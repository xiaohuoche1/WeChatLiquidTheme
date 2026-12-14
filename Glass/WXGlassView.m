#import "WXGlassView.h"
#import "WXTheme.h"
#import <objc/message.h>
#import <objc/runtime.h>

static const void *kWXGlassAssocKey = &kWXGlassAssocKey;
static const void *kWXHiddenBackgroundsKey = &kWXHiddenBackgroundsKey;

static NSHashTable<WXGlassView *> *sWXAllGlasses = nil;
static NSHashTable<UIView *> *sWXHosts = nil;

@interface WXGlassView ()

@property (nonatomic, strong) UIView *tintView;
@property (nonatomic, strong) CAGradientLayer *specularGradient;
@property (nonatomic, strong) CAShapeLayer *specularMask;
@property (nonatomic, strong) CAShapeLayer *edgeLayer;

@end

@implementation WXGlassView

+ (void)initialize {
    if (self == [WXGlassView class]) {
        sWXAllGlasses = [NSHashTable weakObjectsHashTable];
        sWXHosts = [NSHashTable weakObjectsHashTable];
    }
}

+ (Class)layerClass {
    return NSClassFromString(@"CABackdropLayer") ?: [CALayer class];
}

+ (instancetype)glassWithFrame:(CGRect)frame cornerRadius:(CGFloat)radius {
    WXGlassView *glass = [[WXGlassView alloc] initWithFrame:frame];
    glass.wxCornerRadius = radius;
    [glass refreshParameters];
    return glass;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.clipsToBounds = YES;
        if (@available(iOS 13.0, *)) {
            self.layer.cornerCurve = kCACornerCurveContinuous;
        }

        _tintView = [[UIView alloc] initWithFrame:self.bounds];
        _tintView.userInteractionEnabled = NO;
        _tintView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _tintView.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor * _Nonnull(UITraitCollection *traitCollection) {
            WXTheme *theme = [WXTheme shared];
            if (traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark) {
                return [UIColor colorWithWhite:0.0 alpha:theme.tintAlphaDark];
            }
            return [UIColor colorWithWhite:1.0 alpha:theme.tintAlphaLight];
        }];
        [self addSubview:_tintView];

        _specularGradient = [CAGradientLayer layer];
        _specularGradient.locations = @[@0.0, @0.14, @0.38, @0.62, @0.86, @1.0];
        _specularGradient.startPoint = CGPointMake(0.0, 0.0);
        _specularGradient.endPoint = CGPointMake(1.0, 1.0);
        _specularMask = [CAShapeLayer layer];
        _specularMask.fillColor = UIColor.clearColor.CGColor;
        _specularMask.strokeColor = UIColor.blackColor.CGColor;
        _specularMask.lineWidth = 1.4;
        _specularGradient.mask = _specularMask;
        [self.layer addSublayer:_specularGradient];

        _edgeLayer = [CAShapeLayer layer];
        _edgeLayer.fillColor = UIColor.clearColor.CGColor;
        _edgeLayer.lineWidth = 1.0;
        [self.layer addSublayer:_edgeLayer];

        [self updateSpecularColors];
        [self updateEdgeColor];
    }
    return self;
}

- (void)setWxCornerRadius:(CGFloat)wxCornerRadius {
    _wxCornerRadius = wxCornerRadius;
    self.layer.cornerRadius = wxCornerRadius;
    [self setNeedsLayout];
}

- (void)refreshParameters {
    WXTheme *theme = [WXTheme shared];
    _wxBlurRadius = theme.blurRadius;
    _wxSaturation = theme.saturation;
    _wxContrast = theme.contrast;
    _wxSpecularOpacity = theme.specularOpacity;
    [self updateSpecularColors];
    [self applyFilters];
    [self setNeedsLayout];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self applyFilters];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _tintView.frame = self.bounds;

    CGRect bounds = self.bounds;
    CGFloat radius = self.wxCornerRadius;
    if (radius <= 0.0) radius = self.layer.cornerRadius;

    _specularGradient.frame = bounds;
    CGRect inset = CGRectInset(bounds, 0.7, 0.7);
    _specularMask.frame = bounds;
    _specularMask.path = [UIBezierPath bezierPathWithRoundedRect:inset
                                                    cornerRadius:MAX(0.0, radius - 0.7)].CGPath;

    _edgeLayer.frame = bounds;
    _edgeLayer.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(bounds, 0.5, 0.5)
                                                cornerRadius:MAX(0.0, radius - 0.5)].CGPath;

    [self applyFilters];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (previousTraitCollection.userInterfaceStyle != self.traitCollection.userInterfaceStyle) {
        [self updateEdgeColor];
    }
}

- (void)updateSpecularColors {
    CGFloat a = self.wxSpecularOpacity;
    if (a <= 0.01) {
        _specularGradient.hidden = YES;
        return;
    }
    _specularGradient.hidden = NO;
    _specularGradient.colors = @[
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:a * 0.34].CGColor,
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:a * 0.12].CGColor,
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        (__bridge id)[UIColor colorWithWhite:0.0 alpha:a * 0.04].CGColor,
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:a * 0.10].CGColor,
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:a * 0.22].CGColor
    ];
}

- (void)updateEdgeColor {
    UIColor *color = [UIColor colorWithWhite:1.0 alpha:0.32];
    if (@available(iOS 13.0, *)) {
        color = [color resolvedColorWithTraitCollection:self.traitCollection];
    }
    _edgeLayer.strokeColor = color.CGColor;
}

- (void)applyFilters {
    CALayer *layer = self.layer;
    Class backdropClass = NSClassFromString(@"CABackdropLayer");
    if (!backdropClass || ![layer isKindOfClass:backdropClass]) return;

    @try {
        [layer setValue:@NO forKey:@"layerUsesCoreImageFilters"];
        [layer setValue:@YES forKey:@"windowServerAware"];
        [layer setValue:@(0.4) forKey:@"scale"];

        Class filterClass = NSClassFromString(@"CAFilter");
        if (!filterClass) return;

        NSMutableArray *filters = [NSMutableArray array];
        id (*msgSend)(id, SEL, NSString *) = (id (*)(id, SEL, NSString *))objc_msgSend;

        if (self.wxBlurRadius > 0.1) {
            id blur = msgSend(filterClass, NSSelectorFromString(@"filterWithType:"), @"gaussianBlur");
            if (blur) {
                @try { [blur setValue:@(self.wxBlurRadius) forKey:@"inputRadius"]; }
                @catch (__unused NSException *e) {}
                [filters addObject:blur];
            }
        }
        if (self.wxSaturation > 1.01) {
            id saturate = msgSend(filterClass, NSSelectorFromString(@"filterWithType:"), @"colorSaturate");
            if (saturate) {
                @try { [saturate setValue:@(self.wxSaturation) forKey:@"inputAmount"]; }
                @catch (__unused NSException *e) {}
                [filters addObject:saturate];
            }
        }
        if (fabs(self.wxContrast - 1.0) > 0.01) {
            id contrast = msgSend(filterClass, NSSelectorFromString(@"filterWithType:"), @"colorContrast");
            if (contrast) {
                @try { [contrast setValue:@(self.wxContrast) forKey:@"inputAmount"]; }
                @catch (__unused NSException *e) {}
                [filters addObject:contrast];
            }
        }
        layer.filters = filters;
    } @catch (NSException *exception) {
        [[WXTheme shared] log:@"applyFilters error: %@", exception.reason];
    }
}

#pragma mark - host installation

+ (void)applyToHost:(UIView *)host cornerRadius:(CGFloat)radius {
    if (!host || CGRectIsEmpty(host.bounds)) return;

    BOOL enabled = [WXTheme shared].enabled;
    WXGlassView *glass = objc_getAssociatedObject(host, kWXGlassAssocKey);

    if (enabled) {
        if (!glass) {
            glass = [[WXGlassView alloc] initWithFrame:host.bounds];
            glass.wxCornerRadius = radius;
            glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [host insertSubview:glass atIndex:0];
            objc_setAssociatedObject(host, kWXGlassAssocKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [sWXAllGlasses addObject:glass];
            [sWXHosts addObject:host];
            [self hideSystemBackgroundOfHost:host];
        }
        glass.frame = host.bounds;
        glass.wxCornerRadius = radius;
        glass.hidden = NO;
        [glass refreshParameters];
    } else {
        if (glass) glass.hidden = YES;
        NSArray<UIView *> *hidden = objc_getAssociatedObject(host, kWXHiddenBackgroundsKey);
        for (UIView *background in hidden) {
            background.hidden = NO;
        }
    }
}

+ (void)hideSystemBackgroundOfHost:(UIView *)host {
    NSMutableArray<UIView *> *hidden = objc_getAssociatedObject(host, kWXHiddenBackgroundsKey);
    if (!hidden) {
        hidden = [NSMutableArray array];
        objc_setAssociatedObject(host, kWXHiddenBackgroundsKey, hidden, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UIView *subview in host.subviews) {
        NSString *className = NSStringFromClass(subview.class);
        if ([className containsString:@"BarBackground"] && !subview.hidden) {
            subview.hidden = YES;
            [hidden addObject:subview];
        }
    }
}

+ (void)refreshAll {
    for (UIView *host in sWXHosts.allObjects) {
        CGFloat radius = 0.0;
        if ([host isKindOfClass:[UITabBar class]]) {
            radius = 0.0;
        }
        [self applyToHost:host cornerRadius:radius];
    }
    for (WXGlassView *glass in sWXAllGlasses.allObjects) {
        [glass refreshParameters];
    }
}

@end
