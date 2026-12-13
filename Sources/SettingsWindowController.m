#import "SettingsWindowController.h"
#import "AppModels.h"
#import "DockHoverMonitor.h"
#import "RadialMenuPanel.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static const CGFloat kSettingsWidth = 540;
static const CGFloat kSettingsHeight = 802;

static NSPasteboardType const kProfileReorderPasteboardType = @"com.cxx.appselector.profileIndex";
static NSPasteboardType const kSlotReorderPasteboardType = @"com.cxx.appselector.slotIndex";

@interface DoubleClickResetSlider : NSSlider
@property (nonatomic, copy, nullable) void (^onDoubleClick)(void);
@end

@implementation DoubleClickResetSlider
- (void)mouseDown:(NSEvent *)event {
    if (event.clickCount == 2 && self.onDoubleClick) {
        self.onDoubleClick();
        return;
    }
    [super mouseDown:event];
}
@end

@interface ProfileTabButtonView : NSView <NSDraggingSource>
@property (nonatomic, assign) NSInteger profileIndex;
@property (nonatomic, strong) NSImageView *iconView;
@property (nonatomic, copy) NSArray<NSString *> *iconSettings;
@property (nonatomic, strong) NSTextField *titleLabel;
@property (nonatomic, strong) NSView *runningDot;
@property (nonatomic, assign) NSPoint dragStartPoint;
@property (nonatomic, assign) BOOL isSelected;
@property (nonatomic, assign) BOOL isDragTarget;
@property (nonatomic, copy, nullable) void (^onSelect)(NSInteger index);
@property (nonatomic, copy, nullable) void (^onSwapProfiles)(NSInteger fromIdx, NSInteger toIdx);
@end

@implementation ProfileTabButtonView

- (instancetype)initWithFrame:(NSRect)frameRect index:(NSInteger)index {
    self = [super initWithFrame:frameRect];
    if (self) {
        _profileIndex = index;
        self.wantsLayer = YES;
        self.layer.cornerRadius = 10.0;
        self.layer.borderWidth = 1.0;
        [self registerForDraggedTypes:@[kProfileReorderPasteboardType]];

        _iconView = [[NSImageView alloc] initWithFrame:NSMakeRect(8, 7, 20, 20)];
        _iconView.imageScaling = NSImageScaleProportionallyUpOrDown;
        _iconView.wantsLayer = YES;
        _iconView.layer.cornerRadius = 4.5;
        _iconView.layer.masksToBounds = YES;
        [self addSubview:_iconView];

        _titleLabel = [NSTextField labelWithString:@""];
        _titleLabel.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.frame = NSMakeRect(32, 9, frameRect.size.width - 44, 16);
        [self addSubview:_titleLabel];

        _runningDot = [[NSView alloc] initWithFrame:NSMakeRect(frameRect.size.width - 10, 14, 5, 5)];
        _runningDot.wantsLayer = YES;
        _runningDot.layer.cornerRadius = 2.5;
        [self addSubview:_runningDot];
    }
    return self;
}

- (void)applyProfile:(DockProfile *)profile selected:(BOOL)selected running:(BOOL)running {
    self.isSelected = selected;
    NSArray *iconSettings = @[profile.iconPresetId ?: @"", profile.customIconPath ?: @"", profile.customColorHex ?: @""];
    if (![self.iconSettings isEqualToArray:iconSettings]) {
        self.iconView.image = [profile resolvedDockIcon];
        self.iconSettings = iconSettings;
    }
    self.titleLabel.stringValue = profile.customName.length > 0 ? profile.customName : [NSString stringWithFormat:@"图标 %ld", (long)(profile.profileIndex + 1)];
    self.iconView.alphaValue = (profile.enabled || selected) ? 1.0 : 0.45;
    self.titleLabel.textColor = selected ? [NSColor labelColor] : (profile.enabled ? [NSColor labelColor] : [NSColor secondaryLabelColor]);

    self.runningDot.hidden = !running;
    self.runningDot.layer.backgroundColor = [NSColor systemGreenColor].CGColor;
    [self refreshBorder];
}

- (void)refreshBorder {
    if (self.isDragTarget) {
        self.layer.backgroundColor = [[NSColor controlAccentColor] colorWithAlphaComponent:0.24].CGColor;
        self.layer.borderColor = [NSColor controlAccentColor].CGColor;
        self.layer.borderWidth = 1.8;
    } else if (self.isSelected) {
        self.layer.backgroundColor = [[NSColor controlAccentColor] colorWithAlphaComponent:0.18].CGColor;
        self.layer.borderColor = [NSColor controlAccentColor].CGColor;
        self.layer.borderWidth = 1.4;
    } else {
        self.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.08].CGColor;
        self.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.20].CGColor;
        self.layer.borderWidth = 0.8;
    }
}

- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    return (context == NSDraggingContextWithinApplication) ? NSDragOperationMove : NSDragOperationNone;
}

- (void)mouseDown:(NSEvent *)event {
    self.dragStartPoint = [self convertPoint:event.locationInWindow fromView:nil];
}

- (void)mouseDragged:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    if (hypot(pt.x - self.dragStartPoint.x, pt.y - self.dragStartPoint.y) < 5.0) {
        return;
    }
    NSPasteboardItem *pbItem = [[NSPasteboardItem alloc] init];
    [pbItem setString:[NSString stringWithFormat:@"%ld", (long)self.profileIndex] forType:kProfileReorderPasteboardType];
    NSDraggingItem *dragItem = [[NSDraggingItem alloc] initWithPasteboardWriter:pbItem];
    NSImage *snapshot = [[NSImage alloc] initWithData:[self dataWithPDFInsideRect:self.bounds]];
    [dragItem setDraggingFrame:self.bounds contents:snapshot];
    [self beginDraggingSessionWithItems:@[dragItem] event:event source:self];
}

- (void)mouseUp:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    if (NSPointInRect(pt, self.bounds) && self.onSelect) {
        self.onSelect(self.profileIndex);
    }
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    NSString *val = [sender.draggingPasteboard stringForType:kProfileReorderPasteboardType];
    if (val && [val integerValue] != self.profileIndex) {
        self.isDragTarget = YES;
        [self refreshBorder];
        return NSDragOperationMove;
    }
    return NSDragOperationNone;
}

- (void)draggingExited:(id<NSDraggingInfo>)sender {
    self.isDragTarget = NO;
    [self refreshBorder];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    self.isDragTarget = NO;
    [self refreshBorder];
    NSString *val = [sender.draggingPasteboard stringForType:kProfileReorderPasteboardType];
    if (val) {
        NSInteger fromIdx = [val integerValue];
        if (fromIdx != self.profileIndex && self.onSwapProfiles) {
            self.onSwapProfiles(fromIdx, self.profileIndex);
            return YES;
        }
    }
    return NO;
}

@end

@interface PresetIconButtonView : NSView
@property (nonatomic, copy) NSString *presetId;
@property (nonatomic, strong) DockIconPreset *preset;
@property (nonatomic, copy, nullable) NSString *renderedColorHex;
@property (nonatomic, strong) NSImageView *imageView;
@property (nonatomic, copy, nullable) void (^onTap)(NSString *presetId);
- (void)updateWithColorHex:(nullable NSString *)colorHex;
@end

@implementation PresetIconButtonView

- (instancetype)initWithFrame:(NSRect)frameRect preset:(DockIconPreset *)preset {
    self = [super initWithFrame:frameRect];
    if (self) {
        _preset = preset;
        _presetId = [preset.presetId copy];
        self.wantsLayer = YES;
        self.layer.cornerRadius = 8.0;
        self.layer.borderWidth = 1.5;
        self.toolTip = preset.title;

        _imageView = [[NSImageView alloc] initWithFrame:NSMakeRect(3, 3, frameRect.size.width - 6, frameRect.size.height - 6)];
        _imageView.imageScaling = NSImageScaleProportionallyUpOrDown;
        _imageView.image = [AppSettingsStore renderPresetIcon:preset customColorHex:nil size:64.0];
        [self addSubview:_imageView];
    }
    return self;
}

- (void)updateWithColorHex:(nullable NSString *)colorHex {
    if ((self.renderedColorHex == colorHex) || [self.renderedColorHex isEqualToString:colorHex]) return;
    self.renderedColorHex = colorHex;
    self.imageView.image = [AppSettingsStore renderPresetIcon:self.preset customColorHex:colorHex size:64.0];
}

- (void)setSelected:(BOOL)selected {
    if (selected) {
        self.layer.borderColor = [NSColor controlAccentColor].CGColor;
        self.layer.backgroundColor = [[NSColor controlAccentColor] colorWithAlphaComponent:0.16].CGColor;
    } else {
        self.layer.borderColor = [NSColor clearColor].CGColor;
        self.layer.backgroundColor = [NSColor clearColor].CGColor;
    }
}

- (void)mouseUp:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    if (NSPointInRect(pt, self.bounds) && self.onTap) {
        self.onTap(self.presetId);
    }
}

@end

@interface ColorSwatchButtonView : NSView
@property (nonatomic, copy, nullable) NSString *colorHex;
@property (nonatomic, strong, nullable) NSColor *swatchColor;
@property (nonatomic, assign) BOOL isSelected;
@property (nonatomic, copy, nullable) void (^onTap)(NSString * _Nullable colorHex);
@end

@implementation ColorSwatchButtonView

- (instancetype)initWithFrame:(NSRect)frameRect colorHex:(nullable NSString *)colorHex color:(nullable NSColor *)color title:(NSString *)title {
    self = [super initWithFrame:frameRect];
    if (self) {
        _colorHex = [colorHex copy];
        _swatchColor = color;
        self.toolTip = title;
    }
    return self;
}

- (void)setSelected:(BOOL)selected {
    if (_isSelected != selected) {
        _isSelected = selected;
        [self setNeedsDisplay:YES];
    }
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    NSRect outer = NSInsetRect(self.bounds, 1.5, 1.5);
    if (self.isSelected) {
        NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:outer];
        [[NSColor controlAccentColor] setStroke];
        ring.lineWidth = 1.8;
        [ring stroke];
    }

    NSRect circleRect = NSInsetRect(self.bounds, 3.5, 3.5);
    NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:circleRect];
    if (self.swatchColor) {
        [self.swatchColor setFill];
        [circle fill];
        [[NSColor colorWithWhite:0.5 alpha:0.35] setStroke];
        circle.lineWidth = 0.8;
        [circle stroke];
    } else {
        NSGradient *g = [[NSGradient alloc] initWithColors:@[
            [NSColor colorWithCalibratedRed:0.30 green:0.64 blue:0.98 alpha:1.0],
            [NSColor colorWithCalibratedRed:0.96 green:0.97 blue:0.99 alpha:1.0],
            [NSColor colorWithCalibratedRed:0.96 green:0.46 blue:0.36 alpha:1.0]
        ]];
        [g drawInBezierPath:circle angle:45.0];
        [[NSColor colorWithWhite:0.45 alpha:0.45] setStroke];
        circle.lineWidth = 0.9;
        [circle stroke];
    }
}

- (void)mouseUp:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    if (NSPointInRect(pt, self.bounds) && self.onTap) {
        self.onTap(self.colorHex);
    }
}

@end

@interface SlotPositionBadgeView : NSView
@property (nonatomic, assign) NSInteger activeIndex;
@end

@implementation SlotPositionBadgeView

- (instancetype)initWithFrame:(NSRect)frameRect activeIndex:(NSInteger)activeIndex {
    self = [super initWithFrame:frameRect];
    if (self) {
        _activeIndex = activeIndex;
    }
    return self;
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat cx = w / 2.0;
    CGFloat cy = h / 2.0;
    CGFloat ringRadius = MIN(w, h) * 0.34;

    NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx - ringRadius, cy - ringRadius, ringRadius * 2.0, ringRadius * 2.0)];
    [[[NSColor secondaryLabelColor] colorWithAlphaComponent:0.28] setStroke];
    ring.lineWidth = 1.1;
    [ring stroke];

    for (NSInteger i = 0; i < 5; i++) {
        double angleRad = (90.0 - (double)i * 72.0) * M_PI / 180.0;
        CGFloat dx = cx + cos(angleRad) * ringRadius;
        CGFloat dy = cy + sin(angleRad) * ringRadius;
        BOOL isActive = (i == self.activeIndex);
        CGFloat dotR = isActive ? 3.5 : 1.9;
        NSRect dotRect = NSMakeRect(dx - dotR, dy - dotR, dotR * 2.0, dotR * 2.0);
        NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:dotRect];
        if (isActive) {
            [[NSColor controlAccentColor] setFill];
            [dot fill];
        } else {
            [[[NSColor secondaryLabelColor] colorWithAlphaComponent:0.42] setFill];
            [dot fill];
        }
    }
}

@end

@interface SlotDropRowView : NSView <NSDraggingSource>
@property (nonatomic, assign) NSInteger slotIndex;
@property (nonatomic, copy, nullable) void (^onDropAppURL)(NSInteger index, NSURL *url);
@property (nonatomic, copy, nullable) void (^onSwapSlots)(NSInteger fromIdx, NSInteger toIdx);
@property (nonatomic, strong) SlotPositionBadgeView *posBadgeView;
@property (nonatomic, strong) NSImageView *iconView;
@property (nonatomic, strong) NSTextField *nameLabel;
@property (nonatomic, strong) NSButton *chooseButton;
@property (nonatomic, strong) NSButton *clearButton;
@property (nonatomic, strong) NSButton *autoQuitButton;
@property (nonatomic, assign) BOOL isDragHighlighted;
@property (nonatomic, assign) NSPoint dragStartPoint;
@end

@implementation SlotDropRowView

- (instancetype)initWithFrame:(NSRect)frameRect index:(NSInteger)index {
    self = [super initWithFrame:frameRect];
    if (self) {
        _slotIndex = index;
        self.wantsLayer = YES;
        self.layer.cornerRadius = 12.0;
        self.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.10].CGColor;
        self.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.22].CGColor;
        self.layer.borderWidth = 0.8;
        [self registerForDraggedTypes:@[kSlotReorderPasteboardType, NSPasteboardTypeFileURL]];

        CGFloat h = frameRect.size.height;
        _posBadgeView = [[SlotPositionBadgeView alloc] initWithFrame:NSMakeRect(12, (h - 28) / 2.0, 28, 28) activeIndex:index];
        [self addSubview:_posBadgeView];

        _iconView = [[NSImageView alloc] initWithFrame:NSMakeRect(48, (h - 30) / 2.0, 30, 30)];
        _iconView.imageScaling = NSImageScaleProportionallyUpOrDown;
        _iconView.wantsLayer = YES;
        _iconView.layer.cornerRadius = 7.0;
        _iconView.layer.masksToBounds = YES;
        [self addSubview:_iconView];

        _nameLabel = [NSTextField labelWithString:@"未设置"];
        _nameLabel.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
        _nameLabel.textColor = [NSColor labelColor];
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _nameLabel.frame = NSMakeRect(88, (h - 18) / 2.0, frameRect.size.width - 302, 18);
        [self addSubview:_nameLabel];

        _autoQuitButton = [NSButton checkboxWithTitle:@"自动退出" target:nil action:nil];
        _autoQuitButton.font = [NSFont systemFontOfSize:11];
        _autoQuitButton.toolTip = @"通过圆盘打开此 App 后，关闭全部窗口时自动退出";
        _autoQuitButton.frame = NSMakeRect(frameRect.size.width - 207, (h - 20) / 2.0, 61, 20);
        [self addSubview:_autoQuitButton];

        _clearButton = [NSButton buttonWithTitle:@"清空" target:nil action:nil];
        _clearButton.bezelStyle = NSBezelStyleRounded;
        _clearButton.controlSize = NSControlSizeSmall;
        _clearButton.frame = NSMakeRect(frameRect.size.width - 146, (h - 24) / 2.0, 52, 24);
        [self addSubview:_clearButton];

        _chooseButton = [NSButton buttonWithTitle:@"选择 App" target:nil action:nil];
        _chooseButton.bezelStyle = NSBezelStyleRounded;
        _chooseButton.controlSize = NSControlSizeSmall;
        _chooseButton.frame = NSMakeRect(frameRect.size.width - 88, (h - 24) / 2.0, 76, 24);
        [self addSubview:_chooseButton];
    }
    return self;
}

- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    return (context == NSDraggingContextWithinApplication) ? NSDragOperationMove : NSDragOperationNone;
}

- (void)mouseDown:(NSEvent *)event {
    self.dragStartPoint = [self convertPoint:event.locationInWindow fromView:nil];
}

- (void)mouseDragged:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    if (hypot(pt.x - self.dragStartPoint.x, pt.y - self.dragStartPoint.y) < 5.0) {
        return;
    }
    NSPasteboardItem *pbItem = [[NSPasteboardItem alloc] init];
    [pbItem setString:[NSString stringWithFormat:@"%ld", (long)self.slotIndex] forType:kSlotReorderPasteboardType];
    NSDraggingItem *dragItem = [[NSDraggingItem alloc] initWithPasteboardWriter:pbItem];
    NSImage *snapshot = [[NSImage alloc] initWithData:[self dataWithPDFInsideRect:self.bounds]];
    [dragItem setDraggingFrame:self.bounds contents:snapshot];
    [self beginDraggingSessionWithItems:@[dragItem] event:event source:self];
}

- (void)applySlot:(AppSlot *)slot highlighted:(BOOL)highlighted {
    NSImage *icon = [slot icon];
    self.autoQuitButton.hidden = !icon;
    self.autoQuitButton.state = slot.autoQuitOnClose ? NSControlStateValueOn : NSControlStateValueOff;
    if (icon) {
        self.iconView.image = icon;
        self.iconView.contentTintColor = nil;
        self.iconView.layer.masksToBounds = YES;
        self.nameLabel.stringValue = [slot resolvedName];
        self.nameLabel.textColor = [NSColor labelColor];
        self.clearButton.hidden = NO;
    } else {
        if (@available(macOS 11.0, *)) {
            self.iconView.image = [NSImage imageWithSystemSymbolName:@"app.dashed" accessibilityDescription:@"未设置"];
            self.iconView.contentTintColor = [NSColor secondaryLabelColor];
        }
        self.iconView.layer.masksToBounds = NO;
        self.nameLabel.stringValue = @"未设置（选择或拖入 .app，可拖拽排序）";
        self.nameLabel.textColor = [NSColor secondaryLabelColor];
        self.clearButton.hidden = YES;
    }

    if (self.isDragHighlighted) {
        self.layer.backgroundColor = [[NSColor controlAccentColor] colorWithAlphaComponent:0.16].CGColor;
        self.layer.borderColor = [NSColor controlAccentColor].CGColor;
        self.layer.borderWidth = 1.5;
    } else if (highlighted) {
        self.layer.backgroundColor = [[NSColor controlAccentColor] colorWithAlphaComponent:0.10].CGColor;
        self.layer.borderColor = [[NSColor controlAccentColor] colorWithAlphaComponent:0.55].CGColor;
        self.layer.borderWidth = 1.0;
    } else {
        self.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.10].CGColor;
        self.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.22].CGColor;
        self.layer.borderWidth = 0.8;
    }
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    NSString *slotVal = [sender.draggingPasteboard stringForType:kSlotReorderPasteboardType];
    if (slotVal && [slotVal integerValue] != self.slotIndex) {
        self.isDragHighlighted = YES;
        self.layer.backgroundColor = [[NSColor controlAccentColor] colorWithAlphaComponent:0.16].CGColor;
        self.layer.borderColor = [NSColor controlAccentColor].CGColor;
        self.layer.borderWidth = 1.5;
        return NSDragOperationMove;
    }

    NSURL *url = [self extractAppURLFromPasteboard:sender.draggingPasteboard];
    if (url) {
        self.isDragHighlighted = YES;
        self.layer.backgroundColor = [[NSColor controlAccentColor] colorWithAlphaComponent:0.16].CGColor;
        self.layer.borderColor = [NSColor controlAccentColor].CGColor;
        self.layer.borderWidth = 1.5;
        return NSDragOperationCopy;
    }
    return NSDragOperationNone;
}

- (void)draggingExited:(id<NSDraggingInfo>)sender {
    self.isDragHighlighted = NO;
    self.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.10].CGColor;
    self.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.22].CGColor;
    self.layer.borderWidth = 0.8;
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    self.isDragHighlighted = NO;
    self.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.10].CGColor;
    self.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.22].CGColor;
    self.layer.borderWidth = 0.8;

    NSString *slotVal = [sender.draggingPasteboard stringForType:kSlotReorderPasteboardType];
    if (slotVal) {
        NSInteger fromIdx = [slotVal integerValue];
        if (fromIdx != self.slotIndex && self.onSwapSlots) {
            self.onSwapSlots(fromIdx, self.slotIndex);
            return YES;
        }
        return NO;
    }

    NSURL *url = [self extractAppURLFromPasteboard:sender.draggingPasteboard];
    if (url && self.onDropAppURL) {
        self.onDropAppURL(self.slotIndex, url);
        return YES;
    }
    return NO;
}

- (nullable NSURL *)extractAppURLFromPasteboard:(NSPasteboard *)pb {
    NSArray<NSURL *> *urls = [pb readObjectsForClasses:@[[NSURL class]]
                                               options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
    NSURL *first = urls.firstObject;
    if (first && [[first.pathExtension lowercaseString] isEqualToString:@"app"]) {
        return first;
    }
    return nil;
}

@end

@interface SettingsWindowController () <NSWindowDelegate, NSTextFieldDelegate>
@property (nonatomic, assign) NSInteger selectedProfileIndex;
@property (nonatomic, copy) NSString *draftName;
@property (nonatomic, copy) NSString *draftPresetId;
@property (nonatomic, copy, nullable) NSString *draftCustomIconPath;
@property (nonatomic, copy, nullable) NSString *draftColorHex;
@property (nonatomic, strong) NSMutableArray<ProfileTabButtonView *> *profileTabs;
@property (nonatomic, strong) NSTextField *profileNameField;
@property (nonatomic, strong) NSButton *profileLaunchButton;
@property (nonatomic, strong) NSButton *profileStopButton;
@property (nonatomic, strong) NSMutableArray<PresetIconButtonView *> *presetButtons;
@property (nonatomic, strong) NSMutableArray<ColorSwatchButtonView *> *colorSwatchButtons;
@property (nonatomic, strong) NSColorWell *colorWell;
@property (nonatomic, strong) NSButton *customIconButton;

@property (nonatomic, strong) NSMutableArray<SlotDropRowView *> *rowViews;
@property (nonatomic, strong) DoubleClickResetSlider *ringSizeSlider;
@property (nonatomic, strong) NSTextField *ringSizeValueLabel;
@property (nonatomic, strong) DoubleClickResetSlider *iconSizeSlider;
@property (nonatomic, strong) NSTextField *iconSizeValueLabel;
@property (nonatomic, strong) NSTextField *defaultHintLabel;

@property (nonatomic, strong) NSButton *hoverToggle;
@property (nonatomic, strong) NSButton *autoQuitToggle;
@property (nonatomic, strong) NSView *statusDot;
@property (nonatomic, strong) NSTextField *permissionLabel;
@property (nonatomic, strong) NSButton *grantButton;
@property (nonatomic, strong) NSButton *refreshButton;
@property (nonatomic, strong) NSTextField *delayLabel;
@property (nonatomic, strong) NSSlider *delaySlider;
@property (nonatomic, assign) NSInteger highlightSlot;
@property (nonatomic, strong) NSScrollView *scrollView;
@property (nonatomic) BOOL refreshScheduled;
@end

@implementation SettingsWindowController

+ (instancetype)sharedController {
    static SettingsWindowController *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[SettingsWindowController alloc] init];
    });
    return instance;
}

- (instancetype)init {
    NSWindow *win = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, kSettingsWidth, kSettingsHeight)
                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable
                    backing:NSBackingStoreBuffered
                      defer:NO];
    win.title = @"APP选择器 设置";
    win.releasedWhenClosed = NO;

    self = [super initWithWindow:win];
    if (self) {
        win.delegate = self;
        _highlightSlot = -1;
        _selectedProfileIndex = [AppSettingsStore sharedStore].currentProfileIndex;
        _profileTabs = [NSMutableArray arrayWithCapacity:5];
        _presetButtons = [NSMutableArray arrayWithCapacity:14];
        _colorSwatchButtons = [NSMutableArray arrayWithCapacity:8];
        _rowViews = [NSMutableArray arrayWithCapacity:5];
        [self loadDraftFromSelectedProfile];
        [self buildUI];

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(scheduleRefresh)
                                                     name:AppSelectorSlotsDidChangeNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(scheduleRefresh)
                                                     name:AppSelectorProfilesDidChangeNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(scheduleRefresh)
                                                     name:AppSelectorSettingsDidChangeNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshSizingControls)
                                                     name:AppSelectorLayoutDidChangeNotification object:nil];
        NSNotificationCenter *workspace = [NSWorkspace sharedWorkspace].notificationCenter;
        [workspace addObserver:self selector:@selector(handleProfileRunStateChange:)
                          name:NSWorkspaceDidLaunchApplicationNotification object:nil];
        [workspace addObserver:self selector:@selector(handleProfileRunStateChange:)
                          name:NSWorkspaceDidTerminateApplicationNotification object:nil];
    }
    return self;
}

- (void)loadDraftFromSelectedProfile {
    DockProfile *p = [[AppSettingsStore sharedStore] profileAtIndex:self.selectedProfileIndex];
    self.draftName = p.customName ?: @"";
    self.draftPresetId = p.iconPresetId ?: @"default";
    self.draftCustomIconPath = p.customIconPath;
    self.draftColorHex = p.customColorHex;
}

- (void)showWithHighlightSlot:(NSInteger)slotIndex {
    [self.window makeFirstResponder:nil];
    self.highlightSlot = slotIndex;
    self.selectedProfileIndex = [AppSettingsStore sharedStore].currentProfileIndex;
    [self loadDraftFromSelectedProfile];
    [RadialPanelController sharedController].isSettingsOpen = YES;
    [self refreshUI];
    NSScreen *screen = self.window.visible ? self.window.screen : nil;
    for (NSScreen *candidate in NSScreen.screens) {
        if (!screen && NSPointInRect(NSEvent.mouseLocation, candidate.frame)) screen = candidate;
    }
    screen = screen ?: NSScreen.mainScreen;
    NSRect available = screen.visibleFrame;
    if (!NSIsEmptyRect(available)) {
        NSRect ideal = [self.window frameRectForContentRect:NSMakeRect(0, 0, kSettingsWidth, kSettingsHeight)];
        ideal.size.height = MIN(ideal.size.height, MAX(1.0, NSHeight(available) - 16.0));
        ideal.origin = NSMakePoint(NSMidX(available) - NSWidth(ideal) / 2.0, NSMidY(available) - NSHeight(ideal) / 2.0);
        [self.window setFrame:ideal display:NO];
    }
    [self scrollToHighlightedSlot];
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

- (void)windowWillClose:(NSNotification *)notification {
    [[AppSettingsStore sharedStore] flushSliderSettings];
    [RadialPanelController sharedController].isSettingsOpen = NO;
    [[RadialPanelController sharedController] hide];
}

- (void)scrollToHighlightedSlot {
    NSClipView *clip = self.scrollView.contentView;
    [clip scrollToPoint:NSMakePoint(0, MAX(0, kSettingsHeight - NSHeight(clip.bounds)))];
    [self.scrollView reflectScrolledClipView:clip];
    if (self.highlightSlot >= 0 && self.highlightSlot < self.rowViews.count) {
        SlotDropRowView *row = self.rowViews[self.highlightSlot];
        [row.superview scrollRectToVisible:row.frame];
    }
}

- (void)buildUI {
    NSView *content = self.window.contentView;
    CGFloat w = kSettingsWidth;

    NSVisualEffectView *background = [[NSVisualEffectView alloc] initWithFrame:content.bounds];
    background.material = NSVisualEffectMaterialSidebar;
    background.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    background.state = NSVisualEffectStateActive;
    background.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [content addSubview:background];

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:background.bounds];
    scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    scroll.drawsBackground = NO;
    scroll.hasVerticalScroller = YES;
    scroll.scrollerStyle = NSScrollerStyleOverlay;
    scroll.autohidesScrollers = YES;
    [background addSubview:scroll];
    self.scrollView = scroll;

    NSView *glassBg = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, w, kSettingsHeight)];
    scroll.documentView = glassBg;

    __weak typeof(self) weakSelf = self;

    // Top 5 Dock Icon Tabs (y=730..764) - supports drag reordering
    CGFloat tabGap = 8.0;
    CGFloat tabW = floor((w - 40.0 - tabGap * 4.0) / 5.0);
    for (NSInteger i = 0; i < 5; i++) {
        NSRect tabFrame = NSMakeRect(20 + i * (tabW + tabGap), 730, tabW, 34);
        ProfileTabButtonView *tab = [[ProfileTabButtonView alloc] initWithFrame:tabFrame index:i];
        tab.onSelect = ^(NSInteger idx) {
            [weakSelf.window makeFirstResponder:nil];
            weakSelf.selectedProfileIndex = [AppSettingsStore sharedStore].profileTabOrder[idx].integerValue;
            weakSelf.highlightSlot = -1;
            [weakSelf loadDraftFromSelectedProfile];
            [weakSelf refreshUI];
        };
        tab.onSwapProfiles = ^(NSInteger fromIdx, NSInteger toIdx) {
            [weakSelf.window makeFirstResponder:nil];
            [[AppSettingsStore sharedStore] swapProfileTabAtPosition:fromIdx withPosition:toIdx];
            [weakSelf refreshUI];
        };
        [glassBg addSubview:tab];
        [self.profileTabs addObject:tab];
    }

    // Selected Dock Icon Config Card (y=590..720, h=130)
    NSView *dockCard = [[NSView alloc] initWithFrame:NSMakeRect(20, 590, w - 40, 130)];
    dockCard.wantsLayer = YES;
    dockCard.layer.cornerRadius = 12.0;
    dockCard.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.10].CGColor;
    dockCard.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.22].CGColor;
    dockCard.layer.borderWidth = 0.8;
    [glassBg addSubview:dockCard];

    NSTextField *nameTitle = [NSTextField labelWithString:@"图标名称"];
    nameTitle.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    nameTitle.frame = NSMakeRect(12, 94, 58, 18);
    [dockCard addSubview:nameTitle];

    self.profileNameField = [[NSTextField alloc] initWithFrame:NSMakeRect(74, 92, 222, 22)];
    self.profileNameField.font = [NSFont systemFontOfSize:12.5];
    self.profileNameField.delegate = self;
    self.profileNameField.placeholderString = @"输入自定义名称";
    [dockCard addSubview:self.profileNameField];

    self.profileLaunchButton = [NSButton buttonWithTitle:@"确定" target:self action:@selector(handleLaunchOrApplyProfile:)];
    self.profileLaunchButton.bezelStyle = NSBezelStyleRounded;
    self.profileLaunchButton.controlSize = NSControlSizeSmall;
    self.profileLaunchButton.frame = NSMakeRect(w - 40 - 172, 91, 92, 24);
    [dockCard addSubview:self.profileLaunchButton];

    self.profileStopButton = [NSButton buttonWithTitle:@"关闭图标" target:self action:@selector(handleStopProfile:)];
    self.profileStopButton.bezelStyle = NSBezelStyleRounded;
    self.profileStopButton.controlSize = NSControlSizeSmall;
    self.profileStopButton.frame = NSMakeRect(w - 40 - 76, 91, 66, 24);
    [dockCard addSubview:self.profileStopButton];

    // 14 Preset Icons in 2 rows of 7 + Color Swatches + Custom Icon Button
    NSArray<DockIconPreset *> *presets = [AppSettingsStore availableIconPresets];
    for (NSInteger i = 0; i < presets.count; i++) {
        NSInteger row = i / 7;
        NSInteger col = i % 7;
        CGFloat px = 12 + col * 38;
        CGFloat py = (row == 0) ? 50 : 12;
        NSRect pFrame = NSMakeRect(px, py, 34, 34);
        PresetIconButtonView *btn = [[PresetIconButtonView alloc] initWithFrame:pFrame preset:presets[i]];
        btn.onTap = ^(NSString *presetId) {
            [weakSelf.window makeFirstResponder:nil];
            weakSelf.draftPresetId = presetId;
            weakSelf.draftCustomIconPath = nil;
            weakSelf.draftColorHex = nil;
            [weakSelf refreshUI];
        };
        [dockCard addSubview:btn];
        [self.presetButtons addObject:btn];
    }

    NSTextField *colorTitle = [NSTextField labelWithString:@"图标配色"];
    colorTitle.font = [NSFont systemFontOfSize:10.5 weight:NSFontWeightMedium];
    colorTitle.textColor = [NSColor secondaryLabelColor];
    colorTitle.frame = NSMakeRect(284, 72, 60, 14);
    [dockCard addSubview:colorTitle];

    NSArray<NSArray *> *swatchSpecs = @[
        @[[NSNull null], [NSNull null], @"原色（恢复预设风格）"],
        @[@"#0A84FF", [NSColor colorWithCalibratedRed:0.04 green:0.52 blue:1.00 alpha:1.0], @"系统蓝"],
        @[@"#7D4DFF", [NSColor colorWithCalibratedRed:0.49 green:0.30 blue:1.00 alpha:1.0], @"极光紫"],
        @[@"#FF453A", [NSColor colorWithCalibratedRed:1.00 green:0.27 blue:0.23 alpha:1.0], @"珊瑚红"],
        @[@"#FF9F0A", [NSColor colorWithCalibratedRed:1.00 green:0.62 blue:0.04 alpha:1.0], @"琥珀橙"],
        @[@"#30D158", [NSColor colorWithCalibratedRed:0.19 green:0.82 blue:0.35 alpha:1.0], @"信息绿"],
        @[@"#6E7582", [NSColor colorWithCalibratedRed:0.43 green:0.46 blue:0.51 alpha:1.0], @"钛金属灰"],
        @[@"#F5F7FA", [NSColor colorWithCalibratedRed:0.96 green:0.97 blue:0.98 alpha:1.0], @"陶瓷白"]
    ];
    for (NSInteger i = 0; i < swatchSpecs.count; i++) {
        NSArray *sp = swatchSpecs[i];
        NSString *hex = [sp[0] isKindOfClass:[NSString class]] ? sp[0] : nil;
        NSColor *col = [sp[1] isKindOfClass:[NSColor class]] ? sp[1] : nil;
        NSString *title = sp[2];
        NSRect sFrame = NSMakeRect(284 + i * 20, 50, 18, 18);
        ColorSwatchButtonView *swatch = [[ColorSwatchButtonView alloc] initWithFrame:sFrame colorHex:hex color:col title:title];
        swatch.onTap = ^(NSString * _Nullable chosenHex) {
            [weakSelf.window makeFirstResponder:nil];
            if ([weakSelf.draftPresetId isEqualToString:@"custom"]) {
                weakSelf.draftPresetId = @"default";
                weakSelf.draftCustomIconPath = nil;
            }
            weakSelf.draftColorHex = chosenHex;
            [weakSelf refreshUI];
        };
        [dockCard addSubview:swatch];
        [self.colorSwatchButtons addObject:swatch];
    }

    self.colorWell = [[NSColorWell alloc] initWithFrame:NSMakeRect(450, 48, 38, 22)];
    self.colorWell.target = self;
    self.colorWell.action = @selector(handleColorWellChanged:);
    self.colorWell.toolTip = @"自定义任意颜色";
    if (@available(macOS 13.0, *)) {
        self.colorWell.colorWellStyle = NSColorWellStyleMinimal;
    }
    [dockCard addSubview:self.colorWell];

    self.customIconButton = [NSButton buttonWithTitle:@"自定义图标..." target:self action:@selector(handleChooseCustomIcon:)];
    self.customIconButton.bezelStyle = NSBezelStyleRounded;
    self.customIconButton.controlSize = NSControlSizeSmall;
    self.customIconButton.frame = NSMakeRect(284, 14, 92, 24);
    [dockCard addSubview:self.customIconButton];

    NSTextField *dragHint = [NSTextField labelWithString:@"拖拽图标或格子排序"];
    dragHint.font = [NSFont systemFontOfSize:10.5];
    dragHint.textColor = [NSColor secondaryLabelColor];
    dragHint.alignment = NSTextAlignmentRight;
    dragHint.frame = NSMakeRect(380, 18, 108, 16);
    [dockCard addSubview:dragHint];

    // 5 App Slots in order: 正上(0), 左上(4), 右上(1), 左下(3), 右下(2) (y=318..578)
    NSInteger displayOrder[5] = {0, 4, 1, 3, 2};
    CGFloat topY = 530;
    for (NSInteger rowIdx = 0; rowIdx < 5; rowIdx++) {
        NSInteger slotIdx = displayOrder[rowIdx];
        NSRect rowFrame = NSMakeRect(20, topY - rowIdx * 53, w - 40, 48);
        SlotDropRowView *row = [[SlotDropRowView alloc] initWithFrame:rowFrame index:slotIdx];
        row.chooseButton.tag = slotIdx;
        row.chooseButton.target = self;
        row.chooseButton.action = @selector(handleChooseApp:);

        row.clearButton.tag = slotIdx;
        row.autoQuitButton.target = self;
        row.autoQuitButton.action = @selector(handleSlotAutoQuitToggle:);
        row.autoQuitButton.tag = row.slotIndex;
        row.clearButton.target = self;
        row.clearButton.action = @selector(handleClearSlot:);

        row.onDropAppURL = ^(NSInteger idx, NSURL *url) {
            [[AppSettingsStore sharedStore] setAppAtIndex:idx withURL:url forProfile:weakSelf.selectedProfileIndex];
            weakSelf.highlightSlot = -1;
            [weakSelf refreshUI];
        };
        row.onSwapSlots = ^(NSInteger fromIdx, NSInteger toIdx) {
            [[AppSettingsStore sharedStore] swapSlotAtIndex:fromIdx withIndex:toIdx forProfile:weakSelf.selectedProfileIndex];
            weakSelf.highlightSlot = -1;
            [weakSelf refreshUI];
        };

        [glassBg addSubview:row];
        [self.rowViews addObject:row];
    }

    // Ring & Icon Size Stepless Sliders Box (y=204..306)
    NSView *layoutBox = [[NSView alloc] initWithFrame:NSMakeRect(20, 204, w - 40, 102)];
    layoutBox.wantsLayer = YES;
    layoutBox.layer.cornerRadius = 12.0;
    layoutBox.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.10].CGColor;
    layoutBox.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.22].CGColor;
    layoutBox.layer.borderWidth = 0.8;
    [glassBg addSubview:layoutBox];

    NSTextField *ringTitle = [NSTextField labelWithString:@"圆环大小 (无级调节)"];
    ringTitle.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
    ringTitle.frame = NSMakeRect(12, 68, 130, 18);
    [layoutBox addSubview:ringTitle];

    self.ringSizeSlider = [[DoubleClickResetSlider alloc] initWithFrame:NSMakeRect(148, 67, 266, 20)];
    self.ringSizeSlider.minValue = 50.0;
    self.ringSizeSlider.maxValue = 150.0;
    self.ringSizeSlider.continuous = YES;
    self.ringSizeSlider.target = self;
    self.ringSizeSlider.action = @selector(handleRingSizeChanged:);
    self.ringSizeSlider.onDoubleClick = ^{
        AppSettingsStore *store = [AppSettingsStore sharedStore];
        store.ringSize = store.defaultRingSize;
        [weakSelf refreshUI];
    };
    [layoutBox addSubview:self.ringSizeSlider];

    self.ringSizeValueLabel = [NSTextField labelWithString:@"110 px"];
    self.ringSizeValueLabel.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    self.ringSizeValueLabel.textColor = [NSColor secondaryLabelColor];
    self.ringSizeValueLabel.alignment = NSTextAlignmentRight;
    self.ringSizeValueLabel.frame = NSMakeRect(w - 40 - 70, 68, 56, 18);
    [layoutBox addSubview:self.ringSizeValueLabel];

    NSTextField *iconTitle = [NSTextField labelWithString:@"图标大小 (无级调节)"];
    iconTitle.font = [NSFont systemFontOfSize:12.5 weight:NSFontWeightMedium];
    iconTitle.frame = NSMakeRect(12, 38, 130, 18);
    [layoutBox addSubview:iconTitle];

    self.iconSizeSlider = [[DoubleClickResetSlider alloc] initWithFrame:NSMakeRect(148, 37, 266, 20)];
    self.iconSizeSlider.minValue = 36.0;
    self.iconSizeSlider.maxValue = 84.0;
    self.iconSizeSlider.continuous = YES;
    self.iconSizeSlider.target = self;
    self.iconSizeSlider.action = @selector(handleIconSizeChanged:);
    self.iconSizeSlider.onDoubleClick = ^{
        AppSettingsStore *store = [AppSettingsStore sharedStore];
        store.iconSize = store.defaultIconSize;
        [weakSelf refreshUI];
    };
    [layoutBox addSubview:self.iconSizeSlider];

    self.iconSizeValueLabel = [NSTextField labelWithString:@"54 px"];
    self.iconSizeValueLabel.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    self.iconSizeValueLabel.textColor = [NSColor secondaryLabelColor];
    self.iconSizeValueLabel.alignment = NSTextAlignmentRight;
    self.iconSizeValueLabel.frame = NSMakeRect(w - 40 - 70, 38, 56, 18);
    [layoutBox addSubview:self.iconSizeValueLabel];

    self.defaultHintLabel = [NSTextField labelWithString:@"双击滑块可恢复默认大小"];
    self.defaultHintLabel.font = [NSFont systemFontOfSize:11];
    self.defaultHintLabel.textColor = [NSColor secondaryLabelColor];
    self.defaultHintLabel.frame = NSMakeRect(12, 9, 340, 16);
    [layoutBox addSubview:self.defaultHintLabel];

    NSButton *saveDefaultBtn = [NSButton buttonWithTitle:@"将当前数值设为默认" target:self action:@selector(handleSaveDefaults:)];
    saveDefaultBtn.bezelStyle = NSBezelStyleRounded;
    saveDefaultBtn.controlSize = NSControlSizeSmall;
    saveDefaultBtn.frame = NSMakeRect(w - 40 - 144, 6, 132, 22);
    [layoutBox addSubview:saveDefaultBtn];

    // Hover & Permission Box (y=66..190, h=124)
    NSView *box = [[NSView alloc] initWithFrame:NSMakeRect(20, 66, w - 40, 124)];
    box.wantsLayer = YES;
    box.layer.cornerRadius = 12.0;
    box.layer.backgroundColor = [NSColor colorWithWhite:1.0 alpha:0.10].CGColor;
    box.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.22].CGColor;
    box.layer.borderWidth = 0.8;
    [glassBg addSubview:box];

    self.hoverToggle = [NSButton checkboxWithTitle:@"鼠标悬停程序坞图标时自动弹出圆盘" target:self action:@selector(handleHoverToggle:)];
    self.hoverToggle.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    self.hoverToggle.frame = NSMakeRect(12, 94, 340, 20);
    [box addSubview:self.hoverToggle];

    self.statusDot = [[NSView alloc] initWithFrame:NSMakeRect(14, 70, 8, 8)];
    self.statusDot.wantsLayer = YES;
    self.statusDot.layer.cornerRadius = 4.0;
    [box addSubview:self.statusDot];

    self.permissionLabel = [NSTextField labelWithString:@""];
    self.permissionLabel.font = [NSFont systemFontOfSize:11.5];
    self.permissionLabel.textColor = [NSColor secondaryLabelColor];
    self.permissionLabel.frame = NSMakeRect(28, 65, 325, 16);
    [box addSubview:self.permissionLabel];

    self.grantButton = [NSButton buttonWithTitle:@"去授权" target:self action:@selector(handleGrantPermission:)];
    self.grantButton.bezelStyle = NSBezelStyleRounded;
    self.grantButton.controlSize = NSControlSizeSmall;
    self.grantButton.frame = NSMakeRect(w - 40 - 130, 62, 62, 22);
    [box addSubview:self.grantButton];

    self.refreshButton = [NSButton buttonWithTitle:@"刷新" target:self action:@selector(refreshUI)];
    self.refreshButton.bezelStyle = NSBezelStyleRounded;
    self.refreshButton.controlSize = NSControlSizeSmall;
    self.refreshButton.frame = NSMakeRect(w - 40 - 62, 62, 50, 22);
    [box addSubview:self.refreshButton];

    self.delayLabel = [NSTextField labelWithString:@"悬停触发延迟：0.18 秒"];
    self.delayLabel.font = [NSFont systemFontOfSize:11.5];
    self.delayLabel.textColor = [NSColor secondaryLabelColor];
    self.delayLabel.frame = NSMakeRect(12, 37, 150, 16);
    [box addSubview:self.delayLabel];

    self.delaySlider = [[NSSlider alloc] initWithFrame:NSMakeRect(166, 35, 196, 20)];
    self.delaySlider.minValue = 0.08;
    self.delaySlider.maxValue = 0.50;
    self.delaySlider.continuous = YES;
    self.delaySlider.target = self;
    self.delaySlider.action = @selector(handleDelayChanged:);
    [box addSubview:self.delaySlider];

    self.autoQuitToggle = [NSButton checkboxWithTitle:@"启用槽位的自动退出功能（仅限通过圆盘新打开的 App）" target:self action:@selector(handleAutoQuitToggle:)];
    self.autoQuitToggle.font = [NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
    self.autoQuitToggle.frame = NSMakeRect(12, 10, 440, 20);
    [box addSubview:self.autoQuitToggle];

    // Footer Buttons (y=22..50)
    NSButton *testBtn = [NSButton buttonWithTitle:@"测试弹出圆盘" target:self action:@selector(handleTestShow:)];
    testBtn.bezelStyle = NSBezelStyleRounded;
    testBtn.frame = NSMakeRect(20, 22, 120, 28);
    [glassBg addSubview:testBtn];

    NSButton *quitBtn = [NSButton buttonWithTitle:@"退出 APP选择器" target:self action:@selector(handleQuit:)];
    quitBtn.bezelStyle = NSBezelStyleRounded;
    quitBtn.frame = NSMakeRect(w - 150, 22, 130, 28);
    [glassBg addSubview:quitBtn];
}

- (void)handleProfileRunStateChange:(NSNotification *)notification {
    NSRunningApplication *app = notification.userInfo[NSWorkspaceApplicationKey];
    if ([app.bundleIdentifier hasPrefix:@"com.cxx.appselector."]) [self scheduleRefresh];
}

- (void)scheduleRefresh {
    if (!self.window.visible || self.refreshScheduled) return;
    self.refreshScheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.refreshScheduled = NO;
        if (self.window.visible) [self refreshUI];
    });
}

- (void)refreshSizingControls {
    if (!self.window.visible) return;
    [self updateSizeLabels];
}

- (void)updateSizeLabels {
    AppSettingsStore *store = [AppSettingsStore sharedStore];
    self.ringSizeSlider.doubleValue = store.ringSize;
    self.ringSizeValueLabel.stringValue = [NSString stringWithFormat:@"%.0f px", store.ringSize];
    self.iconSizeSlider.doubleValue = store.iconSize;
    self.iconSizeValueLabel.stringValue = [NSString stringWithFormat:@"%.0f px", store.iconSize];
    self.defaultHintLabel.stringValue = [NSString stringWithFormat:@"双击滑块可恢复默认 (圆环 %.0f / 图标 %.0f px)", store.defaultRingSize, store.defaultIconSize];
}

- (void)refreshUI {
    AppSettingsStore *store = [AppSettingsStore sharedStore];
    NSArray<NSNumber *> *order = store.profileTabOrder;
    for (NSInteger i = 0; i < self.profileTabs.count && i < order.count; i++) {
        NSInteger profileID = order[i].integerValue;
        [self.profileTabs[i] applyProfile:[store profileAtIndex:profileID]
                                 selected:(self.selectedProfileIndex == profileID)
                                  running:[store isProfileRunning:profileID]];
    }

    DockProfile *activeProfile = [store profileAtIndex:self.selectedProfileIndex];
    self.profileNameField.enabled = YES;
    if (![self.window.firstResponder isKindOfClass:[NSTextView class]]) {
        self.profileNameField.stringValue = self.draftName ?: @"";
    }

    if (self.selectedProfileIndex == 0) {
        self.profileLaunchButton.title = @"确定";
        self.profileStopButton.hidden = YES;
    } else {
        BOOL running = [store isProfileRunning:self.selectedProfileIndex];
        self.profileLaunchButton.title = running ? @"确定" : @"启用并启动";
        self.profileStopButton.hidden = NO;
        self.profileStopButton.enabled = (running || activeProfile.enabled);
    }

    for (PresetIconButtonView *btn in self.presetButtons) {
        BOOL isSelected = [btn.presetId isEqualToString:self.draftPresetId];
        [btn updateWithColorHex:(isSelected ? self.draftColorHex : nil)];
        [btn setSelected:isSelected];
    }

    NSString *curHex = self.draftColorHex;
    for (ColorSwatchButtonView *swatch in self.colorSwatchButtons) {
        if (curHex.length == 0) {
            [swatch setSelected:(swatch.colorHex == nil)];
        } else {
            [swatch setSelected:(swatch.colorHex != nil && [swatch.colorHex caseInsensitiveCompare:curHex] == NSOrderedSame)];
        }
    }
    if (curHex.length > 0) {
        NSString *clean = [curHex hasPrefix:@"#"] ? [curHex substringFromIndex:1] : curHex;
        unsigned int rgb = 0;
        if (clean.length == 6 && [[NSScanner scannerWithString:clean] scanHexInt:&rgb]) {
            self.colorWell.color = [NSColor colorWithCalibratedRed:((rgb >> 16) & 0xFF) / 255.0
                                                             green:((rgb >> 8) & 0xFF) / 255.0
                                                              blue:(rgb & 0xFF) / 255.0
                                                             alpha:1.0];
        }
    }

    NSArray<AppSlot *> *slots = activeProfile.slots;
    for (SlotDropRowView *row in self.rowViews) {
        if (row.slotIndex >= 0 && row.slotIndex < slots.count) {
            [row applySlot:slots[row.slotIndex] highlighted:(self.highlightSlot == row.slotIndex)];
            row.autoQuitButton.enabled = store.autoQuitClosedAppsEnabled;
        }
    }

    [self updateSizeLabels];

    self.hoverToggle.state = store.hoverToOpenEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    self.autoQuitToggle.state = store.autoQuitClosedAppsEnabled ? NSControlStateValueOn : NSControlStateValueOff;

    if (store.currentProfileIndex > 0) {
        self.statusDot.layer.backgroundColor = [NSColor systemGreenColor].CGColor;
        self.permissionLabel.stringValue = @"辅助功能权限由主程序图标共用（无需单独授权）";
        self.grantButton.hidden = YES;
    } else {
        BOOL granted = [DockHoverMonitor isAccessibilityGranted];
        if (granted) {
            self.statusDot.layer.backgroundColor = [NSColor systemGreenColor].CGColor;
            self.permissionLabel.stringValue = @"辅助功能权限已开启，所有程序坞图标共用悬停检测";
            self.grantButton.hidden = YES;
            [[DockHoverMonitor sharedMonitor] start];
        } else {
            self.statusDot.layer.backgroundColor = [NSColor systemOrangeColor].CGColor;
            self.permissionLabel.stringValue = @"悬停检测需“辅助功能”权限（仅主图标授权一次即可共用）";
            self.grantButton.hidden = NO;
        }
    }

    self.delaySlider.doubleValue = store.hoverDelay;
    self.delaySlider.enabled = store.hoverToOpenEnabled;
    self.delayLabel.stringValue = [NSString stringWithFormat:@"悬停触发延迟：%.2f 秒", store.hoverDelay];
}

- (void)controlTextDidChange:(NSNotification *)obj {
    if (obj.object == self.profileNameField) {
        self.draftName = self.profileNameField.stringValue;
    }
}

- (void)controlTextDidEndEditing:(NSNotification *)obj {
    if (obj.object == self.profileNameField) {
        self.draftName = self.profileNameField.stringValue;
        NSInteger movement = [obj.userInfo[@"NSTextMovement"] integerValue];
        if (movement == NSReturnTextMovement) {
            [self handleLaunchOrApplyProfile:nil];
        }
    }
}

- (void)handleLaunchOrApplyProfile:(id)sender {
    [self.window makeFirstResponder:nil];
    self.draftName = self.profileNameField.stringValue;
    AppSettingsStore *store = [AppSettingsStore sharedStore];
    [store updateProfile:self.selectedProfileIndex
              customName:self.draftName
            iconPresetId:self.draftPresetId
          customIconPath:self.draftCustomIconPath
          customColorHex:self.draftColorHex];

    if (self.selectedProfileIndex == 0) {
        [store applyCurrentProfileDockIcon];
        [store applyMainAppNameAndRelaunchIfNeeded:self.draftName];
    } else {
        [store launchOrUpdateProfileApp:self.selectedProfileIndex];
    }
    [self refreshUI];
}

- (void)handleStopProfile:(id)sender {
    if (self.selectedProfileIndex <= 0) return;
    [self.window makeFirstResponder:nil];
    AppSettingsStore *store = [AppSettingsStore sharedStore];
    [store removeAndTerminateProfileApp:self.selectedProfileIndex];
    [self loadDraftFromSelectedProfile];
    [self refreshUI];
}

- (void)handleColorWellChanged:(NSColorWell *)sender {
    [self.window makeFirstResponder:nil];
    NSColor *srgb = [sender.color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    if (!srgb) return;
    int r = (int)round(srgb.redComponent * 255.0);
    int g = (int)round(srgb.greenComponent * 255.0);
    int b = (int)round(srgb.blueComponent * 255.0);
    NSString *hex = [NSString stringWithFormat:@"#%02X%02X%02X", r, g, b];

    if ([self.draftPresetId isEqualToString:@"custom"]) {
        self.draftPresetId = @"default";
        self.draftCustomIconPath = nil;
    }
    self.draftColorHex = hex;
    [self refreshUI];
}

- (void)handleChooseCustomIcon:(id)sender {
    [self.window makeFirstResponder:nil];
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.title = @"选择程序坞图标 (图片、.icns 或 .app)";
    panel.canChooseFiles = YES;
    panel.canChooseDirectories = NO;
    panel.allowsMultipleSelection = NO;
    panel.treatsFilePackagesAsDirectories = NO;
    if (@available(macOS 11.0, *)) {
        panel.allowedContentTypes = @[UTTypePNG, UTTypeJPEG, UTTypeICNS, UTTypeApplicationBundle];
    }

    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
        if (result == NSModalResponseOK && panel.URL) {
            self.draftPresetId = @"custom";
            self.draftCustomIconPath = panel.URL.path;
            [self refreshUI];
        }
    }];
}

- (void)handleRingSizeChanged:(NSSlider *)sender {
    [AppSettingsStore sharedStore].ringSize = sender.doubleValue;
    self.ringSizeValueLabel.stringValue = [NSString stringWithFormat:@"%.0f px", sender.doubleValue];
}

- (void)handleIconSizeChanged:(NSSlider *)sender {
    [AppSettingsStore sharedStore].iconSize = sender.doubleValue;
    self.iconSizeValueLabel.stringValue = [NSString stringWithFormat:@"%.0f px", sender.doubleValue];
}

- (void)handleSaveDefaults:(id)sender {
    [[AppSettingsStore sharedStore] saveCurrentSizesAsDefault];
    [self refreshUI];
}

- (void)handleChooseApp:(NSButton *)sender {
    NSInteger idx = sender.tag;
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.title = @"选择要添加到圆盘的应用";
    panel.canChooseFiles = YES;
    panel.canChooseDirectories = NO;
    panel.allowsMultipleSelection = NO;
    panel.treatsFilePackagesAsDirectories = NO;
    if (@available(macOS 11.0, *)) {
        panel.allowedContentTypes = @[UTTypeApplicationBundle];
    }
    panel.directoryURL = [NSURL fileURLWithPath:@"/Applications"];

    [panel beginSheetModalForWindow:self.window completionHandler:^(NSModalResponse result) {
        if (result == NSModalResponseOK && panel.URL) {
            [[AppSettingsStore sharedStore] setAppAtIndex:idx withURL:panel.URL forProfile:self.selectedProfileIndex];
            self.highlightSlot = -1;
            [self refreshUI];
        }
    }];
}

- (void)handleClearSlot:(NSButton *)sender {
    [[AppSettingsStore sharedStore] clearSlotAtIndex:sender.tag forProfile:self.selectedProfileIndex];
    self.highlightSlot = -1;
    [self refreshUI];
}

- (void)handleHoverToggle:(NSButton *)sender {
    [AppSettingsStore sharedStore].hoverToOpenEnabled = (sender.state == NSControlStateValueOn);
    [self refreshUI];
}

- (void)handleSlotAutoQuitToggle:(NSButton *)sender {
    [[AppSettingsStore sharedStore] setAutoQuitOnClose:(sender.state == NSControlStateValueOn)
                                              atSlot:sender.tag
                                          forProfile:self.selectedProfileIndex];
}

- (void)handleAutoQuitToggle:(NSButton *)sender {
    [AppSettingsStore sharedStore].autoQuitClosedAppsEnabled = (sender.state == NSControlStateValueOn);
    [self refreshUI];
}

- (void)handleGrantPermission:(id)sender {
    [DockHoverMonitor requestAccessibilityPermission];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self refreshUI];
    });
}

- (void)handleDelayChanged:(NSSlider *)sender {
    [AppSettingsStore sharedStore].hoverDelay = sender.doubleValue;
    self.delayLabel.stringValue = [NSString stringWithFormat:@"悬停触发延迟：%.2f 秒", sender.doubleValue];
}

- (void)handleTestShow:(id)sender {
    NSRect rect = NSZeroRect;
    BOOL hasRect = [[DockHoverMonitor sharedMonitor] findDockIconCocoaRect:&rect];
    [[RadialPanelController sharedController] showWithAnchorRect:rect hasAnchor:hasRect];
}

- (void)handleQuit:(id)sender {
    [NSApp terminate:nil];
}

@end
