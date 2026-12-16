#import "pod.h"

UIVisualEffectView *GlassPanel(CGFloat radius) {
    UIVisualEffectView *v;
    if (NSClassFromString(@"UIGlassEffect")) {          // iOS 26 and later: Liquid Glass
        v = [[UIVisualEffectView alloc] initWithEffect:[UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular]];
        v.cornerConfiguration = [UICornerConfiguration configurationWithRadius:[UICornerRadius fixedRadius:radius]];
    } else {                                             // older iOS: frosted material
        v = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
        v.layer.cornerRadius = radius;
        v.clipsToBounds = YES;
    }
    return v;
}

@interface Backdrop ()
@property UIImageView *image;
@property UIVisualEffectView *blur;
@property NSArray<CAGradientLayer *> *blobs;
@end

@implementation Backdrop
+ (instancetype)fill:(UIView *)view {
    Backdrop *b = [[Backdrop alloc] initWithFrame:view.bounds];
    b.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [view insertSubview:b atIndex:0];
    return b;
}
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    self.backgroundColor = UIColor.blackColor;
    self.userInteractionEnabled = NO;
    self.clipsToBounds = YES;
    NSArray *colors = @[ [UIColor colorWithRed:0.16 green:0.42 blue:0.95 alpha:1],
                         [UIColor colorWithRed:0.56 green:0.22 blue:0.85 alpha:1],
                         [UIColor colorWithRed:0.05 green:0.62 blue:0.66 alpha:1] ];
    NSMutableArray *blobs = [NSMutableArray array];
    for (UIColor *c in colors) {
        CAGradientLayer *g = [CAGradientLayer layer];
        g.type = kCAGradientLayerRadial;
        g.colors = @[ (id)[c colorWithAlphaComponent:0.55].CGColor, (id)[c colorWithAlphaComponent:0].CGColor ];
        g.startPoint = CGPointMake(0.5, 0.5);
        g.endPoint = CGPointMake(1, 1);
        [self.layer addSublayer:g];
        [blobs addObject:g];
    }
    self.blobs = blobs;
    self.image = [UIImageView new];
    self.image.contentMode = UIViewContentModeScaleAspectFill;
    self.image.alpha = 0;
    [self addSubview:self.image];
    self.blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
    self.blur.hidden = YES;
    [self addSubview:self.blur];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height, d = MAX(w, h) * 0.85;
    CGPoint at[3] = { { w * 0.05, h * 0.12 }, { w, h * 0.45 }, { w * 0.2, h * 0.95 } };
    for (int i = 0; i < 3; i++) self.blobs[i].frame = CGRectMake(at[i].x - d / 2, at[i].y - d / 2, d, d);
    self.image.frame = self.bounds;
    self.blur.frame = self.bounds;
}
- (void)setArt:(UIImage *)art {
    _art = art;
    if (art) self.image.image = art;
    self.blur.hidden = !art;
    [UIView animateWithDuration:0.4 animations:^{ self.image.alpha = art ? 0.7 : 0; }];
}
@end
