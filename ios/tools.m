/* Live meters, Wi-Fi, boot sound, backup/restore, logs and terminal. */
#import "common.h"
#import <AVFoundation/AVFoundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static UITextView *Console(CGFloat height) {
    UITextView *t = [UITextView new];
    t.editable = NO;
    t.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    t.textColor = UIColor.labelColor;
    t.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    t.layer.cornerRadius = 12;
    [t.heightAnchor constraintEqualToConstant:height].active = YES;
    return t;
}
static UILabel *Hint(NSString *s) { return Label(s, Small(), UIColor.secondaryLabelColor); }

#pragma mark - Live meters

@interface Ring : UIView { @public double level[8]; }
@end
@implementation Ring
- (void)drawRect:(CGRect)r {
    CGPoint c = CGPointMake(self.bounds.size.width / 2, self.bounds.size.height / 2);
    CGFloat R = MIN(c.x, c.y) - 4;
    for (int k = 1; k <= 7; k++) {
        CGFloat mid = -M_PI_2 + (k - 0.5) * 2 * M_PI / 7, half = M_PI / 7 - 0.03;
        UIBezierPath *p = [UIBezierPath bezierPathWithArcCenter:c radius:R startAngle:mid - half endAngle:mid + half clockwise:YES];
        [p addArcWithCenter:c radius:R * 0.66 startAngle:mid + half endAngle:mid - half clockwise:NO];
        [p closePath];
        [[Accent() colorWithAlphaComponent:0.1 + 0.9 * level[k]] setFill];
        [p fill];
        NSString *n = [NSString stringWithFormat:@"%d", k];
        [n drawAtPoint:CGPointMake(c.x + cos(mid) * R * 0.83 - 4, c.y + sin(mid) * R * 0.83 - 9)
            withAttributes:@{ NSFontAttributeName: [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold], NSForegroundColorAttributeName: UIColor.whiteColor }];
    }
    CGFloat w = R * (0.18 + 0.4 * level[0]);
    [[UIColor.systemOrangeColor colorWithAlphaComponent:0.35 + 0.6 * level[0]] setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(c.x - w, c.y - w, 2 * w, 2 * w)] fill];
}
@end

@interface Meters : Screen <NSURLSessionDataDelegate>
@property Ring *ring;
@property UILabel *state_, *woofer;
@property NSURLSession *stream;
@property NSMutableData *buffer;
@end
@implementation Meters
- (void)build {
    self.ring = [Ring new];
    self.ring.backgroundColor = UIColor.clearColor;
    [self.ring.heightAnchor constraintEqualToConstant:310].active = YES;
    self.state_ = Label(@"Connecting…", Body(), UIColor.secondaryLabelColor);
    self.woofer = Label(@" ", Small(), UIColor.secondaryLabelColor);
    self.state_.textAlignment = self.woofer.textAlignment = NSTextAlignmentCenter;
    [self card:@"Live" views:@[self.ring, self.state_, self.woofer,
        Hint(@"Outer segments are the seven tweeters; the middle is the woofer. Brighter means more power.")]];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.buffer = [NSMutableData data];
    NSString *h = [self.host componentsSeparatedByString:@":"].firstObject;
    NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"http://%@:8081/api/meters", h]];
    NSURLSessionConfiguration *c = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    c.timeoutIntervalForRequest = 30;
    self.stream = [NSURLSession sessionWithConfiguration:c delegate:self delegateQueue:NSOperationQueue.mainQueue];
    if (u) [[self.stream dataTaskWithURL:u] resume];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.stream invalidateAndCancel];       // also releases this screen as the delegate
    self.stream = nil;
}
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)t didReceiveData:(NSData *)data {
    [self.buffer appendData:data];
    if (self.buffer.length > 200000) self.buffer = [NSMutableData data];
    NSString *text = [[NSString alloc] initWithData:self.buffer encoding:NSUTF8StringEncoding];
    NSRange end = [text rangeOfString:@"\n\n" options:NSBackwardsSearch];
    if (!text || end.location == NSNotFound) return;
    NSString *done = [text substringToIndex:end.location];
    self.buffer = [[[text substringFromIndex:NSMaxRange(end)] dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    NSString *last = nil;
    for (NSString *line in [done componentsSeparatedByString:@"\n"]) if ([line hasPrefix:@"data: "]) last = [line substringFromIndex:6];
    if (!last) return;
    NSDictionary *d = Dict([NSJSONSerialization JSONObjectWithData:[last dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil]);
    NSArray *w = Arr(d[@"w"]), *db = Arr(d[@"db"]), *x = Arr(d[@"x"]);
    BOOL live = w.count == 8;
    for (int k = 1; k < 8; k++) {
        double watts = live ? Num(w[k], 0) : 0;
        self.ring->level[k] = watts > 0 ? MAX(0, MIN(1, (log10(watts) + 3) / 3.5)) : 0;
    }
    double limit = Num(d[@"xlim"], 0);
    self.ring->level[0] = x.count == 2 && limit > 0 ? MIN(1, Num(x[1], 0) / limit) : db.count ? MAX(0, MIN(1, (Num(db[0], -60) + 60) / 60)) : 0;
    [self.ring setNeedsDisplay];
    self.state_.text = !live ? @"The audio feeder is not running." : Yes(d[@"muted"]) ? @"Muted" : Yes(d[@"playing"]) ? @"Playing" : @"Nothing is playing";
    self.woofer.text = x.count == 2 && limit > 0 ? [NSString stringWithFormat:@"Woofer travel %.1f of %.1f mm", Num(x[1], 0), limit] : @" ";
}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t didCompleteWithError:(NSError *)e {
    if (s == self.stream) self.state_.text = @"The live meters are not available on this pod.";
}
@end

#pragma mark - Wi-Fi

@interface WiFi : Screen
@property UILabel *name, *signal, *ip, *join;
@property UIStackView *saved, *found;
@property (copy) NSString *shown;
@property NSArray *networks;
@end
@implementation WiFi
- (void)build {
    __weak WiFi *me = self;
    self.name = Label(@"–", Body(), UIColor.secondaryLabelColor);
    self.signal = Label(@"–", Body(), UIColor.secondaryLabelColor);
    self.ip = Label(@"–", Body(), UIColor.secondaryLabelColor);
    self.join = Label(@"", Small(), UIColor.systemOrangeColor);
    [self card:@"Connection" views:@[Row(@"Network", self.name), Row(@"Signal", self.signal), Row(@"IP address", self.ip), self.join]];
    self.saved = VStack(@[], 10);
    [self card:@"Saved networks" views:@[self.saved]];
    self.found = VStack(@[], 10);
    [self card:@"Join a network" views:@[self.found, Button(@"Scan", @"magnifyingglass", YES, ^{
        [me problem:@"Scanning (about 6 seconds)…"];
        [me post:@"wifi.cgi" body:@"action=scan" then:^(NSDictionary *d) { if (Yes(d[@"ok"])) [me list:Arr(d[@"networks"])]; }];
    }), Hint(@"A joined network is gone after a restart unless you save a settings backup. If joining fails, the pod goes back to the old network.")]];
}
- (void)list:(NSArray *)networks {
    for (UIView *v in self.found.arrangedSubviews) [v removeFromSuperview];
    __weak WiFi *me = self;
    for (id x in networks) {
        NSDictionary *n = Dict(x);
        NSString *hex = Str(n[@"ssid_hex"]), *name = TextFromHex(hex);
        if (Yes(n[@"hidden"]) || !name.length) continue;
        BOOL open = [Str(n[@"security"]) isEqual:@"open"];
        [self.found addArrangedSubview:Row([NSString stringWithFormat:@"%@  (%d dBm)", name, (int)Num(n[@"signal_dbm"], 0)],
            Button(@"Join", open ? nil : @"lock.fill", NO, ^{
                void (^go)(NSString *) = ^(NSString *psk) {
                    [me confirm:[NSString stringWithFormat:@"Move this pod to “%@”? If your phone is not on that network you will lose sight of the pod.", name]
                         action:@"Join" run:^{
                        [me post:@"wifi.cgi" body:[NSString stringWithFormat:@"action=join&ssid=%@%@", hex, psk.length ? [@"&psk=" stringByAppendingString:ToHex(psk)] : @""] then:nil];
                    }];
                };
                if (open) go(@""); else [me ask:[@"Password for " stringByAppendingString:name] value:@"" secure:YES action:@"Next" then:go];
            }))];
    }
}
- (void)refresh {
    [self get:@"wifi.cgi" then:^(NSDictionary *d) {
        self.name.text = Yes(d[@"connected"]) ? TextFromHex(d[@"ssid_hex"]) : @"Not connected";
        self.signal.text = Yes(d[@"connected"]) ? [NSString stringWithFormat:@"%d dBm", (int)Num(d[@"signal_dbm"], 0)] : @"–";
        self.ip.text = Str(d[@"ip"]);
        NSDictionary *j = Dict(d[@"join"]);
        self.join.text = [Str(j[@"state"]) isEqual:@"none"] ? @"" : [NSString stringWithFormat:@"Last join: %@ %@", Str(j[@"state"]), Str(j[@"detail"])];
        NSArray *saved = Arr(d[@"saved"]);
        if ([saved.description isEqual:self.shown]) return;
        self.shown = saved.description;
        for (UIView *v in self.saved.arrangedSubviews) [v removeFromSuperview];
        __weak WiFi *me = self;
        for (id x in saved) {
            NSDictionary *n = Dict(x);
            NSString *hex = Str(n[@"ssid_hex"]), *name = TextFromHex(hex);
            BOOL cur = Yes(n[@"current"]);
            [self.saved addArrangedSubview:Row(cur ? [name stringByAppendingString:@" (in use)"] : name, Button(@"Forget", nil, NO, ^{
                [me confirm:cur ? @"This is the network the pod is using now. Forgetting it can cut the pod off until you set it up again over USB."
                                : [NSString stringWithFormat:@"Forget “%@”?", name] action:@"Forget" run:^{
                    [me post:@"wifi.cgi" body:[NSString stringWithFormat:@"action=forget&id=%d&ssid=%@%@", (int)Num(n[@"id"], 0), hex, cur ? @"&confirm=current" : @""] then:nil];
                }];
            }))];
        }
    }];
}
@end

#pragma mark - Boot sound

/* Any audio file -> 48 kHz 16-bit stereo WAV, at most `max` seconds, which is what the pod takes. */
static NSData *BootWav(NSURL *url, double max) {
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:url error:nil];
    if (!file) return nil;
    AVAudioFormat *out = [[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16 sampleRate:48000 channels:2 interleaved:YES];
    AVAudioConverter *conv = [[AVAudioConverter alloc] initFromFormat:file.processingFormat toFormat:out];
    if (!conv) return nil;
    if (file.processingFormat.channelCount == 1) conv.channelMap = @[@0, @0];
    AVAudioPCMBuffer *dst = [[AVAudioPCMBuffer alloc] initWithPCMFormat:out frameCapacity:(AVAudioFrameCount)(48000 * max)];
    NSError *err = nil;
    AVAudioConverterOutputStatus st = [conv convertToBuffer:dst error:&err withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount count, AVAudioConverterInputStatus *status) {
        AVAudioPCMBuffer *in = [[AVAudioPCMBuffer alloc] initWithPCMFormat:file.processingFormat frameCapacity:count];
        if (file.framePosition >= file.length || ![file readIntoBuffer:in frameCount:count error:nil] || !in.frameLength) {
            *status = AVAudioConverterInputStatus_EndOfStream;
            return nil;
        }
        *status = AVAudioConverterInputStatus_HaveData;
        return in;
    }];
    if (st == AVAudioConverterOutputStatus_Error || dst.frameLength < 4800) return nil;
    if (dst.frameLength == dst.frameCapacity) {            // cut off: fade the last half second
        int16_t *p = dst.int16ChannelData[0];
        for (int i = 0; i < 24000; i++) {
            int f = dst.frameLength - 24000 + i;
            p[2 * f] = p[2 * f] * (24000 - i) / 24000;
            p[2 * f + 1] = p[2 * f + 1] * (24000 - i) / 24000;
        }
    }
    uint32_t bytes = dst.frameLength * 4;
    NSMutableData *wav = [NSMutableData data];
    void (^u32)(uint32_t) = ^(uint32_t v) { [wav appendBytes:&v length:4]; };
    void (^u16)(uint16_t) = ^(uint16_t v) { [wav appendBytes:&v length:2]; };
    [wav appendBytes:"RIFF" length:4]; u32(36 + bytes); [wav appendBytes:"WAVEfmt " length:8];
    u32(16); u16(1); u16(2); u32(48000); u32(192000); u16(4); u16(16);
    [wav appendBytes:"data" length:4]; u32(bytes);
    [wav appendBytes:dst.int16ChannelData[0] length:bytes];
    return wav;
}

@interface Boot : Screen <UIDocumentPickerDelegate>
@property UISwitch *on;
@property UILabel *info;
@property double max;
@end
@implementation Boot
- (void)build {
    __weak Boot *me = self;
    self.max = 20;
    self.on = Switch(^(BOOL v) { [me post:@"bootsound.cgi" body:v ? @"action=set&enabled=on" : @"action=set&enabled=off" then:nil]; });
    self.info = Label(@"–", Body(), UIColor.secondaryLabelColor);
    [self card:@"Boot sound" views:@[Row(@"Play at start-up", self.on), Row(@"Sound", self.info),
        Buttons(@[Button(@"Play now", @"play.fill", NO, ^{ [me post:@"bootsound.cgi" body:@"action=play" then:nil]; }),
                  Button(@"Built-in", @"arrow.uturn.backward", NO, ^{
                      [me confirm:@"Remove your own boot sound?" action:@"Remove" run:^{ [me post:@"bootsound.cgi" body:@"action=reset" then:nil]; }]; })]),
        Button(@"Choose an audio file", @"folder", YES, ^{
            UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeAudio] asCopy:YES];
            p.delegate = me;
            [me presentViewController:p animated:YES completion:nil];
        }), Hint(@"Only the first 20 seconds are used.")]];
}
- (void)documentPicker:(UIDocumentPickerViewController *)p didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSData *wav = urls.count ? BootWav(urls[0], self.max) : nil;
    if (!wav) { [self say:@"Can't use that file" text:@"Try an MP3, M4A or WAV file."]; return; }
    [self problem:@"Sending the sound to the pod…"];
    [self upload:@"bootsound.cgi?action=upload" data:wav then:^(NSDictionary *d) {
        [self problem:Yes(d[@"ok"]) ? nil : Str(d[@"error"])];
        if (Yes(d[@"ok"])) [self say:@"Stored" text:@"Save a settings backup so it survives a power cut."];
    }];
}
- (void)refresh {
    [self get:@"bootsound.cgi" then:^(NSDictionary *d) {
        if (!Yes(d[@"available"])) { [self problem:@"This build has no boot sound setting."]; return; }
        self.on.on = Yes(d[@"enabled"]);
        self.max = Num(d[@"max_seconds"], 20);
        self.info.text = [NSString stringWithFormat:@"%@, %.1f s", Yes(d[@"custom"]) ? @"Your own" : @"Built-in", Num(d[@"seconds"], 0)];
    }];
}
@end

#pragma mark - Backup and restore

@interface Backup : Screen <UIDocumentPickerDelegate>
@property UILabel *result;
@end
@implementation Backup
- (void)build {
    __weak Backup *me = self;
    self.result = Label(@"", Small(), UIColor.labelColor);
    [self card:@"Backup" views:@[Button(@"Save a settings backup", @"square.and.arrow.down", YES, ^{ [me save]; }),
        Hint(@"It contains your Wi-Fi password and Bluetooth pairings. Keep it private.")]];
    [self card:@"Restore" views:@[Button(@"Restore from a file", @"arrow.counterclockwise", NO, ^{
        UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
        p.delegate = me;
        [me presentViewController:p animated:YES completion:nil];
    }), self.result]];
}
- (void)save {
    NSURL *u = [self url:@"/cgi-bin/config.cgi?action=export"];
    if (!u) return;
    [[self.session dataTaskWithURL:u completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *type = [(NSHTTPURLResponse *)r valueForHTTPHeaderField:@"Content-Type"];
            if (!d || ![type hasPrefix:@"application/gzip"]) { [self problem:@"The backup could not be downloaded."]; return; }
            ShareData(self, d, r.suggestedFilename ?: @"homepod-config.tar.gz");
        });
    }] resume];
}
- (void)documentPicker:(UIDocumentPickerViewController *)p didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSData *d = urls.count ? [NSData dataWithContentsOfURL:urls[0]] : nil;
    const uint8_t *b = d.bytes;
    if (d.length < 20 || d.length > 6291456 || b[0] != 0x1f || b[1] != 0x8b) { [self say:@"Not a backup" text:@"Pick a homepod-config .tar.gz file."]; return; }
    [self confirm:[NSString stringWithFormat:@"Restore “%@”? It replaces this pod's Wi-Fi networks, AirPlay settings and Bluetooth pairings.", urls[0].lastPathComponent]
           action:@"Restore" run:^{
        self.result.text = @"Restoring, up to a minute…";
        [self upload:@"config.cgi?action=import" data:d then:^(NSDictionary *a) {
            self.result.text = Yes(a[@"ok"]) ? (Yes(a[@"partial"]) ? @"Restored, but one step did not go through." : @"Settings restored.")
                : [@"No confirmation: " stringByAppendingString:Str(a[@"error"])];
        }];
    }];
}
@end

#pragma mark - Logs

@interface Logs : Screen
@property UIButton *pick;
@property UITextView *text;
@property (copy) NSString *log;
@end
@implementation Logs
- (void)build {
    __weak Logs *me = self;
    self.log = @"audio";
    self.pick = MenuButton();
    self.text = Console(420);
    [self card:@"Logs" views:@[Row(@"Log", self.pick), self.text,
        Buttons(@[Button(@"Reload", @"arrow.clockwise", NO, ^{ [me read]; }),
                  Button(@"Share", @"square.and.arrow.up", NO, ^{ ShareData(me, [me.text.text dataUsingEncoding:NSUTF8StringEncoding], [me.log stringByAppendingString:@".log"]); })])]];
    SetMenu(self.pick, @[@"kernel", @"audio", @"airplay", @"bluetooth", @"glow", @"nqptp", @"avahi", @"bluetoothd", @"bluealsa", @"dbus"], self.log, ^(NSString *k) {
        me.log = k; SetTitle(me.pick, Title(k)); [me read];
    });
    [self read];
}
- (void)read {
    NSURL *u = [self url:[NSString stringWithFormat:@"/cgi-bin/logs.cgi?action=read&log=%@&lines=300", self.log]];
    if (!u) return;
    NSString *asked = self.log;
    [[self.session dataTaskWithURL:u completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        NSString *s = d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![asked isEqual:self.log]) return;
            self.text.text = s ?: e.localizedDescription;
            [self.text scrollRangeToVisible:NSMakeRange(self.text.text.length, 0)];
        });
    }] resume];
}
- (void)refresh {}
@end

#pragma mark - Terminal

@interface Terminal : Screen <UITextFieldDelegate>
@property UITextView *out;
@property UITextField *field;
@end
@implementation Terminal
- (void)build {
    self.out = Console(380);
    self.field = [UITextField new];
    self.field.borderStyle = UITextBorderStyleRoundedRect;
    self.field.placeholder = @"command";
    self.field.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
    self.field.autocorrectionType = UITextAutocorrectionTypeNo;
    self.field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.field.smartQuotesType = UITextSmartQuotesTypeNo;
    self.field.smartDashesType = UITextSmartDashesTypeNo;
    self.field.returnKeyType = UIReturnKeySend;
    self.field.delegate = self;
    [self card:@"Terminal" views:@[self.field, self.out, Hint(@"Commands run as root on the pod and are stopped after 5 seconds.")]];
}
- (BOOL)textFieldShouldReturn:(UITextField *)f {
    NSString *cmd = f.text;
    if (!cmd.length) return NO;
    f.text = @"";
    [self post:@"exec.cgi" body:[@"cmd=" stringByAppendingString:ToHex(cmd)] then:^(NSDictionary *d) {
        NSData *raw = DataFromHex(Str(d[@"output_hex"]));
        NSString *o = Yes(d[@"ok"]) ? [[NSString alloc] initWithData:raw encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:raw encoding:NSISOLatin1StringEncoding] : Str(d[@"error"]);
        NSString *all = [NSString stringWithFormat:@"%@# %@\n%@\n", self.out.text ?: @"", cmd, o ?: @""];
        if (all.length > 60000) all = [all substringFromIndex:all.length - 60000];
        self.out.text = all;
        [self.out scrollRangeToVisible:NSMakeRange(all.length, 0)];
    }];
    return NO;
}
- (void)refresh {}
@end

void OpenTool(Screen *from, NSString *which) {
    NSDictionary *classes = @{ @"Live meters": Meters.class, @"Wi-Fi": WiFi.class, @"Boot sound": Boot.class,
        @"Backup and restore": Backup.class, @"Logs": Logs.class, @"Terminal": Terminal.class };
    Screen *s = [classes[which] new];
    s.host = from.host;
    s.title = which;
    [from.navigationController pushViewController:s animated:YES];
}
