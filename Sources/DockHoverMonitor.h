#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface DockHoverMonitor : NSObject

@property (nonatomic, copy, nullable) void (^onHoverOpen)(NSRect dockIconRect);
@property (nonatomic, copy, nullable) BOOL (^isMenuVisible)(void);
@property (nonatomic, copy, nullable) BOOL (^isSettingsOpen)(void);
@property (nonatomic, copy, nullable) NSRect (^menuFrameProvider)(void);
@property (nonatomic, copy, nullable) void (^onHoverExitAll)(void);

+ (instancetype)sharedMonitor;
+ (BOOL)isAccessibilityGranted;
+ (void)requestAccessibilityPermission;

- (void)start;
- (void)stop;
- (void)markOpenedByClick;
- (void)markClosed;
- (BOOL)findDockIconCocoaRect:(NSRect *)outRect;

@end

NS_ASSUME_NONNULL_END
