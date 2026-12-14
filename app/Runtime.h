// SPDX-License-Identifier: GPL-2.0-only
#pragma once
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <vlc/vlc.h>
#include "firmware.h"

#if defined(__arm64__)
#define VLC_ARCH @"arm64"
#define VLC_HASH "64a89d93cdd30b0e97131743e246373db82d6826ea882d265d46d74b136da2b7"
#elif defined(__x86_64__)
#define VLC_ARCH @"intel64"
#define VLC_HASH "1ef6c903e2dc026d4e58ddf7b2a9ed0eb6f8caf80a9a9f46f96490340b962707"
#endif

static NSString *playerDir(NSString *root) {
    return [root stringByAppendingPathComponent:@"VLC-3.0.24-" VLC_ARCH];
}
static NSString *firmwareDir(NSString *root) {
    return [root stringByAppendingPathComponent:@"firmware"];
}
static BOOL playerInstalled(NSString *root) {
    for (NSString *name in @[@"lib/libvlccore.dylib", @"lib/libvlc.dylib", @"plugins/libts_plugin.dylib"])
        if (![NSFileManager.defaultManager fileExistsAtPath:[playerDir(root) stringByAppendingPathComponent:name]])
            return NO;
    return YES;
}
static BOOL installed(NSString *root) {
    return playerInstalled(root) && load_images(firmwareDir(root).fileSystemRepresentation);
}

static BOOL runTool(NSString *path, NSArray<NSString *> *args) {
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:path];
    task.arguments = args;
    task.standardInput = NSFileHandle.fileHandleWithNullDevice;
    task.standardOutput = NSFileHandle.fileHandleWithNullDevice;
    if (![task launchAndReturnError:nil]) return NO;
    [task waitUntilExit];
    return task.terminationStatus == 0;
}
static BOOL download(NSString *url, NSString *file, const char *sha) {
    if (!runTool(@"/usr/bin/curl", @[@"-q", @"--proto", @"=https", @"-fsSL", @"--retry", @"2",
                                     @"--max-time", @"300", @"-o", file, url])) return NO;
    NSData *data = [NSData dataWithContentsOfFile:file options:NSDataReadingMappedIfSafe error:nil];
    return data && matches_hash(data.bytes, data.length, sha);
}
// All temporary files live on the same volume as the destination. Never modify the app bundle.
static NSString *installComponents(NSString *root) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *work = [root stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *mount = [work stringByAppendingPathComponent:@"disc"];
    BOOL mounted = NO;
    NSError *err = nil;
    if (![fm createDirectoryAtPath:work withIntermediateDirectories:YES
                        attributes:@{NSFilePosixPermissions:@0700} error:&err]) return err.localizedDescription;
    @try {
        NSString *fw = firmwareDir(root);
        if (![fm createDirectoryAtPath:fw withIntermediateDirectories:YES attributes:nil error:&err])
            return err.localizedDescription;
        NSString *base = @"https://raw.githubusercontent.com/LibreELEC/dvb-firmware/"
                          "90261ae2934329f6ca84dd6c72d10d0777bf4b0e/firmware/";
        for (size_t i = 0; i < IMAGE_COUNT; i++) {
            const struct image *img = &images[i];
            if (read_image(fw.fileSystemRepresentation, img)) continue;
            NSString *name = @(img->name);
            NSString *tmp = [work stringByAppendingPathComponent:name];
            NSString *dest = [fw stringByAppendingPathComponent:name];
            if (!download([base stringByAppendingString:name], tmp, img->sha))
                return [NSString stringWithFormat:@"Download o verifica di %@ non riusciti.", name];
            if (rename(tmp.fileSystemRepresentation, dest.fileSystemRepresentation))
                return @"Impossibile salvare il firmware.";
        }
        if (!playerInstalled(root)) {
            NSString *url = @"https://download.videolan.org/pub/videolan/vlc/3.0.24/macosx/vlc-3.0.24-" VLC_ARCH @".dmg";
            NSString *dmg = [work stringByAppendingPathComponent:@"vlc.dmg"];
            if (!download(url, dmg, VLC_HASH)) return @"Download o verifica di VLC non riusciti.";
            mounted = runTool(@"/usr/bin/hdiutil", @[@"attach", @"-readonly", @"-nobrowse", @"-mountpoint", mount, dmg]);
            if (!mounted) return @"Impossibile aprire l’immagine di VLC.";
            NSString *src = [mount stringByAppendingPathComponent:@"VLC.app/Contents/MacOS"];
            NSString *stage = [work stringByAppendingPathComponent:@"player"];
            if (![fm createDirectoryAtPath:stage withIntermediateDirectories:NO attributes:nil error:&err])
                return err.localizedDescription;
            for (NSString *name in @[@"lib", @"plugins"]) {
                if (![fm copyItemAtPath:[src stringByAppendingPathComponent:name]
                                 toPath:[stage stringByAppendingPathComponent:name] error:&err])
                    return err.localizedDescription;
            }
            NSString *dest = playerDir(root);
            if ([fm fileExistsAtPath:dest] &&
                ![fm moveItemAtPath:dest toPath:[work stringByAppendingPathComponent:@"incomplete"] error:&err])
                return err.localizedDescription;
            if (![fm moveItemAtPath:stage toPath:dest error:&err]) return err.localizedDescription;
        }
        return installed(root) ? nil : @"Verifica dei componenti non riuscita.";
    } @finally {
        if (!mounted || runTool(@"/usr/bin/hdiutil", @[@"detach", mount]))
            [fm removeItemAtPath:work error:nil];
    }
}

// Use the official VLC 3 header declarations without a link-time dependency on the developer's VLC.
#define VLC_FUNCTIONS(X) \
    X(libvlc_new) X(libvlc_release) X(libvlc_audio_set_mute) X(libvlc_audio_set_volume) \
    X(libvlc_media_add_option) X(libvlc_media_get_stats) X(libvlc_media_new_fd) X(libvlc_media_release) \
    X(libvlc_media_player_new_from_media) X(libvlc_media_player_play) X(libvlc_media_player_release) \
    X(libvlc_media_player_set_nsobject) X(libvlc_media_player_stop) X(libvlc_video_get_track)
#define DECLARE(fn) __typeof__(&fn) fn;
static struct { VLC_FUNCTIONS(DECLARE) } api;
#undef DECLARE

static libvlc_instance_t *openPlayer(NSString *root, BOOL silent) {
    NSString *dir = playerDir(root);
    setenv("VLC_PLUGIN_PATH", [dir stringByAppendingPathComponent:@"plugins"].fileSystemRepresentation, 1);
    NSString *core = [dir stringByAppendingPathComponent:@"lib/libvlccore.dylib"];
    NSString *lib = [dir stringByAppendingPathComponent:@"lib/libvlc.dylib"];
    if (!dlopen(core.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL)) return NULL;
    void *handle = dlopen(lib.fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL);
    if (!handle) return NULL;
#define BIND(fn) if (!(api.fn = dlsym(handle, #fn))) return NULL;
    VLC_FUNCTIONS(BIND)
#undef BIND
    const char *args[] = {"--no-video-title-show", "--no-osd", "--no-media-library", "--vout=macosx",
                          "--no-spu", "--no-metadata-network-access", "--aout=adummy"};
    return api.libvlc_new(silent ? 7 : 6, args);
}
