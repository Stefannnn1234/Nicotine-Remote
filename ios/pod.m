/* Native screens for one pod. Everything talks to the pod's /cgi-bin JSON interface. */
#import "common.h"

#pragma mark - Small helpers

double Num(id v, double d) { return [v isKindOfClass:NSNumber.class] || [v isKindOfClass:NSString.class] ? [v doubleValue] : d; }
BOOL Yes(id v) { return [v isKindOfClass:NSNumber.class] && [v boolValue]; }
NSString *Str(id v) { return [v isKindOfClass:NSString.class] ? v : @""; }
NSArray *Arr(id v) { return [v isKindOfClass:NSArray.class] ? v : @[]; }
NSDictionary *Dict(id v) { return [v isKindOfClass:NSDictionary.class] ? v : @{}; }
NSString *ToHex(NSString *s) {
    NSData *d = [s dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableString *h = [NSMutableString string];
    for (NSUInteger i = 0; i < d.length; i++) [h appendFormat:@"%02x", ((const uint8_t *)d.bytes)[i]];
    return h;
}
NSData *DataFromHex(NSString *h) {
    NSMutableData *d = [NSMutableData data];
    for (NSUInteger i = 0; i + 1 < h.length; i += 2) {
        unsigned v = 0;
        [[NSScanner scannerWithString:[h substringWithRange:NSMakeRange(i, 2)]] scanHexInt:&v];
        uint8_t b = v;
        [d appendBytes:&b length:1];
    }
    return d;
}
NSString *TextFromHex(id h) { return [[NSString alloc] initWithData:DataFromHex(Str(h)) encoding:NSUTF8StringEncoding] ?: @""; }
NSString *Title(NSString *key) {
    NSDictionary *n = @{ @"auto": @"Album artwork", @"nicotine": @"Nicotine", @"white": @"Warm white", @"custom": @"Your colors",
        @"blobs": @"Blobs", @"meter": @"Level meter", @"bands": @"Bass / mid / treble", @"off": @"React to music",
        @"breathe": @"Breathing", @"wave": @"Aurora wave", @"fl": @"Front left", @"fr": @"Front right", @"c": @"Center",
        @"lfe": @"Subwoofer", @"sl": @"Surround left", @"sr": @"Surround right", @"hl": @"Height left", @"hr": @"Height right" };
    return n[key] ?: (key.length ? key.capitalizedString : @"–");
}
static UIColor *ColorFromHex(NSString *h) {
    h = [h stringByReplacingOccurrencesOfString:@"#" withString:@""];
    unsigned v = 0;
    [[NSScanner scannerWithString:h] scanHexInt:&v];
    return [UIColor colorWithRed:((v >> 16) & 255) / 255.0 green:((v >> 8) & 255) / 255.0 blue:(v & 255) / 255.0 alpha:1];
}
static NSString *HexFromColor(UIColor *c) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [c getRed:&r green:&g blue:&b alpha:&a];
    int R = (int)lround(MAX(0, MIN(1, r)) * 255), G = (int)lround(MAX(0, MIN(1, g)) * 255), B = (int)lround(MAX(0, MIN(1, b)) * 255);
    return [NSString stringWithFormat:@"%02x%02x%02x", R, G, B];
}

UIColor *Accent(void) { return [UIColor colorWithRed:0.35 green:0.65 blue:1 alpha:1]; }

UILabel *Label(NSString *text, UIFont *font, UIColor *color) {
    UILabel *l = [UILabel new];
    l.text = text; l.font = font; l.textColor = color; l.numberOfLines = 0;
    return l;
}
UIStackView *HStack(NSArray *views, CGFloat gap) {
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:views];
    s.spacing = gap; s.alignment = UIStackViewAlignmentCenter;
    return s;
}
UIStackView *VStack(NSArray *views, CGFloat gap) {
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:views];
    s.axis = UILayoutConstraintAxisVertical; s.spacing = gap;
    return s;
}
UIButton *Button(NSString *title, NSString *symbol, BOOL filled, void (^tap)(void)) {
    UIButtonConfiguration *c = filled ? UIButtonConfiguration.filledButtonConfiguration : UIButtonConfiguration.grayButtonConfiguration;
    c.title = title;
    if (symbol) c.image = [UIImage systemImageNamed:symbol];
    c.imagePadding = 6;
    c.cornerStyle = UIButtonConfigurationCornerStyleLarge;
    UIButton *b = [UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a) { if (tap) tap(); }]];
    return b;
}
void SetTitle(UIButton *b, NSString *title) {
    UIButtonConfiguration *c = b.configuration;
    c.title = title;
    b.configuration = c;
}
void SetMenu(UIButton *b, NSArray *keys, NSString *current, void (^pick)(NSString *)) {
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *k in keys) {
        UIAction *a = [UIAction actionWithTitle:Title(k) image:nil identifier:nil handler:^(UIAction *x) { pick(k); }];
        a.state = [k isEqual:current] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:a];
    }
    b.menu = [UIMenu menuWithChildren:items];
    b.showsMenuAsPrimaryAction = YES;
    SetTitle(b, Title(current));
}
UIButton *MenuButton(void) { return Button(@"–", @"chevron.up.chevron.down", NO, nil); }
UIView *Row(NSString *name, UIView *control) {
    UILabel *l = Label(name, [UIFont preferredFontForTextStyle:UIFontTextStyleBody], UIColor.labelColor);
    [control setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [control setContentCompressionResistancePriority:UILayoutPriorityRequired - 1 forAxis:UILayoutConstraintAxisHorizontal];
    return HStack(@[l, control], 12);
}
UISwitch *Switch(void (^changed)(BOOL)) {
    UISwitch *s = [UISwitch new];
    s.onTintColor = Accent();
    [s addAction:[UIAction actionWithHandler:^(UIAction *a) { changed(((UISwitch *)a.sender).on); }] forControlEvents:UIControlEventValueChanged];
    return s;
}
/* A slider that reports once, when the finger lifts. */
UISlider *Slider(float min, float max, void (^live)(float), void (^done)(float)) {
    UISlider *s = [UISlider new];
    s.minimumValue = min; s.maximumValue = max; s.minimumTrackTintColor = Accent();
    s.continuous = YES;
    if (live) [s addAction:[UIAction actionWithHandler:^(UIAction *a) { live(((UISlider *)a.sender).value); }] forControlEvents:UIControlEventValueChanged];
    [s addAction:[UIAction actionWithHandler:^(UIAction *a) { done(((UISlider *)a.sender).value); }]
        forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
    return s;
}

UIFont *Small(void) { return [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote]; }
UIFont *Body(void) { return [UIFont preferredFontForTextStyle:UIFontTextStyleBody]; }
UIStackView *Buttons(NSArray *views) {
    UIStackView *s = HStack(views, 10);
    s.distribution = UIStackViewDistributionFillEqually;
    return s;
}
void ShareData(UIViewController *from, NSData *data, NSString *name) {
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:name.lastPathComponent]];
    [data writeToURL:file atomically:YES];
    UIActivityViewController *s = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
    s.popoverPresentationController.sourceView = from.view;
    s.popoverPresentationController.sourceRect = CGRectMake(from.view.bounds.size.width / 2, from.view.bounds.size.height / 2, 1, 1);
    [from presentViewController:s animated:YES completion:nil];
}
static NSDictionary *Answer(NSData *data, NSError *e) {
    id j = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [j isKindOfClass:NSDictionary.class] ? j
        : @{ @"ok": @NO, @"error": e.localizedDescription ?: @"The pod sent an answer this app doesn't understand." };
}
void PodCall(NSURLSession *s, NSString *host, NSString *script, NSString *form, void (^done)(NSDictionary *)) {
    NSString *path = [script containsString:@"?"] || form ? script : [script stringByAppendingString:@"?action=status"];
    NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"http://%@/cgi-bin/%@", host, path]];
    if (!u) { done(@{ @"ok": @NO, @"error": @"Bad address" }); return; }
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:u];
    r.timeoutInterval = 45;
    if (form) {
        r.HTTPMethod = @"POST";
        r.HTTPBody = [form dataUsingEncoding:NSUTF8StringEncoding];
        [r setValue:@"application/x-homepod" forHTTPHeaderField:@"Content-Type"];
    }
    [[s dataTaskWithRequest:r completionHandler:^(NSData *data, NSURLResponse *resp, NSError *e) {
        NSDictionary *d = Answer(data, e);
        dispatch_async(dispatch_get_main_queue(), ^{ done(d); });
    }] resume];
}

#pragma mark - Base screen: scrolling cards, polling, requests

@implementation Screen
- (void)build {}
- (void)refresh {}
- (NSTimeInterval)interval { return 5; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.backdrop = [Backdrop fill:self.view];
    NSURLSessionConfiguration *c = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    c.timeoutIntervalForRequest = 20;
    self.session = [NSURLSession sessionWithConfiguration:c];
    UIScrollView *scroll = [UIScrollView new];
    scroll.alwaysBounceVertical = YES;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.stack = VStack(@[], 16);
    self.note = Label(@"", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.systemOrangeColor);
    self.note.textAlignment = NSTextAlignmentCenter;
    self.note.hidden = YES;
    [self.stack addArrangedSubview:self.note];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    self.stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];
    [scroll addSubview:self.stack];
    UILayoutGuide *g = self.view.safeAreaLayoutGuide, *cg = scroll.contentLayoutGuide, *fg = scroll.frameLayoutGuide;
    UILayoutGuide *r = self.view.readableContentGuide;
    /* The card column's edges are pinned to the screen, so its width never depends on what the cards contain. */
    [NSLayoutConstraint activateConstraints:@[
        /* Edge to edge, so content slides under the glass bars. */
        [scroll.topAnchor constraintEqualToAnchor:self.view.topAnchor], [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:g.leadingAnchor], [scroll.trailingAnchor constraintEqualToAnchor:g.trailingAnchor],
        [cg.widthAnchor constraintEqualToAnchor:fg.widthAnchor],
        [self.stack.topAnchor constraintEqualToAnchor:cg.topAnchor constant:12],
        [self.stack.bottomAnchor constraintEqualToAnchor:cg.bottomAnchor constant:-24],
        [self.stack.leadingAnchor constraintEqualToAnchor:r.leadingAnchor],
        [self.stack.trailingAnchor constraintEqualToAnchor:r.trailingAnchor]]];
    [self build];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refresh];
    __weak Screen *weak = self;
    [self.timer invalidate];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:self.interval repeats:YES block:^(NSTimer *t) {
        if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) [weak refresh];
    }];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.timer invalidate];
}
- (UIStackView *)card:(NSString *)title views:(NSArray *)views {
    UIStackView *s = VStack(views, 14);
    if (title) [s insertArrangedSubview:Label(title.uppercaseString, [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold],
        UIColor.secondaryLabelColor) atIndex:0];
    s.layoutMarginsRelativeArrangement = YES;
    s.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(16, 16, 16, 16);
    UIVisualEffectView *panel = GlassPanel(26);
    s.translatesAutoresizingMaskIntoConstraints = NO;
    [panel.contentView addSubview:s];
    [NSLayoutConstraint activateConstraints:@[
        [s.topAnchor constraintEqualToAnchor:panel.contentView.topAnchor], [s.bottomAnchor constraintEqualToAnchor:panel.contentView.bottomAnchor],
        [s.leadingAnchor constraintEqualToAnchor:panel.contentView.leadingAnchor], [s.trailingAnchor constraintEqualToAnchor:panel.contentView.trailingAnchor]]];
    [self.stack addArrangedSubview:panel];
    return s;
}
- (void)upload:(NSString *)path data:(NSData *)data then:(void (^)(NSDictionary *))then {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[self url:[@"/cgi-bin/" stringByAppendingString:path]]];
    r.HTTPMethod = @"POST";
    r.timeoutInterval = 170;
    r.HTTPBody = data;
    [r setValue:@"application/x-homepod" forHTTPHeaderField:@"Content-Type"];
    [self request:r done:then];
}
- (void)say:(NSString *)title text:(NSString *)text {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:text preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)ask:(NSString *)title value:(NSString *)value secure:(BOOL)secure action:(NSString *)action then:(void (^)(NSString *))then {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *t) {
        t.text = value; t.secureTextEntry = secure;
        t.autocorrectionType = UITextAutocorrectionTypeNo; t.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:action style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { then(a.textFields[0].text); }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)problem:(NSString *)text { self.note.text = text; self.note.hidden = !text.length; }
- (NSURL *)url:(NSString *)path { return [NSURL URLWithString:[NSString stringWithFormat:@"http://%@%@", self.host, path]]; }
- (void)request:(NSURLRequest *)r done:(void (^)(NSDictionary *))done {
    [[self.session dataTaskWithRequest:r completionHandler:^(NSData *data, NSURLResponse *resp, NSError *e) {
        id j = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSDictionary *d = [j isKindOfClass:NSDictionary.class] ? j
            : @{ @"ok": @NO, @"error": e.localizedDescription ?: @"The pod sent an answer this app doesn't understand." };
        dispatch_async(dispatch_get_main_queue(), ^{ done(d); });
    }] resume];
}
/* Poll. Answers that arrive while (or right after) you change something are dropped. */
- (void)get:(NSString *)script then:(void (^)(NSDictionary *))then {
    NSURL *u = [self url:[NSString stringWithFormat:@"/cgi-bin/%@?action=status", script]];
    if (!u) return;
    NSTimeInterval started = NSDate.timeIntervalSinceReferenceDate;
    [self request:[NSURLRequest requestWithURL:u] done:^(NSDictionary *d) {
        if (self.sending || self.lastSend > started) return;
        if (!Yes(d[@"ok"])) { [self problem:Str(d[@"error"])]; return; }
        [self problem:nil];
        then(d);
    }];
}
- (void)post:(NSString *)script body:(NSString *)body then:(void (^)(NSDictionary *))then {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[self url:[@"/cgi-bin/" stringByAppendingString:script]]];
    r.HTTPMethod = @"POST";
    r.timeoutInterval = 45;
    r.HTTPBody = [body dataUsingEncoding:NSUTF8StringEncoding];
    [r setValue:@"application/x-homepod" forHTTPHeaderField:@"Content-Type"];
    self.sending++;
    [self request:r done:^(NSDictionary *d) {
        self.sending--;
        self.lastSend = NSDate.timeIntervalSinceReferenceDate;
        BOOL ok = Yes(d[@"ok"]);
        [self problem:ok ? nil : Str(d[@"error"])];
        if (then) then(d);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self refresh]; });
    }];
}
- (void)confirm:(NSString *)message action:(NSString *)action run:(void (^)(void))run {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:action style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { run(); }]];
    [self presentViewController:a animated:YES completion:nil];
}
@end

#pragma mark - Now Playing

@interface Playing : Screen
@property UIImageView *art;
@property UILabel *track, *artist, *times, *volText;
@property UIProgressView *progress;
@property UIButton *prev, *play, *next, *mute;
@property UISlider *volume;
@property (copy) NSString *coverPath;
@property NSDictionary *now;
@property double skew;
@end

@implementation Playing
- (NSTimeInterval)interval { return 3; }
- (void)build {
    self.art = [UIImageView new];
    self.art.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    self.art.layer.cornerRadius = 24;
    self.art.clipsToBounds = YES;
    self.art.tintColor = UIColor.tertiaryLabelColor;
    self.art.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *holder = [UIView new];
    [holder addSubview:self.art];
    NSLayoutConstraint *w = [self.art.widthAnchor constraintEqualToAnchor:holder.widthAnchor multiplier:0.86];
    w.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        w, [self.art.widthAnchor constraintLessThanOrEqualToConstant:360],
        [self.art.heightAnchor constraintEqualToAnchor:self.art.widthAnchor],
        [self.art.centerXAnchor constraintEqualToAnchor:holder.centerXAnchor],
        [self.art.topAnchor constraintEqualToAnchor:holder.topAnchor],
        [self.art.bottomAnchor constraintEqualToAnchor:holder.bottomAnchor]]];
    [self placeholder];
    self.track = Label(@"Nothing playing", [UIFont systemFontOfSize:22 weight:UIFontWeightBold], UIColor.labelColor);
    self.artist = Label(@" ", [UIFont systemFontOfSize:17], Accent());
    self.times = Label(@" ", [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular], UIColor.secondaryLabelColor);
    self.track.textAlignment = self.artist.textAlignment = self.times.textAlignment = NSTextAlignmentCenter;
    self.progress = [UIProgressView new];
    self.progress.progressTintColor = Accent();
    __weak Playing *me = self;
    self.prev = Button(nil, @"backward.fill", NO, ^{ [me transport:@"previous"]; });
    self.play = Button(nil, @"playpause.fill", YES, ^{ [me transport:@"playpause"]; });
    self.next = Button(nil, @"forward.fill", NO, ^{ [me transport:@"next"]; });
    if (NSClassFromString(@"UIGlassEffect")) {
        for (UIButton *b in @[self.prev, self.play, self.next]) {
            UIButtonConfiguration *c = b == self.play ? UIButtonConfiguration.prominentGlassButtonConfiguration
                                                      : UIButtonConfiguration.glassButtonConfiguration;
            c.image = b.configuration.image;
            b.configuration = c;
        }
    }
    UIStackView *buttons = HStack(@[self.prev, self.play, self.next], 14);
    buttons.distribution = UIStackViewDistributionFillEqually;
    [buttons.heightAnchor constraintEqualToConstant:56].active = YES;
    buttons.alignment = UIStackViewAlignmentFill;
    self.volume = Slider(0, 100, ^(float v) { me.volText.text = [NSString stringWithFormat:@"%.0f%%", v]; }, ^(float v) {
        [me post:@"speaker.cgi" body:[NSString stringWithFormat:@"action=volume&pct=%.0f", v] then:nil];
    });
    self.volText = Label(@"–", [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightSemibold], UIColor.secondaryLabelColor);
    [self.volText.widthAnchor constraintEqualToConstant:46].active = YES;
    self.volText.textAlignment = NSTextAlignmentRight;
    self.mute = Button(nil, @"speaker.wave.2.fill", NO, ^{ [me post:@"speaker.cgi" body:@"action=mute&state=toggle" then:nil]; });
    [self.stack addArrangedSubview:holder];
    [self.stack addArrangedSubview:VStack(@[self.track, self.artist], 4)];
    [self.stack addArrangedSubview:VStack(@[self.progress, self.times], 8)];
    [self.stack addArrangedSubview:buttons];
    [self card:@"Volume" views:@[HStack(@[self.mute, self.volume, self.volText], 10)]];
}
- (void)placeholder {
    self.art.contentMode = UIViewContentModeCenter;
    self.art.image = [UIImage systemImageNamed:@"music.note"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:80]];
}
- (void)transport:(NSString *)cmd {
    [self post:@"nowplaying.cgi" body:[@"action=transport&cmd=" stringByAppendingString:cmd] then:nil];
}
- (void)cover:(NSString *)path {
    if ([path isEqual:self.coverPath]) return;
    self.coverPath = path;
    [self placeholder];
    self.backdrop.art = nil;
    if (![path hasPrefix:@"/cover/"]) return;
    NSURL *u = [self url:path];
    if (!u) return;
    [[self.session dataTaskWithURL:u completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        UIImage *img = d ? [UIImage imageWithData:d] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!img) { self.coverPath = nil; return; }
            if (![path isEqual:self.coverPath]) return;
            self.art.contentMode = UIViewContentModeScaleAspectFill;
            self.art.image = img;
            self.backdrop.art = img;
        });
    }] resume];
}
- (void)refresh {
    [self tick];
    [self get:@"nowplaying.cgi" then:^(NSDictionary *d) {
        self.now = Dict(d[@"now"]);
        self.skew = Num(d[@"time"], 0) - NSDate.date.timeIntervalSince1970;
        BOOL idle = [Str(self.now[@"source"]) isEqual:@"none"];
        NSString *t = Str(self.now[@"title"]);
        self.track.text = idle ? @"Nothing playing" : (t.length ? t : @"Playing");
        NSString *ar = Str(self.now[@"artist"]), *al = Str(self.now[@"album"]);
        self.artist.text = ar.length && al.length ? [NSString stringWithFormat:@"%@ — %@", ar, al] : (ar.length ? ar : @" ");
        [self cover:idle ? @"" : Str(self.now[@"cover"])];
        NSDictionary *can = Dict(d[@"can"]);
        self.prev.enabled = Yes(can[@"previous"]);
        self.play.enabled = Yes(can[@"playpause"]);
        self.next.enabled = Yes(can[@"next"]);
        UIButtonConfiguration *c = self.play.configuration;
        c.image = [UIImage systemImageNamed:[Str(self.now[@"state"]) isEqual:@"playing"] ? @"pause.fill" : @"play.fill"];
        self.play.configuration = c;
        c = self.mute.configuration;
        c.image = [UIImage systemImageNamed:Yes(d[@"muted"]) ? @"speaker.slash.fill" : @"speaker.wave.2.fill"];
        self.mute.configuration = c;
        BOOL has = [d[@"volume"] isKindOfClass:NSNumber.class];
        self.volume.enabled = has;
        if (has && !self.volume.tracking) {
            self.volume.value = Num(d[@"volume"], 0);
            self.volText.text = [NSString stringWithFormat:@"%.0f%%", Num(d[@"volume"], 0)];
        }
        [self tick];
    }];
}
- (void)tick {
    double len = Num(self.now[@"duration"], 0), pos = Num(self.now[@"position"], 0);
    if ([Str(self.now[@"state"]) isEqual:@"playing"])
        pos += NSDate.date.timeIntervalSince1970 + self.skew - Num(self.now[@"position_at"], 0);
    if (len <= 0) { self.progress.progress = 0; self.times.text = @" "; return; }
    pos = MAX(0, MIN(len, pos));
    self.progress.progress = pos / len;
    self.times.text = [NSString stringWithFormat:@"%d:%02d / %d:%02d", (int)pos / 60, (int)pos % 60, (int)len / 60, (int)len % 60];
}
@end

#pragma mark - Equalizer control

static const double kHz[10] = { 31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000 };
static NSString *BandType(int i) { return i == 0 ? @"lowshelf" : i == 9 ? @"highshelf" : @"peak"; }
static double BandQ(int i) { return i == 0 || i == 9 ? 0.71 : 1.41; }

/* RBJ cookbook filters, as the speaker runs them: used to leave headroom for boosts. */
static double MagDb(int i, double db, double f) {
    double fs = 48000, A = pow(10, db / 40), w0 = 2 * M_PI * kHz[i] / fs, cw = cos(w0), al = sin(w0) / (2 * BandQ(i));
    double b0, b1, b2, a0, a1, a2, k = 2 * sqrt(A) * al;
    if (i == 0) {
        b0 = A*((A+1)-(A-1)*cw+k); b1 = 2*A*((A-1)-(A+1)*cw); b2 = A*((A+1)-(A-1)*cw-k);
        a0 = (A+1)+(A-1)*cw+k; a1 = -2*((A-1)+(A+1)*cw); a2 = (A+1)+(A-1)*cw-k;
    } else if (i == 9) {
        b0 = A*((A+1)+(A-1)*cw+k); b1 = -2*A*((A-1)+(A+1)*cw); b2 = A*((A+1)+(A-1)*cw-k);
        a0 = (A+1)-(A-1)*cw+k; a1 = 2*((A-1)-(A+1)*cw); a2 = (A+1)-(A-1)*cw-k;
    } else {
        b0 = 1+al*A; b1 = -2*cw; b2 = 1-al*A; a0 = 1+al/A; a1 = -2*cw; a2 = 1-al/A;
    }
    b0 /= a0; b1 /= a0; b2 /= a0; a1 /= a0; a2 /= a0;
    double s = sin(M_PI * f / fs), p = s * s, bs = b0+b1+b2, as = 1+a1+a2;
    double num = bs*bs - 4*(b0*b1 + 4*b0*b2 + b1*b2)*p + 16*b0*b2*p*p;
    double den = as*as - 4*(a1 + 4*a2 + a1*a2)*p + 16*a2*p*p;
    return 10 * log10(num / den);
}
static double PeakDb(const double *g) {
    double m = 0;
    for (int n = 0; n <= 2000; n++) {
        double f = pow(24000, n / 2000.0), s = 0;
        for (int i = 0; i < 10; i++) if (g[i]) s += MagDb(i, g[i], f);
        if (s > m) m = s;
    }
    return MIN(12, ceil(m * 10 - 1e-6) / 10);
}

@interface EQView : UIControl { @public double gain[10]; }
@property BOOL dragging;
@property int band;
@end

@implementation EQView
- (instancetype)init {
    self = [super initWithFrame:CGRectZero];
    self.backgroundColor = UIColor.clearColor;
    self.contentMode = UIViewContentModeRedraw;
    /* A zero-delay press wins over the scroll view, so a drag moves the band, not the page. */
    UILongPressGestureRecognizer *g = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
    g.minimumPressDuration = 0.05;
    [self addGestureRecognizer:g];
    [self.heightAnchor constraintEqualToConstant:220].active = YES;
    return self;
}
- (CGFloat)yFor:(double)db { return 24 + (6 - db) / 18 * (self.bounds.size.height - 48); }
- (void)drag:(UILongPressGestureRecognizer *)g {
    CGPoint p = [g locationInView:self];
    if (g.state == UIGestureRecognizerStateBegan) {
        self.dragging = YES;
        self.band = MAX(0, MIN(9, (int)(p.x / (self.bounds.size.width / 10))));
    }
    double db = 6 - (p.y - 24) / (self.bounds.size.height - 48) * 18;
    gain[self.band] = MAX(-12, MIN(6, round(db * 2) / 2));
    [self setNeedsDisplay];
    if (g.state == UIGestureRecognizerStateEnded) {
        self.dragging = NO;
        [self sendActionsForControlEvents:UIControlEventValueChanged];
    } else if (g.state == UIGestureRecognizerStateCancelled || g.state == UIGestureRecognizerStateFailed) self.dragging = NO;
}
- (void)drawRect:(CGRect)rect {
    CGFloat col = self.bounds.size.width / 10, zero = [self yFor:0];
    NSDictionary *small = @{ NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightRegular],
                             NSForegroundColorAttributeName: UIColor.secondaryLabelColor };
    NSArray *names = @[@"31", @"62", @"125", @"250", @"500", @"1k", @"2k", @"4k", @"8k", @"16k"];
    for (int i = 0; i < 10; i++) {
        CGFloat x = col * i + col / 2, y = [self yFor:gain[i]];
        [UIColor.tertiarySystemFillColor setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x - 3, [self yFor:6], 6, [self yFor:-12] - [self yFor:6]) cornerRadius:3] fill];
        [Accent() setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x - 3, MIN(y, zero), 6, MAX(2, fabs(y - zero))) cornerRadius:3] fill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x - 9, y - 9, 18, 18)] fill];
        NSString *v = [NSString stringWithFormat:gain[i] ? @"%+g" : @"%g", gain[i]];
        CGSize s = [v sizeWithAttributes:small];
        [v drawAtPoint:CGPointMake(x - s.width / 2, 2) withAttributes:small];
        s = [names[i] sizeWithAttributes:small];
        [names[i] drawAtPoint:CGPointMake(x - s.width / 2, self.bounds.size.height - 14) withAttributes:small];
    }
}
@end

#pragma mark - Sound

@interface Sound : Screen
@property UISwitch *eqOn, *loud, *bass;
@property UIButton *preset, *placement, *channels;
@property EQView *eq;
@property UISlider *ambient, *front;
@property UILabel *ambientText, *frontText, *syncText;
@property UIStepper *sync;
@property UIView *syncCard;
@end

@implementation Sound
static NSArray *Presets(void) {
    NSArray *mine = [NSUserDefaults.standardUserDefaults arrayForKey:@"eqPresets"] ?: @[];
    return [@[ @[@"Flat", @[@0,@0,@0,@0,@0,@0,@0,@0,@0,@0]], @[@"Bass boost", @[@5,@4,@3,@1.5,@0,@0,@0,@0,@0,@0]],
        @[@"Bass cut", @[@-6,@-5,@-3,@-1.5,@0,@0,@0,@0,@0,@0]], @[@"Vocal", @[@-2,@-2,@-1,@0,@1,@2,@3,@2,@0,@-1]],
        @[@"Treble lift", @[@0,@0,@0,@0,@0,@0,@1,@2,@3,@4]], @[@"Late night", @[@-8,@-6,@-4,@-2,@0,@0,@1,@1,@0,@-1]],
        @[@"Rock", @[@4,@3,@1.5,@-1,@-2,@-0.5,@1.5,@3,@3.5,@3]], @[@"Pop", @[@-1,@1,@2.5,@3,@2,@0,@-1,@-1,@0,@0]],
        @[@"Hip-hop", @[@5,@4.5,@2,@0.5,@-0.5,@0,@0.5,@0,@1,@1.5]], @[@"Electronic", @[@4.5,@3.5,@1,@0,@-1.5,@0.5,@0,@1.5,@3,@3.5]],
        @[@"Jazz", @[@2,@1.5,@0.5,@1,@-1,@-1,@0,@1,@2,@2.5]], @[@"Classical", @[@3,@2,@1.5,@1,@0,@0,@0,@0.5,@1.5,@2.5]],
        @[@"Acoustic", @[@3,@2.5,@2,@0.5,@1,@1,@1.5,@2,@2.5,@2]], @[@"Speech", @[@-6,@-5,@-3,@0,@1.5,@3,@3.5,@2.5,@0,@-2]],
        @[@"Warm", @[@2,@2,@1.5,@1,@0,@-1,@-2,@-3,@-4,@-5]], @[@"Bright", @[@-2,@-1.5,@-1,@0,@0,@1,@2,@3.5,@4.5,@5]],
        @[@"Loudness smile", @[@4,@3,@1,@-1,@-2,@-2,@-0.5,@1.5,@3.5,@4.5]] ] arrayByAddingObjectsFromArray:mine];
}
- (void)set:(NSArray<NSArray *> *)pairs {
    NSMutableString *body = [NSMutableString stringWithString:@"action=set"];
    int n = 1;
    for (NSArray *p in pairs) { [body appendFormat:@"&k%d=%@&v%d=%@", n, p[0], n, ToHex(p[1])]; n++; }
    [self post:@"sound.cgi" body:body then:nil];
}
- (void)sendEQ {
    NSMutableArray *p = [NSMutableArray arrayWithObject:@[@"eq", @"1"]];
    double peak = PeakDb(self.eq->gain);
    [p addObject:@[@"eq_pre", [NSString stringWithFormat:@"%g", peak > 0 ? -peak : 0]]];
    for (int i = 0; i < 10; i++) {
        NSString *v = self.eq->gain[i] ? [NSString stringWithFormat:@"%@,%.0f,%g,%g", BandType(i), kHz[i], self.eq->gain[i], BandQ(i)] : @"off";
        [p addObject:@[[NSString stringWithFormat:@"eq%d", i], v]];
    }
    self.eqOn.on = YES;
    [self showPreset];
    [self set:p];
}
- (void)savePreset {
    NSMutableArray *g = [NSMutableArray array];
    for (int i = 0; i < 10; i++) [g addObject:@(self.eq->gain[i])];
    [self ask:@"Name this preset" value:@"" secure:NO action:@"Save" then:^(NSString *name) {
        if (!name.length) return;
        NSMutableArray *mine = [([NSUserDefaults.standardUserDefaults arrayForKey:@"eqPresets"] ?: @[]) mutableCopy];
        for (NSArray *p in mine.copy) if ([p[0] isEqual:name]) [mine removeObject:p];
        [mine addObject:@[name, g]];
        [NSUserDefaults.standardUserDefaults setObject:mine forKey:@"eqPresets"];
        [self showPreset];
    }];
}
- (void)deletePreset {
    NSArray *mine = [NSUserDefaults.standardUserDefaults arrayForKey:@"eqPresets"] ?: @[];
    if (!mine.count) { [self say:@"No presets of your own" text:@"Save one first."]; return; }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Delete which preset?" message:nil preferredStyle:UIAlertControllerStyleAlert];
    for (NSArray *p in mine) [a addAction:[UIAlertAction actionWithTitle:p[0] style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
        NSMutableArray *m = [mine mutableCopy];
        [m removeObject:p];
        [NSUserDefaults.standardUserDefaults setObject:m forKey:@"eqPresets"];
        [self showPreset];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)showPreset {
    NSString *name = @"Custom";
    for (NSArray *p in Presets()) {
        BOOL same = YES;
        for (int i = 0; i < 10; i++) if (fabs([p[1][i] doubleValue] - self.eq->gain[i]) > 0.05) same = NO;
        if (same) name = p[0];
    }
    NSMutableArray *items = [NSMutableArray array];
    __weak Sound *me = self;
    for (NSArray *p in Presets()) {
        UIAction *a = [UIAction actionWithTitle:p[0] image:nil identifier:nil handler:^(UIAction *x) {
            for (int i = 0; i < 10; i++) me.eq->gain[i] = [p[1][i] doubleValue];
            [me.eq setNeedsDisplay];
            [me sendEQ];
        }];
        a.state = [name isEqual:p[0]] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:a];
    }
    self.preset.menu = [UIMenu menuWithChildren:items];
    self.preset.showsMenuAsPrimaryAction = YES;
    SetTitle(self.preset, name);
}
- (void)build {
    __weak Sound *me = self;
    self.eqOn = Switch(^(BOOL on) { [me set:@[@[@"eq", on ? @"1" : @"0"]]]; });
    self.preset = MenuButton();
    self.eq = [EQView new];
    [self.eq addAction:[UIAction actionWithHandler:^(UIAction *a) { [me sendEQ]; }] forControlEvents:UIControlEventValueChanged];
    UIButton *keep = Button(@"Save as preset", @"plus.square.on.square", NO, ^{ [me savePreset]; });
    UIButton *drop = Button(@"Delete preset", @"trash", NO, ^{ [me deletePreset]; });
    [self card:@"Equalizer" views:@[Row(@"Equalizer", self.eqOn), Row(@"Preset", self.preset), self.eq, Buttons(@[keep, drop])]];
    [self showPreset];

    self.loud = Switch(^(BOOL on) { [me set:@[@[@"loudness", on ? @"auto" : @"off"]]]; });
    self.bass = Switch(^(BOOL on) { [me set:@[@[@"reduce_bass", on ? @"1" : @"0"]]]; });
    self.placement = MenuButton();
    self.channels = MenuButton();
    [self card:@"Sound" views:@[Row(@"Loudness", self.loud), Row(@"Reduce bass", self.bass),
        Row(@"Placement", self.placement), Row(@"Channels", self.channels)]];

    self.ambientText = Label(@"–", [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightRegular], UIColor.secondaryLabelColor);
    self.ambient = Slider(-12, 6, ^(float v) { me.ambientText.text = [NSString stringWithFormat:@"%+.1f dB", v]; },
        ^(float v) { [me set:@[@[@"ambient_db", [NSString stringWithFormat:@"%.1f", v]]]]; });
    self.frontText = Label(@"–", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    self.front = Slider(0, 359, ^(float v) { [me showFront:v]; },
        ^(float v) { [me set:@[@[@"front_deg", [NSString stringWithFormat:@"%.1f", v]]]]; });
    NSMutableArray *tweeters = [NSMutableArray array], *tests = [NSMutableArray array];
    for (int k = 1; k <= 7; k++) {
        double deg = round((k - 1) * 3600.0 / 7) / 10;
        NSString *n = [NSString stringWithFormat:@"%d", k];
        UIButton *b = Button(n, nil, NO, ^{
            me.front.value = deg; [me showFront:deg];
            [me set:@[@[@"front_deg", [NSString stringWithFormat:@"%.1f", deg]]]];
        });
        UIButton *t = Button(n, nil, NO, ^{ [me post:@"sound.cgi" body:[NSString stringWithFormat:@"action=identify&slot=%d", k] then:nil]; });
        for (UIButton *x in @[b, t]) {
            UIButtonConfiguration *c = x.configuration;
            c.contentInsets = NSDirectionalEdgeInsetsMake(8, 0, 8, 0);
            x.configuration = c;
        }
        [tweeters addObject:b]; [tests addObject:t];
    }
    UIStackView *a = HStack(tweeters, 5), *t = HStack(tests, 5);
    a.distribution = t.distribution = UIStackViewDistributionFillEqually;
    UIFont *small = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    [self card:@"Soundstage" views:@[Row(@"Ambience", self.ambientText), self.ambient,
        Label(@"Tweeter facing the room", small, UIColor.labelColor), a, self.front, self.frontText,
        Label(@"Test a tweeter (play something first)", small, UIColor.labelColor), t]];

    self.syncText = Label(@"0 ms", [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightRegular], UIColor.secondaryLabelColor);
    self.sync = [UIStepper new];
    self.sync.minimumValue = -150; self.sync.maximumValue = 300; self.sync.stepValue = 10;
    [self.sync addAction:[UIAction actionWithHandler:^(UIAction *x) {
        NSString *v = [NSString stringWithFormat:@"%.0f", me.sync.value];
        me.syncText.text = [v stringByAppendingString:@" ms"];
        [me set:@[@[@"sync_ms", v]]];
    }] forControlEvents:UIControlEventValueChanged];
    self.syncCard = [self card:@"AirPlay timing" views:@[Row(@"Trim", HStack(@[self.syncText, self.sync], 12))]].superview.superview;
    self.syncCard.hidden = YES;   // only builds that report a trim get it
}
- (void)showFront:(double)deg {
    double step = 360.0 / 7;
    int near = (int)lround(deg / step) % 7 + 1;
    self.frontText.text = [NSString stringWithFormat:@"%.0f° from tweeter 1, nearest is tweeter %d", deg, near];
}
- (void)refresh {
    [self get:@"sound.cgi" then:^(NSDictionary *d) {
        NSDictionary *s = Dict(d[@"sound"]);
        if (self.eq.dragging) return;
        self.eqOn.on = Num(s[@"eq"], 0) == 1;
        self.loud.on = ![Str(s[@"loudness"]) isEqual:@"off"];
        self.bass.on = Num(s[@"reduce_bass"], 0) == 1;
        NSArray *bands = Arr(s[@"eq_bands"]);
        for (int i = 0; i < 10; i++) self.eq->gain[i] = i < (int)bands.count ? Num(Dict(bands[i])[@"db"], 0) : 0;
        [self.eq setNeedsDisplay];
        [self showPreset];
        __weak Sound *me = self;
        SetMenu(self.placement, @[@"free", @"wall", @"book"], Str(s[@"placement"]), ^(NSString *k) {
            SetTitle(me.placement, Title(k)); [me set:@[@[@"placement", k]]];
        });
        SetMenu(self.channels, @[@"stereo", @"mono", @"left", @"right"], Str(s[@"channels"]), ^(NSString *k) {
            SetTitle(me.channels, Title(k)); [me set:@[@[@"channels", k]]];
        });
        if (!self.ambient.tracking) {
            self.ambient.value = Num(s[@"ambient_db"], 0);
            self.ambientText.text = [NSString stringWithFormat:@"%+.1f dB", Num(s[@"ambient_db"], 0)];
        }
        if (!self.front.tracking) { self.front.value = Num(s[@"front_deg"], 0); [self showFront:self.front.value]; }
        self.syncCard.hidden = ![s[@"sync_ms"] isKindOfClass:NSNumber.class];
        self.sync.value = Num(s[@"sync_ms"], 0);
        self.syncText.text = [NSString stringWithFormat:@"%.0f ms", self.sync.value];
    }];
}
@end

#pragma mark - Sound Glow

@interface Glow : Screen <UIColorPickerViewControllerDelegate>
@property UISwitch *on, *touch, *lights;
@property UISlider *brightness;
@property UILabel *brightnessText, *stateText;
@property UIButton *palette, *mode, *effect;
@property UIStackView *swatches;
@property NSMutableArray<NSString *> *colors;
@end

@implementation Glow
- (void)set:(NSString *)kv { [self post:@"glow.cgi" body:[@"action=set&" stringByAppendingString:kv] then:nil]; }
- (void)build {
    __weak Glow *me = self;
    self.colors = [NSMutableArray array];
    self.on = Switch(^(BOOL v) { [me post:@"glow.cgi" body:v ? @"action=on" : @"action=off" then:nil]; });
    self.stateText = Label(@" ", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor);
    self.brightnessText = Label(@"–", [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightRegular], UIColor.secondaryLabelColor);
    self.brightness = Slider(1, 100, ^(float v) { me.brightnessText.text = [NSString stringWithFormat:@"%.0f%%", v]; },
        ^(float v) { [me set:[NSString stringWithFormat:@"brightness=%.0f", v]]; });
    [self card:@"Sound Glow" views:@[Row(@"Sound Glow", self.on), self.stateText, Row(@"Brightness", self.brightnessText), self.brightness]];
    self.palette = MenuButton(); self.mode = MenuButton(); self.effect = MenuButton();
    [self card:@"Look" views:@[Row(@"Colors", self.palette), Row(@"Animation", self.mode), Row(@"Always-on effect", self.effect)]];
    self.swatches = HStack(@[], 8);
    UIScrollView *strip = [UIScrollView new];
    strip.showsHorizontalScrollIndicator = NO;
    self.swatches.translatesAutoresizingMaskIntoConstraints = NO;
    [strip addSubview:self.swatches];
    [NSLayoutConstraint activateConstraints:@[
        [self.swatches.topAnchor constraintEqualToAnchor:strip.contentLayoutGuide.topAnchor],
        [self.swatches.bottomAnchor constraintEqualToAnchor:strip.contentLayoutGuide.bottomAnchor],
        [self.swatches.leadingAnchor constraintEqualToAnchor:strip.contentLayoutGuide.leadingAnchor],
        [self.swatches.trailingAnchor constraintEqualToAnchor:strip.contentLayoutGuide.trailingAnchor],
        [self.swatches.heightAnchor constraintEqualToAnchor:strip.frameLayoutGuide.heightAnchor],
        [strip.heightAnchor constraintEqualToConstant:40]]];
    UIButton *add = Button(@"Add color", @"plus", YES, ^{
        UIColorPickerViewController *p = [UIColorPickerViewController new];
        p.supportsAlpha = NO;
        p.delegate = me;
        [me presentViewController:p animated:YES completion:nil];
    });
    UIButton *clear = Button(@"Start over", @"trash", NO, ^{ [me.colors removeAllObjects]; [me showColors]; });
    UIStackView *row = HStack(@[add, clear], 10);
    row.distribution = UIStackViewDistributionFillEqually;
    [self card:@"Your colors" views:@[strip, row,
        Label(@"Up to 12. Tap a color to remove it.", [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote], UIColor.secondaryLabelColor)]];
    self.touch = Switch(^(BOOL v) { [me post:@"glow.cgi" body:v ? @"action=touch&state=on" : @"action=touch&state=off" then:nil]; });
    self.lights = Switch(^(BOOL v) { [me post:@"glow.cgi" body:v ? @"action=lights&state=on" : @"action=lights&state=off" then:nil]; });
    [self card:@"Top of the speaker" views:@[Row(@"Touch controls", self.touch), Row(@"+ / − lights", self.lights)]];
}
- (void)showColors {
    for (UIView *v in self.swatches.arrangedSubviews) [v removeFromSuperview];
    __weak Glow *me = self;
    [self.colors enumerateObjectsUsingBlock:^(NSString *hex, NSUInteger i, BOOL *stop) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom primaryAction:[UIAction actionWithHandler:^(UIAction *a) {
            if (i >= me.colors.count) return;
            [me.colors removeObjectAtIndex:i];
            [me showColors];
            [me sendColors];
        }]];
        b.backgroundColor = ColorFromHex(hex);
        b.layer.cornerRadius = 20;
        [b.widthAnchor constraintEqualToConstant:40].active = YES;
        [b.heightAnchor constraintEqualToConstant:40].active = YES;
        [me.swatches addArrangedSubview:b];
    }];
}
- (void)sendColors {
    if (self.colors.count) [self set:[@"color=" stringByAppendingString:[self.colors componentsJoinedByString:@"-"]]];
}
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)p {
    if (self.colors.count >= 12) return;
    [self.colors addObject:HexFromColor(p.selectedColor)];
    [self showColors];
    [self sendColors];
}
- (void)refresh {
    [self get:@"glow.cgi" then:^(NSDictionary *d) {
        if (!Yes(d[@"available"])) { [self problem:@"This build has no Sound Glow."]; return; }
        self.on.on = Yes(d[@"enabled"]);
        self.stateText.text = Yes(d[@"busy"]) ? @"Working…" : (Yes(d[@"running"]) ? @"Running" : @"Off");
        if (!self.brightness.tracking) {
            self.brightness.value = Num(d[@"brightness"], 50);
            self.brightnessText.text = [NSString stringWithFormat:@"%.0f%%", self.brightness.value];
        }
        __weak Glow *me = self;
        SetMenu(self.palette, Arr(d[@"palettes"]), Str(d[@"palette"]), ^(NSString *k) {
            SetTitle(me.palette, Title(k)); [me set:[@"palette=" stringByAppendingString:k]];
        });
        SetMenu(self.mode, Arr(d[@"modes"]), Str(d[@"mode"]), ^(NSString *k) {
            SetTitle(me.mode, Title(k)); [me set:[@"mode=" stringByAppendingString:k]];
        });
        SetMenu(self.effect, Arr(d[@"effects"]), Str(d[@"effect"]), ^(NSString *k) {
            SetTitle(me.effect, Title(k)); [me set:[@"effect=" stringByAppendingString:k]];
        });
        self.touch.on = [Str(d[@"touch"]) isEqual:@"on"];
        self.lights.on = Yes(d[@"lights"]);
        if (!self.presentedViewController) {
            NSString *c = Str(d[@"color"]);
            self.colors = c.length ? [[c componentsSeparatedByString:@"-"] mutableCopy] : [NSMutableArray array];
            [self showColors];
        }
    }];
}
@end

#pragma mark - Pod

@interface Info : Screen
@property UILabel *build_, *uptime, *memory, *address, *amp, *temps, *apName, *btState, *limitText, *startText;
@property UIButton *profile, *idle, *startMode, *pair;
@property UISlider *limit, *start;
@property UIStackView *btList;
@property (copy) NSString *btShown;
@property BOOL pairing;
@property int round_;
@end

@implementation Info
- (UILabel *)value {
    UILabel *l = Label(@"–", [UIFont preferredFontForTextStyle:UIFontTextStyleBody], UIColor.secondaryLabelColor);
    l.textAlignment = NSTextAlignmentRight;
    return l;
}
- (void)setting:(NSString *)kv { [self post:@"settings.cgi" body:[@"action=set&" stringByAppendingString:kv] then:nil]; }
- (void)build {
    __weak Info *me = self;
    self.build_ = [self value]; self.uptime = [self value]; self.memory = [self value]; self.address = [self value];
    self.amp = [self value]; self.temps = [self value];
    [self card:@"Status" views:@[Row(@"Build", self.build_), Row(@"Uptime", self.uptime), Row(@"Memory", self.memory),
        Row(@"Address", self.address), Row(@"Amplifiers", self.amp), Row(@"Temperatures", self.temps)]];

    self.profile = MenuButton(); self.startMode = MenuButton(); self.idle = MenuButton();
    self.limitText = [self value]; self.startText = [self value];
    self.limit = Slider(10, 100, ^(float v) { me.limitText.text = [NSString stringWithFormat:@"%.0f%%", v]; },
        ^(float v) { [me setting:[NSString stringWithFormat:@"volume_limit=%.0f", v]]; });
    self.start = Slider(0, 100, ^(float v) { me.startText.text = [NSString stringWithFormat:@"%.0f%%", v]; },
        ^(float v) { [me setting:[NSString stringWithFormat:@"startup_volume=%.0f", v]]; });
    [self card:@"Volume and power" views:@[Row(@"Sound profile", self.profile), Row(@"Maximum volume", self.limitText), self.limit,
        Row(@"Volume at start-up", self.startMode), self.start, Row(@"Standby after", self.idle)]];

    self.apName = [self value];
    UIButton *rename = Button(@"Rename", @"pencil", NO, ^{ [me renameAirPlay]; });
    UIButton *restart = Button(@"Restart", @"arrow.clockwise", NO, ^{
        [me confirm:@"Restart AirPlay? Playback stops for a moment." action:@"Restart" run:^{
            [me post:@"airplay.cgi" body:@"action=restart" then:nil];
        }];
    });
    UIStackView *ap = HStack(@[rename, restart], 10);
    ap.distribution = UIStackViewDistributionFillEqually;
    [self card:@"AirPlay" views:@[Row(@"Name", self.apName), ap]];

    self.btState = [self value];
    self.pair = Button(@"Start pairing", @"dot.radiowaves.left.and.right", YES, ^{
        [me post:@"bluetooth.cgi" body:me.pairing ? @"action=pair_stop" : @"action=pair" then:nil];
    });
    self.btList = VStack(@[], 10);
    [self card:@"Bluetooth" views:@[Row(@"State", self.btState), self.btList, self.pair]];

    NSArray *tools = @[ @[@"Live meters", @"waveform"], @[@"Wi-Fi", @"wifi"], @[@"Boot sound", @"speaker.wave.3"],
        @[@"Backup and restore", @"externaldrive"], @[@"Logs", @"doc.text"], @[@"Terminal", @"terminal"] ];
    NSMutableArray *views = [NSMutableArray array];
    for (NSArray *x in tools) [views addObject:Button(x[0], x[1], NO, ^{ OpenTool(me, x[0]); })];
    [views addObject:Button(@"Open web page in Safari", @"safari", NO, ^{
        NSURL *u = [me url:@"/"];
        if (u) [UIApplication.sharedApplication openURL:u options:@{} completionHandler:nil];
    })];
    [self card:@"Tools" views:views];
}
- (void)renameAirPlay {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"AirPlay name"
        message:@"The name shown in the AirPlay picker. AirPlay restarts." preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *t) { t.text = self.apName.text; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Rename" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSString *n = [a.textFields[0].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (n.length) [self post:@"airplay.cgi" body:[@"action=rename&name=" stringByAppendingString:ToHex(n)] then:nil];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)refresh {
    __weak Info *me = self;
    [self get:@"status.cgi" then:^(NSDictionary *d) {
        NSString *b = Str(d[@"build"]);
        me.build_.text = b.length ? b : Str(d[@"version_id"]);
        me.uptime.text = Str(d[@"uptime"]);
        me.memory.text = [NSString stringWithFormat:@"%.0f of %.0f MB", Num(d[@"mem_used"], 0) / 1024, Num(d[@"mem_total"], 0) / 1024];
        me.address.text = Str(d[@"wifi_ip"]);
    }];
    [self get:@"speaker.cgi" then:^(NSDictionary *d) {
        NSData *raw = DataFromHex(Str(d[@"daemon_json_hex"]));
        NSDictionary *s = raw.length ? Dict([NSJSONSerialization JSONObjectWithData:raw options:0 error:nil]) : @{};
        NSDictionary *tel = Dict(s[@"telemetry"]);
        NSString *amp = Str(s[@"amp_state"]);
        me.amp.text = Title(amp.length ? amp : Str(d[@"amp_state"]));
        NSMutableArray *t = [NSMutableArray array];
        for (NSString *k in @[@"temp_mcu", @"temp_psu", @"temp_ntc1", @"temp_ntc2"])
            if ([tel[k] isKindOfClass:NSNumber.class]) [t addObject:[NSString stringWithFormat:@"%.0f°", [tel[k] doubleValue] / 10]];
        me.temps.text = t.count ? [t componentsJoinedByString:@"  "] : @"–";
        double hot = 0;
        for (NSString *k in @[@"temp_mcu", @"temp_psu", @"temp_ntc1", @"temp_ntc2"]) hot = MAX(hot, Num(tel[k], 0) / 10);
        me.temps.textColor = hot >= 80 ? UIColor.systemRedColor : UIColor.secondaryLabelColor;
        if (hot >= 80) [me problem:[NSString stringWithFormat:@"Running hot: %.0f °C. Turn it down and give it air.", hot]];
        SetMenu(me.profile, @[@"apple3", @"apple2", @"apple"], Str(d[@"profile"]), ^(NSString *k) {
            SetTitle(me.profile, Title(k)); [me post:@"speaker.cgi" body:[@"action=profile&name=" stringByAppendingString:k] then:nil];
        });
    }];
    [self get:@"settings.cgi" then:^(NSDictionary *d) {
        if (!Yes(d[@"available"])) return;
        if (!me.limit.tracking) {
            me.limit.value = Num(d[@"volume_limit"], 100);
            me.limitText.text = [NSString stringWithFormat:@"%.0f%%", me.limit.value];
        }
        BOOL last = [Str(d[@"startup_volume"]) isEqual:@"last"];
        me.start.hidden = last;
        if (!me.start.tracking && !last) me.start.value = Num(d[@"startup_volume"], 30);
        SetMenu(me.startMode, @[@"last volume", @"fixed"], last ? @"last volume" : @"fixed", ^(NSString *k) {
            SetTitle(me.startMode, Title(k));
            [me setting:[k isEqual:@"fixed"] ? [NSString stringWithFormat:@"startup_volume=%.0f", me.start.value] : @"startup_volume=last"];
        });
        int now = (int)Num(d[@"idle_standby"], 300);
        NSMutableArray *items = [NSMutableArray array];
        for (NSNumber *n in @[@30, @60, @120, @300, @600, @1800, @3600]) {
            int s = n.intValue;
            NSString *name = s < 60 ? [NSString stringWithFormat:@"%d seconds", s] : [NSString stringWithFormat:@"%d min", s / 60];
            UIAction *a = [UIAction actionWithTitle:name image:nil identifier:nil handler:^(UIAction *x) {
                SetTitle(me.idle, name); [me setting:[NSString stringWithFormat:@"idle_standby=%d", s]];
            }];
            a.state = s == now ? UIMenuElementStateOn : UIMenuElementStateOff;
            [items addObject:a];
        }
        me.idle.menu = [UIMenu menuWithChildren:items];
        me.idle.showsMenuAsPrimaryAction = YES;
        SetTitle(me.idle, now < 60 ? [NSString stringWithFormat:@"%d seconds", now] : [NSString stringWithFormat:@"%d min", now / 60]);
    }];
    [self get:@"airplay.cgi" then:^(NSDictionary *d) { me.apName.text = TextFromHex(d[@"name_hex"]); }];
    [self get:@"bluetooth.cgi" then:^(NSDictionary *d) { [me showBluetooth:d]; }];
}
- (NSTimeInterval)interval { return 6; }
- (void)showBluetooth:(NSDictionary *)d {
    self.pairing = Yes(d[@"pairing"]);
    self.pair.enabled = Yes(d[@"available"]);
    self.btState.text = !Yes(d[@"available"]) ? @"Not available" : self.pairing ? @"Pairing…" : Yes(d[@"connected"]) ? @"Connected" :
        Yes(d[@"running"]) ? @"On" : @"Off";
    SetTitle(self.pair, self.pairing ? @"Stop pairing" : @"Start pairing");
    NSArray *devices = Arr(d[@"devices"]);
    NSString *sig = devices.description;
    if ([sig isEqual:self.btShown]) return;
    self.btShown = sig;
    for (UIView *v in self.btList.arrangedSubviews) [v removeFromSuperview];
    __weak Info *me = self;
    for (id dev in devices) {
        NSString *addr = Str(Dict(dev)[@"addr"]), *name = TextFromHex(Dict(dev)[@"name_hex"]);
        UIButton *forget = Button(@"Forget", nil, NO, ^{
            [me confirm:[NSString stringWithFormat:@"Forget %@? It has to pair again before it can play.", name.length ? name : addr]
                 action:@"Forget" run:^{
                [me post:@"bluetooth.cgi" body:[@"action=forget&addr=" stringByAppendingString:
                    [addr stringByReplacingOccurrencesOfString:@":" withString:@"-"]] then:nil];
            }];
        });
        [self.btList addArrangedSubview:Row(name.length ? name : addr, forget)];
    }
}
@end

#pragma mark - Tabs

UIViewController *MakePodVC(NSString *host) {
    Class Room = MakeRoomScreen().class;
    NSArray *spec = @[ @[Playing.class, @"Playing", @"play.circle.fill"], @[Sound.class, @"Sound", @"slider.vertical.3"],
        @[Glow.class, @"Glow", @"sparkles"], @[Room, @"Room", @"hifispeaker.2.fill"], @[Info.class, @"Pod", @"info.circle.fill"] ];
    NSMutableArray *screens = [NSMutableArray array];
    for (NSArray *s in spec) {
        Screen *v = [s[0] new];
        v.host = host;
        v.tabBarItem = [[UITabBarItem alloc] initWithTitle:s[1] image:[UIImage systemImageNamed:s[2]] tag:screens.count];
        [screens addObject:v];
    }
    UITabBarController *t = [UITabBarController new];
    t.viewControllers = screens;
    t.title = PodName(host);
    t.view.tintColor = Accent();
    if ([t respondsToSelector:@selector(setTabBarMinimizeBehavior:)])
        t.tabBarMinimizeBehavior = UITabBarMinimizeBehaviorOnScrollDown;
    /* Build and fill every tab now, so switching shows values instead of blanks. */
    for (Screen *v in screens) { [v loadViewIfNeeded]; [v refresh]; }
    return t;
}
