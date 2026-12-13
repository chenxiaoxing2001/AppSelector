#import <Cocoa/Cocoa.h>
#import <ApplicationServices/ApplicationServices.h>

static NSSet<NSString *> *LoadConfiguredAppPaths(void) {
    NSMutableSet<NSString *> *paths = [NSMutableSet set];
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:@"com.cxx.appselector"];
    [defaults synchronize];
    NSData *data = [defaults dataForKey:@"app_selector_profiles_v2"];
    if (!data) return paths;

    NSArray *profiles = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![profiles isKindOfClass:[NSArray class]]) return paths;

    for (NSDictionary *profile in profiles) {
        if (![profile isKindOfClass:[NSDictionary class]]) continue;
        NSArray *slots = profile[@"slots"];
        if (![slots isKindOfClass:[NSArray class]]) continue;
        for (NSDictionary *slot in slots) {
            if (![slot isKindOfClass:[NSDictionary class]]) continue;
            NSString *path = slot[@"bundlePath"];
            if ([path isKindOfClass:[NSString class]] && path.length > 0) {
                NSString *stdPath = [[NSURL fileURLWithPath:path] URLByStandardizingPath].path;
                if (stdPath.length > 0) {
                    [paths addObject:stdPath];
                }
            }
        }
    }
    return paths;
}

static NSInteger WindowCountForPID(pid_t pid) {
    AXUIElementRef appElem = AXUIElementCreateApplication(pid);
    if (!appElem) return -1;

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

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSDictionary *opts = @{(__bridge NSString *)kAXTrustedCheckOptionPrompt: @YES};
        if (!AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)opts)) {
            printf("请在“系统设置 -> 隐私与安全性 -> 辅助功能”中授权当前终端后继续运行...\n");
            fflush(stdout);
        }

        printf("已启动后台窗口监测（每 1.5 秒检查一次，按 Ctrl+C 停止）\n");
        fflush(stdout);

        NSMutableSet<NSNumber *> *hadWindowPids = [NSMutableSet set];
        NSMutableDictionary<NSNumber *, NSDate *> *zeroSinceMap = [NSMutableDictionary dictionary];
        NSTimeInterval graceSeconds = 2.0;

        while (1) {
            @autoreleasepool {
                if (AXIsProcessTrusted()) {
                    NSSet<NSString *> *targetPaths = LoadConfiguredAppPaths();
                    NSArray<NSRunningApplication *> *running = [[NSWorkspace sharedWorkspace] runningApplications];
                    NSMutableSet<NSNumber *> *activePids = [NSMutableSet set];

                    for (NSRunningApplication *app in running) {
                        NSString *bundlePath = app.bundleURL ? [app.bundleURL URLByStandardizingPath].path : nil;
                        if (!bundlePath || ![targetPaths containsObject:bundlePath]) {
                            continue;
                        }
                        if ([app.bundleIdentifier isEqualToString:@"com.apple.finder"] ||
                            [app.bundleIdentifier hasPrefix:@"com.cxx.appselector"]) {
                            continue;
                        }

                        NSNumber *pidKey = @(app.processIdentifier);
                        [activePids addObject:pidKey];

                        if (app.isHidden) {
                            [zeroSinceMap removeObjectForKey:pidKey];
                            continue;
                        }

                        NSInteger count = WindowCountForPID(app.processIdentifier);
                        if (count < 0) {
                            continue;
                        }

                        if (count > 0) {
                            [hadWindowPids addObject:pidKey];
                            [zeroSinceMap removeObjectForKey:pidKey];
                        } else if ([hadWindowPids containsObject:pidKey]) {
                            NSDate *since = zeroSinceMap[pidKey];
                            if (since) {
                                if ([[NSDate date] timeIntervalSinceDate:since] >= graceSeconds) {
                                    const char *name = (app.localizedName ?: bundlePath).UTF8String;
                                    printf("%s 已关闭全部窗口，自动退出后台进程\n", name);
                                    fflush(stdout);
                                    [app terminate];
                                    [hadWindowPids removeObject:pidKey];
                                    [zeroSinceMap removeObjectForKey:pidKey];
                                }
                            } else {
                                zeroSinceMap[pidKey] = [NSDate date];
                            }
                        }
                    }

                    for (NSNumber *pidKey in [hadWindowPids copy]) {
                        if (![activePids containsObject:pidKey]) {
                            [hadWindowPids removeObject:pidKey];
                            [zeroSinceMap removeObjectForKey:pidKey];
                        }
                    }
                }
            }
            [NSThread sleepForTimeInterval:1.5];
        }
    }
    return 0;
}
