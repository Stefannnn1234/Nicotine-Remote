#import "pod.h"

double Num(id v, double d);
BOOL Yes(id v);
NSString *Str(id v);
NSArray *Arr(id v);
NSDictionary *Dict(id v);
NSString *ToHex(NSString *s);
NSData *DataFromHex(NSString *h);
NSString *TextFromHex(id h);
NSString *Title(NSString *key);
UILabel *Label(NSString *text, UIFont *font, UIColor *color);
UIFont *Small(void);
UIFont *Body(void);
UIStackView *HStack(NSArray *views, CGFloat gap);
UIStackView *VStack(NSArray *views, CGFloat gap);
UIStackView *Buttons(NSArray *views);
UIButton *Button(NSString *title, NSString *symbol, BOOL filled, void (^tap)(void));
void SetTitle(UIButton *b, NSString *title);
void SetMenu(UIButton *b, NSArray *keys, NSString *current, void (^pick)(NSString *));
UIButton *MenuButton(void);
UIView *Row(NSString *name, UIView *control);
UISwitch *Switch(void (^changed)(BOOL));
UISlider *Slider(float min, float max, void (^live)(float), void (^done)(float));
void ShareData(UIViewController *from, NSData *data, NSString *name);

/* One request to any pod. form == nil is a GET of ?action=status unless path has a query. */
void PodCall(NSURLSession *s, NSString *host, NSString *script, NSString *form, void (^done)(NSDictionary *));

@interface Screen : UIViewController
@property (copy) NSString *host;
@property UIStackView *stack;
@property UILabel *note;
@property NSTimer *timer;
@property NSURLSession *session;
@property Backdrop *backdrop;
@property int sending;
@property NSTimeInterval lastSend;
- (void)build;
- (void)refresh;
- (NSTimeInterval)interval;
- (UIStackView *)card:(NSString *)title views:(NSArray *)views;
- (void)problem:(NSString *)text;
- (NSURL *)url:(NSString *)path;
- (void)request:(NSURLRequest *)r done:(void (^)(NSDictionary *))done;
- (void)get:(NSString *)script then:(void (^)(NSDictionary *))then;
- (void)post:(NSString *)script body:(NSString *)body then:(void (^)(NSDictionary *))then;
- (void)upload:(NSString *)path data:(NSData *)data then:(void (^)(NSDictionary *))then;
- (void)confirm:(NSString *)message action:(NSString *)action run:(void (^)(void))run;
- (void)say:(NSString *)title text:(NSString *)text;
- (void)ask:(NSString *)title value:(NSString *)value secure:(BOOL)secure action:(NSString *)action then:(void (^)(NSString *))then;
@end

UIViewController *MakeRoomScreen(void);
void OpenTool(Screen *from, NSString *which);
UIViewController *MakeHouseVC(NSArray<NSString *> *hosts);
