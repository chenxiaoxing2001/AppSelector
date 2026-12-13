#import "DockHoverMonitor.h"
#import "AppModels.h"
#import <ApplicationServices/ApplicationServices.h>

static NSString * const kHoverCommandNotification = @"com.cxx.appselector.hoverCommand";
static NSString * const kPanelStateNotification = @"com.cxx.appselector.panelState";

@interface DockHoverMonitor ()
@property (nonatomic, strong, nullable) id globalMouseMonitor;
@property (nonatomic, strong, nullable) id localMouseMonitor;
@property (nonatomic, strong, nullable) NSTimer *pollTimer;
@property (nonatomic, strong, nullable) NSTimer *permissionTimer;
@property (nonatomic, copy, nullable) NSDictionary<NSNumber *, NSValue *> *cachedDockRects;
@property (nonatomic) NSTimeInterval dockRectsReadAt;
@property (nonatomic) NSTimeInterval lastMouseCheck;
@property (nonatomic) NSTimeInterval lastMotionAt;
@property (nonatomic) NSPoint lastMouseLocation;
@property (nonatomic, strong, nullable) dispatch_block_t dwellBlock;
@property (nonatomic, strong, nullable) dispatch_block_t exitBlock;
@property (nonatomic, assign) BOOL isCursorInsideDockIcon;
@property (nonatomic, assign) NSInteger hoveredProfileIndex;
@property (nonatomic, assign) NSInteger activeHoverProfileIndex;
@property (nonatomic, assign) BOOL openedByHover;
@property (nonatomic, assign) BOOL isStarted;
@property (nonatomic, assign) NSTimeInterval lastHoverOpenTime;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSValue *> *remoteMenuFrames;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *remoteMenuVisible;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *remoteSettingsOpen;
@end

@implementation DockHoverMonitor

+ (instancetype)sharedMonitor {
    static DockHoverMonitor *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[DockHoverMonitor alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _hoveredProfileIndex = -1;
        _activeHoverProfileIndex = -1;
        _remoteMenuFrames = [NSMutableDictionary dictionary];
        _remoteMenuVisible = [NSMutableDictionary dictionary];
        _remoteSettingsOpen = [NSMutableDictionary dictionary];
        if ([AppSettingsStore sharedStore].currentProfileIndex == 0) {
            [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                                selector:@selector(handleRemotePanelState:)
                                                                    name:kPanelStateNotification
                                                                  object:nil];
            [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self
                                                                   selector:@selector(handleApplicationTerminated:)
                                                                       name:NSWorkspaceDidTerminateApplicationNotification
                                                                     object:nil];
        }
    }
    return self;
}

- (void)handleRemotePanelState:(NSNotification *)note {
    NSNumber *pNum = note.userInfo[@"profileIndex"];
    if (!pNum) return;
    BOOL visible = [note.userInfo[@"visible"] boolValue];
    BOOL settingsOpen = [note.userInfo[@"settingsOpen"] boolValue];
    NSString *frameStr = note.userInfo[@"frame"];
    NSRect frame = (frameStr.length > 0) ? NSRectFromString(frameStr) : NSZeroRect;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.remoteMenuVisible[pNum] = @(visible);
        self.remoteSettingsOpen[pNum] = @(settingsOpen);
        if (visible && !NSIsEmptyRect(frame)) {
            self.remoteMenuFrames[pNum] = [NSValue valueWithRect:frame];
        } else if (!visible) {
            [self.remoteMenuFrames removeObjectForKey:pNum];
        }
    });
}

+ (BOOL)isAccessibilityGranted {
    return AXIsProcessTrusted();
}

+ (void)requestAccessibilityPermission {
    NSDictionary *options = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES};
    AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)options);
}

- (void)start {
    if (![AppSettingsStore sharedStore].hoverToOpenEnabled) {
        [self stop];
        return;
    }
    // Only the primary instance (profile 0) runs the AX Dock hover coordinator
    if ([AppSettingsStore sharedStore].currentProfileIndex != 0) {
        return;
    }
    if (![DockHoverMonitor isAccessibilityGranted]) {
        if (self.isStarted) [self stop];
        if (!self.permissionTimer) {
            self.permissionTimer = [NSTimer timerWithTimeInterval:2.0 repeats:YES block:^(NSTimer *timer) {
                if ([DockHoverMonitor isAccessibilityGranted]) [self start];
            }];
            self.permissionTimer.tolerance = 0.4;
            [[NSRunLoop mainRunLoop] addTimer:self.permissionTimer forMode:NSRunLoopCommonModes];
        }
        return;
    }
    [self.permissionTimer invalidate];
    self.permissionTimer = nil;
    if (self.isStarted) return;
    self.isStarted = YES;

    __weak typeof(self) weakSelf = self;
    self.globalMouseMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskMouseMoved handler:^(NSEvent *event) {
        [weakSelf handlePointer];
    }];
    self.localMouseMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskMouseMoved handler:^NSEvent *(NSEvent *event) {
        [weakSelf handlePointer];
        return event;
    }];
    [self handlePointer];
}

- (void)handleApplicationTerminated:(NSNotification *)note {
    NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
    if ([app.bundleIdentifier isEqualToString:@"com.apple.dock"]) {
        self.cachedDockRects = nil;
        return;
    }
    for (NSInteger index = 1; index < 5; index++) {
        if ([app.bundleIdentifier isEqualToString:[NSString stringWithFormat:@"com.cxx.appselector.profile%ld", (long)index]]) {
            [self.remoteMenuFrames removeObjectForKey:@(index)];
            [self.remoteMenuVisible removeObjectForKey:@(index)];
            [self.remoteSettingsOpen removeObjectForKey:@(index)];
            self.cachedDockRects = nil;
            break;
        }
    }
}

- (void)handlePointer {
    if (!self.isStarted) return;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    NSPoint mouse = NSEvent.mouseLocation;
    if (!self.lastMouseCheck || !NSEqualPoints(mouse, self.lastMouseLocation)) {
        self.lastMotionAt = now;
        self.lastMouseLocation = mouse;
    }
    BOOL nearEdge = [self isPointNearAnyScreenEdge:mouse];
    BOOL interacting = self.activeHoverProfileIndex >= 0 || self.isCursorInsideDockIcon;
    if ((nearEdge || interacting) && now - self.lastMouseCheck >= 0.030) {
        self.lastMouseCheck = now;
        [self handleMouseMoved];
    }

    // Give an auto-hidden or magnifying Dock time to settle after the pointer stops.
    BOOL needsFollowUp = (nearEdge || interacting) && now - self.lastMotionAt < 0.8;
    if (needsFollowUp && !self.pollTimer && self.isStarted) {
        self.pollTimer = [NSTimer timerWithTimeInterval:0.10 repeats:NO block:^(NSTimer *timer) {
            self.pollTimer = nil;
            [self handlePointer];
        }];
        self.pollTimer.tolerance = 0.02;
        [[NSRunLoop mainRunLoop] addTimer:self.pollTimer forMode:NSRunLoopCommonModes];
    }
}

- (void)stop {
    self.isStarted = NO;
    [self.permissionTimer invalidate];
    self.permissionTimer = nil;
    self.cachedDockRects = nil;
    self.lastMouseCheck = 0;
    self.lastMotionAt = 0;
    if (self.globalMouseMonitor) {
        [NSEvent removeMonitor:self.globalMouseMonitor];
        self.globalMouseMonitor = nil;
    }
    if (self.localMouseMonitor) {
        [NSEvent removeMonitor:self.localMouseMonitor];
        self.localMouseMonitor = nil;
    }
    if (self.pollTimer) {
        [self.pollTimer invalidate];
        self.pollTimer = nil;
    }
    [self cancelDwell];
    [self cancelExit];
    if (self.openedByHover && ![self isSettingsOpenForProfile:self.activeHoverProfileIndex]) {
        [self closeHoverForProfile:self.activeHoverProfileIndex];
    }
    self.openedByHover = NO;
    self.activeHoverProfileIndex = -1;
    self.isCursorInsideDockIcon = NO;
    self.hoveredProfileIndex = -1;
}

- (void)markOpenedByClick {
    self.openedByHover = NO;
    self.activeHoverProfileIndex = -1;
    [self cancelExit];
}

- (void)markClosed {
    if (self.activeHoverProfileIndex == 0) {
        self.openedByHover = NO;
        self.activeHoverProfileIndex = -1;
    }
    if (self.hoveredProfileIndex == 0) {
        self.isCursorInsideDockIcon = NO;
        self.hoveredProfileIndex = -1;
        [self cancelDwell];
    }
}

- (void)cancelDwell {
    if (self.dwellBlock) {
        dispatch_block_cancel(self.dwellBlock);
        self.dwellBlock = nil;
    }
}

- (void)cancelExit {
    if (self.exitBlock) {
        dispatch_block_cancel(self.exitBlock);
        self.exitBlock = nil;
    }
}

- (BOOL)isPointNearAnyScreenEdge:(NSPoint)mouse {
    CGFloat edgeBand = 150.0;
    for (NSScreen *s in [NSScreen screens]) {
        if (NSPointInRect(mouse, s.frame)) {
            NSRect f = s.frame;
            if (mouse.y <= NSMinY(f) + edgeBand ||
                mouse.x <= NSMinX(f) + edgeBand ||
                mouse.x >= NSMaxX(f) - edgeBand) {
                return YES;
            }
            return NO;
        }
    }
    return YES;
}

- (NSRect)menuFrameForProfile:(NSInteger)profileIdx {
    if (profileIdx == 0) {
        return self.menuFrameProvider ? self.menuFrameProvider() : NSZeroRect;
    }
    return self.remoteMenuFrames[@(profileIdx)].rectValue;
}

- (BOOL)isMenuVisibleForProfile:(NSInteger)profileIdx {
    if (profileIdx == 0) return self.isMenuVisible ? self.isMenuVisible() : NO;
    return [self.remoteMenuVisible[@(profileIdx)] boolValue];
}

- (BOOL)isSettingsOpenForProfile:(NSInteger)profileIdx {
    if (profileIdx == 0) return self.isSettingsOpen ? self.isSettingsOpen() : NO;
    return [self.remoteSettingsOpen[@(profileIdx)] boolValue];
}

- (void)handleMouseMoved {
    if ([AppSettingsStore sharedStore].currentProfileIndex != 0) return;
    if (![AppSettingsStore sharedStore].hoverToOpenEnabled) return;
    if (![DockHoverMonitor isAccessibilityGranted]) {
        [self start];
        return;
    }

    NSPoint mouse = [NSEvent mouseLocation];
    BOOL anyHoverActive = (self.activeHoverProfileIndex >= 0);

    if (!anyHoverActive && !self.isCursorInsideDockIcon && ![self isPointNearAnyScreenEdge:mouse]) {
        return;
    }

    BOOL nearEdge = [self isPointNearAnyScreenEdge:mouse];
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (nearEdge && (!self.cachedDockRects || now - self.dockRectsReadAt >= 0.15)) {
        self.cachedDockRects = [self findAllProfileDockRects];
        self.dockRectsReadAt = now;
    }
    NSDictionary<NSNumber *, NSValue *> *dockRects = self.cachedDockRects;

    NSInteger hitProfile = -1;
    NSRect hitRect = NSZeroRect;
    for (NSNumber *pKey in dockRects) {
        NSRect r = dockRects[pKey].rectValue;
        if (NSPointInRect(mouse, NSInsetRect(r, -4, -4))) {
            hitProfile = [pKey integerValue];
            hitRect = r;
            break;
        }
    }

    if (hitProfile >= 0) {
        [self cancelExit];
        if (self.activeHoverProfileIndex >= 0 && self.activeHoverProfileIndex != hitProfile) {
            if ([self isSettingsOpenForProfile:self.activeHoverProfileIndex]) return;
            [self closeHoverForProfile:self.activeHoverProfileIndex];
        }
        if (!self.isCursorInsideDockIcon || self.hoveredProfileIndex != hitProfile) {
            self.isCursorInsideDockIcon = YES;
            self.hoveredProfileIndex = hitProfile;
            if (![self isMenuVisibleForProfile:hitProfile]) {
                [self scheduleHoverOpenForProfile:hitProfile rect:hitRect];
            }
        }
    } else {
        self.isCursorInsideDockIcon = NO;
        self.hoveredProfileIndex = -1;
        [self cancelDwell];

        if (self.activeHoverProfileIndex >= 0 && self.openedByHover) {
            NSInteger activeIdx = self.activeHoverProfileIndex;
            if ([self isSettingsOpenForProfile:activeIdx]) return;

            NSRect dockRect = dockRects[@(activeIdx)] ? dockRects[@(activeIdx)].rectValue : NSZeroRect;
            NSRect menuRect = [self menuFrameForProfile:activeIdx];
            if (activeIdx > 0 && NSIsEmptyRect(menuRect) && (CFAbsoluteTimeGetCurrent() - self.lastHoverOpenTime < 0.65)) {
                return;
            }

            BOOL insideMenu = NO;
            if (!NSIsEmptyRect(menuRect) && !NSIsEmptyRect(dockRect)) {
                NSRect bridgeRect = NSUnionRect(dockRect, menuRect);
                NSRect activeZone = NSInsetRect(bridgeRect, -12, -12);
                insideMenu = NSPointInRect(mouse, activeZone);
            } else if (!NSIsEmptyRect(menuRect)) {
                insideMenu = NSPointInRect(mouse, NSInsetRect(menuRect, -12, -12));
            }

            if (insideMenu) {
                [self cancelExit];
            } else if (activeIdx == 0) {
                [self closeHoverForProfile:activeIdx];
            } else if (!self.exitBlock) {
                __weak typeof(self) weakSelf = self;
                dispatch_block_t exitBlk = dispatch_block_create(0, ^{
                    __strong typeof(weakSelf) strongSelf = weakSelf;
                    if (!strongSelf) return;
                    strongSelf.exitBlock = nil;
                    if (strongSelf.activeHoverProfileIndex == activeIdx && strongSelf.openedByHover) {
                        [strongSelf closeHoverForProfile:activeIdx];
                    }
                });
                self.exitBlock = exitBlk;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), exitBlk);
            }
        }
    }
}

- (void)scheduleHoverOpenForProfile:(NSInteger)profileIdx rect:(NSRect)dockRect {
    [self cancelDwell];
    [self cancelExit];
    double delay = [AppSettingsStore sharedStore].hoverDelay;

    __weak typeof(self) weakSelf = self;
    dispatch_block_t block = dispatch_block_create(0, ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.dwellBlock = nil;
        NSValue *currentPosition = strongSelf.cachedDockRects[@(profileIdx)];
        NSRect currentRect = currentPosition ? currentPosition.rectValue : dockRect;
        if (!strongSelf.isCursorInsideDockIcon || strongSelf.hoveredProfileIndex != profileIdx ||
            !NSPointInRect(NSEvent.mouseLocation, NSInsetRect(currentRect, -4, -4)) ||
            [strongSelf isMenuVisibleForProfile:profileIdx]) return;

        // Close any previously hover-opened profile first
        if (strongSelf.activeHoverProfileIndex >= 0 && strongSelf.activeHoverProfileIndex != profileIdx) {
            [strongSelf closeHoverForProfile:strongSelf.activeHoverProfileIndex];
        }

        strongSelf.openedByHover = YES;
        strongSelf.activeHoverProfileIndex = profileIdx;
        strongSelf.lastHoverOpenTime = CFAbsoluteTimeGetCurrent();

        if (profileIdx == 0) {
            if (strongSelf.onHoverOpen) {
                strongSelf.onHoverOpen(currentRect);
            }
        } else {
            [[NSDistributedNotificationCenter defaultCenter]
                postNotificationName:kHoverCommandNotification
                              object:nil
                            userInfo:@{
                                @"profileIndex": @(profileIdx),
                                @"action": @"open",
                                @"rect": NSStringFromRect(currentRect)
                            }
                  deliverImmediately:YES];
        }
    });
    self.dwellBlock = block;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}

- (void)closeHoverForProfile:(NSInteger)profileIdx {
    self.openedByHover = NO;
    self.activeHoverProfileIndex = -1;
    if (profileIdx == 0) {
        if (self.onHoverExitAll) {
            self.onHoverExitAll();
        }
    } else if (profileIdx > 0) {
        [[NSDistributedNotificationCenter defaultCenter]
            postNotificationName:kHoverCommandNotification
                          object:nil
                        userInfo:@{
                            @"profileIndex": @(profileIdx),
                            @"action": @"close"
                        }
              deliverImmediately:YES];
    }
}

- (NSDictionary<NSNumber *, NSValue *> *)findAllProfileDockRects {
    NSMutableDictionary<NSNumber *, NSValue *> *result = [NSMutableDictionary dictionary];
    if (![DockHoverMonitor isAccessibilityGranted]) return result;

    NSArray<NSRunningApplication *> *dockApps = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.dock"];
    NSRunningApplication *dockApp = dockApps.firstObject;
    if (!dockApp) return result;

    AXUIElementRef dockElement = AXUIElementCreateApplication(dockApp.processIdentifier);
    if (!dockElement) return result;

    CFTypeRef childrenRef = NULL;
    AXError err = AXUIElementCopyAttributeValue(dockElement, kAXChildrenAttribute, &childrenRef);
    CFRelease(dockElement);
    if (err != kAXErrorSuccess || !childrenRef) return result;

    NSArray *children = CFBridgingRelease(childrenRef);
    if (![children isKindOfClass:[NSArray class]]) return result;

    NSURL *mainBundleURL = [[[NSBundle mainBundle] bundleURL] URLByStandardizingPath];
    NSString *mainBundlePath = mainBundleURL.path;
    NSString *mainName = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleDisplayName"]
        ?: [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleName"]
        ?: @"APP选择器";

    NSString *appSupport = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;

    CGFloat primaryHeight = [NSScreen screens].firstObject.frame.size.height;

    for (id childObj in children) {
        AXUIElementRef child = (__bridge AXUIElementRef)childObj;
        CFTypeRef roleRef = NULL;
        if (AXUIElementCopyAttributeValue(child, kAXRoleAttribute, &roleRef) != kAXErrorSuccess || !roleRef) {
            continue;
        }
        NSString *role = CFBridgingRelease(roleRef);
        if (![role isKindOfClass:[NSString class]] || ![role isEqualToString:(__bridge NSString *)kAXListRole]) {
            continue;
        }

        CFTypeRef listItemsRef = NULL;
        if (AXUIElementCopyAttributeValue(child, kAXChildrenAttribute, &listItemsRef) != kAXErrorSuccess || !listItemsRef) {
            continue;
        }
        NSArray *items = CFBridgingRelease(listItemsRef);
        if (![items isKindOfClass:[NSArray class]]) continue;

        for (id itemObj in items) {
            AXUIElementRef item = (__bridge AXUIElementRef)itemObj;

            CFTypeRef subroleRef = NULL;
            AXUIElementCopyAttributeValue(item, kAXSubroleAttribute, &subroleRef);
            NSString *subrole = CFBridgingRelease(subroleRef);
            if ([subrole isKindOfClass:[NSString class]] && ![subrole isEqualToString:@"AXApplicationDockItem"]) {
                continue;
            }

            NSInteger matchedProfile = -1;
            CFTypeRef urlRef = NULL;
            if (AXUIElementCopyAttributeValue(item, kAXURLAttribute, &urlRef) == kAXErrorSuccess && urlRef) {
                id urlObj = CFBridgingRelease(urlRef);
                NSURL *itemURL = nil;
                if ([urlObj isKindOfClass:[NSURL class]]) {
                    itemURL = [(NSURL *)urlObj URLByStandardizingPath];
                } else if ([urlObj isKindOfClass:[NSString class]]) {
                    itemURL = [[NSURL URLWithString:(NSString *)urlObj] URLByStandardizingPath];
                }
                if (itemURL) {
                    NSString *itemPath = itemURL.path;
                    if ([itemURL isEqual:mainBundleURL] || [itemPath isEqualToString:mainBundlePath]) {
                        matchedProfile = 0;
                    } else if (appSupport.length > 0) {
                        for (NSInteger pIdx = 1; pIdx < 5; pIdx++) {
                            NSString *needle = [NSString stringWithFormat:@"/DockIcons/profile_%ld/", (long)pIdx];
                            if ([itemPath rangeOfString:needle].location != NSNotFound) {
                                matchedProfile = pIdx;
                                break;
                            }
                        }
                    }
                }
            }

            if (matchedProfile < 0 && !result[@0]) {
                CFTypeRef titleRef = NULL;
                if (AXUIElementCopyAttributeValue(item, kAXTitleAttribute, &titleRef) == kAXErrorSuccess && titleRef) {
                    NSString *title = CFBridgingRelease(titleRef);
                    if ([title isKindOfClass:[NSString class]] && [title isEqualToString:mainName]) {
                        matchedProfile = 0;
                    }
                }
            }

            if (matchedProfile >= 0 && !result[@(matchedProfile)]) {
                CFTypeRef posRef = NULL;
                CFTypeRef sizeRef = NULL;
                if (AXUIElementCopyAttributeValue(item, kAXPositionAttribute, &posRef) == kAXErrorSuccess &&
                    AXUIElementCopyAttributeValue(item, kAXSizeAttribute, &sizeRef) == kAXErrorSuccess &&
                    posRef && sizeRef) {
                    CGPoint pt = CGPointZero;
                    CGSize sz = CGSizeZero;
                    AXValueGetValue((AXValueRef)posRef, kAXValueCGPointType, &pt);
                    AXValueGetValue((AXValueRef)sizeRef, kAXValueCGSizeType, &sz);
                    CFRelease(posRef);
                    CFRelease(sizeRef);

                    CGFloat cocoaY = primaryHeight - pt.y - sz.height;
                    result[@(matchedProfile)] = [NSValue valueWithRect:NSMakeRect(pt.x, cocoaY, sz.width, sz.height)];
                } else {
                    if (posRef) CFRelease(posRef);
                    if (sizeRef) CFRelease(sizeRef);
                }
            }
        }
    }

    return result;
}

- (BOOL)findDockIconCocoaRect:(NSRect *)outRect {
    if (![DockHoverMonitor isAccessibilityGranted]) return NO;

    NSArray<NSRunningApplication *> *dockApps = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.dock"];
    NSRunningApplication *dockApp = dockApps.firstObject;
    if (!dockApp) return NO;

    AXUIElementRef dockElement = AXUIElementCreateApplication(dockApp.processIdentifier);
    if (!dockElement) return NO;

    CFTypeRef childrenRef = NULL;
    AXError err = AXUIElementCopyAttributeValue(dockElement, kAXChildrenAttribute, &childrenRef);
    CFRelease(dockElement);
    if (err != kAXErrorSuccess || !childrenRef) return NO;

    NSArray *children = CFBridgingRelease(childrenRef);
    if (![children isKindOfClass:[NSArray class]]) return NO;

    NSString *appName = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleDisplayName"]
        ?: [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleName"]
        ?: @"APP选择器";
    NSURL *bundleURL = [[[NSBundle mainBundle] bundleURL] URLByStandardizingPath];
    NSString *bundlePath = bundleURL.path;

    // Retain matched AXUIElement via ARC __strong id so it never becomes a dangling pointer!
    __strong id urlMatchedObj = nil;
    __strong id titleFallbackObj = nil;

    for (id childObj in children) {
        AXUIElementRef child = (__bridge AXUIElementRef)childObj;
        CFTypeRef roleRef = NULL;
        if (AXUIElementCopyAttributeValue(child, kAXRoleAttribute, &roleRef) != kAXErrorSuccess || !roleRef) {
            continue;
        }
        NSString *role = CFBridgingRelease(roleRef);
        if (![role isKindOfClass:[NSString class]] || ![role isEqualToString:(__bridge NSString *)kAXListRole]) {
            continue;
        }

        CFTypeRef listItemsRef = NULL;
        if (AXUIElementCopyAttributeValue(child, kAXChildrenAttribute, &listItemsRef) != kAXErrorSuccess || !listItemsRef) {
            continue;
        }
        NSArray *items = CFBridgingRelease(listItemsRef);
        if (![items isKindOfClass:[NSArray class]]) continue;

        for (id itemObj in items) {
            AXUIElementRef item = (__bridge AXUIElementRef)itemObj;

            CFTypeRef subroleRef = NULL;
            AXUIElementCopyAttributeValue(item, kAXSubroleAttribute, &subroleRef);
            NSString *subrole = CFBridgingRelease(subroleRef);
            if ([subrole isKindOfClass:[NSString class]] && ![subrole isEqualToString:@"AXApplicationDockItem"]) {
                continue;
            }

            CFTypeRef urlRef = NULL;
            if (AXUIElementCopyAttributeValue(item, kAXURLAttribute, &urlRef) == kAXErrorSuccess && urlRef) {
                id urlObj = CFBridgingRelease(urlRef);
                NSURL *itemURL = nil;
                if ([urlObj isKindOfClass:[NSURL class]]) {
                    itemURL = [(NSURL *)urlObj URLByStandardizingPath];
                } else if ([urlObj isKindOfClass:[NSString class]]) {
                    itemURL = [[NSURL URLWithString:(NSString *)urlObj] URLByStandardizingPath];
                }
                if (itemURL && ([itemURL isEqual:bundleURL] || [itemURL.path isEqualToString:bundlePath])) {
                    urlMatchedObj = itemObj;
                    break;
                }
            }

            if (!titleFallbackObj) {
                CFTypeRef titleRef = NULL;
                if (AXUIElementCopyAttributeValue(item, kAXTitleAttribute, &titleRef) == kAXErrorSuccess && titleRef) {
                    NSString *title = CFBridgingRelease(titleRef);
                    if ([title isKindOfClass:[NSString class]] && [title isEqualToString:appName]) {
                        titleFallbackObj = itemObj;
                    }
                }
            }
        }
        if (urlMatchedObj) break;
    }

    id targetObj = urlMatchedObj ?: titleFallbackObj;
    if (!targetObj) return NO;
    AXUIElementRef targetItem = (__bridge AXUIElementRef)targetObj;

    CFTypeRef posRef = NULL;
    CFTypeRef sizeRef = NULL;
    if (AXUIElementCopyAttributeValue(targetItem, kAXPositionAttribute, &posRef) == kAXErrorSuccess &&
        AXUIElementCopyAttributeValue(targetItem, kAXSizeAttribute, &sizeRef) == kAXErrorSuccess &&
        posRef && sizeRef) {
        CGPoint pt = CGPointZero;
        CGSize sz = CGSizeZero;
        AXValueGetValue((AXValueRef)posRef, kAXValueCGPointType, &pt);
        AXValueGetValue((AXValueRef)sizeRef, kAXValueCGSizeType, &sz);
        CFRelease(posRef);
        CFRelease(sizeRef);

        CGFloat primaryHeight = [NSScreen screens].firstObject.frame.size.height;
        CGFloat cocoaY = primaryHeight - pt.y - sz.height;
        if (outRect) {
            *outRect = NSMakeRect(pt.x, cocoaY, sz.width, sz.height);
        }
        return YES;
    }
    if (posRef) CFRelease(posRef);
    if (sizeRef) CFRelease(sizeRef);

    return NO;
}

@end
