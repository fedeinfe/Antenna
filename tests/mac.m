// SPDX-License-Identifier: GPL-2.0-only
// Test first-use setup and MPEG-TS decoding in a private directory, without a receiver.
#import "../app/Runtime.h"
#import <Cocoa/Cocoa.h>
#include <fcntl.h>
#include <unistd.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 3) {
            fprintf(stderr, "Usage: %s <test directory> <test.ts>\n", argv[0]);
            return 2;
        }
        NSString *root = [@(argv[1]) stringByStandardizingPath];
        if (!root.isAbsolutePath) return 2;
        if (!installed(root)) {
            NSString *error = installComponents(root);
            if (error) {
                NSLog(@"%@", error);
                return 1;
            }
        }
        NSApplication *app = NSApplication.sharedApplication;
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 320, 240)
                                                      styleMask:NSWindowStyleMaskBorderless
                                                        backing:NSBackingStoreBuffered defer:NO];
        NSView *view = window.contentView;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            libvlc_instance_t *vlc = openPlayer(root, YES);
            if (!vlc) exit(1);
            int fd = open(argv[2], O_RDONLY);
            if (fd < 0) exit(1);
            libvlc_media_t *media = api.libvlc_media_new_fd(vlc, fd);
            if (!media) exit(1);
            api.libvlc_media_add_option(media, ":demux=ts");
            libvlc_media_player_t *p = api.libvlc_media_player_new_from_media(media);
            if (!p) exit(1);
            api.libvlc_media_player_set_nsobject(p, (__bridge void *)view);
            if (api.libvlc_media_player_play(p) < 0) exit(1);
            libvlc_media_stats_t st = {};
            for (int i = 0; i < 100; i++) {
                usleep(100000);
                api.libvlc_media_get_stats(media, &st);
                if (st.i_displayed_pictures > 10 && i > 80) break;
            }
            printf("Video %d, audio %d, displayed %d\n", st.i_decoded_video, st.i_decoded_audio, st.i_displayed_pictures);
            api.libvlc_media_player_stop(p);
            api.libvlc_media_player_release(p);
            api.libvlc_media_release(media);
            api.libvlc_release(vlc);
            close(fd);
            exit((st.i_decoded_audio > 10 && st.i_displayed_pictures > 10) ? 0 : 1);
        });
        [app run];
    }
}
