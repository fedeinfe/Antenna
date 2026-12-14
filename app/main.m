// SPDX-License-Identifier: GPL-2.0-only
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import "Runtime.h"

#define fmt(...) [NSString stringWithFormat:__VA_ARGS__]
static NSColor *rgb(int c) {
    return [NSColor colorWithSRGBRed:(c >> 16) / 255.
                               green:((c >> 8) & 255) / 255.
                                blue:(c & 255) / 255.
                               alpha:1];
}
static NSColor *accent(void) { return rgb(0x54e2c2); }
static NSColor *muted(void) { return rgb(0x98a9bc); }
static NSView *panel(NSView *parent, NSRect f, int color) {
    NSView *v = [[NSView alloc] initWithFrame:f];
    v.wantsLayer = YES;
    v.layer.backgroundColor = rgb(color).CGColor;
    [parent addSubview:v];
    return v;
}
static NSTextField *label(NSView *parent, NSRect f, NSString *text, int size, NSFontWeight w,
                          NSColor *color) {
    NSTextField *l = [NSTextField labelWithString:text];
    l.font = [NSFont systemFontOfSize:size weight:w];
    l.textColor = color;
    l.frame = f;
    l.lineBreakMode = NSLineBreakByTruncatingTail;
    [parent addSubview:l];
    return l;
}
static NSImage *symbol(NSString *name, CGFloat size) {
    return [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil]
        imageWithSymbolConfiguration:[NSImageSymbolConfiguration
                                         configurationWithPointSize:size
                                                             weight:NSFontWeightMedium]];
}
static NSButton *button(NSView *parent, NSRect f, NSString *icon, NSString *hint, id target, SEL action) {
    NSButton *b = [NSButton buttonWithImage:symbol(icon, 17) target:target action:action];
    b.frame = f;
    b.bordered = NO;
    b.contentTintColor = NSColor.whiteColor;
    b.toolTip = hint;
    [b setAccessibilityLabel:hint];
    [parent addSubview:b];
    return b;
}
static NSString *const libraryName = @"Antenna";
static const int tunerNoSignal = 3; // Exit status from driver/tuner.c
static NSString *channelFile(void) {
    NSURL *dir = [[[NSFileManager defaultManager]
                      URLsForDirectory:NSApplicationSupportDirectory
                             inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:libraryName];
    [[NSFileManager defaultManager] createDirectoryAtURL:dir
                             withIntermediateDirectories:YES
                                              attributes:nil
                                                   error:nil];
    // Keep using the existing list on upgrades.
    NSString *legacy = [dir URLByAppendingPathComponent:@"Canali.tsv"].path;
    return [NSFileManager.defaultManager fileExistsAtPath:legacy] ? legacy
        : [dir URLByAppendingPathComponent:@"Channels.tsv"].path;
}
@interface Channel : NSObject
@property(copy) NSString *name, *key, *number;
@property int freq, sid, lcn;
@property BOOL tv;
@property(strong) NSMutableArray<NSNumber *> *frequencies;
@end
@implementation Channel
@end

static NSArray<Channel *> *channels(NSString *text) {
    NSMutableDictionary<NSString *, Channel *> *map = [NSMutableDictionary dictionary];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray *a = [line componentsSeparatedByString:@"\t"];
        if (a.count != 6 || ![a[0] isEqual:@"CH"])
            continue;
        int freq = [a[1] intValue], sid = [a[2] intValue], lcn = [a[3] intValue];
        if (freq < 174000 || freq > 694000 || sid <= 0 || sid > 65535)
            continue;
        NSString *name =
            [a[5] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *key = fmt(@"%d/%@", lcn, name.uppercaseString);
        Channel *ch = map[key];
        if (!ch) {
            ch = [Channel new];
            ch.name = name;
            ch.key = key;
            ch.freq = freq;
            ch.sid = sid;
            ch.lcn = lcn;
            ch.number = lcn ? fmt(@"%d", lcn) : @"–";
            ch.tv = [a[4] boolValue];
            ch.frequencies = [NSMutableArray array];
            map[key] = ch;
        }
        if (ch.sid == sid && ![ch.frequencies containsObject:@(freq)])
            [ch.frequencies addObject:@(freq)];
    }
    return [map.allValues sortedArrayUsingComparator:^NSComparisonResult(Channel *a, Channel *b) {
        int x = a.lcn ?: 9999, y = b.lcn ?: 9999;
        return x == y ? [a.name localizedStandardCompare:b.name]
                      : (x < y ? NSOrderedAscending : NSOrderedDescending);
    }];
}

@interface Antenna : NSObject <NSApplicationDelegate, NSTableViewDelegate, NSTableViewDataSource,
                               NSSearchFieldDelegate, NSWindowDelegate> {
    NSWindow *win;
    NSView *screen, *placeholder, *video, *side, *controls;
    NSTextField *heading, *descriptionLine, *playing, *details, *status, *count, *empty;
    NSImageView *mark;
    NSButton *scan, *star, *stop, *audio, *full, *prev, *next, *go;
    NSProgressIndicator *progress;
    NSSearchField *search;
    NSSegmentedControl *segments;
    NSSlider *volume;
    NSTableView *list;
    NSArray<Channel *> *all, *shown;
    NSMutableSet *favorites;
    Channel *selected;
    NSTask *task;
    NSFileHandle *stream;
    BOOL scanning, mutedAudio, cinema, quitting, testing;
    NSInteger epoch;
    dispatch_queue_t teardown;
    BOOL busy, preparing;
    libvlc_instance_t *vlc;
    libvlc_media_player_t *player;
    libvlc_media_t *media;
    NSMutableString *scanData;
    NSString *errorText;
    int scanCount, attempt, seconds, frames, stalled;
}
@end

@implementation Antenna
- (void)menu {
    NSMenu *bar = [NSMenu new];
    NSMenu *appMenu = [NSMenu new];
    [bar addItem:[NSMenuItem new]];
    bar.itemArray.lastObject.submenu = appMenu;
    [appMenu addItemWithTitle:@"About Antenna"
                       action:@selector(orderFrontStandardAboutPanel:)
                keyEquivalent:@""];
    [appMenu addItem:NSMenuItem.separatorItem];
    [appMenu addItemWithTitle:@"Hide Antenna" action:@selector(hide:) keyEquivalent:@"h"];
    [appMenu addItemWithTitle:@"Quit Antenna" action:@selector(terminate:) keyEquivalent:@"q"];
    NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
    [bar addItem:[NSMenuItem new]];
    bar.itemArray.lastObject.submenu = edit;
    [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    NSMenu *tv = [[NSMenu alloc] initWithTitle:@"TV"];
    [bar addItem:[NSMenuItem new]];
    bar.itemArray.lastObject.submenu = tv;
    for (NSArray *item in @[
             @[ @"Find Channel", @"find:", @"f" ], @[ @"Previous Channel", @"previous:", @"[" ],
             @[ @"Next Channel", @"following:", @"]" ], @[ @"Toggle Favorite", @"favorite:", @"d" ],
             @[ @"Mute or Unmute", @"mute:", @"m" ], @[ @"Full Screen", @"fullscreen:", @"\r" ],
             @[ @"Stop", @"halt:", @"." ]
         ]) {
        [tv addItemWithTitle:item[0] action:NSSelectorFromString(item[1]) keyEquivalent:item[2]].target =
            self;
    }
    NSApp.mainMenu = bar;
}
- (void)build {
    [self menu];
    win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1130, 660)
                                      styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                        backing:NSBackingStoreBuffered
                                          defer:NO];
    win.title = @"Antenna — Pinnacle PCTV Hybrid Pro 330e";
    win.delegate = self;
    win.minSize = NSMakeSize(900, 540);
    win.backgroundColor = rgb(0x121a26);
    win.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    win.releasedWhenClosed = NO;
    [win center];
    NSView *root = win.contentView;
    side = panel(root, NSMakeRect(0, 0, 278, 660), 0x151f2c);
    NSImageView *logo = [NSImageView imageViewWithImage:symbol(@"antenna.radiowaves.left.and.right", 24)];
    logo.contentTintColor = accent();
    [side addSubview:logo];
    logo.frame = NSMakeRect(17, 609, 33, 33);
    logo.autoresizingMask = NSViewMinYMargin;
    label(side, NSMakeRect(58, 607, 174, 34), @"Antenna", 24, NSFontWeightBold, NSColor.whiteColor)
        .autoresizingMask = NSViewMinYMargin;
    search = [[NSSearchField alloc] initWithFrame:NSMakeRect(16, 563, 246, 30)];
    search.placeholderString = @"Channel name or number";
    search.delegate = self;
    search.autoresizingMask = NSViewMinYMargin;
    [side addSubview:search];
    segments = [NSSegmentedControl segmentedControlWithLabels:@[ @"All", @"Favorites" ]
                                                 trackingMode:NSSegmentSwitchTrackingSelectOne
                                                       target:self
                                                       action:@selector(filter:)];
    segments.frame = NSMakeRect(14, 521, 250, 30);
    segments.selectedSegment = 0;
    segments.autoresizingMask = NSViewMinYMargin;
    [side addSubview:segments];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(8, 87, 262, 424)];
    scroll.autoresizingMask = NSViewHeightSizable;
    scroll.hasVerticalScroller = YES;
    scroll.drawsBackground = NO;
    list = [NSTableView new];
    NSTableColumn *col = [[NSTableColumn alloc] initWithIdentifier:@"channel"];
    col.width = 258;
    [list addTableColumn:col];
    list.headerView = nil;
    list.rowHeight = 39;
    list.intercellSpacing = NSMakeSize(0, 2);
    list.backgroundColor = NSColor.clearColor;
    list.selectionHighlightStyle = NSTableViewSelectionHighlightStyleNone;
    list.style = NSTableViewStylePlain;
    list.dataSource = self;
    list.delegate = self;
    list.target = self;
    list.action = @selector(choose:);
    scroll.documentView = list;
    [side addSubview:scroll];
    empty = label(side, NSMakeRect(14, 390, 250, 80), @"", 13, NSFontWeightRegular, muted());
    empty.alignment = NSTextAlignmentCenter;
    empty.autoresizingMask = NSViewMinYMargin;
    empty.maximumNumberOfLines = 3;
    empty.lineBreakMode = NSLineBreakByWordWrapping;
    count = label(side, NSMakeRect(20, 54, 242, 20), @"", 12, NSFontWeightMedium, muted());
    scan = [NSButton buttonWithTitle:@"Scan for Channels"
                               image:symbol(@"arrow.triangle.2.circlepath", 13)
                              target:self
                              action:@selector(startScan:)];
    scan.frame = NSMakeRect(14, 12, 250, 35);
    scan.bezelStyle = NSBezelStyleRounded;
    [side addSubview:scan];
    screen = panel(root, NSMakeRect(278, 84, 852, 576), 0x060b11);
    placeholder = panel(screen, screen.bounds, 0x0b121d);
    placeholder.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    mark = [NSImageView imageViewWithImage:symbol(@"tv", 56)];
    mark.contentTintColor = accent();
    [placeholder addSubview:mark];
    heading = label(placeholder, NSZeroRect, @"", 26, NSFontWeightSemibold, NSColor.whiteColor);
    heading.alignment = NSTextAlignmentCenter;
    descriptionLine = label(placeholder, NSZeroRect, @"", 14, NSFontWeightRegular, muted());
    descriptionLine.alignment = NSTextAlignmentCenter;
    descriptionLine.maximumNumberOfLines = 2;
    descriptionLine.lineBreakMode = NSLineBreakByWordWrapping;
    progress = [NSProgressIndicator new];
    progress.indeterminate = NO;
    progress.maxValue = 36;
    progress.hidden = YES;
    [placeholder addSubview:progress];
    go = [NSButton buttonWithTitle:@"Watch" target:self action:@selector(resume:)];
    go.controlSize = NSControlSizeLarge;
    go.bezelStyle = NSBezelStyleRounded;
    go.bezelColor = rgb(0x117d70);
    [placeholder addSubview:go];
    controls = panel(root, NSMakeRect(278, 0, 852, 84), 0x101924);
    playing = label(controls, NSMakeRect(22, 39, 360, 27), @"Digital TV", 19, NSFontWeightSemibold,
                    NSColor.whiteColor);
    details = label(controls, NSMakeRect(22, 17, 330, 19), @"Pinnacle PCTV 330e   ·   DVB-T", 12,
                    NSFontWeightRegular, muted());
    status = label(controls, NSZeroRect, @"", 11, NSFontWeightBold, accent());
    status.alignment = NSTextAlignmentRight;
    star = button(controls, NSZeroRect, @"star", @"Toggle Favorite  ⌘D", self, @selector(favorite:));
    prev =
        button(controls, NSZeroRect, @"backward.end.fill", @"Previous Channel", self, @selector(previous:));
    stop = button(controls, NSZeroRect, @"stop.fill", @"Stop", self, @selector(halt:));
    next =
        button(controls, NSZeroRect, @"forward.end.fill", @"Next Channel", self, @selector(following:));
    audio = button(controls, NSZeroRect, @"speaker.wave.2.fill", @"Mute or unmute", self,
                   @selector(mute:));
    volume = [NSSlider sliderWithValue:55 minValue:0 maxValue:100 target:self action:@selector(level:)];
    [controls addSubview:volume];
    full = button(controls, NSZeroRect, @"arrow.up.left.and.arrow.down.right", @"Full Screen  ⌘↩", self,
                  @selector(fullscreen:));
    [self layout];
    [win makeKeyAndOrderFront:nil];
    [NSApp activate];
}
- (void)layout {
    NSRect bounds = win.contentView.bounds;
    CGFloat w = bounds.size.width, h = bounds.size.height;
    side.hidden = cinema;
    controls.hidden = cinema;
    side.frame = NSMakeRect(0, 0, 278, h);
    screen.frame = cinema ? bounds : NSMakeRect(278, 84, w - 278, h - 84);
    controls.frame = NSMakeRect(278, 0, w - 278, 84);
    CGFloat W = screen.bounds.size.width, H = screen.bounds.size.height;
    mark.frame = NSMakeRect(W / 2 - 48, H / 2 + 40, 96, 76);
    heading.frame = NSMakeRect(20, H / 2 - 10, W - 40, 38);
    descriptionLine.frame = NSMakeRect(40, H / 2 - 62, W - 80, 45);
    progress.frame = NSMakeRect(W / 2 - 150, H / 2 - 82, 300, 14);
    go.frame = NSMakeRect(W / 2 - 111, H / 2 - 105, 222, 38);
    CGFloat x = w - 278;
    playing.frame = NSMakeRect(20, 39, x - 420, 26);
    details.frame = NSMakeRect(20, 16, x - 415, 19);
    status.frame = NSMakeRect(x - 412, 32, 88, 18);
    star.frame = NSMakeRect(x - 320, 24, 32, 36);
    prev.frame = NSMakeRect(x - 278, 24, 34, 36);
    stop.frame = NSMakeRect(x - 240, 24, 34, 36);
    next.frame = NSMakeRect(x - 202, 24, 34, 36);
    audio.frame = NSMakeRect(x - 163, 24, 30, 36);
    volume.frame = NSMakeRect(x - 131, 29, 79, 26);
    full.frame = NSMakeRect(x - 44, 24, 34, 36);
}
- (void)windowDidResize:(NSNotification *)n {
    [self layout];
}
- (void)windowWillEnterFullScreen:(NSNotification *)n {
    cinema = YES;
    [self layout];
}
- (void)windowWillExitFullScreen:(NSNotification *)n {
    cinema = NO;
    [self layout];
}
- (void)fullscreen:(id)sender {
    [win toggleFullScreen:nil];
}
- (void)find:(id)sender {
    if (cinema)
        [self fullscreen:nil];
    [win makeFirstResponder:search];
}
- (void)controlTextDidChange:(NSNotification *)n {
    [self filter:nil];
}
- (void)filter:(id)sender {
    NSString *q = [[search.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]
        stringByReplacingOccurrencesOfString:@" "
                                  withString:@""];
    NSMutableArray *a = [NSMutableArray array];
    for (Channel *ch in all) {
        if (segments.selectedSegment == 1 && ![favorites containsObject:ch.key])
            continue;
        if (!q.length ||
            [[ch.name stringByReplacingOccurrencesOfString:@" "
                                                withString:@""] localizedCaseInsensitiveContainsString:q] ||
            [ch.number hasPrefix:q])
            [a addObject:ch];
    }
    shown = a;
    [list reloadData];
    if (shown.count && (sender || q.length))
        [list scrollRowToVisible:0];
    count.stringValue = shown.count == 1 ? @"1 channel available"
                                         : fmt(@"%lu channels available", (unsigned long)shown.count);
    empty.hidden = shown.count > 0;
    empty.stringValue = q.length                   ? @"No matching channels"
                        : segments.selectedSegment ? @"Click the star to add a channel to your favorites."
                                                   : @"Scan to find TV and radio channels.";
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t {
    return shown.count;
}
- (NSView *)tableView:(NSTableView *)t viewForTableColumn:(NSTableColumn *)column row:(NSInteger)row {
    Channel *ch = shown[row];
    BOOL current = selected == ch;
    NSView *cell = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 254, 39)];
    cell.wantsLayer = YES;
    cell.layer.cornerRadius = 8;
    cell.layer.backgroundColor = rgb(current ? 0x204442 : 0x151f2c).CGColor;
    NSTextField *num = label(cell, NSMakeRect(4, 9, 38, 19), ch.number, 13, NSFontWeightSemibold,
                             current ? accent() : muted());
    num.alignment = NSTextAlignmentCenter;
    label(cell, NSMakeRect(47, 9, 180, 20), ch.name, 14, current ? NSFontWeightSemibold : NSFontWeightRegular,
          NSColor.whiteColor);
    if ([favorites containsObject:ch.key])
        label(cell, NSMakeRect(230, 10, 20, 20), @"★", 14, NSFontWeightMedium, accent());
    return cell;
}
- (void)choose:(id)sender {
    NSInteger i = list.clickedRow;
    if (i >= 0 && i < shown.count && !scanning)
        [self play:shown[i]];
}
- (void)step:(int)d {
    if (!shown.count || scanning)
        return;
    NSInteger i = [shown indexOfObjectIdenticalTo:selected], n = shown.count;
    i = i == NSNotFound ? (d > 0 ? 0 : n - 1) : (i + n + d) % n;
    [self play:shown[i]];
    [list scrollRowToVisible:i];
}
- (void)following:(id)sender {
    [self step:1];
}
- (void)previous:(id)sender {
    [self step:-1];
}
- (void)favorite:(id)sender {
    if (!selected)
        return;
    if ([favorites containsObject:selected.key])
        [favorites removeObject:selected.key];
    else
        [favorites addObject:selected.key];
    [NSUserDefaults.standardUserDefaults setObject:favorites.allObjects forKey:@"stars"];
    [self filter:nil];
    [self update];
}
- (void)mute:(id)sender {
    mutedAudio = !mutedAudio;
    [self level:nil];
}
- (void)level:(id)sender {
    if (sender)
        mutedAudio = NO;
    int value = mutedAudio ? 0 : volume.intValue;
    if (player) {
        api.libvlc_audio_set_volume(player, value);
        api.libvlc_audio_set_mute(player, !value);
    }
    audio.image = symbol(value ? @"speaker.wave.2.fill" : @"speaker.slash.fill", 17);
}
- (void)update {
    star.enabled = selected && !scanning;
    star.image = symbol([favorites containsObject:selected.key ?: @""] ? @"star.fill" : @"star", 17);
    star.contentTintColor = accent();
    stop.enabled = busy;
    prev.enabled = next.enabled = !scanning && all.count > 0;
    scan.title = scanning ? @"Cancel Scan" : @"Scan for Channels";
    progress.hidden = !scanning;
    go.hidden = busy;
    if (!busy)
        go.title = selected ? fmt(@"Watch %@", selected.name.length <= 19 ? selected.name : @"Live TV")
                            : @"Scan for Channels";
    playing.stringValue = scanning ? @"Scanning" : selected ? selected.name : @"Digital TV";
    details.stringValue = selected && !scanning ? fmt(@"%@   ·   %.1f MHz   ·   DVB-T", selected.number,
                                                      selected.frequencies[attempt].intValue / 1000.)
                                                : @"Pinnacle PCTV 330e   ·   DVB-T";
}
- (void)message:(NSString *)title text:(NSString *)body icon:(NSString *)icon {
    heading.stringValue = title;
    descriptionLine.stringValue = body;
    mark.image = symbol(icon, 56);
    placeholder.hidden = NO;
}
- (void)home {
    [self message:all.count ? @"Choose a channel" : @"Find your channels"
             text:all.count ? @"Select a channel in the list to start watching or listening."
                            : @"Connect your antenna and Pinnacle PCTV Hybrid Pro 330e, then start a scan."
             icon:@"tv"];
    status.stringValue = @"";
    [self update];
}
- (void)resume:(id)sender {
    if (selected)
        [self play:selected];
    else
        [self startScan:nil];
}
- (void)shutdown {
    epoch++;
    busy = scanning = NO;
    NSTask *old = task;
    task = nil;
    NSFileHandle *handle = stream;
    stream = nil;
    libvlc_media_player_t *p = player;
    player = NULL;
    libvlc_media_t *m = media;
    media = NULL;
    NSView *v = video;
    video = nil;
    v.hidden = YES;
    if (old.running)
        [old terminate];
    dispatch_async(teardown, ^{
        if (old) {
            for (int j = 0; j < 40 && old.running; j++)
                usleep(50000);
            if (old.running)
                kill(old.processIdentifier, SIGKILL);
            [old waitUntilExit];
        }
        if (p) {
            api.libvlc_media_player_stop(p);
            api.libvlc_media_player_release(p);
        }
        if (m)
            api.libvlc_media_release(m);
        [handle closeFile];
        dispatch_async(dispatch_get_main_queue(), ^{
            [v removeFromSuperview];
        });
    });
}
- (void)halt:(id)sender {
    [self shutdown];
    [self home];
    if (cinema)
        [self fullscreen:nil];
}
- (void)problem:(NSString *)msg {
    if (testing)
        NSLog(@"Error %@", msg);
    [self shutdown];
    [self update];
    status.stringValue = @"";
    if (cinema)
        [self fullscreen:nil];
    [self message:@"Live TV unavailable" text:msg icon:@"exclamationmark.triangle"];
}
- (void)prepare:(dispatch_block_t)ready {
    if (preparing || quitting) return;
    NSString *root = channelFile().stringByDeletingLastPathComponent;
    BOOL downloadNeeded = !installed(root);
    if (downloadNeeded) {
        NSAlert *prompt = [NSAlert new];
        prompt.messageText = @"Download the TV components?";
        prompt.informativeText = @"Antenna will download firmware for the Pinnacle PCTV Hybrid Pro 330e from LibreELEC on GitHub and VLC components from VideoLAN (up to 65 MB). Once Antenna verifies the files, you can watch TV offline.";
        [prompt addButtonWithTitle:@"Download and Continue"];
        [prompt addButtonWithTitle:@"Cancel"];
        if ([prompt runModal] != NSAlertFirstButtonReturn) return;
    }
    preparing = YES;
    go.enabled = scan.enabled = NO;
    [self message:@"Setting up Antenna"
             text:downloadNeeded ? @"Downloading and verifying components…"
                                 : @"Preparing the video player…"
             icon:downloadNeeded ? @"arrow.down.circle" : @"tv"];
    BOOL silent = testing && !getenv("ANTENNA_AUDIO_TEST");
    dispatch_async(teardown, ^{
        NSString *error = downloadNeeded ? installComponents(root) : nil;
        if (downloadNeeded && !error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                self->descriptionLine.stringValue = @"Starting VLC for the first time. This may take a few minutes.";
            });
        }
        libvlc_instance_t *instance = error ? NULL : openPlayer(root, silent);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->quitting) {
                if (instance) api.libvlc_release(instance);
                return;
            }
            self->preparing = NO;
            self->go.enabled = self->scan.enabled = YES;
            if (!instance) {
                [self message:@"Setup failed"
                         text:error ?: @"Could not start VLC."
                         icon:@"exclamationmark.triangle"];
                return;
            }
            self->vlc = instance;
            ready();
        });
    });
}
- (void)play:(Channel *)ch {
    if (!ch || scanning)
        return;
    if (!vlc) {
        [self prepare:^{ [self play:ch]; }];
        return;
    }
    selected = ch;
    attempt = 0;
    if (!testing)
        [NSUserDefaults.standardUserDefaults setObject:ch.key forKey:@"lastChannel"];
    [self begin:NO];
}
- (void)startScan:(id)sender {
    if (scanning) {
        [self halt:nil];
        return;
    }
    if (!vlc) {
        [self prepare:^{ [self startScan:nil]; }];
        return;
    }
    scanData = [NSMutableString string];
    scanCount = 0;
    progress.doubleValue = 0;
    [self begin:YES];
}
- (void)begin:(BOOL)isScan {
    [self shutdown];
    busy = YES;
    scanning = isScan;
    errorText = nil;
    frames = seconds = stalled = 0;
    [self update];
    [list reloadData];
    status.stringValue = @"";
    [self message:isScan ? @"Scanning for channels" : selected.name
             text:@"Starting the USB tuner…"
             icon:isScan ? @"antenna.radiowaves.left.and.right" : @"tv"];
    NSInteger token = epoch;
    dispatch_async(teardown, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            if (token == self->epoch)
                [self launch];
        });
    });
}
- (void)launch {
    task = [NSTask new];
    task.executableURL = [NSBundle.mainBundle URLForAuxiliaryExecutable:@"tuner"];
    NSMutableDictionary *env = NSProcessInfo.processInfo.environment.mutableCopy;
    env[@"ANTENNA_FW"] = firmwareDir(channelFile().stringByDeletingLastPathComponent);
    task.environment = env;
    task.arguments = scanning ? @[ @"scan" ] : @[ selected.frequencies[attempt].stringValue ];
    NSPipe *log = [NSPipe pipe];
    task.standardError = log;
    if (scanning)
        task.standardOutput = NSFileHandle.fileHandleWithNullDevice;
    else {
        NSPipe *pipe = [NSPipe pipe];
        stream = pipe.fileHandleForReading;
        task.standardOutput = pipe;
    }
    NSError *e = nil;
    if (![task launchAndReturnError:&e]) {
        task = nil;
        [self problem:e.localizedDescription];
        return;
    }
    NSInteger token = epoch;
    NSTask *current = task;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        FILE *fp = fdopen(dup(log.fileHandleForReading.fileDescriptor), "r");
        char buf[2048];
        while (fp && fgets(buf, sizeof buf, fp)) {
            @autoreleasepool {
                NSString *line = [[NSString alloc] initWithBytes:buf
                                                          length:strlen(buf)
                                                        encoding:NSUTF8StringEncoding];
                if (!line)
                    continue;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (self->epoch == token)
                        [self read:line];
                });
            }
        }
        if (fp)
            fclose(fp);
        [current waitUntilExit];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->epoch == token)
                [self finished:current.terminationStatus];
        });
    });
    if (scanning)
        return;
    video = panel(screen, screen.bounds, 0x000000);
    video.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [screen addSubview:placeholder positioned:NSWindowAbove relativeTo:video];
    media = api.libvlc_media_new_fd(vlc, stream.fileDescriptor);
    if (!media) {
        [self problem:@"Could not open the video stream."];
        return;
    }
    api.libvlc_media_add_option(media, ":demux=ts");
    api.libvlc_media_add_option(media, ":file-caching=650");
    api.libvlc_media_add_option(media, fmt(@":program=%d", selected.sid).UTF8String);
    player = api.libvlc_media_player_new_from_media(media);
    if (!player) {
        [self problem:@"Could not create the video player."];
        return;
    }
    api.libvlc_media_player_set_nsobject(player, (__bridge void *)video);
    [self level:nil];
    if (api.libvlc_media_player_play(player) < 0)
        [self problem:@"Could not play this channel."];
}
- (void)read:(NSString *)line {
    NSString *prefix = @"ERROR ";
    if ([line hasPrefix:prefix])
        errorText = [[line substringFromIndex:prefix.length]
            stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet];
    if ([line hasPrefix:@"CH\t"] && scanning) {
        [scanData appendString:line];
        scanCount++;
    }
    int step, f;
    if (scanning && sscanf(line.UTF8String, "SCAN %d %d", &step, &f) == 2) {
        progress.doubleValue = step - 1;
        descriptionLine.stringValue =
            fmt(@"%.1f MHz   ·   Frequency %d of 36   ·   Found %d", f / 1000., step, scanCount);
    } else if (!scanning && [line hasPrefix:@"FREQ "])
        descriptionLine.stringValue = @"Waiting for the broadcast…";
}
- (void)finished:(int)code {
    if (scanning) {
        NSArray *result = channels(scanData);
        [self shutdown];
        if (code || !result.count) {
            [self home];
            [self message:@"Scan failed"
                     text:errorText
                              ?: @"No channels found. Check your antenna. Your previous list is unchanged."
                     icon:@"antenna.radiowaves.left.and.right.slash"];
            return;
        }
        NSError *err = nil;
        [scanData writeToFile:channelFile() atomically:YES encoding:NSUTF8StringEncoding error:&err];
        all = result;
        selected = all.firstObject;
        attempt = 0;
        search.stringValue = @"";
        segments.selectedSegment = 0;
        [self filter:self];
        [self home];
        [self message:all.count == 1 ? @"1 channel found" : fmt(@"%lu channels found", (unsigned long)all.count)
                 text:err ? @"Could not save this list. It will be available until you quit."
                          : @"Channel list saved. Select a channel to start watching or listening."
                 icon:@"checkmark.circle"];
    } else if (attempt + 1 < selected.frequencies.count && code == tunerNoSignal) {
        attempt++;
        [self begin:NO];
    } else
        [self problem:errorText ?: @"The stream stopped. Check the USB connection and try again."];
}
- (void)tick:(NSTimer *)timer {
    if (!player || !media)
        return;
    libvlc_media_stats_t st = {};
    api.libvlc_media_get_stats(media, &st);
    seconds++;
    int decoded = selected.tv ? st.i_displayed_pictures : st.i_decoded_audio;
    if (testing)
        NSLog(@"%@ | %d s | video %d audio %d displayed %d played %d track %d", selected.name, seconds,
              st.i_decoded_video, st.i_decoded_audio, st.i_displayed_pictures, st.i_played_abuffers,
              api.libvlc_video_get_track(player));
    if (decoded > frames) {
        if (!frames) {
            [self level:nil];
            status.stringValue = @"●  LIVE";
            if (selected.tv)
                placeholder.hidden = YES;
            else
                [self message:selected.name text:@"Live radio" icon:@"radio"];
        }
        stalled = 0;
        frames = decoded;
    } else if (++stalled > 14) {
        if (attempt + 1 < selected.frequencies.count) {
            attempt++;
            [self begin:NO];
        } else
            [self problem:@"This channel is unavailable. Try again or choose another channel."];
    }
}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    testing = getenv("ANTENNA_TEST") != NULL;
    teardown = dispatch_queue_create("it.locale.antenna330e.player", DISPATCH_QUEUE_SERIAL);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    favorites = [NSMutableSet setWithArray:[defaults arrayForKey:@"stars"] ?: @[]];
    all = channels([NSString stringWithContentsOfFile:channelFile() encoding:NSUTF8StringEncoding error:nil]
                       ?: @"");
    selected = all.firstObject;
    for (Channel *ch in all)
        if ([ch.key isEqual:[defaults stringForKey:@"lastChannel"]])
            selected = ch;
    [self build];
    [self filter:nil];
    [self home];
    if (getenv("ANTENNA_LAYOUT")) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            NSView *v = self->win.contentView;
            NSBitmapImageRep *bitmap = [v bitmapImageRepForCachingDisplayInRect:v.bounds];
            [v cacheDisplayInRect:v.bounds toBitmapImageRep:bitmap];
            [[bitmap representationUsingType:NSBitmapImageFileTypePNG
                                  properties:@{}] writeToFile:@"build/layout.png" atomically:YES];
            [NSApp terminate:nil];
        });
        return;
    }
    if (testing) mutedAudio = YES;
    [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
    if (testing) {
        NSLog(@"Channels %lu", (unsigned long)all.count);
        for (Channel *ch in all)
            if (ch.lcn == 1) {
                [self play:ch];
                break;
            }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            for (Channel *ch in self->all)
                if (ch.lcn == 5) {
                    [self play:ch];
                    break;
                }
        });
        [NSTimer scheduledTimerWithTimeInterval:25
                                        repeats:NO
                                          block:^(NSTimer *t) {
                                              [NSApp terminate:nil];
                                          }];
    }
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app {
    return YES;
}
- (void)completeQuit:(id)sender {
    [NSApp replyToApplicationShouldTerminate:YES];
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    if (quitting)
        return NSTerminateLater;
    quitting = YES;
    [self shutdown];
    dispatch_async(teardown, ^{
        if (self->vlc)
            api.libvlc_release(self->vlc);
        [self performSelectorOnMainThread:@selector(completeQuit:)
                               withObject:nil
                            waitUntilDone:NO
                                    modes:@[ NSRunLoopCommonModes, NSModalPanelRunLoopMode ]];
    });
    return NSTerminateLater;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        Antenna *delegate = [Antenna new];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
