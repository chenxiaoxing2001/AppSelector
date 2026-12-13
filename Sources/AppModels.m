#import "AppModels.h"
#import <QuartzCore/QuartzCore.h>
#import <CommonCrypto/CommonDigest.h>

NSNotificationName const AppSelectorSlotsDidChangeNotification = @"AppSelectorSlotsDidChangeNotification";
NSNotificationName const AppSelectorSettingsDidChangeNotification = @"AppSelectorSettingsDidChangeNotification";
NSNotificationName const AppSelectorLayoutDidChangeNotification = @"AppSelectorLayoutDidChangeNotification";
NSNotificationName const AppSelectorProfilesDidChangeNotification = @"AppSelectorProfilesDidChangeNotification";

NSNotificationName const AppSelectorAutoQuitTrackNotification = @"com.cxx.appselector.autoQuitTrack";

static NSString * const kSlotLaunchRequest = @"com.cxx.appselector.slotLaunchRequest";
static NSString * const kProfileActionNotification = @"com.cxx.appselector.profileAction";
static NSString * const kProfileTabOrderKey = @"app_selector_profile_tab_order_v1";
static NSString * const kSharedSuiteName = @"com.cxx.appselector";
static NSString * const kDistributedConfigChanged = @"com.cxx.appselector.distributedConfigChanged";

static NSString * const kSlotsUserDefaultsKey = @"app_selector_slots_v1";
static NSString * const kProfilesUserDefaultsKey = @"app_selector_profiles_v2";
static NSString * const kHoverEnabledKey = @"app_selector_hover_enabled_v1";
static NSString * const kAutoQuitClosedAppsKey = @"app_selector_auto_quit_closed_v1";
static NSString * const kHoverDelayKey = @"app_selector_hover_delay_v1";
static NSString * const kRingSizeKey = @"app_selector_ring_size_v1";
static NSString * const kIconSizeKey = @"app_selector_icon_size_v1";
static NSString * const kDefaultRingSizeKey = @"app_selector_default_ring_size_v1";
static NSString * const kDefaultIconSizeKey = @"app_selector_default_icon_size_v1";

@implementation AppSlot

- (instancetype)initWithIndex:(NSInteger)index
                   bundlePath:(nullable NSString *)bundlePath
                  displayName:(nullable NSString *)displayName {
    self = [super init];
    if (self) {
        _index = index;
        _bundlePath = [bundlePath copy];
        _displayName = [displayName copy];
    }
    return self;
}

- (BOOL)isEmpty {
    if (self.bundlePath.length == 0) {
        return YES;
    }
    return ![[NSFileManager defaultManager] fileExistsAtPath:self.bundlePath];
}

- (NSString *)resolvedName {
    if (self.displayName.length > 0) {
        return self.displayName;
    }
    if (self.bundlePath.length > 0) {
        return [[self.bundlePath lastPathComponent] stringByDeletingPathExtension];
    }
    return @"未设置";
}

- (nullable NSImage *)icon {
    if ([self isEmpty]) {
        return nil;
    }
    return [[NSWorkspace sharedWorkspace] iconForFile:self.bundlePath];
}

@end

@implementation DockIconPreset
@end

@implementation DockProfile

- (NSImage *)resolvedDockIcon {
    if ([self.iconPresetId isEqualToString:@"custom"] && self.customIconPath.length > 0) {
        NSFileManager *fm = [NSFileManager defaultManager];
        if ([fm fileExistsAtPath:self.customIconPath]) {
            if ([[self.customIconPath.pathExtension lowercaseString] isEqualToString:@"app"]) {
                NSImage *appIcon = [[NSWorkspace sharedWorkspace] iconForFile:self.customIconPath];
                if (appIcon) return appIcon;
            } else {
                NSImage *img = [[NSImage alloc] initWithContentsOfFile:self.customIconPath];
                if (img) return img;
            }
        }
    }
    for (DockIconPreset *preset in [AppSettingsStore availableIconPresets]) {
        if ([preset.presetId isEqualToString:self.iconPresetId]) {
            return [AppSettingsStore renderPresetIcon:preset customColorHex:self.customColorHex size:256.0];
        }
    }
    return [AppSettingsStore renderPresetIcon:[AppSettingsStore availableIconPresets].firstObject customColorHex:self.customColorHex size:256.0];
}

@end

@interface AppSettingsStore ()
@property (nonatomic, strong) NSUserDefaults *sharedDefaults;
@property (nonatomic, assign, readwrite) NSInteger currentProfileIndex;
@property (nonatomic, strong) NSMutableArray<DockProfile *> *mutableProfiles;
@property (nonatomic, assign, readwrite) double defaultRingSize;
@property (nonatomic, assign, readwrite) double defaultIconSize;
@property (nonatomic, strong) NSString *instanceToken;
@property (nonatomic, copy, readwrite) NSArray<NSNumber *> *profileTabOrder;
@property (nonatomic, copy, nullable) NSData *loadedProfilesData;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *pendingSliderValues;
@property (nonatomic, strong, nullable) NSTimer *sliderSaveTimer;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSUUID *> *profileOperations;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, dispatch_block_t> *profileBuilds;
@property (nonatomic, strong) NSMutableSet<NSString *> *pendingAppLaunches;
@property (nonatomic, strong) dispatch_queue_t profileBuildQueue;
@property (nonatomic, copy, nullable) NSString *executableDigest;
@end

@implementation AppSettingsStore

+ (instancetype)sharedStore {
    static AppSettingsStore *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[AppSettingsStore alloc] init];
    });
    return instance;
}

+ (NSArray<DockIconPreset *> *)availableIconPresets {
    static NSArray<DockIconPreset *> *presets = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSArray<NSArray *> *specs = @[
            @[@"default", @"默认", @"circle.hexagongrid.fill",
              [NSColor colorWithCalibratedRed:0.20 green:0.56 blue:0.98 alpha:1.0],
              [NSColor colorWithCalibratedRed:0.36 green:0.28 blue:0.92 alpha:1.0]],
            @[@"work", @"办公", @"briefcase.fill",
              [NSColor colorWithCalibratedRed:0.12 green:0.52 blue:0.95 alpha:1.0],
              [NSColor colorWithCalibratedRed:0.08 green:0.30 blue:0.78 alpha:1.0]],
            @[@"code", @"开发", @"terminal.fill",
              [NSColor colorWithCalibratedRed:0.46 green:0.30 blue:0.94 alpha:1.0],
              [NSColor colorWithCalibratedRed:0.26 green:0.14 blue:0.68 alpha:1.0]],
            @[@"media", @"影音", @"play.circle.fill",
              [NSColor colorWithCalibratedRed:0.98 green:0.36 blue:0.42 alpha:1.0],
              [NSColor colorWithCalibratedRed:0.78 green:0.14 blue:0.34 alpha:1.0]],
            @[@"tools", @"工具", @"wrench.and.screwdriver.fill",
              [NSColor colorWithCalibratedRed:0.18 green:0.78 blue:0.56 alpha:1.0],
              [NSColor colorWithCalibratedRed:0.06 green:0.52 blue:0.42 alpha:1.0]],
            @[@"star", @"收藏", @"star.fill",
              [NSColor colorWithCalibratedRed:0.99 green:0.74 blue:0.18 alpha:1.0],
              [NSColor colorWithCalibratedRed:0.92 green:0.44 blue:0.08 alpha:1.0]],
            @[@"bolt", @"效率", @"bolt.fill",
              [NSColor colorWithCalibratedRed:0.14 green:0.76 blue:0.96 alpha:1.0],
              [NSColor colorWithCalibratedRed:0.08 green:0.48 blue:0.86 alpha:1.0]],
            @[@"folder", @"文件", @"folder.fill",
              [NSColor colorWithCalibratedRed:0.34 green:0.64 blue:0.98 alpha:1.0],
              [NSColor colorWithCalibratedRed:0.18 green:0.42 blue:0.86 alpha:1.0]],
            @[@"music", @"音乐制作", @"music.note.list",
              [NSColor colorWithCalibratedRed:0.94 green:0.28 blue:0.66 alpha:1.0],
              [NSColor colorWithCalibratedRed:0.58 green:0.14 blue:0.78 alpha:1.0]],
            @[@"video", @"视频制作", @"film.fill",
              [NSColor colorWithCalibratedRed:1.00 green:0.48 blue:0.22 alpha:1.0],
              [NSColor colorWithCalibratedRed:0.82 green:0.18 blue:0.24 alpha:1.0]],
            @[@"ai", @"AI工具", @"sparkles",
              [NSColor colorWithCalibratedRed:0.20 green:0.84 blue:0.96 alpha:1.0],
              [NSColor colorWithCalibratedRed:0.32 green:0.36 blue:0.96 alpha:1.0]],
            @[@"entertainment", @"娱乐", @"gamecontroller.fill",
              [NSColor colorWithCalibratedRed:0.96 green:0.34 blue:0.76 alpha:1.0],
              [NSColor colorWithCalibratedRed:0.64 green:0.18 blue:0.84 alpha:1.0]],
            @[@"design", @"设计", @"paintbrush.fill",
              [NSColor colorWithCalibratedRed:0.98 green:0.56 blue:0.32 alpha:1.0],
              [NSColor colorWithCalibratedRed:0.86 green:0.24 blue:0.48 alpha:1.0]],
            @[@"social", @"社交", @"bubble.left.and.bubble.right.fill",
              [NSColor colorWithCalibratedRed:0.26 green:0.74 blue:0.98 alpha:1.0],
              [NSColor colorWithCalibratedRed:0.12 green:0.46 blue:0.90 alpha:1.0]]
        ];
        NSMutableArray *list = [NSMutableArray arrayWithCapacity:specs.count];
        for (NSArray *s in specs) {
            DockIconPreset *p = [[DockIconPreset alloc] init];
            p.presetId = s[0];
            p.title = s[1];
            p.symbolName = s[2];
            p.topColor = s[3];
            p.bottomColor = s[4];
            [list addObject:p];
        }
        presets = [list copy];
    });
    return presets;
}

+ (nullable NSColor *)colorFromHex:(nullable NSString *)hex {
    if (hex.length == 0) return nil;
    NSString *clean = [hex stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([clean hasPrefix:@"#"]) clean = [clean substringFromIndex:1];
    if (clean.length != 6) return nil;
    unsigned int rgb = 0;
    if (![[NSScanner scannerWithString:clean] scanHexInt:&rgb]) return nil;
    CGFloat r = ((rgb >> 16) & 0xFF) / 255.0;
    CGFloat g = ((rgb >> 8) & 0xFF) / 255.0;
    CGFloat b = (rgb & 0xFF) / 255.0;
    return [NSColor colorWithCalibratedRed:r green:g blue:b alpha:1.0];
}

+ (NSImage *)renderTintedGradientSymbol:(NSString *)symbolName pointSize:(CGFloat)pointSize topColor:(NSColor *)topColor bottomColor:(NSColor *)bottomColor {
    if (@available(macOS 11.0, *)) {
        NSImage *sym = [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:nil];
        NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:pointSize weight:NSFontWeightSemibold];
        NSImage *configured = [sym imageWithSymbolConfiguration:cfg];
        if (!configured) return nil;

        NSSize s = configured.size;
        NSImage *result = [[NSImage alloc] initWithSize:s];
        [result lockFocus];
        [[NSGraphicsContext currentContext] setImageInterpolation:NSImageInterpolationHigh];

        [configured drawInRect:NSMakeRect(0, 0, s.width, s.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
        NSGradient *grad = [[NSGradient alloc] initWithStartingColor:bottomColor endingColor:topColor];
        CGContextRef ctx = [NSGraphicsContext currentContext].CGContext;
        CGContextSetBlendMode(ctx, kCGBlendModeSourceAtop);
        [grad drawInRect:NSMakeRect(0, 0, s.width, s.height) angle:90.0];

        [result unlockFocus];
        return result;
    }
    return nil;
}

+ (NSImage *)renderPresetIcon:(DockIconPreset *)preset size:(CGFloat)size {
    return [self renderPresetIcon:preset customColorHex:nil size:size];
}

+ (NSImage *)renderPresetIcon:(DockIconPreset *)preset customColorHex:(nullable NSString *)colorHex size:(CGFloat)size {
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(size, size)];
    [image lockFocus];
    [[NSGraphicsContext currentContext] setImageInterpolation:NSImageInterpolationHigh];

    CGFloat pad = size * 0.095;
    NSRect box = NSMakeRect(pad, pad, size - pad * 2.0, size - pad * 2.0);
    CGFloat radius = box.size.width * 0.2237;
    NSBezierPath *squircle = [NSBezierPath bezierPathWithRoundedRect:box xRadius:radius yRadius:radius];

    NSString *pid = preset.presetId ?: @"default";
    NSColor *customColor = [self colorFromHex:colorHex];

    BOOL isLightCeramic = NO;
    BOOL isTerminal = NO;
    BOOL isAppleAI = NO;

    NSColor *topColor = preset.topColor;
    NSColor *bottomColor = preset.bottomColor;
    NSColor *glyphTop = [NSColor colorWithWhite:1.0 alpha:1.0];
    NSColor *glyphBot = [NSColor colorWithCalibratedRed:0.86 green:0.90 blue:0.95 alpha:1.0];

    if (customColor) {
        NSColor *rgbColor = [customColor colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: customColor;
        CGFloat r = rgbColor.redComponent, g = rgbColor.greenComponent, b = rgbColor.blueComponent;
        CGFloat lum = 0.299 * r + 0.587 * g + 0.114 * b;
        if (lum > 0.85) {
            isLightCeramic = YES;
            topColor = [NSColor colorWithCalibratedRed:0.99 green:0.99 blue:1.00 alpha:1.0];
            bottomColor = [NSColor colorWithCalibratedRed:0.90 green:0.92 blue:0.95 alpha:1.0];
            glyphTop = [NSColor colorWithCalibratedRed:0.24 green:0.27 blue:0.33 alpha:1.0];
            glyphBot = [NSColor colorWithCalibratedRed:0.12 green:0.14 blue:0.18 alpha:1.0];
        } else {
            CGFloat h = 0, s = 0, br = 0, a = 1;
            [rgbColor getHue:&h saturation:&s brightness:&br alpha:&a];
            topColor = [NSColor colorWithHue:h saturation:MAX(0.0, s * 0.90) brightness:MIN(1.0, br * 1.14 + 0.06) alpha:1.0];
            bottomColor = [NSColor colorWithHue:h saturation:MIN(1.0, s * 1.08) brightness:MAX(0.10, br * 0.72) alpha:1.0];
        }
    } else {
        if ([pid isEqualToString:@"work"] || [pid isEqualToString:@"star"] || [pid isEqualToString:@"folder"] || [pid isEqualToString:@"design"]) {
            isLightCeramic = YES;
            topColor = [NSColor colorWithCalibratedRed:0.99 green:0.99 blue:1.00 alpha:1.0];
            bottomColor = [NSColor colorWithCalibratedRed:0.90 green:0.92 blue:0.95 alpha:1.0];
            if ([pid isEqualToString:@"work"]) {
                glyphTop = [NSColor colorWithCalibratedRed:0.22 green:0.56 blue:0.98 alpha:1.0];
                glyphBot = [NSColor colorWithCalibratedRed:0.10 green:0.34 blue:0.82 alpha:1.0];
            } else if ([pid isEqualToString:@"star"]) {
                glyphTop = [NSColor colorWithCalibratedRed:1.00 green:0.78 blue:0.22 alpha:1.0];
                glyphBot = [NSColor colorWithCalibratedRed:0.94 green:0.52 blue:0.08 alpha:1.0];
            } else if ([pid isEqualToString:@"folder"]) {
                glyphTop = [NSColor colorWithCalibratedRed:0.38 green:0.76 blue:0.99 alpha:1.0];
                glyphBot = [NSColor colorWithCalibratedRed:0.14 green:0.52 blue:0.92 alpha:1.0];
            } else {
                glyphTop = [NSColor colorWithCalibratedRed:0.96 green:0.42 blue:0.38 alpha:1.0];
                glyphBot = [NSColor colorWithCalibratedRed:0.74 green:0.20 blue:0.64 alpha:1.0];
            }
        } else if ([pid isEqualToString:@"code"]) {
            isTerminal = YES;
            topColor = [NSColor colorWithCalibratedRed:0.90 green:0.92 blue:0.95 alpha:1.0];
            bottomColor = [NSColor colorWithCalibratedRed:0.70 green:0.73 blue:0.78 alpha:1.0];
            glyphTop = [NSColor colorWithCalibratedRed:0.42 green:0.96 blue:0.66 alpha:1.0];
            glyphBot = [NSColor colorWithCalibratedRed:0.18 green:0.78 blue:0.52 alpha:1.0];
        } else if ([pid isEqualToString:@"ai"]) {
            isAppleAI = YES;
            topColor = [NSColor colorWithCalibratedRed:0.15 green:0.18 blue:0.34 alpha:1.0];
            bottomColor = [NSColor colorWithCalibratedRed:0.14 green:0.10 blue:0.26 alpha:1.0];
        } else if ([pid isEqualToString:@"tools"]) {
            topColor = [NSColor colorWithCalibratedRed:0.56 green:0.60 blue:0.66 alpha:1.0];
            bottomColor = [NSColor colorWithCalibratedRed:0.32 green:0.35 blue:0.41 alpha:1.0];
        } else if ([pid isEqualToString:@"social"]) {
            topColor = [NSColor colorWithCalibratedRed:0.36 green:0.92 blue:0.44 alpha:1.0];
            bottomColor = [NSColor colorWithCalibratedRed:0.10 green:0.72 blue:0.24 alpha:1.0];
        }
    }

    // 1. Soft macOS Dock drop shadow
    [NSGraphicsContext saveGraphicsState];
    NSShadow *outerShadow = [[NSShadow alloc] init];
    outerShadow.shadowColor = [NSColor colorWithWhite:0.0 alpha:0.28];
    outerShadow.shadowOffset = NSMakeSize(0, -size * 0.022);
    outerShadow.shadowBlurRadius = size * 0.042;
    [outerShadow set];
    [[NSColor whiteColor] setFill];
    [squircle fill];
    [NSGraphicsContext restoreGraphicsState];

    // 2. Base fill clipped to squircle
    [NSGraphicsContext saveGraphicsState];
    [squircle addClip];

    NSGradient *bgGrad = [[NSGradient alloc] initWithStartingColor:bottomColor endingColor:topColor];
    [bgGrad drawInBezierPath:squircle angle:90.0];

    if (isLightCeramic) {
        NSPoint center = NSMakePoint(NSMidX(box), NSMaxY(box) - box.size.height * 0.12);
        NSGradient *rad = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithWhite:1.0 alpha:0.65]
                                                        endingColor:[NSColor colorWithWhite:1.0 alpha:0.0]];
        [rad drawFromCenter:center radius:0 toCenter:center radius:box.size.width * 0.75 options:0];
    } else if (isTerminal) {
        CGFloat bezel = box.size.width * 0.075;
        NSRect inner = NSInsetRect(box, bezel, bezel);
        CGFloat innerRadius = inner.size.width * 0.175;
        NSBezierPath *innerPath = [NSBezierPath bezierPathWithRoundedRect:inner xRadius:innerRadius yRadius:innerRadius];
        NSGradient *screenGrad = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedRed:0.07 green:0.08 blue:0.11 alpha:1.0]
                                                               endingColor:[NSColor colorWithCalibratedRed:0.16 green:0.18 blue:0.22 alpha:1.0]];
        [screenGrad drawInBezierPath:innerPath angle:90.0];
        [[NSColor colorWithWhite:0.0 alpha:0.45] setStroke];
        innerPath.lineWidth = MAX(1.0, size * 0.01);
        [innerPath stroke];
    } else {
        NSPoint center = NSMakePoint(NSMidX(box), NSMaxY(box) - box.size.height * 0.10);
        NSGradient *rad = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithWhite:1.0 alpha:0.24]
                                                        endingColor:[NSColor colorWithWhite:1.0 alpha:0.0]];
        [rad drawFromCenter:center radius:0 toCenter:center radius:box.size.width * 0.78 options:0];

        NSRect botRect = NSMakeRect(box.origin.x, box.origin.y, box.size.width, box.size.height * 0.38);
        NSGradient *botGrad = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithWhite:0.0 alpha:0.15]
                                                            endingColor:[NSColor colorWithWhite:0.0 alpha:0.0]];
        [botGrad drawInRect:botRect angle:90.0];
    }

    // 3. Subtle inner rim highlight
    NSRect rimRect = NSInsetRect(box, MAX(0.75, size * 0.006), MAX(0.75, size * 0.006));
    NSBezierPath *rimPath = [NSBezierPath bezierPathWithRoundedRect:rimRect xRadius:MAX(1.0, radius - 1.0) yRadius:MAX(1.0, radius - 1.0)];
    [[NSColor colorWithWhite:1.0 alpha:(isLightCeramic ? 0.85 : 0.28)] setStroke];
    rimPath.lineWidth = MAX(1.0, size * 0.011);
    [rimPath stroke];
    [NSGraphicsContext restoreGraphicsState];

    if (isLightCeramic) {
        [[NSColor colorWithCalibratedRed:0.72 green:0.75 blue:0.80 alpha:0.65] setStroke];
        squircle.lineWidth = MAX(1.0, size * 0.008);
        [squircle stroke];
    }

    // 4. Dimensional centerpiece symbol
    CGFloat ptSize = isTerminal ? (size * 0.34) : (size * 0.40);
    NSImage *glyph = nil;
    if (isAppleAI) {
        if (@available(macOS 11.0, *)) {
            NSImage *sym = [NSImage imageWithSystemSymbolName:preset.symbolName accessibilityDescription:nil];
            NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:ptSize weight:NSFontWeightSemibold];
            NSImage *configured = [sym imageWithSymbolConfiguration:cfg];
            if (configured) {
                NSSize s = configured.size;
                glyph = [[NSImage alloc] initWithSize:s];
                [glyph lockFocus];
                [configured drawInRect:NSMakeRect(0, 0, s.width, s.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
                NSGradient *aiGrad = [[NSGradient alloc] initWithColors:@[
                    [NSColor colorWithCalibratedRed:0.24 green:0.86 blue:1.00 alpha:1.0],
                    [NSColor colorWithCalibratedRed:0.62 green:0.46 blue:1.00 alpha:1.0],
                    [NSColor colorWithCalibratedRed:1.00 green:0.44 blue:0.68 alpha:1.0]
                ]];
                CGContextSetBlendMode([NSGraphicsContext currentContext].CGContext, kCGBlendModeSourceAtop);
                [aiGrad drawInRect:NSMakeRect(0, 0, s.width, s.height) angle:35.0];
                [glyph unlockFocus];
            }
        }
    } else {
        glyph = [self renderTintedGradientSymbol:preset.symbolName pointSize:ptSize topColor:glyphTop bottomColor:glyphBot];
    }

    if (glyph) {
        [NSGraphicsContext saveGraphicsState];
        NSShadow *gShadow = [[NSShadow alloc] init];
        gShadow.shadowColor = [NSColor colorWithWhite:0.0 alpha:(isLightCeramic ? 0.18 : 0.32)];
        gShadow.shadowOffset = NSMakeSize(0, -size * (isLightCeramic ? 0.015 : 0.018));
        gShadow.shadowBlurRadius = size * (isLightCeramic ? 0.030 : 0.036);
        [gShadow set];
        NSSize symSize = glyph.size;
        NSRect drawRect = NSMakeRect((size - symSize.width) / 2.0, (size - symSize.height) / 2.0, symSize.width, symSize.height);
        [glyph drawInRect:drawRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
        [NSGraphicsContext restoreGraphicsState];
    }

    [image unlockFocus];
    return image;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _instanceToken = [[NSUUID UUID] UUIDString];
        _sharedDefaults = [[NSUserDefaults alloc] initWithSuiteName:kSharedSuiteName] ?: [NSUserDefaults standardUserDefaults];
        _currentProfileIndex = [self resolveCurrentProfileIndex];
        _mutableProfiles = [NSMutableArray arrayWithCapacity:5];

        _pendingSliderValues = [NSMutableDictionary dictionary];
        _profileOperations = [NSMutableDictionary dictionary];
        _profileBuilds = [NSMutableDictionary dictionary];
        _pendingAppLaunches = [NSMutableSet set];
        _profileBuildQueue = dispatch_queue_create("com.cxx.appselector.profileBuild", DISPATCH_QUEUE_SERIAL);
        [self loadAllFromDefaults];
        [self loadProfiles];
        [self loadProfileTabOrder];
        if (_currentProfileIndex == 0) {
            [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                                selector:@selector(handleProfileAction:)
                                                                    name:kProfileActionNotification
                                                                  object:nil];
            [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                                selector:@selector(handleSlotLaunchRequest:)
                                                                    name:kSlotLaunchRequest
                                                                  object:nil];
        }

        [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                            selector:@selector(handleDistributedChange:)
                                                                name:kDistributedConfigChanged
                                                              object:nil];
    }
    return self;
}

- (NSInteger)resolveCurrentProfileIndex {
    NSArray<NSString *> *args = [[NSProcessInfo processInfo] arguments];
    for (NSUInteger i = 0; i + 1 < args.count; i++) {
        if ([args[i] isEqualToString:@"--profile"]) {
            NSInteger idx = [args[i + 1] integerValue];
            if (idx >= 0 && idx < 5) return idx;
        }
    }
    id infoVal = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"AppSelectorProfileID"];
    if ([infoVal respondsToSelector:@selector(integerValue)]) {
        NSInteger idx = [infoVal integerValue];
        if (idx >= 0 && idx < 5) return idx;
    }
    return 0;
}

- (void)handleDistributedChange:(NSNotification *)note {
    NSString *senderToken = note.userInfo[@"sender"];
    if ([senderToken isEqualToString:self.instanceToken]) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self reloadFromDisk];
    });
}

- (void)broadcastDistributedChange {
    [[NSDistributedNotificationCenter defaultCenter] postNotificationName:kDistributedConfigChanged
                                                                   object:nil
                                                                 userInfo:@{@"sender": self.instanceToken}
                                                       deliverImmediately:YES];
}

- (NSArray<NSString *> *)currentDockIconSettings {
    DockProfile *profile = [self profileAtIndex:self.currentProfileIndex];
    return @[profile.iconPresetId ?: @"", profile.customIconPath ?: @"", profile.customColorHex ?: @""];
}

- (void)reloadFromDisk {
    [self.sharedDefaults synchronize];
    BOOL hover = self.hoverToOpenEnabled;
    BOOL autoQuit = self.autoQuitClosedAppsEnabled;
    double delay = self.hoverDelay;
    double ringSize = self.ringSize;
    double iconSize = self.iconSize;
    double defaultRingSize = self.defaultRingSize;
    double defaultIconSize = self.defaultIconSize;
    NSArray *oldOrder = self.profileTabOrder;
    [self loadAllFromDefaults];
    [self loadProfileTabOrder];

    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    NSData *profileData = [self.sharedDefaults dataForKey:kProfilesUserDefaultsKey];
    BOOL profilesChanged = self.loadedProfilesData != profileData && ![self.loadedProfilesData isEqual:profileData];
    if (profilesChanged) {
        NSArray *oldIcon = [self currentDockIconSettings];
        [self loadProfiles];
        if (![[self currentDockIconSettings] isEqual:oldIcon]) {
            [self applyCurrentProfileDockIcon];
        }
        [center postNotificationName:AppSelectorSlotsDidChangeNotification object:nil];
    }
    if (profilesChanged || ![oldOrder isEqualToArray:self.profileTabOrder]) {
        [center postNotificationName:AppSelectorProfilesDidChangeNotification object:nil];
    }
    if (ringSize != self.ringSize || iconSize != self.iconSize) {
        [center postNotificationName:AppSelectorLayoutDidChangeNotification object:nil];
    }
    if (hover != self.hoverToOpenEnabled || autoQuit != self.autoQuitClosedAppsEnabled || delay != self.hoverDelay ||
        defaultRingSize != self.defaultRingSize || defaultIconSize != self.defaultIconSize) {
        [center postNotificationName:AppSelectorSettingsDidChangeNotification object:nil];
    }
}

- (void)loadAllFromDefaults {
    NSUserDefaults *defaults = self.sharedDefaults;

    if ([defaults objectForKey:kHoverEnabledKey] != nil) {
        _hoverToOpenEnabled = [defaults boolForKey:kHoverEnabledKey];
    } else {
        _hoverToOpenEnabled = YES;
    }

    _autoQuitClosedAppsEnabled = [defaults boolForKey:kAutoQuitClosedAppsKey];
    double savedDelay = self.pendingSliderValues[kHoverDelayKey] ? [self.pendingSliderValues[kHoverDelayKey] doubleValue] : [defaults doubleForKey:kHoverDelayKey];
    _hoverDelay = (savedDelay >= 0.08 && savedDelay <= 0.50) ? savedDelay : 0.18;

    double savedDefRing = [defaults doubleForKey:kDefaultRingSizeKey];
    double savedDefIcon = [defaults doubleForKey:kDefaultIconSizeKey];
    _defaultRingSize = (savedDefRing >= 50.0 && savedDefRing <= 150.0) ? savedDefRing : 110.0;
    _defaultIconSize = (savedDefIcon >= 36.0 && savedDefIcon <= 84.0) ? savedDefIcon : 54.0;

    double savedRing = self.pendingSliderValues[kRingSizeKey] ? [self.pendingSliderValues[kRingSizeKey] doubleValue] : [defaults doubleForKey:kRingSizeKey];
    _ringSize = (savedRing >= 50.0 && savedRing <= 150.0) ? savedRing : _defaultRingSize;

    double savedIcon = self.pendingSliderValues[kIconSizeKey] ? [self.pendingSliderValues[kIconSizeKey] doubleValue] : [defaults doubleForKey:kIconSizeKey];
    _iconSize = (savedIcon >= 36.0 && savedIcon <= 84.0) ? savedIcon : _defaultIconSize;
}

- (void)loadProfileTabOrder {
    NSArray *ids = @[@0, @1, @2, @3, @4];
    NSMutableOrderedSet<NSNumber *> *order = [NSMutableOrderedSet orderedSetWithCapacity:5];
    for (NSNumber *profileID in [self.sharedDefaults arrayForKey:kProfileTabOrderKey]) {
        if ([ids containsObject:profileID]) [order addObject:profileID];
    }
    [order addObjectsFromArray:ids];
    self.profileTabOrder = order.array;
}

- (NSArray<DockProfile *> *)profiles {
    return [self.mutableProfiles copy];
}

- (DockProfile *)profileAtIndex:(NSInteger)profileIndex {
    if (profileIndex < 0 || profileIndex >= self.mutableProfiles.count) {
        return self.mutableProfiles.firstObject;
    }
    return self.mutableProfiles[profileIndex];
}

- (NSArray<AppSlot *> *)slots {
    return [[self profileAtIndex:self.currentProfileIndex].slots copy];
}

- (void)setHoverToOpenEnabled:(BOOL)hoverToOpenEnabled {
    _hoverToOpenEnabled = hoverToOpenEnabled;
    [self.sharedDefaults setBool:hoverToOpenEnabled forKey:kHoverEnabledKey];
    [self.sharedDefaults synchronize];
    [self broadcastDistributedChange];
    [[NSNotificationCenter defaultCenter] postNotificationName:AppSelectorSettingsDidChangeNotification object:nil];
}

- (void)setAutoQuitClosedAppsEnabled:(BOOL)enabled {
    if (_autoQuitClosedAppsEnabled == enabled) return;
    _autoQuitClosedAppsEnabled = enabled;
    [self.sharedDefaults setBool:enabled forKey:kAutoQuitClosedAppsKey];
    [self.sharedDefaults synchronize];
    [self broadcastDistributedChange];
    [[NSNotificationCenter defaultCenter] postNotificationName:AppSelectorSettingsDidChangeNotification object:nil];
}

- (void)queueSliderValue:(double)value forKey:(NSString *)key {
    self.pendingSliderValues[key] = @(value);
    if (self.sliderSaveTimer) {
        self.sliderSaveTimer.fireDate = [NSDate dateWithTimeIntervalSinceNow:0.18];
        return;
    }
    self.sliderSaveTimer = [NSTimer timerWithTimeInterval:0.18 repeats:NO block:^(NSTimer *timer) {
        [self flushSliderSettings];
    }];
    self.sliderSaveTimer.tolerance = 0.035;
    [[NSRunLoop mainRunLoop] addTimer:self.sliderSaveTimer forMode:NSRunLoopCommonModes];
}

- (void)flushSliderSettings {
    [self.sliderSaveTimer invalidate];
    self.sliderSaveTimer = nil;
    if (self.pendingSliderValues.count == 0) return;
    for (NSString *key in self.pendingSliderValues) {
        [self.sharedDefaults setObject:self.pendingSliderValues[key] forKey:key];
    }
    [self.pendingSliderValues removeAllObjects];
    [self.sharedDefaults synchronize];
    [self broadcastDistributedChange];
}

- (void)setHoverDelay:(double)hoverDelay {
    double clamped = MAX(0.08, MIN(0.50, hoverDelay));
    if (_hoverDelay == clamped) return;
    _hoverDelay = clamped;
    [self queueSliderValue:clamped forKey:kHoverDelayKey];
}

- (NSSet<NSString *> *)autoQuitAppPaths {
    NSMutableSet<NSString *> *paths = [NSMutableSet set];
    for (DockProfile *profile in self.mutableProfiles) {
        if (profile.profileIndex != 0 && !profile.enabled) continue;
        for (AppSlot *slot in profile.slots) {
            if (slot.autoQuitOnClose && slot.bundlePath.length) {
                NSURL *url = [NSURL fileURLWithPath:slot.bundlePath];
                [paths addObject:url.URLByResolvingSymlinksInPath.URLByStandardizingPath.path];
            }
        }
    }
    return paths;
}

- (void)setRingSize:(double)ringSize {
    double clamped = MAX(50.0, MIN(150.0, ringSize));
    if (_ringSize == clamped) return;
    _ringSize = clamped;
    [self queueSliderValue:clamped forKey:kRingSizeKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:AppSelectorLayoutDidChangeNotification object:nil];
}

- (void)setIconSize:(double)iconSize {
    double clamped = MAX(36.0, MIN(84.0, iconSize));
    if (_iconSize == clamped) return;
    _iconSize = clamped;
    [self queueSliderValue:clamped forKey:kIconSizeKey];
    [[NSNotificationCenter defaultCenter] postNotificationName:AppSelectorLayoutDidChangeNotification object:nil];
}

- (void)saveCurrentSizesAsDefault {
    [self flushSliderSettings];
    self.defaultRingSize = self.ringSize;
    self.defaultIconSize = self.iconSize;
    [self.sharedDefaults setDouble:self.defaultRingSize forKey:kDefaultRingSizeKey];
    [self.sharedDefaults setDouble:self.defaultIconSize forKey:kDefaultIconSizeKey];
    [self.sharedDefaults synchronize];
    [self broadcastDistributedChange];
}

- (void)resetSizesToDefault {
    self.ringSize = self.defaultRingSize;
    self.iconSize = self.defaultIconSize;
}

- (void)loadProfiles {
    [self.mutableProfiles removeAllObjects];
    NSArray<NSString *> *defaultNames = @[@"APP选择器", @"办公", @"开发", @"影音", @"工具"];
    NSArray<NSString *> *defaultPresets = @[@"default", @"work", @"code", @"media", @"tools"];

    NSData *data = [self.sharedDefaults dataForKey:kProfilesUserDefaultsKey];
    self.loadedProfilesData = data;
    if (data) {
        NSError *err = nil;
        NSArray *arr = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
        if (!err && [arr isKindOfClass:[NSArray class]] && arr.count == 5) {
            for (NSInteger pIdx = 0; pIdx < 5; pIdx++) {
                NSDictionary *dict = [arr[pIdx] isKindOfClass:[NSDictionary class]] ? arr[pIdx] : @{};
                DockProfile *profile = [[DockProfile alloc] init];
                profile.profileIndex = pIdx;
                profile.enabled = pIdx == 0 || ([dict[@"enabled"] isKindOfClass:[NSNumber class]] && [dict[@"enabled"] boolValue]);
                NSString *cName = [dict[@"customName"] isKindOfClass:[NSString class]] ? dict[@"customName"] : nil;
                profile.customName = cName.length > 0 ? cName : defaultNames[pIdx];
                NSString *presetId = [dict[@"iconPresetId"] isKindOfClass:[NSString class]] ? dict[@"iconPresetId"] : nil;
                profile.iconPresetId = presetId.length > 0 ? presetId : defaultPresets[pIdx];
                profile.customIconPath = [dict[@"customIconPath"] isKindOfClass:[NSString class]] ? dict[@"customIconPath"] : nil;
                profile.customColorHex = [dict[@"customColorHex"] isKindOfClass:[NSString class]] ? dict[@"customColorHex"] : nil;
                profile.slots = [self parseSlotsArray:dict[@"slots"] fallbackToDefaults:(pIdx == 0)];
                [self.mutableProfiles addObject:profile];
            }
            return;
        }
    }

    // First-time migration from legacy kSlotsUserDefaultsKey into profile 0
    for (NSInteger pIdx = 0; pIdx < 5; pIdx++) {
        DockProfile *profile = [[DockProfile alloc] init];
        profile.profileIndex = pIdx;
        profile.enabled = (pIdx == 0);
        profile.customName = defaultNames[pIdx];
        profile.iconPresetId = defaultPresets[pIdx];
        profile.customIconPath = nil;
        if (pIdx == 0) {
            profile.slots = [self loadLegacySlots];
        } else {
            profile.slots = [self emptySlots];
        }
        [self.mutableProfiles addObject:profile];
    }
    [self saveProfiles];
}

- (NSMutableArray<AppSlot *> *)parseSlotsArray:(id)arr fallbackToDefaults:(BOOL)fallbackToDefaults {
    if ([arr isKindOfClass:[NSArray class]] && [(NSArray *)arr count] == 5) {
        NSMutableArray<AppSlot *> *list = [NSMutableArray arrayWithCapacity:5];
        for (NSInteger i = 0; i < 5; i++) {
            NSDictionary *dict = [arr[i] isKindOfClass:[NSDictionary class]] ? arr[i] : @{};
            NSString *path = [dict[@"bundlePath"] isKindOfClass:[NSString class]] ? dict[@"bundlePath"] : nil;
            NSString *name = [dict[@"displayName"] isKindOfClass:[NSString class]] ? dict[@"displayName"] : nil;
            AppSlot *slot = [[AppSlot alloc] initWithIndex:i bundlePath:path displayName:name];
            slot.autoQuitOnClose = [dict[@"autoQuitOnClose"] isKindOfClass:[NSNumber class]] && [dict[@"autoQuitOnClose"] boolValue];
            [list addObject:slot];
        }
        return list;
    }
    return fallbackToDefaults ? [self defaultSlots] : [self emptySlots];
}

- (NSMutableArray<AppSlot *> *)loadLegacySlots {
    NSData *data = [self.sharedDefaults dataForKey:kSlotsUserDefaultsKey];
    if (data) {
        NSError *err = nil;
        NSArray *arr = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
        if (!err && [arr isKindOfClass:[NSArray class]] && arr.count == 5) {
            return [self parseSlotsArray:arr fallbackToDefaults:YES];
        }
    }
    return [self defaultSlots];
}

- (NSMutableArray<AppSlot *> *)emptySlots {
    NSMutableArray<AppSlot *> *list = [NSMutableArray arrayWithCapacity:5];
    for (NSInteger i = 0; i < 5; i++) {
        [list addObject:[[AppSlot alloc] initWithIndex:i bundlePath:nil displayName:nil]];
    }
    return list;
}

- (NSMutableArray<AppSlot *> *)defaultSlots {
    NSArray<NSArray<NSString *> *> *candidates = @[
        @[@"/System/Applications/Safari.app", @"Safari"],
        @[@"/Applications/Safari.app", @"Safari"],
        @[@"/System/Applications/Notes.app", @"备忘录"],
        @[@"/System/Applications/Utilities/Terminal.app", @"终端"],
        @[@"/System/Applications/Calculator.app", @"计算器"],
        @[@"/System/Applications/System Settings.app", @"系统设置"],
        @[@"/System/Applications/Calendar.app", @"日历"]
    ];

    NSMutableArray<AppSlot *> *list = [NSMutableArray arrayWithCapacity:5];
    NSMutableSet<NSString *> *used = [NSMutableSet set];
    NSFileManager *fm = [NSFileManager defaultManager];

    for (NSArray<NSString *> *item in candidates) {
        if (list.count >= 5) break;
        NSString *path = item[0];
        NSString *fallback = item[1];
        if ([fm fileExistsAtPath:path] && ![used containsObject:path]) {
            [used addObject:path];
            NSBundle *bundle = [NSBundle bundleWithPath:path];
            NSString *name = [bundle objectForInfoDictionaryKey:@"CFBundleDisplayName"]
                ?: [bundle objectForInfoDictionaryKey:@"CFBundleName"]
                ?: fallback;
            [list addObject:[[AppSlot alloc] initWithIndex:list.count bundlePath:path displayName:name]];
        }
    }

    while (list.count < 5) {
        [list addObject:[[AppSlot alloc] initWithIndex:list.count bundlePath:nil displayName:nil]];
    }
    return list;
}

- (void)saveProfiles {
    NSMutableArray *arr = [NSMutableArray arrayWithCapacity:5];
    for (DockProfile *p in self.mutableProfiles) {
        NSMutableArray *slotArr = [NSMutableArray arrayWithCapacity:5];
        for (AppSlot *slot in p.slots) {
            NSMutableDictionary *sd = [NSMutableDictionary dictionary];
            sd[@"index"] = @(slot.index);
            if (slot.bundlePath) sd[@"bundlePath"] = slot.bundlePath;
            if (slot.displayName) sd[@"displayName"] = slot.displayName;
            if (slot.autoQuitOnClose) sd[@"autoQuitOnClose"] = @YES;
            [slotArr addObject:sd];
        }
        NSMutableDictionary *pd = [NSMutableDictionary dictionary];
        pd[@"profileIndex"] = @(p.profileIndex);
        pd[@"enabled"] = @(p.enabled);
        pd[@"customName"] = p.customName ?: @"APP选择器";
        pd[@"iconPresetId"] = p.iconPresetId ?: @"default";
        if (p.customIconPath) pd[@"customIconPath"] = p.customIconPath;
        if (p.customColorHex) pd[@"customColorHex"] = p.customColorHex;
        pd[@"slots"] = slotArr;
        [arr addObject:pd];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:arr options:0 error:nil];
    if (data) {
        self.loadedProfilesData = data;
        [self.sharedDefaults setObject:data forKey:kProfilesUserDefaultsKey];
        [self.sharedDefaults synchronize];
    }
}

- (void)setAppAtIndex:(NSInteger)slotIndex withURL:(NSURL *)url forProfile:(NSInteger)profileIndex {
    if (slotIndex < 0 || slotIndex >= 5 || profileIndex < 0 || profileIndex >= 5) return;
    NSString *path = url.path;
    NSBundle *bundle = [NSBundle bundleWithURL:url];
    NSString *name = [bundle objectForInfoDictionaryKey:@"CFBundleDisplayName"]
        ?: [bundle objectForInfoDictionaryKey:@"CFBundleName"]
        ?: [[url lastPathComponent] stringByDeletingPathExtension];

    DockProfile *profile = [self profileAtIndex:profileIndex];
    profile.slots[slotIndex] = [[AppSlot alloc] initWithIndex:slotIndex bundlePath:path displayName:name];
    [self saveProfiles];
    [self broadcastDistributedChange];
    [[NSNotificationCenter defaultCenter] postNotificationName:AppSelectorSlotsDidChangeNotification object:nil];
}

- (void)clearSlotAtIndex:(NSInteger)slotIndex forProfile:(NSInteger)profileIndex {
    if (slotIndex < 0 || slotIndex >= 5 || profileIndex < 0 || profileIndex >= 5) return;
    DockProfile *profile = [self profileAtIndex:profileIndex];
    profile.slots[slotIndex] = [[AppSlot alloc] initWithIndex:slotIndex bundlePath:nil displayName:nil];
    [self saveProfiles];
    [self broadcastDistributedChange];
    [[NSNotificationCenter defaultCenter] postNotificationName:AppSelectorSlotsDidChangeNotification object:nil];
}

- (void)setAutoQuitOnClose:(BOOL)enabled atSlot:(NSInteger)slotIndex forProfile:(NSInteger)profileIndex {
    if (slotIndex < 0 || slotIndex >= 5 || profileIndex < 0 || profileIndex >= 5) return;
    AppSlot *slot = [self profileAtIndex:profileIndex].slots[slotIndex];
    if ([slot isEmpty] || slot.autoQuitOnClose == enabled) return;
    slot.autoQuitOnClose = enabled;
    [self saveProfiles];
    [self broadcastDistributedChange];
    [[NSNotificationCenter defaultCenter] postNotificationName:AppSelectorSlotsDidChangeNotification object:nil];
}

- (void)swapSlotAtIndex:(NSInteger)indexA withIndex:(NSInteger)indexB forProfile:(NSInteger)profileIndex {
    if (indexA < 0 || indexA >= 5 || indexB < 0 || indexB >= 5 || indexA == indexB) return;
    if (profileIndex < 0 || profileIndex >= 5) return;
    DockProfile *profile = [self profileAtIndex:profileIndex];
    AppSlot *slotA = profile.slots[indexA];
    AppSlot *slotB = profile.slots[indexB];
    slotA.index = indexB;
    slotB.index = indexA;
    profile.slots[indexA] = slotB;
    profile.slots[indexB] = slotA;
    [self saveProfiles];
    [self broadcastDistributedChange];
    [[NSNotificationCenter defaultCenter] postNotificationName:AppSelectorSlotsDidChangeNotification object:nil];
}

- (void)swapProfileTabAtPosition:(NSInteger)positionA withPosition:(NSInteger)positionB {
    if (positionA < 0 || positionA >= 5 || positionB < 0 || positionB >= 5 || positionA == positionB) return;
    NSMutableArray<NSNumber *> *order = [self.profileTabOrder mutableCopy];
    [order exchangeObjectAtIndex:positionA withObjectAtIndex:positionB];
    self.profileTabOrder = order;
    [self.sharedDefaults setObject:self.profileTabOrder forKey:kProfileTabOrderKey];
    [self.sharedDefaults synchronize];
    [self broadcastDistributedChange];
    [[NSNotificationCenter defaultCenter] postNotificationName:AppSelectorProfilesDidChangeNotification object:nil];
}

- (void)setAppAtIndex:(NSInteger)index withURL:(NSURL *)url {
    [self setAppAtIndex:index withURL:url forProfile:self.currentProfileIndex];
}

- (void)clearSlotAtIndex:(NSInteger)index {
    [self clearSlotAtIndex:index forProfile:self.currentProfileIndex];
}

- (void)launchAppAtIndex:(NSInteger)index {
    if (index < 0 || index >= 5) return;
    AppSlot *slot = self.slots[index];
    if ([slot isEmpty]) return;
    if (self.currentProfileIndex > 0 && self.autoQuitClosedAppsEnabled && slot.autoQuitOnClose &&
        [self isProfileRunning:0]) {
        [[NSDistributedNotificationCenter defaultCenter] postNotificationName:kSlotLaunchRequest
                                                                       object:nil
                                                                     userInfo:@{@"profile": @(self.currentProfileIndex),
                                                                                @"slot": @(index),
                                                                                @"path": slot.bundlePath}
                                                           deliverImmediately:YES];
    } else {
        [self openAppSlot:slot];
    }
}

- (void)handleSlotLaunchRequest:(NSNotification *)notification {
    NSNumber *profileID = notification.userInfo[@"profile"];
    NSNumber *index = notification.userInfo[@"slot"];
    NSString *path = notification.userInfo[@"path"];
    if (![profileID isKindOfClass:[NSNumber class]] || profileID.integerValue < 1 || profileID.integerValue >= 5 ||
        ![index isKindOfClass:[NSNumber class]] || index.integerValue < 0 || index.integerValue >= 5 ||
        ![path isKindOfClass:[NSString class]]) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self reloadFromDisk];
        DockProfile *profile = [self profileAtIndex:profileID.integerValue];
        AppSlot *slot = profile.slots[index.integerValue];
        if (profile.enabled && [path isEqualToString:slot.bundlePath] && ![slot isEmpty]) {
            [self openAppSlot:slot];
        }
    });
}

- (void)openAppSlot:(AppSlot *)slot {
    NSURL *url = [NSURL fileURLWithPath:slot.bundlePath].URLByResolvingSymlinksInPath.URLByStandardizingPath;
    if ([self.pendingAppLaunches containsObject:url.path]) return;
    [self.pendingAppLaunches addObject:url.path];
    NSString *bundleID = [NSBundle bundleWithURL:url].bundleIdentifier;
    NSWorkspaceOpenConfiguration *config = [NSWorkspaceOpenConfiguration configuration];
    config.activates = YES;
    BOOL track = self.currentProfileIndex == 0 && self.autoQuitClosedAppsEnabled && slot.autoQuitOnClose && bundleID.length &&
        ![bundleID isEqualToString:@"com.apple.finder"] && ![bundleID hasPrefix:@"com.cxx.appselector"] &&
        [NSRunningApplication runningApplicationsWithBundleIdentifier:bundleID].count == 0;
    // Request a new instance only when no instance of the selected app is running.
    config.createsNewApplicationInstance = track;
    [[NSWorkspace sharedWorkspace] openApplicationAtURL:url configuration:config completionHandler:^(NSRunningApplication *app, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.pendingAppLaunches removeObject:url.path];
            if (error) {
                NSLog(@"Failed to open app at %@: %@", url.path, error.localizedDescription);
                return;
            }
            if (!track || !app.launchDate || app.processIdentifier <= 0) return;
            NSDictionary *process = @{
                @"pid": @(app.processIdentifier),
                @"launchDate": app.launchDate,
                @"path": url.path
            };
            [[NSNotificationCenter defaultCenter] postNotificationName:AppSelectorAutoQuitTrackNotification object:nil userInfo:process];
        });
    }];
}

- (void)updateProfile:(NSInteger)profileIndex
           customName:(nullable NSString *)customName
         iconPresetId:(nullable NSString *)iconPresetId
       customIconPath:(nullable NSString *)customIconPath
       customColorHex:(nullable NSString *)customColorHex {
    if (profileIndex < 0 || profileIndex >= 5) return;
    DockProfile *p = [self profileAtIndex:profileIndex];
    if (customName.length > 0) p.customName = customName;
    if (iconPresetId.length > 0) p.iconPresetId = iconPresetId;
    p.customIconPath = customIconPath;
    p.customColorHex = customColorHex;
    [self saveProfiles];
    [self broadcastDistributedChange];
    if (profileIndex == self.currentProfileIndex) {
        [self applyCurrentProfileDockIcon];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:AppSelectorProfilesDidChangeNotification object:nil];
}

- (void)setProfileEnabled:(BOOL)enabled atIndex:(NSInteger)profileIndex {
    if (profileIndex <= 0 || profileIndex >= 5) return;
    DockProfile *p = [self profileAtIndex:profileIndex];
    if (p.enabled == enabled) return;
    p.enabled = enabled;
    if (!enabled) [self cancelProfileOperation:profileIndex];
    [self saveProfiles];
    [self broadcastDistributedChange];
    [[NSNotificationCenter defaultCenter] postNotificationName:AppSelectorProfilesDidChangeNotification object:nil];
}

- (NSString *)bundleIdentifierForProfile:(NSInteger)profileIndex {
    if (profileIndex <= 0) return @"com.cxx.appselector";
    return [NSString stringWithFormat:@"com.cxx.appselector.profile%ld", (long)profileIndex];
}

- (BOOL)isProfileRunning:(NSInteger)profileIndex {
    NSString *bid = [self bundleIdentifierForProfile:profileIndex];
    return [NSRunningApplication runningApplicationsWithBundleIdentifier:bid].count > 0;
}

- (void)applyCurrentProfileDockIcon {
    DockProfile *p = [self profileAtIndex:self.currentProfileIndex];
    if (self.currentProfileIndex == 0 && [p.iconPresetId isEqualToString:@"default"] && p.customIconPath.length == 0 && p.customColorHex.length == 0) {
        NSImage *bundleIcon = [NSImage imageNamed:@"AppIcon"];
        if (bundleIcon) {
            [NSApp setApplicationIconImage:bundleIcon];
            return;
        }
    }
    NSImage *img = [p resolvedDockIcon];
    if (img) {
        [NSApp setApplicationIconImage:img];
    }
}

- (NSString *)sanitizedAppName:(NSString *)name fallbackIndex:(NSInteger)idx {
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"/:\\"];
    NSString *cleaned = [[name componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@"_"];
    cleaned = [cleaned stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (cleaned.length == 0) {
        cleaned = [NSString stringWithFormat:@"APP选择器 %ld", (long)(idx + 1)];
    }
    return cleaned;
}

- (BOOL)writeICNSFromImage:(NSImage *)image toPath:(NSString *)icnsPath {
    NSMutableData *chunks = [NSMutableData data];
    NSArray<NSArray *> *entries = @[
        @[@"ic07", @128],
        @[@"ic08", @256],
        @[@"ic09", @512]
    ];

    for (NSArray *entry in entries) {
        NSString *typeCode = entry[0];
        NSInteger px = [entry[1] integerValue];
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
            initWithBitmapDataPlanes:NULL
                          pixelsWide:px
                          pixelsHigh:px
                       bitsPerSample:8
                     samplesPerPixel:4
                            hasAlpha:YES
                            isPlanar:NO
                      colorSpaceName:NSCalibratedRGBColorSpace
                         bytesPerRow:0
                        bitsPerPixel:0];
        rep.size = NSMakeSize(px, px);
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
        [[NSGraphicsContext currentContext] setImageInterpolation:NSImageInterpolationHigh];
        [image drawInRect:NSMakeRect(0, 0, px, px) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1.0];
        [NSGraphicsContext restoreGraphicsState];

        NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        if (!png) continue;

        uint32_t totalLen = (uint32_t)(8 + png.length);
        uint32_t beLen = CFSwapInt32HostToBig(totalLen);
        [chunks appendBytes:[typeCode UTF8String] length:4];
        [chunks appendBytes:&beLen length:4];
        [chunks appendData:png];
    }

    if (chunks.length == 0) return NO;
    NSMutableData *icnsData = [NSMutableData data];
    uint32_t fileLen = CFSwapInt32HostToBig((uint32_t)(8 + chunks.length));
    [icnsData appendBytes:"icns" length:4];
    [icnsData appendBytes:&fileLen length:4];
    [icnsData appendData:chunks];
    return [icnsData writeToFile:icnsPath atomically:YES];
}

- (NSURL *)helperDirectoryForProfile:(NSInteger)profileIndex {
    NSURL *support = [[[NSFileManager defaultManager] URLsForDirectory:NSApplicationSupportDirectory
                                                            inDomains:NSUserDomainMask] firstObject];
    NSString *path = [NSString stringWithFormat:@"APP选择器/DockIcons/profile_%ld", (long)profileIndex];
    return [support URLByAppendingPathComponent:path isDirectory:YES];
}

- (NSString *)sourceExecutableDigest {
    if (self.executableDigest) return self.executableDigest;
    NSData *data = [NSData dataWithContentsOfFile:NSBundle.mainBundle.executablePath];
    if (!data.length) return nil;
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, hash);
    NSMutableString *hex = [NSMutableString stringWithCapacity:sizeof(hash) * 2];
    for (NSUInteger i = 0; i < sizeof(hash); i++) [hex appendFormat:@"%02x", hash[i]];
    self.executableDigest = hex;
    return hex;
}

- (NSDictionary *)helperInfoForProfile:(DockProfile *)profile {
    NSString *safeName = [self sanitizedAppName:profile.customName fallbackIndex:profile.profileIndex];
    NSBundle *sourceBundle = NSBundle.mainBundle;
    return @{
        @"CFBundleDevelopmentRegion": @"zh_CN",
        @"CFBundleDisplayName": safeName,
        @"CFBundleName": safeName,
        @"CFBundleExecutable": @"AppSelector",
        @"CFBundleIconFile": @"AppIcon",
        @"CFBundleIdentifier": [self bundleIdentifierForProfile:profile.profileIndex],
        @"CFBundleInfoDictionaryVersion": @"6.0",
        @"CFBundlePackageType": @"APPL",
        @"CFBundleShortVersionString": [sourceBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"",
        @"CFBundleVersion": [sourceBundle objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"",
        @"LSMinimumSystemVersion": [sourceBundle objectForInfoDictionaryKey:@"LSMinimumSystemVersion"] ?: @"13.0",
        @"NSHighResolutionCapable": @YES,
        @"AppSelectorProfileID": @(profile.profileIndex)
    };
}

- (NSDictionary *)helperBuildKeyForProfile:(DockProfile *)profile info:(NSDictionary *)info {
    NSString *digest = [self sourceExecutableDigest];
    if (!digest) return nil;
    NSString *iconPath = profile.customIconPath ?: @"";
    NSDictionary *iconAttributes = iconPath.length
        ? [[NSFileManager defaultManager] attributesOfItemAtPath:iconPath error:nil] : nil;
    if ([iconPath.pathExtension.lowercaseString isEqualToString:@"app"]) {
        NSBundle *iconBundle = [NSBundle bundleWithPath:iconPath];
        NSString *file = [iconBundle objectForInfoDictionaryKey:@"CFBundleIconFile"];
        if (file.length && !file.pathExtension.length) file = [file stringByAppendingPathExtension:@"icns"];
        NSString *iconFilePath = file.length ? [iconBundle.resourcePath stringByAppendingPathComponent:file] : nil;
        if (iconFilePath) {
            iconAttributes = [[NSFileManager defaultManager] attributesOfItemAtPath:iconFilePath error:nil] ?: iconAttributes;
        }
    }
    return @{
        @"info": info,
        @"executable": digest,
        @"preset": profile.iconPresetId ?: @"",
        @"color": profile.customColorHex ?: @"",
        @"iconPath": iconPath,
        @"iconModified": iconAttributes[NSFileModificationDate] ?: @0,
        @"iconBytes": iconAttributes[NSFileSize] ?: @0
    };
}

- (BOOL)writeHelperBundleAtURL:(NSURL *)url info:(NSDictionary *)info buildKey:(NSDictionary *)buildKey
                         icon:(NSImage *)icon sourceExecutable:(NSURL *)sourceExecutable error:(NSError **)error {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *execDir = [url URLByAppendingPathComponent:@"Contents/MacOS" isDirectory:YES];
    NSURL *resources = [url URLByAppendingPathComponent:@"Contents/Resources" isDirectory:YES];
    if (![fm createDirectoryAtURL:execDir withIntermediateDirectories:YES attributes:nil error:error] ||
        ![fm createDirectoryAtURL:resources withIntermediateDirectories:YES attributes:nil error:error] ||
        ![fm copyItemAtURL:sourceExecutable toURL:[execDir URLByAppendingPathComponent:@"AppSelector"] error:error] ||
        ![self writeICNSFromImage:icon toPath:[resources URLByAppendingPathComponent:@"AppIcon.icns"].path] ||
        ![info writeToURL:[url URLByAppendingPathComponent:@"Contents/Info.plist"] error:error] ||
        ![buildKey writeToURL:[resources URLByAppendingPathComponent:@"BuildKey.plist"] error:error]) return NO;

    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/codesign"];
    task.arguments = @[@"--force", @"--sign", @"-", url.path];
    if (![task launchAndReturnError:error]) return NO;
    [task waitUntilExit];
    return task.terminationStatus == 0;
}

- (BOOL)helperAtURL:(NSURL *)url matchesBuildKey:(NSDictionary *)key {
    NSURL *keyURL = [url URLByAppendingPathComponent:@"Contents/Resources/BuildKey.plist"];
    NSDictionary *existing = [NSDictionary dictionaryWithContentsOfURL:keyURL error:nil];
    NSFileManager *fm = [NSFileManager defaultManager];
    return [key isEqualToDictionary:existing] &&
        [fm isExecutableFileAtPath:[url URLByAppendingPathComponent:@"Contents/MacOS/AppSelector"].path] &&
        [fm fileExistsAtPath:[url URLByAppendingPathComponent:@"Contents/Resources/AppIcon.icns"].path] &&
        [fm fileExistsAtPath:[url URLByAppendingPathComponent:@"Contents/_CodeSignature/CodeResources"].path];
}

- (void)terminateProfileApp:(NSInteger)profileIndex {
    if (profileIndex <= 0 || profileIndex >= 5) return;
    NSString *bid = [self bundleIdentifierForProfile:profileIndex];
    NSArray<NSRunningApplication *> *apps = [NSRunningApplication runningApplicationsWithBundleIdentifier:bid];
    for (NSRunningApplication *app in apps) {
        [app terminate];
    }
}

- (void)removeAndTerminateProfileApp:(NSInteger)profileIndex {
    if (profileIndex <= 0 || profileIndex >= 5) return;
    [self setProfileEnabled:NO atIndex:profileIndex];
    if ([self forwardProfileAction:@"remove" profile:profileIndex]) return;
    [self cancelProfileOperation:profileIndex];
    [self terminateProfileApp:profileIndex];

    // Remove generated helper .app bundle
    NSString *appSupport = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    NSString *profileDir = [appSupport stringByAppendingPathComponent:
        [NSString stringWithFormat:@"APP选择器/DockIcons/profile_%ld", (long)profileIndex]];
    [[NSFileManager defaultManager] removeItemAtPath:profileDir error:nil];

    // If pinned in macOS Dock persistent-apps, remove it and refresh Dock
    NSUserDefaults *dockDefaults = [[NSUserDefaults alloc] initWithSuiteName:@"com.apple.dock"];
    NSArray *persistentApps = [dockDefaults arrayForKey:@"persistent-apps"];
    if ([persistentApps isKindOfClass:[NSArray class]]) {
        NSString *needle = [NSString stringWithFormat:@"/DockIcons/profile_%ld/", (long)profileIndex];
        NSMutableArray *filtered = [NSMutableArray arrayWithCapacity:persistentApps.count];
        BOOL removedAny = NO;
        for (id entry in persistentApps) {
            BOOL matched = NO;
            if ([entry isKindOfClass:[NSDictionary class]]) {
                NSDictionary *tileData = entry[@"tile-data"];
                if ([tileData isKindOfClass:[NSDictionary class]]) {
                    NSDictionary *fileData = tileData[@"file-data"];
                    if ([fileData isKindOfClass:[NSDictionary class]]) {
                        NSString *urlStr = fileData[@"_CFURLString"];
                        if ([urlStr isKindOfClass:[NSString class]] && [urlStr rangeOfString:needle].location != NSNotFound) {
                            matched = YES;
                        }
                    }
                }
            }
            if (matched) {
                removedAny = YES;
            } else {
                [filtered addObject:entry];
            }
        }
        if (removedAny) {
            [dockDefaults setObject:filtered forKey:@"persistent-apps"];
            [dockDefaults synchronize];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                NSTask *killDock = [[NSTask alloc] init];
                killDock.executableURL = [NSURL fileURLWithPath:@"/usr/bin/killall"];
                killDock.arguments = @[@"Dock"];
                @try {
                    [killDock launchAndReturnError:nil];
                } @catch (NSException *ex) {
                }
            });
        }
    }
}

- (BOOL)forwardProfileAction:(NSString *)action profile:(NSInteger)profileIndex {
    if (self.currentProfileIndex == 0 || ![self isProfileRunning:0]) return NO;
    [[NSDistributedNotificationCenter defaultCenter] postNotificationName:kProfileActionNotification
                                                                   object:nil
                                                                 userInfo:@{@"action": action, @"profile": @(profileIndex)}
                                                       deliverImmediately:YES];
    return YES;
}

- (void)handleProfileAction:(NSNotification *)notification {
    NSNumber *profileID = notification.userInfo[@"profile"];
    NSString *action = notification.userInfo[@"action"];
    if (![profileID isKindOfClass:[NSNumber class]] || ![action isKindOfClass:[NSString class]]) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self reloadFromDisk];
        NSInteger index = profileID.integerValue;
        if (index < 1 || index >= 5) return;
        BOOL enabled = [self profileAtIndex:index].enabled;
        if (enabled && [action isEqualToString:@"launch"]) [self launchOrUpdateProfileApp:index];
        if (!enabled && [action isEqualToString:@"remove"]) [self removeAndTerminateProfileApp:index];
    });
}

- (void)cancelProfileOperation:(NSInteger)index {
    NSNumber *profileID = @(index);
    dispatch_block_t build = self.profileBuilds[profileID];
    if (build) dispatch_block_cancel(build);
    [self.profileBuilds removeObjectForKey:profileID];
    [self.profileOperations removeObjectForKey:profileID];
}

- (BOOL)profileOperation:(NSUUID *)operation isCurrentForProfile:(NSInteger)index {
    return [self.profileOperations[@(index)] isEqual:operation] && [self profileAtIndex:index].enabled;
}

- (void)finishProfileOperation:(NSUUID *)operation profile:(NSInteger)index error:(NSError *)error {
    if (![self.profileOperations[@(index)] isEqual:operation]) return;
    [self.profileOperations removeObjectForKey:@(index)];
    [self.profileBuilds removeObjectForKey:@(index)];
    if (error) NSLog(@"Failed to update APP Selector profile %ld: %@", (long)index, error.localizedDescription);
    [[NSNotificationCenter defaultCenter] postNotificationName:AppSelectorProfilesDidChangeNotification object:nil];

}

- (void)openHelperAtURL:(NSURL *)url profile:(NSInteger)index operation:(NSUUID *)operation {
    if (![self profileOperation:operation isCurrentForProfile:index]) return;
    NSWorkspaceOpenConfiguration *config = [NSWorkspaceOpenConfiguration configuration];
    config.activates = NO;
    [[NSWorkspace sharedWorkspace] openApplicationAtURL:url configuration:config completionHandler:^(NSRunningApplication *app, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![self profileAtIndex:index].enabled) [app terminate];
            [self finishProfileOperation:operation profile:index error:error];
        });
    }];
}

- (void)installHelperAtURL:(NSURL *)staged destination:(NSURL *)destination profile:(NSInteger)index
                operation:(NSUUID *)operation deadline:(NSTimeInterval)deadline {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSURL *stagingDirectory = staged.URLByDeletingLastPathComponent;
    if (![self profileOperation:operation isCurrentForProfile:index]) {
        [fm removeItemAtURL:stagingDirectory error:nil];
        return;
    }
    if ([self isProfileRunning:index]) {
        if (NSProcessInfo.processInfo.systemUptime >= deadline) {
            [fm removeItemAtURL:stagingDirectory error:nil];
            NSError *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError
                                            userInfo:@{NSLocalizedDescriptionKey: @"旧版分身尚未退出"}];
            [self finishProfileOperation:operation profile:index error:error];
            return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [self installHelperAtURL:staged destination:destination profile:index operation:operation deadline:deadline];
        });
        return;
    }

    NSError *error = nil;
    BOOL installed;
    if ([fm fileExistsAtPath:destination.path]) {
        installed = [fm replaceItemAtURL:destination withItemAtURL:staged backupItemName:nil options:0
                        resultingItemURL:nil error:&error];
    } else {
        installed = [fm moveItemAtURL:staged toURL:destination error:&error];
    }
    [fm removeItemAtURL:stagingDirectory error:nil];
    if (installed) {
        [self openHelperAtURL:destination profile:index operation:operation];
    } else {
        [self finishProfileOperation:operation profile:index error:error];
    }
}

- (void)launchOrUpdateProfileApp:(NSInteger)profileIndex {
    if (profileIndex <= 0 || profileIndex >= 5) return;
    [self setProfileEnabled:YES atIndex:profileIndex];
    if ([self forwardProfileAction:@"launch" profile:profileIndex]) return;
    [self cancelProfileOperation:profileIndex];

    NSNumber *profileID = @(profileIndex);
    NSUUID *operation = [NSUUID UUID];
    self.profileOperations[profileID] = operation;
    DockProfile *profile = [self profileAtIndex:profileIndex];
    NSDictionary *info = [self helperInfoForProfile:profile];
    NSDictionary *buildKey = [self helperBuildKeyForProfile:profile info:info];
    NSURL *directory = [self helperDirectoryForProfile:profileIndex];
    NSURL *sourceExecutable = NSBundle.mainBundle.executableURL;
    if (!buildKey || !directory || !sourceExecutable) {
        [self finishProfileOperation:operation profile:profileIndex
                              error:[NSError errorWithDomain:NSCocoaErrorDomain code:NSFileNoSuchFileError userInfo:nil]];
        return;
    }

    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSURL *> *contents = [fm contentsOfDirectoryAtURL:directory includingPropertiesForKeys:nil
                                                     options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    NSString *bundleName = [info[@"CFBundleName"] stringByAppendingPathExtension:@"app"];
    NSURL *destination = [directory URLByAppendingPathComponent:bundleName isDirectory:YES];
    // Keep the existing path so a pinned Dock icon keeps pointing to this profile.
    for (NSURL *item in contents) {
        if ([item.pathExtension.lowercaseString isEqualToString:@"app"]) {
            destination = item;
            break;
        }
    }
    if ([self helperAtURL:destination matchesBuildKey:buildKey]) {
        if ([self isProfileRunning:profileIndex]) {
            [self finishProfileOperation:operation profile:profileIndex error:nil];
        } else {
            [self openHelperAtURL:destination profile:profileIndex operation:operation];
        }
        return;
    }

    NSImage *icon = [profile resolvedDockIcon];
    // Stage beside the profile so removal and publication cannot race with the build.
    NSURL *staging = [directory.URLByDeletingLastPathComponent
        URLByAppendingPathComponent:[@".build-" stringByAppendingString:operation.UUIDString] isDirectory:YES];
    NSURL *stagedApp = [staging URLByAppendingPathComponent:destination.lastPathComponent isDirectory:YES];
    dispatch_block_t build = dispatch_block_create(0, ^{
        NSError *error = nil;
        BOOL built = [self writeHelperBundleAtURL:stagedApp info:info buildKey:buildKey icon:icon
                                sourceExecutable:sourceExecutable error:&error];
        if (!built && !error) {
            error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileWriteUnknownError
                                    userInfo:@{NSLocalizedDescriptionKey: @"无法生成或签名分身"}];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!built || ![self profileOperation:operation isCurrentForProfile:profileIndex]) {
                [fm removeItemAtURL:staging error:nil];
                [self finishProfileOperation:operation profile:profileIndex error:error];
                return;
            }
            NSError *directoryError = nil;
            if (![fm createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:&directoryError]) {
                [fm removeItemAtURL:staging error:nil];
                [self finishProfileOperation:operation profile:profileIndex error:directoryError];
                return;
            }
            [self terminateProfileApp:profileIndex];
            [self installHelperAtURL:stagedApp destination:destination profile:profileIndex operation:operation
                            deadline:NSProcessInfo.processInfo.systemUptime + 3.0];
        });
    });
    self.profileBuilds[profileID] = build;
    dispatch_async(self.profileBuildQueue, build);
}

- (void)launchAllEnabledSecondaryProfiles {
    if (self.currentProfileIndex != 0) return;
    for (NSInteger i = 1; i < 5; i++) {
        DockProfile *p = [self profileAtIndex:i];
        if (p.enabled) {
            [self launchOrUpdateProfileApp:i];
        }
    }
}

- (void)applyMainAppNameAndRelaunchIfNeeded:(NSString *)newName {
    NSString *trimmed = [newName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *targetName = trimmed.length > 0 ? trimmed : @"APP选择器";

    NSURL *mainBundleURL = nil;
    if (self.currentProfileIndex == 0) {
        mainBundleURL = [[NSBundle mainBundle] bundleURL];
    } else {
        NSRunningApplication *mainApp = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.cxx.appselector"].firstObject;
        mainBundleURL = mainApp.bundleURL ?: [[NSWorkspace sharedWorkspace] URLForApplicationWithBundleIdentifier:@"com.cxx.appselector"];
    }
    if (!mainBundleURL) return;

    NSString *plistPath = [mainBundleURL.path stringByAppendingPathComponent:@"Contents/Info.plist"];
    NSMutableDictionary *plist = [NSMutableDictionary dictionaryWithContentsOfFile:plistPath];
    if (!plist) return;

    NSString *currentDisplayName = plist[@"CFBundleDisplayName"] ?: plist[@"CFBundleName"] ?: @"";
    if ([currentDisplayName isEqualToString:targetName]) {
        return;
    }

    plist[@"CFBundleDisplayName"] = targetName;
    plist[@"CFBundleName"] = targetName;
    plist[@"LSHasLocalizedDisplayName"] = @YES;
    if (![plist writeToFile:plistPath atomically:YES]) {
        return;
    }

    NSString *bundlePath = [mainBundleURL.path copy];
    NSString *resourcesDir = [bundlePath stringByAppendingPathComponent:@"Contents/Resources"];
    NSString *escapedName = [[targetName stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"] stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""];
    NSString *stringsContent = [NSString stringWithFormat:@"\"CFBundleDisplayName\" = \"%@\";\n\"CFBundleName\" = \"%@\";\n", escapedName, escapedName];
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *lproj in @[@"zh-Hans.lproj", @"zh_CN.lproj", @"en.lproj", @"Base.lproj"]) {
        NSString *lprojDir = [resourcesDir stringByAppendingPathComponent:lproj];
        [fm createDirectoryAtPath:lprojDir withIntermediateDirectories:YES attributes:nil error:nil];
        [stringsContent writeToFile:[lprojDir stringByAppendingPathComponent:@"InfoPlist.strings"]
                         atomically:YES
                           encoding:NSUTF8StringEncoding
                              error:nil];
    }
    [fm setAttributes:@{NSFileModificationDate: [NSDate date]} ofItemAtPath:bundlePath error:nil];

    NSTask *signTask = [[NSTask alloc] init];
    signTask.executableURL = [NSURL fileURLWithPath:@"/usr/bin/codesign"];
    signTask.arguments = @[@"--force", @"--deep", @"--sign", @"-", bundlePath];
    @try {
        [signTask launchAndReturnError:nil];
        [signTask waitUntilExit];
    } @catch (NSException *ex) {
    }

    // Refresh LaunchServices cache so Dock reads updated CFBundleDisplayName / CFBundleName
    NSTask *lsTask = [[NSTask alloc] init];
    lsTask.executableURL = [NSURL fileURLWithPath:@"/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"];
    lsTask.arguments = @[@"-f", bundlePath];
    @try {
        [lsTask launchAndReturnError:nil];
        [lsTask waitUntilExit];
    } @catch (NSException *ex) {
    }

    // If main app is pinned in macOS Dock persistent-apps, update its cached file-label and refresh Dock
    NSUserDefaults *dockDefaults = [[NSUserDefaults alloc] initWithSuiteName:@"com.apple.dock"];
    NSArray *persistentApps = [dockDefaults arrayForKey:@"persistent-apps"];
    if ([persistentApps isKindOfClass:[NSArray class]]) {
        NSMutableArray *updatedApps = [NSMutableArray arrayWithCapacity:persistentApps.count];
        BOOL modifiedDock = NO;
        NSString *encodedPath = [mainBundleURL.absoluteString copy];
        for (id entry in persistentApps) {
            if ([entry isKindOfClass:[NSDictionary class]]) {
                NSMutableDictionary *mEntry = [entry mutableCopy];
                NSDictionary *tileData = entry[@"tile-data"];
                if ([tileData isKindOfClass:[NSDictionary class]]) {
                    NSDictionary *fileData = tileData[@"file-data"];
                    NSString *urlStr = [fileData isKindOfClass:[NSDictionary class]] ? fileData[@"_CFURLString"] : nil;
                    if ([urlStr isKindOfClass:[NSString class]] &&
                        ([urlStr rangeOfString:bundlePath].location != NSNotFound ||
                         (encodedPath.length > 0 && [urlStr rangeOfString:encodedPath].location != NSNotFound))) {
                        NSMutableDictionary *mTile = [tileData mutableCopy];
                        mTile[@"file-label"] = targetName;
                        mEntry[@"tile-data"] = mTile;
                        modifiedDock = YES;
                    }
                }
                [updatedApps addObject:mEntry];
            } else {
                [updatedApps addObject:entry];
            }
        }
        if (modifiedDock) {
            [dockDefaults setObject:updatedApps forKey:@"persistent-apps"];
            [dockDefaults synchronize];
            NSTask *killDock = [[NSTask alloc] init];
            killDock.executableURL = [NSURL fileURLWithPath:@"/usr/bin/killall"];
            killDock.arguments = @[@"Dock"];
            @try {
                [killDock launchAndReturnError:nil];
                [killDock waitUntilExit];
            } @catch (NSException *ex) {
            }
        }
    }

    if (self.currentProfileIndex == 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSTask *openTask = [[NSTask alloc] init];
            openTask.executableURL = [NSURL fileURLWithPath:@"/usr/bin/open"];
            openTask.arguments = @[@"-n", bundlePath];
            @try {
                [openTask launchAndReturnError:nil];
            } @catch (NSException *ex) {
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [NSApp terminate:nil];
            });
        });
    } else {
        NSArray<NSRunningApplication *> *running = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.cxx.appselector"];
        for (NSRunningApplication *app in running) {
            [app terminate];
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSTask *openTask = [[NSTask alloc] init];
            openTask.executableURL = [NSURL fileURLWithPath:@"/usr/bin/open"];
            openTask.arguments = @[@"-n", bundlePath];
            @try {
                [openTask launchAndReturnError:nil];
            } @catch (NSException *ex) {
            }
        });
    }
}

@end
