#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

extern NSNotificationName const AppSelectorSlotsDidChangeNotification;
extern NSNotificationName const AppSelectorSettingsDidChangeNotification;
extern NSNotificationName const AppSelectorLayoutDidChangeNotification;
extern NSNotificationName const AppSelectorProfilesDidChangeNotification;
extern NSNotificationName const AppSelectorAutoQuitTrackNotification;

@interface AppSlot : NSObject

@property (nonatomic, assign) NSInteger index;
@property (nonatomic, copy, nullable) NSString *bundlePath;
@property (nonatomic, copy, nullable) NSString *displayName;
@property (nonatomic, assign) BOOL autoQuitOnClose;

- (instancetype)initWithIndex:(NSInteger)index
                   bundlePath:(nullable NSString *)bundlePath
                  displayName:(nullable NSString *)displayName;

- (BOOL)isEmpty;
- (NSString *)resolvedName;
- (nullable NSImage *)icon;

@end

@interface DockIconPreset : NSObject
@property (nonatomic, copy) NSString *presetId;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *symbolName;
@property (nonatomic, strong) NSColor *topColor;
@property (nonatomic, strong) NSColor *bottomColor;
@end

@interface DockProfile : NSObject
@property (nonatomic, assign) NSInteger profileIndex; // 0..4
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, copy) NSString *customName;
@property (nonatomic, copy) NSString *iconPresetId;
@property (nonatomic, copy, nullable) NSString *customIconPath;
@property (nonatomic, copy, nullable) NSString *customColorHex;
@property (nonatomic, strong) NSMutableArray<AppSlot *> *slots;

- (NSImage *)resolvedDockIcon;
@end

@interface AppSettingsStore : NSObject

@property (nonatomic, assign, readonly) NSInteger currentProfileIndex;
@property (nonatomic, strong, readonly) NSArray<DockProfile *> *profiles;
@property (nonatomic, copy, readonly) NSArray<NSNumber *> *profileTabOrder;
@property (nonatomic, strong, readonly) NSArray<AppSlot *> *slots; // Current running profile's 5 slots

@property (nonatomic, assign) BOOL hoverToOpenEnabled;
@property (nonatomic, assign) BOOL autoQuitClosedAppsEnabled;
@property (nonatomic, assign) double hoverDelay;
@property (nonatomic, assign) double ringSize;
@property (nonatomic, assign) double iconSize;
@property (nonatomic, assign, readonly) double defaultRingSize;
@property (nonatomic, assign, readonly) double defaultIconSize;

+ (instancetype)sharedStore;
+ (NSArray<DockIconPreset *> *)availableIconPresets;
+ (NSImage *)renderPresetIcon:(DockIconPreset *)preset size:(CGFloat)size;
+ (NSImage *)renderPresetIcon:(DockIconPreset *)preset customColorHex:(nullable NSString *)colorHex size:(CGFloat)size;

- (DockProfile *)profileAtIndex:(NSInteger)profileIndex;
- (void)reloadFromDisk;
- (void)flushSliderSettings;

// Slot editing for any profileIndex (0..4)
- (void)setAppAtIndex:(NSInteger)slotIndex withURL:(NSURL *)url forProfile:(NSInteger)profileIndex;
- (void)clearSlotAtIndex:(NSInteger)slotIndex forProfile:(NSInteger)profileIndex;
- (void)setAutoQuitOnClose:(BOOL)enabled atSlot:(NSInteger)slotIndex forProfile:(NSInteger)profileIndex;
- (void)swapSlotAtIndex:(NSInteger)indexA withIndex:(NSInteger)indexB forProfile:(NSInteger)profileIndex;
- (void)setAppAtIndex:(NSInteger)index withURL:(NSURL *)url;
- (void)clearSlotAtIndex:(NSInteger)index;
- (void)launchAppAtIndex:(NSInteger)index;

// Profile customization & multi-instance Dock management
- (void)swapProfileTabAtPosition:(NSInteger)positionA withPosition:(NSInteger)positionB;
- (void)updateProfile:(NSInteger)profileIndex
           customName:(nullable NSString *)customName
         iconPresetId:(nullable NSString *)iconPresetId
       customIconPath:(nullable NSString *)customIconPath
       customColorHex:(nullable NSString *)customColorHex;
- (void)setProfileEnabled:(BOOL)enabled atIndex:(NSInteger)profileIndex;
- (BOOL)isProfileRunning:(NSInteger)profileIndex;
- (void)launchOrUpdateProfileApp:(NSInteger)profileIndex;
- (void)terminateProfileApp:(NSInteger)profileIndex;
- (void)removeAndTerminateProfileApp:(NSInteger)profileIndex;
- (void)launchAllEnabledSecondaryProfiles;
- (void)applyCurrentProfileDockIcon;
- (void)applyMainAppNameAndRelaunchIfNeeded:(NSString *)newName;
- (NSSet<NSString *> *)autoQuitAppPaths;

- (void)saveCurrentSizesAsDefault;
- (void)resetSizesToDefault;

@end

NS_ASSUME_NONNULL_END
