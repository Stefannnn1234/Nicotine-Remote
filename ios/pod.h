#import <UIKit/UIKit.h>
NSString *PodName(NSString *host);
UIViewController *MakePodVC(NSString *host);
UIColor *Accent(void);

/* Soft colored background that gives the glass something to refract; optionally shows cover art. */
@interface Backdrop : UIView
@property (nonatomic) UIImage *art;
+ (instancetype)fill:(UIView *)view;
@end
UIVisualEffectView *GlassPanel(CGFloat radius);
