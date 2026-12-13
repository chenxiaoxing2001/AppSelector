#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface RadialPanelController : NSObject

@property (nonatomic, copy, nullable) void (^onRequestOpenSettings)(NSInteger highlightSlot);
@property (nonatomic, assign, readonly) BOOL isVisible;
@property (nonatomic, assign) BOOL isSettingsOpen;

+ (instancetype)sharedController;

- (NSRect)currentPanelFrame;
- (void)toggleWithAnchorRect:(NSRect)anchorRect hasAnchor:(BOOL)hasAnchor;
- (void)showWithAnchorRect:(NSRect)anchorRect hasAnchor:(BOOL)hasAnchor;
- (void)hide;

@end

NS_ASSUME_NONNULL_END
