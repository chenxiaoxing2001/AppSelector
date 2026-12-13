#import "AppDelegate.h"
#import "AppModels.h"
#import "DockHoverMonitor.h"
#import "RadialMenuPanel.h"
#import "SettingsWindowController.h"
#import <ApplicationServices/ApplicationServices.h>

static NSString * const kHoverCommandNotification = @"com.cxx.appselector.hoverCommand";

@interface AppDelegate ()
@property (nonatomic, assign) BOOL hasFinishedInitialLaunch;
@property (nonatomic, strong, nullable) NSTimer *autoQuitTimer;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSDictionary *> *trackedAppProcesses;
@property (nonatomic, strong) NSMutableSet<NSNumber *> *hadWindowPids;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSDate *> *zeroSinceMap;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];

    AppSettingsStore *store = [AppSettingsStore sharedStore];
    [store applyCurrentProfileDockIcon];

    DockHoverMonitor *monitor = [DockHoverMonitor sharedMonitor];
    monitor.isMenuVisible = ^BOOL{
        return [RadialPanelController sharedController].isVisible;
    };
    monitor.isSettingsOpen = ^BOOL{
        return [RadialPanelController sharedController].isSettingsOpen;
    };
    monitor.menuFrameProvider = ^NSRect{
        return [[RadialPanelController sharedController] currentPanelFrame];
    };
    monitor.onHoverOpen = ^(NSRect dockIconRect) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[RadialPanelController sharedController] showWithAnchorRect:dockIconRect hasAnchor:YES];
        });
    };
    monitor.onHoverExitAll = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            [[RadialPanelController sharedController] hide];
        });
    };
    [monitor start];

    if (store.currentProfileIndex > 0) {
        [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                            selector:@selector(handleHoverCommand:)
                                                                name:kHoverCommandNotification
                                                              object:nil];
    }

    [RadialPanelController sharedController].onRequestOpenSettings = ^(NSInteger highlightSlot) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[SettingsWindowController sharedController] showWithHighlightSlot:highlightSlot];
        });
    };

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(handleSettingsChanged)
                                                 name:AppSelectorSettingsDidChangeNotification
                                               object:nil];

    if (store.currentProfileIndex == 0) {
        self.trackedAppProcesses = [NSMutableDictionary dictionary];
        self.hadWindowPids = [NSMutableSet set];
        self.zeroSinceMap = [NSMutableDictionary dictionary];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(trackAutoQuitApp:)
                                                     name:AppSelectorAutoQuitTrackNotification object:nil];
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self.hasFinishedInitialLaunch = YES;
        if (store.currentProfileIndex == 0) {
            [store launchAllEnabledSecondaryProfiles];
        }
    });
}

- (void)handleHoverCommand:(NSNotification *)note {
    NSInteger targetProfile = [note.userInfo[@"profileIndex"] integerValue];
    if (targetProfile != [AppSettingsStore sharedStore].currentProfileIndex) return;

    NSString *action = note.userInfo[@"action"];
    NSString *rectStr = note.userInfo[@"rect"];
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([action isEqualToString:@"open"]) {
            NSRect r = rectStr.length > 0 ? NSRectFromString(rectStr) : NSZeroRect;
            [[RadialPanelController sharedController] showWithAnchorRect:r hasAnchor:!NSIsEmptyRect(r)];
        } else if ([action isEqualToString:@"close"]) {
            [[RadialPanelController sharedController] hide];
        }
    });
}

- (void)applicationDidBecomeActive:(NSNotification *)notification {
    if (self.hasFinishedInitialLaunch) [self handleSettingsChanged];
}

- (void)handleSettingsChanged {
    [[DockHoverMonitor sharedMonitor] start];
    if (![AppSettingsStore sharedStore].autoQuitClosedAppsEnabled) {
        [self.trackedAppProcesses removeAllObjects];
        [self.hadWindowPids removeAllObjects];
        [self.zeroSinceMap removeAllObjects];
        [self.autoQuitTimer invalidate];
        self.autoQuitTimer = nil;
    }
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    if (!self.hasFinishedInitialLaunch) {
        return NO;
    }
    [[DockHoverMonitor sharedMonitor] markOpenedByClick];
    NSRect rect = NSZeroRect;
    BOOL hasRect = [[DockHoverMonitor sharedMonitor] findDockIconCocoaRect:&rect];
    [[RadialPanelController sharedController] toggleWithAnchorRect:rect hasAnchor:hasRect];
    return NO;
}

- (NSMenu *)applicationDockMenu:(NSApplication *)sender {
    NSMenu *menu = [[NSMenu alloc] init];

    NSMenuItem *showItem = [[NSMenuItem alloc] initWithTitle:@"弹出应用圆盘" action:@selector(menuShowWheel) keyEquivalent:@""];
    showItem.target = self;
    [menu addItem:showItem];

    NSMenuItem *settingsItem = [[NSMenuItem alloc] initWithTitle:@"设置..." action:@selector(menuOpenSettings) keyEquivalent:@""];
    settingsItem.target = self;
    [menu addItem:settingsItem];

    if ([AppSettingsStore sharedStore].currentProfileIndex > 0) {
        [menu addItem:[NSMenuItem separatorItem]];
        NSMenuItem *removeItem = [[NSMenuItem alloc] initWithTitle:@"关闭并从程序坞移除" action:@selector(menuRemoveSelfFromDock) keyEquivalent:@""];
        removeItem.target = self;
        [menu addItem:removeItem];
    }

    return menu;
}

- (void)menuRemoveSelfFromDock {
    NSInteger idx = [AppSettingsStore sharedStore].currentProfileIndex;
    if (idx > 0) {
        [[AppSettingsStore sharedStore] removeAndTerminateProfileApp:idx];
    }
}

- (void)menuShowWheel {
    [[DockHoverMonitor sharedMonitor] markOpenedByClick];
    NSRect rect = NSZeroRect;
    BOOL hasRect = [[DockHoverMonitor sharedMonitor] findDockIconCocoaRect:&rect];
    [[RadialPanelController sharedController] showWithAnchorRect:rect hasAnchor:hasRect];
}

- (void)menuOpenSettings {
    [[SettingsWindowController sharedController] showWithHighlightSlot:-1];
}

- (NSInteger)windowCountForPID:(pid_t)pid {
    AXUIElementRef appElem = AXUIElementCreateApplication(pid);
    if (!appElem) return -1;
    AXUIElementSetMessagingTimeout(appElem, 0.12);
    CFTypeRef val = NULL;
    AXError err = AXUIElementCopyAttributeValue(appElem, kAXWindowsAttribute, &val);
    CFRelease(appElem);
    if (err == kAXErrorSuccess && val) {
        NSArray *windows = CFBridgingRelease(val);
        return [windows isKindOfClass:[NSArray class]] ? (NSInteger)windows.count : -1;
    }
    if (err == kAXErrorNoValue) {
        return 0;
    }
    return -1;
}

- (void)trackAutoQuitApp:(NSNotification *)notification {
    NSDictionary *record = notification.userInfo;
    NSNumber *pid = record[@"pid"];
    NSDate *launchDate = record[@"launchDate"];
    NSString *path = record[@"path"];
    if (![pid isKindOfClass:[NSNumber class]] || pid.intValue <= 0 ||
        ![launchDate isKindOfClass:[NSDate class]] || ![path isKindOfClass:[NSString class]]) return;

    dispatch_async(dispatch_get_main_queue(), ^{
        AppSettingsStore *store = [AppSettingsStore sharedStore];
        if (!store.autoQuitClosedAppsEnabled || ![[store autoQuitAppPaths] containsObject:path]) return;
        NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid.intValue];
        NSString *appPath = app.bundleURL.URLByResolvingSymlinksInPath.URLByStandardizingPath.path;
        if (![app.launchDate isEqualToDate:launchDate] || ![appPath isEqualToString:path] ||
            [app.bundleIdentifier isEqualToString:@"com.apple.finder"] ||
            [app.bundleIdentifier hasPrefix:@"com.cxx.appselector"]) return;
        self.trackedAppProcesses[pid] = record;
        [self.hadWindowPids removeObject:pid];
        [self.zeroSinceMap removeObjectForKey:pid];
        if (!self.autoQuitTimer) {
            self.autoQuitTimer = [NSTimer timerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *timer) {
                [self checkAutoQuitClosedApps];
            }];
            self.autoQuitTimer.tolerance = 0.3;
            [[NSRunLoop mainRunLoop] addTimer:self.autoQuitTimer forMode:NSRunLoopCommonModes];
        }
    });
}

- (void)checkAutoQuitClosedApps {
    AppSettingsStore *store = [AppSettingsStore sharedStore];
    if (!store.autoQuitClosedAppsEnabled) {
        [self handleSettingsChanged];
        return;
    }

    NSSet<NSString *> *targetPaths = [store autoQuitAppPaths];
    BOOL trusted = [DockHoverMonitor isAccessibilityGranted];
    NSDate *now = [NSDate date];
    for (NSNumber *pid in self.trackedAppProcesses.allKeys) {
        NSDictionary *record = self.trackedAppProcesses[pid];
        NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:pid.intValue];
        if (![targetPaths containsObject:record[@"path"]] || app.terminated ||
            ![app.launchDate isEqualToDate:record[@"launchDate"]]) {
            [self.trackedAppProcesses removeObjectForKey:pid];
            [self.hadWindowPids removeObject:pid];
            [self.zeroSinceMap removeObjectForKey:pid];
            continue;
        }

        NSInteger count = (trusted && !app.hidden && app.activationPolicy == NSApplicationActivationPolicyRegular)
            ? [self windowCountForPID:pid.intValue] : -1;
        if (count != 0) {
            [self.zeroSinceMap removeObjectForKey:pid];
            if (count > 0) [self.hadWindowPids addObject:pid];
        } else if ([self.hadWindowPids containsObject:pid]) {
            NSDate *since = self.zeroSinceMap[pid];
            if (!since) {
                self.zeroSinceMap[pid] = now;
            } else if ([now timeIntervalSinceDate:since] >= 2.0) {
                [app terminate];
                [self.trackedAppProcesses removeObjectForKey:pid];
                [self.hadWindowPids removeObject:pid];
                [self.zeroSinceMap removeObjectForKey:pid];
            }
        }
    }

    if (self.trackedAppProcesses.count == 0) {
        [self.autoQuitTimer invalidate];
        self.autoQuitTimer = nil;
    }
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    [[AppSettingsStore sharedStore] flushSliderSettings];
    if (self.autoQuitTimer) {
        [self.autoQuitTimer invalidate];
        self.autoQuitTimer = nil;
    }
    if ([AppSettingsStore sharedStore].currentProfileIndex == 0) {
        for (NSInteger i = 1; i < 5; i++) {
            [[AppSettingsStore sharedStore] terminateProfileApp:i];
        }
    }
}

@end
