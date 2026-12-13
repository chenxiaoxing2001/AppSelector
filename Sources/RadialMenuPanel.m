#import "RadialMenuPanel.h"
#import "AppModels.h"
#import "DockHoverMonitor.h"
#import <QuartzCore/QuartzCore.h>

#pragma mark - RadialSlotButtonView (Rounded Icon, No Circle)

@interface RadialSlotButtonView : NSView
@property (nonatomic, assign) NSInteger slotIndex;
@property (nonatomic, strong) AppSlot *slot;
@property (nonatomic, assign) CGFloat iconSize;
@property (nonatomic, copy, nullable) void (^onHoverChanged)(NSInteger index, BOOL hovering);
@property (nonatomic, copy, nullable) void (^onTap)(NSInteger index);

@property (nonatomic, strong) CALayer *animLayer;
@property (nonatomic, strong) CALayer *iconShadowLayer;
@property (nonatomic, strong) NSImageView *iconView;
@property (nonatomic, strong) CAShapeLayer *hoverRimLayer;
@property (nonatomic, strong) NSVisualEffectView *emptyGlassView;
@property (nonatomic, strong) NSTrackingArea *trackingArea;
@property (nonatomic, assign) BOOL isHovered;
@end

@implementation RadialSlotButtonView

- (instancetype)initWithFrame:(NSRect)frameRect index:(NSInteger)index iconSize:(CGFloat)iconSize {
    self = [super initWithFrame:frameRect];
    if (self) {
        _slotIndex = index;
        _iconSize = iconSize;
        self.wantsLayer = YES;
        self.layer.masksToBounds = NO;

        CGFloat w = frameRect.size.width;
        CGFloat h = frameRect.size.height;

        _animLayer = [CALayer layer];
        _animLayer.bounds = CGRectMake(0, 0, w, h);
        _animLayer.anchorPoint = CGPointMake(0.5, 0.5);
        _animLayer.position = CGPointMake(w / 2.0, h / 2.0);
        _animLayer.masksToBounds = NO;
        [self.layer addSublayer:_animLayer];

        _iconShadowLayer = [CALayer layer];
        _iconShadowLayer.bounds = CGRectMake(0, 0, w, h);
        _iconShadowLayer.position = CGPointMake(w / 2.0, h / 2.0);
        _iconShadowLayer.shadowColor = [NSColor blackColor].CGColor;
        _iconShadowLayer.shadowOpacity = 0.28;
        _iconShadowLayer.shadowRadius = 7.0;
        _iconShadowLayer.shadowOffset = CGSizeMake(0, -3);
        _iconShadowLayer.masksToBounds = NO;
        [_animLayer addSublayer:_iconShadowLayer];

        CGFloat corner = iconSize * 0.225;

        _emptyGlassView = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, w, h)];
        _emptyGlassView.material = NSVisualEffectMaterialPopover;
        _emptyGlassView.blendingMode = NSVisualEffectBlendingModeBehindWindow;
        _emptyGlassView.state = NSVisualEffectStateActive;
        _emptyGlassView.wantsLayer = YES;
        _emptyGlassView.layer.cornerRadius = corner;
        _emptyGlassView.layer.masksToBounds = YES;
        _emptyGlassView.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.35].CGColor;
        _emptyGlassView.layer.borderWidth = 1.0;
        _emptyGlassView.hidden = YES;

        _iconView = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, w, h)];
        _iconView.imageScaling = NSImageScaleProportionallyUpOrDown;
        _iconView.wantsLayer = YES;
        _iconView.layer.cornerRadius = corner;
        _iconView.layer.masksToBounds = YES;

        // Place iconView inside a wrapper NSView or directly; keep animLayer as visual host
        // To ensure animLayer transforms affect iconView, we add iconView's layer or use subviews inside a container:
        // Actually, transforming self.layer via animContainerView is cleanest in AppKit!
        // Let's keep _animLayer for rim/shadow and transform _contentContainerView properly in layout.
        _hoverRimLayer = [CAShapeLayer layer];
        _hoverRimLayer.frame = CGRectMake(0, 0, w, h);
        CGPathRef rimPath = CGPathCreateWithRoundedRect(CGRectMake(-1.5, -1.5, w + 3.0, h + 3.0), corner + 1.5, corner + 1.5, NULL);
        _hoverRimLayer.path = rimPath;
        CGPathRelease(rimPath);
        _hoverRimLayer.fillColor = [NSColor clearColor].CGColor;
        _hoverRimLayer.strokeColor = [NSColor colorWithWhite:1.0 alpha:0.0].CGColor;
        _hoverRimLayer.lineWidth = 1.8;
        [_animLayer addSublayer:_hoverRimLayer];

        [self addSubview:_emptyGlassView];
        [self addSubview:_iconView];
    }
    return self;
}

- (void)layout {
    [super layout];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    self.animLayer.position = CGPointMake(w / 2.0, h / 2.0);
}

- (NSView *)hitTest:(NSPoint)point {
    NSPoint local = [self convertPoint:point fromView:self.superview];
    return NSPointInRect(local, self.bounds) ? self : nil;
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.trackingArea) {
        [self removeTrackingArea:self.trackingArea];
    }
    self.trackingArea = [[NSTrackingArea alloc] initWithRect:self.bounds
                                                     options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
                                                       owner:self
                                                    userInfo:nil];
    [self addTrackingArea:self.trackingArea];
}

- (void)applySlot:(AppSlot *)slot {
    self.slot = slot;
    NSImage *icon = [slot icon];
    if (icon) {
        self.emptyGlassView.hidden = YES;
        self.iconView.image = icon;
        self.iconView.contentTintColor = nil;
        self.iconView.layer.cornerRadius = self.iconSize * 0.225;
        self.iconView.layer.masksToBounds = YES;
    } else {
        self.emptyGlassView.hidden = NO;
        if (@available(macOS 11.0, *)) {
            NSImage *plus = [NSImage imageWithSystemSymbolName:@"plus" accessibilityDescription:@"添加应用"];
            NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:MAX(14.0, self.iconSize * 0.36)
                                                                                              weight:NSFontWeightMedium];
            self.iconView.image = [plus imageWithSymbolConfiguration:cfg];
            self.iconView.contentTintColor = [NSColor secondaryLabelColor];
        }
        self.iconView.layer.masksToBounds = NO;
    }
    [self refreshAppearanceAnimated:NO];
}

- (void)mouseEntered:(NSEvent *)event {
    self.isHovered = YES;
    [self refreshAppearanceAnimated:YES];
    if (self.onHoverChanged) self.onHoverChanged(self.slotIndex, YES);
}

- (void)mouseExited:(NSEvent *)event {
    self.isHovered = NO;
    [self refreshAppearanceAnimated:YES];
    if (self.onHoverChanged) self.onHoverChanged(self.slotIndex, NO);
}

- (void)mouseDown:(NSEvent *)event {
    [self setScale:0.93 animated:YES];
}

- (void)mouseUp:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    if (NSPointInRect(pt, self.bounds)) {
        [self setScale:1.18 animated:YES];
        if (self.onTap) self.onTap(self.slotIndex);
    } else {
        [self setScale:1.0 animated:YES];
    }
}

- (void)refreshAppearanceAnimated:(BOOL)animated {
    if (self.isHovered) {
        self.hoverRimLayer.strokeColor = [NSColor colorWithWhite:1.0 alpha:0.75].CGColor;
        self.iconShadowLayer.shadowOpacity = 0.42;
        self.iconShadowLayer.shadowRadius = 11.0;
        [self setScale:1.18 animated:animated];
    } else {
        self.hoverRimLayer.strokeColor = [NSColor colorWithWhite:1.0 alpha:0.0].CGColor;
        self.iconShadowLayer.shadowOpacity = 0.25;
        self.iconShadowLayer.shadowRadius = 6.0;
        [self setScale:1.0 animated:animated];
    }
}

- (void)setScale:(CGFloat)scale animated:(BOOL)animated {
    // Transform iconView.layer & emptyGlassView.layer & animLayer around their exact centers
    NSArray<CALayer *> *targets = @[self.animLayer, self.iconView.layer, self.emptyGlassView.layer];
    for (CALayer *layer in targets) {
        CGSize sz = layer.bounds.size;
        layer.anchorPoint = CGPointMake(0.5, 0.5);
        layer.position = CGPointMake(sz.width / 2.0, sz.height / 2.0);
        CATransform3D target = CATransform3DMakeScale(scale, scale, 1.0);
        if (!animated) {
            layer.transform = target;
        } else {
            CASpringAnimation *anim = [CASpringAnimation animationWithKeyPath:@"transform"];
            anim.fromValue = [NSValue valueWithCATransform3D:layer.presentationLayer ? layer.presentationLayer.transform : layer.transform];
            anim.toValue = [NSValue valueWithCATransform3D:target];
            anim.stiffness = 380;
            anim.damping = 22;
            anim.mass = 0.8;
            anim.duration = anim.settlingDuration;
            layer.transform = target;
            [layer addAnimation:anim forKey:@"hoverScale"];
        }
    }
}

@end

#pragma mark - RadialCenterGearView (Fixed Dead-Center Hover & Liquid Glass)

@interface RadialCenterGearView : NSView
@property (nonatomic, copy, nullable) void (^onHoverChanged)(BOOL hovering);
@property (nonatomic, copy, nullable) void (^onTap)(void);
@property (nonatomic, strong) NSView *scaleHostView;
@property (nonatomic, strong) NSVisualEffectView *bgEffect;
@property (nonatomic, strong) CAGradientLayer *specularRimLayer;
@property (nonatomic, strong) CAShapeLayer *rimMaskLayer;
@property (nonatomic, strong) CAGradientLayer *topSheenLayer;
@property (nonatomic, strong) NSImageView *gearIconView;
@property (nonatomic, strong) NSTrackingArea *trackingArea;
@property (nonatomic, assign) BOOL isHovered;
@end

@implementation RadialCenterGearView

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.wantsLayer = YES;
        self.layer.masksToBounds = NO;

        CGFloat side = frameRect.size.width;
        _scaleHostView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, side, side)];
        _scaleHostView.wantsLayer = YES;
        _scaleHostView.layer.masksToBounds = NO;
        _scaleHostView.layer.shadowColor = [NSColor blackColor].CGColor;
        _scaleHostView.layer.shadowOpacity = 0.24;
        _scaleHostView.layer.shadowRadius = 10.0;
        _scaleHostView.layer.shadowOffset = CGSizeMake(0, -3);
        [self addSubview:_scaleHostView];

        _bgEffect = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, side, side)];
        _bgEffect.material = NSVisualEffectMaterialPopover;
        _bgEffect.blendingMode = NSVisualEffectBlendingModeBehindWindow;
        _bgEffect.state = NSVisualEffectStateActive;
        _bgEffect.wantsLayer = YES;
        _bgEffect.layer.cornerRadius = side / 2.0;
        _bgEffect.layer.masksToBounds = YES;
        [_scaleHostView addSubview:_bgEffect];

        // Top-hemisphere liquid glass sheen
        _topSheenLayer = [CAGradientLayer layer];
        _topSheenLayer.frame = CGRectMake(0, side * 0.35, side, side * 0.65);
        _topSheenLayer.colors = @[
            (id)[NSColor colorWithWhite:1.0 alpha:0.32].CGColor,
            (id)[NSColor colorWithWhite:1.0 alpha:0.04].CGColor,
            (id)[NSColor colorWithWhite:1.0 alpha:0.0].CGColor
        ];
        _topSheenLayer.startPoint = CGPointMake(0.5, 1.0);
        _topSheenLayer.endPoint = CGPointMake(0.5, 0.0);
        [_bgEffect.layer addSublayer:_topSheenLayer];

        // Diagonal specular glass rim
        _specularRimLayer = [CAGradientLayer layer];
        _specularRimLayer.frame = CGRectMake(0, 0, side, side);
        _specularRimLayer.colors = @[
            (id)[NSColor colorWithWhite:1.0 alpha:0.85].CGColor,
            (id)[NSColor colorWithWhite:1.0 alpha:0.18].CGColor,
            (id)[NSColor colorWithWhite:1.0 alpha:0.55].CGColor
        ];
        _specularRimLayer.startPoint = CGPointMake(0.0, 1.0);
        _specularRimLayer.endPoint = CGPointMake(1.0, 0.0);

        _rimMaskLayer = [CAShapeLayer layer];
        _rimMaskLayer.frame = CGRectMake(0, 0, side, side);
        CGPathRef rimPath = CGPathCreateWithEllipseInRect(CGRectInset(CGRectMake(0, 0, side, side), 0.8, 0.8), NULL);
        _rimMaskLayer.path = rimPath;
        CGPathRelease(rimPath);
        _rimMaskLayer.fillColor = [NSColor clearColor].CGColor;
        _rimMaskLayer.strokeColor = [NSColor whiteColor].CGColor;
        _rimMaskLayer.lineWidth = 1.4;
        _specularRimLayer.mask = _rimMaskLayer;
        [_scaleHostView.layer addSublayer:_specularRimLayer];

        CGFloat iconSide = MAX(22.0, side * 0.46);
        CGFloat offset = (side - iconSide) / 2.0;
        _gearIconView = [[NSImageView alloc] initWithFrame:NSMakeRect(offset, offset, iconSide, iconSide)];
        _gearIconView.wantsLayer = YES;
        _gearIconView.imageAlignment = NSImageAlignCenter;
        _gearIconView.imageScaling = NSImageScaleProportionallyDown;
        if (@available(macOS 11.0, *)) {
            NSImage *gear = [NSImage imageWithSystemSymbolName:@"gearshape.fill" accessibilityDescription:@"设置"];
            NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:MAX(18.0, side * 0.38)
                                                                                              weight:NSFontWeightSemibold];
            _gearIconView.image = [gear imageWithSymbolConfiguration:cfg];
            _gearIconView.contentTintColor = [NSColor labelColor];
        }
        [_scaleHostView addSubview:_gearIconView];
    }
    return self;
}

- (void)layout {
    [super layout];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    // Pin scaleHostView.layer anchor & position to exact center so scaling never drifts!
    self.scaleHostView.layer.anchorPoint = CGPointMake(0.5, 0.5);
    self.scaleHostView.layer.position = CGPointMake(w / 2.0, h / 2.0);

    CGFloat iconW = self.gearIconView.bounds.size.width;
    CGFloat iconH = self.gearIconView.bounds.size.height;
    self.gearIconView.layer.anchorPoint = CGPointMake(0.5, 0.5);
    self.gearIconView.layer.position = CGPointMake(w / 2.0, h / 2.0);
    (void)iconW;
    (void)iconH;
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.trackingArea) {
        [self removeTrackingArea:self.trackingArea];
    }
    self.trackingArea = [[NSTrackingArea alloc] initWithRect:self.bounds
                                                     options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways
                                                       owner:self
                                                    userInfo:nil];
    [self addTrackingArea:self.trackingArea];
}

- (void)mouseEntered:(NSEvent *)event {
    self.isHovered = YES;
    [self updateHoverVisuals];
    if (self.onHoverChanged) self.onHoverChanged(YES);
}

- (void)mouseExited:(NSEvent *)event {
    self.isHovered = NO;
    [self updateHoverVisuals];
    if (self.onHoverChanged) self.onHoverChanged(NO);
}

- (void)mouseUp:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    if (NSPointInRect(pt, self.bounds) && self.onTap) {
        self.onTap();
    }
}

- (void)updateHoverVisuals {
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;

    self.scaleHostView.layer.anchorPoint = CGPointMake(0.5, 0.5);
    self.scaleHostView.layer.position = CGPointMake(w / 2.0, h / 2.0);
    self.gearIconView.layer.anchorPoint = CGPointMake(0.5, 0.5);
    self.gearIconView.layer.position = CGPointMake(w / 2.0, h / 2.0);

    CGFloat targetScale = self.isHovered ? 1.12 : 1.0;
    CGFloat targetAngle = self.isHovered ? (65.0 * M_PI / 180.0) : 0.0;

    self.rimMaskLayer.lineWidth = self.isHovered ? 2.0 : 1.4;
    if (@available(macOS 11.0, *)) {
        self.gearIconView.contentTintColor = self.isHovered ? [NSColor controlAccentColor] : [NSColor labelColor];
    }

    CASpringAnimation *scaleAnim = [CASpringAnimation animationWithKeyPath:@"transform.scale"];
    scaleAnim.toValue = @(targetScale);
    scaleAnim.stiffness = 340;
    scaleAnim.damping = 22;
    scaleAnim.duration = scaleAnim.settlingDuration;
    self.scaleHostView.layer.transform = CATransform3DMakeScale(targetScale, targetScale, 1.0);
    [self.scaleHostView.layer addAnimation:scaleAnim forKey:@"gearScale"];

    CASpringAnimation *rotAnim = [CASpringAnimation animationWithKeyPath:@"transform.rotation.z"];
    rotAnim.toValue = @(targetAngle);
    rotAnim.stiffness = 280;
    rotAnim.damping = 20;
    rotAnim.duration = rotAnim.settlingDuration;
    self.gearIconView.layer.transform = CATransform3DMakeRotation(targetAngle, 0, 0, 1);
    [self.gearIconView.layer addAnimation:rotAnim forKey:@"gearSpin"];
}

@end

#pragma mark - RadialFloatingPanel

@interface RadialFloatingPanel : NSPanel
@end

@implementation RadialFloatingPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

#pragma mark - RadialPanelController

@interface RadialPanelController ()
@property (nonatomic) BOOL layoutDirty;
@property (nonatomic) BOOL layoutScheduled;
@property (nonatomic, strong, nullable) RadialFloatingPanel *panel;
@property (nonatomic, strong) NSView *rootView;
@property (nonatomic, strong) NSView *wheelContainer;
@property (nonatomic, strong) RadialCenterGearView *centerGearView;
@property (nonatomic, strong) NSMutableArray<RadialSlotButtonView *> *slotViews;
@property (nonatomic, strong) NSVisualEffectView *tooltipContainer;
@property (nonatomic, strong) NSTextField *tooltipLabel;

@property (nonatomic, strong, nullable) id globalClickMonitor;
@property (nonatomic, strong, nullable) id localKeyMonitor;
@property (nonatomic, assign, readwrite) BOOL isVisible;
@property (nonatomic, assign) NSInteger hideGeneration;

@property (nonatomic, assign) CGFloat canvasWidth;
@property (nonatomic, assign) CGFloat canvasHeight;
@property (nonatomic, assign) CGFloat wheelCenterX;
@property (nonatomic, assign) CGFloat wheelCenterY;
@property (nonatomic, assign) CGFloat bottomMargin;
@property (nonatomic, assign) CGFloat sideMargin;
@property (nonatomic, assign) BOOL hasLastAnchor;
@property (nonatomic, assign) NSRect lastAnchorRect;
@property (nonatomic, assign) NSTimeInterval lastGlobalHideTime;
@property (nonatomic, assign) NSPoint lastGlobalHideMouse;
@end

@implementation RadialPanelController

+ (instancetype)sharedController {
    static RadialPanelController *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[RadialPanelController alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _slotViews = [NSMutableArray arrayWithCapacity:5];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(reloadSlots)
                                                     name:AppSelectorSlotsDidChangeNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(handleLayoutDidChange)
                                                     name:AppSelectorLayoutDidChangeNotification
                                                   object:nil];
    }
    return self;
}

- (void)setIsSettingsOpen:(BOOL)isSettingsOpen {
    _isSettingsOpen = isSettingsOpen;
    [self sendPanelState];
}

- (void)handleLayoutDidChange {
    self.layoutDirty = YES;
    if (!self.isVisible || self.layoutScheduled) return;
    self.layoutScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        self.layoutScheduled = NO;
        if (!self.isVisible || !self.layoutDirty) return;
        [self ensurePanel];
        [self reloadSlots];
        NSPoint origin = [self computeOriginWithAnchorRect:self.lastAnchorRect hasAnchor:self.hasLastAnchor];
        [self.panel setFrame:NSMakeRect(origin.x, origin.y, self.canvasWidth, self.canvasHeight) display:YES];
        [self sendPanelState];
    });
}

- (NSRect)currentPanelFrame {
    return self.panel ? self.panel.frame : NSZeroRect;
}

- (void)sendPanelState {
    NSInteger pIdx = [AppSettingsStore sharedStore].currentProfileIndex;
    if (pIdx <= 0) return;
    NSString *frameStr = (self.isVisible && self.panel) ? NSStringFromRect(self.panel.frame) : @"";
    [[NSDistributedNotificationCenter defaultCenter]
        postNotificationName:@"com.cxx.appselector.panelState"
                      object:nil
                    userInfo:@{
                        @"profileIndex": @(pIdx),
                        @"visible": @(self.isVisible),
                        @"settingsOpen": @(self.isSettingsOpen),
                        @"frame": frameStr
                    }
          deliverImmediately:YES];
}

- (void)toggleWithAnchorRect:(NSRect)anchorRect hasAnchor:(BOOL)hasAnchor {
    if (self.isVisible) {
        if (self.isSettingsOpen) {
            return;
        }
        [self hide];
    } else {
        NSPoint mouse = [NSEvent mouseLocation];
        if (CFAbsoluteTimeGetCurrent() - self.lastGlobalHideTime < 0.45 &&
            hypot(mouse.x - self.lastGlobalHideMouse.x, mouse.y - self.lastGlobalHideMouse.y) < 16.0) {
            self.lastGlobalHideTime = 0;
            return;
        }
        [self showWithAnchorRect:anchorRect hasAnchor:hasAnchor];
    }
}

- (void)showWithAnchorRect:(NSRect)anchorRect hasAnchor:(BOOL)hasAnchor {
    self.lastAnchorRect = anchorRect;
    self.hasLastAnchor = hasAnchor;

    [self ensurePanel];
    [self reloadSlots];
    self.hideGeneration += 1;

    NSPoint origin = [self computeOriginWithAnchorRect:anchorRect hasAnchor:hasAnchor];
    [self.panel setFrame:NSMakeRect(origin.x, origin.y, self.canvasWidth, self.canvasHeight) display:YES];

    [self hideTooltip];
    self.isVisible = YES;
    [self sendPanelState];

    self.wheelContainer.layer.anchorPoint = CGPointMake(self.wheelCenterX / self.canvasWidth, self.wheelCenterY / self.canvasHeight);
    self.wheelContainer.layer.position = CGPointMake(self.wheelCenterX, self.wheelCenterY);
    self.wheelContainer.layer.opacity = 0.0;
    CATransform3D startWheel = CATransform3DConcat(CATransform3DMakeScale(0.18, 0.18, 1.0),
                                                   CATransform3DMakeRotation(-110.0 * M_PI / 180.0, 0, 0, 1));
    self.wheelContainer.layer.transform = startWheel;

    self.centerGearView.layer.anchorPoint = CGPointMake(0.5, 0.5);
    self.centerGearView.layer.position = CGPointMake(self.wheelCenterX, self.wheelCenterY);
    self.centerGearView.layer.opacity = 0.0;
    CATransform3D startGear = CATransform3DConcat(CATransform3DMakeScale(0.25, 0.25, 1.0),
                                                  CATransform3DMakeRotation(90.0 * M_PI / 180.0, 0, 0, 1));
    self.centerGearView.layer.transform = startGear;

    [self.panel orderFrontRegardless];
    if (!self.isSettingsOpen) {
        [self.panel makeKeyWindow];
    }

    [CATransaction begin];
    [CATransaction setAnimationDuration:0.42];

    CASpringAnimation *wheelTransform = [CASpringAnimation animationWithKeyPath:@"transform"];
    wheelTransform.fromValue = [NSValue valueWithCATransform3D:startWheel];
    wheelTransform.toValue = [NSValue valueWithCATransform3D:CATransform3DIdentity];
    wheelTransform.stiffness = 290;
    wheelTransform.damping = 21;
    wheelTransform.mass = 0.9;
    wheelTransform.duration = wheelTransform.settlingDuration;
    self.wheelContainer.layer.transform = CATransform3DIdentity;
    [self.wheelContainer.layer addAnimation:wheelTransform forKey:@"popInTransform"];

    CABasicAnimation *wheelOpacity = [CABasicAnimation animationWithKeyPath:@"opacity"];
    wheelOpacity.fromValue = @0.0;
    wheelOpacity.toValue = @1.0;
    wheelOpacity.duration = 0.18;
    self.wheelContainer.layer.opacity = 1.0;
    [self.wheelContainer.layer addAnimation:wheelOpacity forKey:@"popInOpacity"];

    CASpringAnimation *gearTransform = [CASpringAnimation animationWithKeyPath:@"transform"];
    gearTransform.fromValue = [NSValue valueWithCATransform3D:startGear];
    gearTransform.toValue = [NSValue valueWithCATransform3D:CATransform3DIdentity];
    gearTransform.stiffness = 320;
    gearTransform.damping = 22;
    gearTransform.duration = gearTransform.settlingDuration;
    self.centerGearView.layer.transform = CATransform3DIdentity;
    [self.centerGearView.layer addAnimation:gearTransform forKey:@"gearPopIn"];

    CABasicAnimation *gearOpacity = [CABasicAnimation animationWithKeyPath:@"opacity"];
    gearOpacity.fromValue = @0.0;
    gearOpacity.toValue = @1.0;
    gearOpacity.duration = 0.18;
    self.centerGearView.layer.opacity = 1.0;
    [self.centerGearView.layer addAnimation:gearOpacity forKey:@"gearOpacity"];

    [CATransaction commit];

    [self installDismissMonitors];
}

- (void)hide {
    if (!self.panel || !self.isVisible) return;
    self.isVisible = NO;
    [self sendPanelState];
    [self removeDismissMonitors];
    [[DockHoverMonitor sharedMonitor] markClosed];
    [self hideTooltip];

    NSInteger gen = ++self.hideGeneration;

    CATransform3D endWheel = CATransform3DConcat(CATransform3DMakeScale(0.22, 0.22, 1.0),
                                                 CATransform3DMakeRotation(65.0 * M_PI / 180.0, 0, 0, 1));

    [NSAnimationContext runAnimationGroup:^(NSAnimationContext * _Nonnull context) {
        context.duration = 0.18;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
        self.wheelContainer.layer.transform = endWheel;
        self.wheelContainer.layer.opacity = 0.0;
        self.centerGearView.layer.transform = CATransform3DMakeScale(0.25, 0.25, 1.0);
        self.centerGearView.layer.opacity = 0.0;
    } completionHandler:^{
        if (!self.isVisible && self.hideGeneration == gen) {
            [self.panel orderOut:nil];
        }
    }];
}

- (void)ensurePanel {
    if (self.panel) {
        if (self.layoutDirty) [self rebuildWheelViews];
        return;
    }

    RadialFloatingPanel *p = [[RadialFloatingPanel alloc]
        initWithContentRect:NSMakeRect(0, 0, 320, 340)
                  styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                    backing:NSBackingStoreBuffered
                      defer:NO];
    p.level = NSFloatingWindowLevel;
    p.opaque = NO;
    p.backgroundColor = [NSColor clearColor];
    p.hasShadow = NO;
    p.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorTransient;
    p.acceptsMouseMovedEvents = YES;

    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 320, 340)];
    root.wantsLayer = YES;
    root.layer.masksToBounds = NO;
    p.contentView = root;
    self.rootView = root;
    self.panel = p;

    [self rebuildWheelViews];
}

- (void)rebuildWheelViews {
    self.layoutDirty = NO;
    AppSettingsStore *store = [AppSettingsStore sharedStore];
    CGFloat ringDiameter = store.ringSize;
    CGFloat iconSize = store.iconSize;
    CGFloat centerSize = MAX(38.0, MIN(52.0, ringDiameter * 0.42));
    // Keep icons densely packed and protruding beyond the glass ring without colliding with the center gear
    CGFloat orbitRadius = MAX(ringDiameter * 0.56, centerSize * 0.5 + iconSize * 0.42);
    CGFloat visualRadius = ceil(MAX(ringDiameter * 0.5, orbitRadius + iconSize * 0.56));

    self.bottomMargin = 14.0;
    self.sideMargin = 18.0;
    CGFloat topMargin = 40.0;

    CGFloat canvasW = ceil(MAX(220.0, visualRadius * 2.0 + self.sideMargin * 2.0));
    CGFloat canvasH = ceil(visualRadius * 2.0 + self.bottomMargin + topMargin);
    self.canvasWidth = canvasW;
    self.canvasHeight = canvasH;
    self.wheelCenterX = canvasW / 2.0;
    self.wheelCenterY = self.bottomMargin + visualRadius;

    self.rootView.frame = NSMakeRect(0, 0, canvasW, canvasH);
    for (NSView *sub in [self.rootView.subviews copy]) {
        [sub removeFromSuperview];
    }
    [self.slotViews removeAllObjects];

    // Full-canvas wheel container so all protruding icons remain inside bounds for full-icon hover tracking
    NSView *wheel = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, canvasW, canvasH)];
    wheel.wantsLayer = YES;
    wheel.layer.masksToBounds = NO;
    wheel.layer.anchorPoint = CGPointMake(self.wheelCenterX / canvasW, self.wheelCenterY / canvasH);
    wheel.layer.position = CGPointMake(self.wheelCenterX, self.wheelCenterY);
    [self.rootView addSubview:wheel];
    self.wheelContainer = wheel;

    // Liquid Glass Ring Backdrop
    NSVisualEffectView *ringGlass = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(self.wheelCenterX - ringDiameter / 2.0,
                                                                                         self.wheelCenterY - ringDiameter / 2.0,
                                                                                         ringDiameter,
                                                                                         ringDiameter)];
    ringGlass.material = NSVisualEffectMaterialHUDWindow;
    ringGlass.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    ringGlass.state = NSVisualEffectStateActive;
    ringGlass.wantsLayer = YES;
    ringGlass.layer.cornerRadius = ringDiameter / 2.0;
    ringGlass.layer.masksToBounds = YES;
    ringGlass.layer.shadowColor = [NSColor blackColor].CGColor;
    ringGlass.layer.shadowOpacity = 0.30;
    ringGlass.layer.shadowRadius = 20.0;
    ringGlass.layer.shadowOffset = CGSizeMake(0, -6);
    [wheel addSubview:ringGlass];

    // Top-hemisphere Liquid Glass refraction sheen
    CAGradientLayer *topSheen = [CAGradientLayer layer];
    topSheen.frame = CGRectMake(0, ringDiameter * 0.42, ringDiameter, ringDiameter * 0.58);
    topSheen.colors = @[
        (id)[NSColor colorWithWhite:1.0 alpha:0.26].CGColor,
        (id)[NSColor colorWithWhite:1.0 alpha:0.05].CGColor,
        (id)[NSColor colorWithWhite:1.0 alpha:0.0].CGColor
    ];
    topSheen.startPoint = CGPointMake(0.5, 1.0);
    topSheen.endPoint = CGPointMake(0.5, 0.0);
    [ringGlass.layer addSublayer:topSheen];

    // Luminous diagonal specular border on the glass ring
    CAGradientLayer *ringRimGrad = [CAGradientLayer layer];
    ringRimGrad.frame = CGRectMake(0, 0, ringDiameter, ringDiameter);
    ringRimGrad.colors = @[
        (id)[NSColor colorWithWhite:1.0 alpha:0.78].CGColor,
        (id)[NSColor colorWithWhite:1.0 alpha:0.14].CGColor,
        (id)[NSColor colorWithWhite:1.0 alpha:0.48].CGColor
    ];
    ringRimGrad.startPoint = CGPointMake(0.0, 1.0);
    ringRimGrad.endPoint = CGPointMake(1.0, 0.0);

    CAShapeLayer *ringRimMask = [CAShapeLayer layer];
    ringRimMask.frame = CGRectMake(0, 0, ringDiameter, ringDiameter);
    CGPathRef outerPath = CGPathCreateWithEllipseInRect(CGRectInset(CGRectMake(0, 0, ringDiameter, ringDiameter), 0.9, 0.9), NULL);
    ringRimMask.path = outerPath;
    CGPathRelease(outerPath);
    ringRimMask.fillColor = [NSColor clearColor].CGColor;
    ringRimMask.strokeColor = [NSColor whiteColor].CGColor;
    ringRimMask.lineWidth = 1.5;
    ringRimGrad.mask = ringRimMask;
    [ringGlass.layer addSublayer:ringRimGrad];

    // 5 outer rounded app icons protruding beyond the glass ring
    __weak typeof(self) weakSelf = self;
    for (NSInteger i = 0; i < 5; i++) {
        double angleDeg = 90.0 - (double)i * 72.0;
        double angleRad = angleDeg * M_PI / 180.0;
        CGFloat cx = self.wheelCenterX + cos(angleRad) * orbitRadius;
        CGFloat cy = self.wheelCenterY + sin(angleRad) * orbitRadius;
        NSRect slotRect = NSMakeRect(cx - iconSize / 2.0, cy - iconSize / 2.0, iconSize, iconSize);

        RadialSlotButtonView *slotView = [[RadialSlotButtonView alloc] initWithFrame:slotRect index:i iconSize:iconSize];
        slotView.onHoverChanged = ^(NSInteger idx, BOOL hovering) {
            if (hovering) {
                AppSlot *s = [AppSettingsStore sharedStore].slots[idx];
                NSString *text = [s isEmpty]
                    ? [NSString stringWithFormat:@"点击设置格子 %ld", (long)(idx + 1)]
                    : [s resolvedName];
                [weakSelf showTooltipWithText:text];
            } else {
                [weakSelf hideTooltip];
            }
        };
        slotView.onTap = ^(NSInteger idx) {
            [weakSelf handleSlotTap:idx];
        };
        [wheel addSubview:slotView];
        [self.slotViews addObject:slotView];
    }

    // Center settings gear (dead-center)
    RadialCenterGearView *gear = [[RadialCenterGearView alloc] initWithFrame:NSMakeRect(self.wheelCenterX - centerSize / 2.0,
                                                                                        self.wheelCenterY - centerSize / 2.0,
                                                                                        centerSize,
                                                                                        centerSize)];
    gear.onHoverChanged = ^(BOOL hovering) {
        if (hovering) {
            [weakSelf showTooltipWithText:@"设置"];
        } else {
            [weakSelf hideTooltip];
        }
    };
    gear.onTap = ^{
        weakSelf.isSettingsOpen = YES;
        if (weakSelf.onRequestOpenSettings) {
            weakSelf.onRequestOpenSettings(-1);
        }
    };
    [self.rootView addSubview:gear];
    self.centerGearView = gear;

    // Liquid Glass Tooltip Pill at top so bottom hugs the Dock
    NSVisualEffectView *tipBg = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect((canvasW - 200) / 2.0, canvasH - 32.0, 200, 26)];
    tipBg.material = NSVisualEffectMaterialPopover;
    tipBg.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    tipBg.state = NSVisualEffectStateActive;
    tipBg.wantsLayer = YES;
    tipBg.layer.cornerRadius = 13.0;
    tipBg.layer.masksToBounds = YES;
    tipBg.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.42].CGColor;
    tipBg.layer.borderWidth = 0.9;
    tipBg.alphaValue = 0.0;

    NSTextField *tipLabel = [NSTextField labelWithString:@""];
    tipLabel.font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium];
    tipLabel.textColor = [NSColor labelColor];
    tipLabel.alignment = NSTextAlignmentCenter;
    tipLabel.frame = NSMakeRect(12, 5, 176, 16);
    [tipBg addSubview:tipLabel];

    [self.rootView addSubview:tipBg];
    self.tooltipContainer = tipBg;
    self.tooltipLabel = tipLabel;
}

- (void)reloadSlots {
    if (self.slotViews.count != 5) return;
    NSArray<AppSlot *> *slots = [AppSettingsStore sharedStore].slots;
    for (NSInteger i = 0; i < 5; i++) {
        [self.slotViews[i] applySlot:slots[i]];
    }
}

- (void)showTooltipWithText:(NSString *)text {
    self.tooltipLabel.stringValue = text;
    NSSize textSize = [self.tooltipLabel sizeThatFits:NSMakeSize(280, 20)];
    CGFloat width = MIN(self.canvasWidth - 24.0, MAX(90.0, textSize.width + 26.0));
    CGFloat x = (self.canvasWidth - width) / 2.0;
    self.tooltipContainer.frame = NSMakeRect(x, self.canvasHeight - 32.0, width, 26);
    self.tooltipLabel.frame = NSMakeRect(13, 5, width - 26.0, 16);

    [NSAnimationContext runAnimationGroup:^(NSAnimationContext * _Nonnull context) {
        context.duration = 0.14;
        self.tooltipContainer.animator.alphaValue = 1.0;
    }];
}

- (void)hideTooltip {
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext * _Nonnull context) {
        context.duration = 0.12;
        self.tooltipContainer.animator.alphaValue = 0.0;
    }];
}

- (void)handleSlotTap:(NSInteger)index {
    AppSlot *slot = [AppSettingsStore sharedStore].slots[index];
    [self hide];
    if ([slot isEmpty]) {
        self.isSettingsOpen = YES;
        if (self.onRequestOpenSettings) {
            self.onRequestOpenSettings(index);
        }
    } else {
        [[AppSettingsStore sharedStore] launchAppAtIndex:index];
    }
}

- (NSPoint)computeOriginWithAnchorRect:(NSRect)anchorRect hasAnchor:(BOOL)hasAnchor {
    NSPoint mouse = [NSEvent mouseLocation];
    NSRect anchor = hasAnchor ? anchorRect : NSMakeRect(mouse.x - 28, mouse.y - 28, 56, 56);

    NSPoint midPt = NSMakePoint(NSMidX(anchor), NSMidY(anchor));
    NSScreen *targetScreen = nil;
    for (NSScreen *s in [NSScreen screens]) {
        if (NSPointInRect(midPt, s.frame)) {
            targetScreen = s;
            break;
        }
    }
    if (!targetScreen) {
        targetScreen = [NSScreen mainScreen] ?: [NSScreen screens].firstObject;
    }

    NSRect full = targetScreen.frame;
    NSRect visible = targetScreen.visibleFrame;
    CGFloat gap = 4.0;
    CGFloat w = self.canvasWidth;
    CGFloat h = self.canvasHeight;

    CGFloat x = NSMidX(anchor) - w / 2.0;
    CGFloat y = NSMaxY(anchor) + gap - self.bottomMargin;

    CGFloat leftInset = NSMinX(visible) - NSMinX(full);
    CGFloat rightInset = NSMaxX(full) - NSMaxX(visible);
    CGFloat bottomInset = NSMinY(visible) - NSMinY(full);

    if (leftInset > 20 && NSMinX(anchor) < NSMinX(full) + leftInset + 40) {
        x = NSMaxX(anchor) + gap - self.sideMargin;
        y = NSMidY(anchor) - self.wheelCenterY;
    } else if (rightInset > 20 && NSMaxX(anchor) > NSMaxX(full) - rightInset - 40) {
        x = NSMinX(anchor) - gap - (w - self.sideMargin);
        y = NSMidY(anchor) - self.wheelCenterY;
    } else if (bottomInset > 20 || NSMidY(anchor) < NSMinY(visible) + 80) {
        x = NSMidX(anchor) - w / 2.0;
        y = MAX(NSMaxY(anchor) + gap, NSMinY(visible) + 2.0) - self.bottomMargin;
    }

    CGFloat clampMargin = 4.0;
    x = MAX(NSMinX(full) + clampMargin, MIN(x, NSMaxX(full) - w - clampMargin));
    y = MAX(NSMinY(full) + clampMargin, MIN(y, NSMaxY(full) - h - clampMargin));

    return NSMakePoint(x, y);
}

- (void)installDismissMonitors {
    [self removeDismissMonitors];

    __weak typeof(self) weakSelf = self;
    self.globalClickMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:(NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown) handler:^(NSEvent * _Nonnull event) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.isVisible || strongSelf.isSettingsOpen) return;
        NSPoint mouse = [NSEvent mouseLocation];
        if (NSPointInRect(mouse, strongSelf.panel.frame)) {
            return;
        }
        NSRect dockRect = NSZeroRect;
        if (event.type == NSEventTypeLeftMouseDown &&
            [[DockHoverMonitor sharedMonitor] findDockIconCocoaRect:&dockRect] &&
            NSPointInRect(mouse, NSInsetRect(dockRect, -6, -6))) {
            return;
        }
        strongSelf.lastGlobalHideTime = CFAbsoluteTimeGetCurrent();
        strongSelf.lastGlobalHideMouse = mouse;
        [strongSelf hide];
    }];

    self.localKeyMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent * _Nullable(NSEvent * _Nonnull event) {
        if (event.keyCode == 53) { // Esc
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf && !strongSelf.isSettingsOpen) {
                [strongSelf hide];
                return nil;
            }
        }
        return event;
    }];
}

- (void)removeDismissMonitors {
    if (self.globalClickMonitor) {
        [NSEvent removeMonitor:self.globalClickMonitor];
        self.globalClickMonitor = nil;
    }
    if (self.localKeyMonitor) {
        [NSEvent removeMonitor:self.localKeyMonitor];
        self.localKeyMonitor = nil;
    }
}

@end
