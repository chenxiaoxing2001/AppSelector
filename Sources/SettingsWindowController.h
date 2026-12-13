#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface SettingsWindowController : NSWindowController

+ (instancetype)sharedController;
- (void)showWithHighlightSlot:(NSInteger)slotIndex;

@end

NS_ASSUME_NONNULL_END
