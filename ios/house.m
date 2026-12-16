/* "All pods": volume and transport for the whole set, copy settings, scenes, sleep timer. */
#import "common.h"

static NSString *const kScenes = @"scenes";

/* Runs on the pod itself, so it keeps counting with the app closed. Fades down, pauses whatever is
   playing, then puts the volume back for next time. $1 = seconds, $2 = 1 to pause (the lead pod only). */
static NSString *const CancelScript = @"D=/run/homepod/app-sleep; if [ -f $D.pid ]; then kill -- -$(cat $D.pid) 2>/dev/null; "
    "[ -f $D.vol ] && /usr/sbin/homepod-audio volume $(cat $D.vol) >/dev/null; rm -f $D.pid $D.vol; fi";
static NSString *SleepScript(int seconds, BOOL pause) {
    return [NSString stringWithFormat:
        @"%@; setsid sh -c 'D=/run/homepod/app-sleep; A=/usr/sbin/homepod-audio; echo $$ > $D.pid; sleep %d; "
        "V=$($A volume | sed -n \"s/^volume=\\([0-9]*\\).*/\\1/p\"); if [ -n \"$V\" ]; then echo $V > $D.vol; "
        "for i in 9 8 7 6 5 4 3 2 1 0; do $A volume $((V*i/10)); sleep 2; done; fi; "
        "if [ %d = 1 ] && grep -q \"\\\"state\\\": *\\\"playing\\\"\" /run/homepod/nowplaying.json; then /opt/led/touch-action playpause; fi; "
        "sleep 3; [ -n \"$V\" ] && $A volume $V; rm -f $D.pid $D.vol' >/dev/null 2>&1 </dev/null & echo started",
        CancelScript, seconds, pause ? 1 : 0];
}

@interface House : Screen
@property NSArray<NSString *> *hosts;
@property NSMutableDictionary<NSString *, NSDictionary *> *pods;   // host -> unit, ref, volume, temp
@property UIStackView *volumes, *scenes;
@property UISlider *master;
@property UILabel *masterText;
@property (copy) NSString *shown;
@property float masterFrom;
@end

@implementation House
- (NSTimeInterval)interval { return 4; }
/* Reachable pods, each once even if saved under two addresses. */
- (NSArray<NSString *> *)live {
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *units = [NSMutableSet set];
    for (NSString *h in self.hosts) {
        NSDictionary *p = self.pods[h];
        if (!p) continue;
        NSString *u = Str(p[@"unit"]).length ? p[@"unit"] : h;
        if ([units containsObject:u]) continue;
        [units addObject:u];
        [out addObject:h];
    }
    return out;
}
- (NSString *)leader {
    for (NSString *h in self.live) if (Str(self.pods[h][@"ref"]).length && [self.pods[h][@"ref"] isEqual:self.pods[h][@"unit"]]) return h;
    return self.live.firstObject;
}
- (void)send:(NSString *)host script:(NSString *)script body:(NSString *)body {
    self.sending++;
    PodCall(self.session, host, script, body, ^(NSDictionary *d) {
        self.sending--;
        self.lastSend = NSDate.timeIntervalSinceReferenceDate;
        if (!Yes(d[@"ok"])) [self problem:[NSString stringWithFormat:@"%@: %@", PodName(host), Str(d[@"error"])]];
    });
}
- (void)all:(NSString *)script body:(NSString *)body { for (NSString *h in self.live) [self send:h script:script body:body]; }
- (void)build {
    __weak House *me = self;
    self.pods = [NSMutableDictionary dictionary];
    self.masterText = Label(@"–", Body(), UIColor.secondaryLabelColor);
    /* Moving the main slider shifts every pod by the same amount, so their balance stays. */
    self.master = Slider(0, 100, ^(float v) { me.masterText.text = [NSString stringWithFormat:@"%.0f%%", v]; }, ^(float v) {
        float by = v - me.masterFrom;
        for (NSString *h in me.live) {
            double now = Num(me.pods[h][@"volume"], 0);
            int to = (int)lround(MAX(0, MIN(100, now + by)));
            [me send:h script:@"speaker.cgi" body:[NSString stringWithFormat:@"action=volume&pct=%d", to]];
            NSMutableDictionary *p = [me.pods[h] mutableCopy]; p[@"volume"] = @(to); me.pods[h] = p;
        }
        me.masterFrom = v;
        me.shown = nil;
        [me showVolumes];
    });
    UIButton *(^transport)(NSString *, NSString *) = ^(NSString *symbol, NSString *cmd) {
        return Button(nil, symbol, [cmd isEqual:@"playpause"], ^{
            if (me.leader) [me send:me.leader script:@"nowplaying.cgi" body:[@"action=transport&cmd=" stringByAppendingString:cmd]];
        });
    };
    self.volumes = VStack(@[], 8);
    [self card:@"Whole room" views:@[Buttons(@[transport(@"backward.fill", @"previous"), transport(@"playpause.fill", @"playpause"), transport(@"forward.fill", @"next")]),
        Row(@"Volume", self.masterText), self.master, self.volumes,
        Buttons(@[Button(@"Mute all", @"speaker.slash.fill", NO, ^{ [me all:@"speaker.cgi" body:@"action=mute&state=on"]; }),
                  Button(@"Unmute all", @"speaker.wave.2.fill", NO, ^{ [me all:@"speaker.cgi" body:@"action=mute&state=off"]; })])]];

    self.scenes = VStack(@[], 10);
    [self card:@"Scenes" views:@[self.scenes, Button(@"Save the current settings as a scene", @"plus", NO, ^{ [me saveScene]; })]];
    [self showScenes];

    [self card:@"Copy to all pods" views:@[
        Button(@"Sound and equalizer", @"slider.vertical.3", NO, ^{ [me copyFrom:@"sound"]; }),
        Button(@"Glow", @"sparkles", NO, ^{ [me copyFrom:@"glow"]; }),
        Button(@"Volume limit and standby", @"speaker.badge.exclamationmark", NO, ^{ [me copyFrom:@"limits"]; }),
        Label(@"Channel, placement and soundstage direction stay as they are on each pod.", Small(), UIColor.secondaryLabelColor)]];

    NSMutableArray *times = [NSMutableArray array];
    for (NSNumber *m in @[@15, @30, @45, @60, @90]) [times addObject:Button(m.stringValue, nil, NO, ^{ [me sleep:m.intValue]; })];
    [self card:@"Sleep timer (minutes)" views:@[Buttons(times), Button(@"Cancel timer", @"xmark", NO, ^{
        for (NSString *h in me.live) [me send:h script:@"exec.cgi" body:[@"cmd=" stringByAppendingString:ToHex(CancelScript)]];
    }), Label(@"Fades out and pauses. The timer runs on the pods, so you can close the app.", Small(), UIColor.secondaryLabelColor)]];
}
- (void)sleep:(int)minutes {
    /* A pod that follows a room leader only fades; the leader, or a pod on its own, also pauses. */
    for (NSString *h in self.live) {
        NSString *ref = Str(self.pods[h][@"ref"]);
        BOOL pause = !ref.length || [ref isEqual:self.pods[h][@"unit"]];
        [self send:h script:@"exec.cgi" body:[@"cmd=" stringByAppendingString:ToHex(SleepScript(minutes * 60, pause))]];
    }
    if (self.live.count) [self say:@"Sleep timer set" text:[NSString stringWithFormat:@"Music fades out in %d minutes.", minutes]];
}
- (void)refresh {
    NSTimeInterval started = NSDate.timeIntervalSinceReferenceDate;
    for (NSString *h in self.hosts) {
        PodCall(self.session, h, @"speaker.cgi", nil, ^(NSDictionary *d) {
            if (self.sending || self.lastSend > started) return;
            if (!Yes(d[@"ok"])) { if (self.pods[h]) { [self.pods removeObjectForKey:h]; [self showVolumes]; } return; }
            NSMutableDictionary *p = [(self.pods[h] ?: @{}) mutableCopy];
            p[@"volume"] = d[@"volume"] ?: @0;
            NSData *raw = DataFromHex(Str(d[@"daemon_json_hex"]));
            NSDictionary *tel = Dict(Dict(raw.length ? [NSJSONSerialization JSONObjectWithData:raw options:0 error:nil] : nil)[@"telemetry"]);
            double hot = 0;
            for (NSString *k in @[@"temp_mcu", @"temp_psu", @"temp_ntc1", @"temp_ntc2"]) hot = MAX(hot, Num(tel[k], 0) / 10);
            p[@"temp"] = @(hot);
            self.pods[h] = p;
            if (hot >= 80) [self problem:[NSString stringWithFormat:@"%@ is running hot: %.0f °C", PodName(h), hot]];
            [self showVolumes];
        });
        PodCall(self.session, h, @"room.cgi", nil, ^(NSDictionary *d) {
            NSDictionary *st = Dict(d[@"state"]);
            if (!self.pods[h] || !Str(st[@"unit"]).length) return;
            NSMutableDictionary *p = [self.pods[h] mutableCopy];
            p[@"unit"] = st[@"unit"];
            p[@"ref"] = Str(st[@"ref"]);
            self.pods[h] = p;
            [self showVolumes];
        });
    }
}
- (void)showVolumes {
    for (UIView *v in self.volumes.arrangedSubviews) if ([v isKindOfClass:UIStackView.class])
        for (UIView *x in ((UIStackView *)v).arrangedSubviews) if ([x isKindOfClass:UISlider.class] && ((UISlider *)x).tracking) return;
    NSArray *live = self.live;
    NSMutableString *sig = [NSMutableString string];
    double sum = 0;
    for (NSString *h in live) { [sig appendFormat:@"%@:%@:%.0f|", h, self.pods[h][@"volume"], Num(self.pods[h][@"temp"], 0)]; sum += Num(self.pods[h][@"volume"], 0); }
    if (!self.master.tracking) {
        self.master.value = self.masterFrom = live.count ? sum / live.count : 0;
        self.masterText.text = live.count ? [NSString stringWithFormat:@"%.0f%%", self.master.value] : @"–";
    }
    if ([sig isEqual:self.shown]) return;
    self.shown = sig;
    for (UIView *v in self.volumes.arrangedSubviews) [v removeFromSuperview];
    __weak House *me = self;
    for (NSString *h in live) {
        UILabel *t = Label([NSString stringWithFormat:@"%.0f%%", Num(self.pods[h][@"volume"], 0)], Small(), UIColor.secondaryLabelColor);
        UISlider *s = Slider(0, 100, ^(float v) { t.text = [NSString stringWithFormat:@"%.0f%%", v]; }, ^(float v) {
            NSMutableDictionary *p = [me.pods[h] mutableCopy]; p[@"volume"] = @(lroundf(v)); me.pods[h] = p;
            [me send:h script:@"speaker.cgi" body:[NSString stringWithFormat:@"action=volume&pct=%.0f", v]];
        });
        s.value = Num(self.pods[h][@"volume"], 0);
        double temp = Num(self.pods[h][@"temp"], 0);
        NSString *n = temp > 0 ? [NSString stringWithFormat:@"%@  %.0f°", PodName(h), temp] : PodName(h);
        [self.volumes addArrangedSubview:Label(n, Small(), temp >= 80 ? UIColor.systemRedColor : UIColor.labelColor)];
        [self.volumes addArrangedSubview:HStack(@[s, t], 8)];
    }
}

#pragma mark Scenes

- (NSArray<NSDictionary *> *)allScenes {
    NSArray *built = @[
        @{ @"name": @"Movie night", @"volume": @55, @"eq": @[@0,@0,@0,@0,@0,@0,@0,@0,@0,@0], @"loudness": @"auto", @"glow": @NO },
        @{ @"name": @"Late night", @"volume": @25, @"eq": @[@-8,@-6,@-4,@-2,@0,@0,@1,@1,@0,@-1], @"loudness": @"auto", @"glow": @NO },
        @{ @"name": @"Party", @"volume": @70, @"eq": @[@5,@4,@3,@1.5,@0,@0,@0,@0,@0,@0], @"loudness": @"auto", @"glow": @YES, @"brightness": @100 } ];
    return [built arrayByAddingObjectsFromArray:[NSUserDefaults.standardUserDefaults arrayForKey:kScenes] ?: @[]];
}
- (void)showScenes {
    for (UIView *v in self.scenes.arrangedSubviews) [v removeFromSuperview];
    __weak House *me = self;
    NSArray *scenes = self.allScenes;
    for (NSUInteger i = 0; i < scenes.count; i++) {
        NSDictionary *s = scenes[i];
        NSString *what = [NSString stringWithFormat:@"Volume %d%%, glow %@", (int)Num(s[@"volume"], 0), Yes(s[@"glow"]) ? @"on" : @"off"];
        UIButton *run = Button(s[@"name"], @"play.circle", NO, ^{ [me apply:s]; });
        NSMutableArray *row = [NSMutableArray arrayWithObject:VStack(@[run, Label(what, Small(), UIColor.secondaryLabelColor)], 2)];
        if (i >= 3) {
            UIButton *del = Button(nil, @"trash", NO, ^{
                NSMutableArray *m = [([NSUserDefaults.standardUserDefaults arrayForKey:kScenes] ?: @[]) mutableCopy];
                [m removeObject:s];
                [NSUserDefaults.standardUserDefaults setObject:m forKey:kScenes];
                [me showScenes];
            });
            [del setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
            [row addObject:del];
        }
        [self.scenes addArrangedSubview:HStack(row, 8)];
    }
}
- (NSString *)eqBody:(NSArray *)eq extra:(NSDictionary *)extra {
    static const int hz[10] = { 31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000 };
    NSMutableArray *pairs = [NSMutableArray array];
    double peak = 0;
    for (NSUInteger i = 0; i < 10 && i < eq.count; i++) {
        double g = Num(eq[i], 0);
        peak = MAX(peak, g);
        NSString *type = i == 0 ? @"lowshelf" : i == 9 ? @"highshelf" : @"peak";
        [pairs addObject:@[[NSString stringWithFormat:@"eq%lu", (unsigned long)i],
            g ? [NSString stringWithFormat:@"%@,%d,%g,%g", type, hz[i], g, i == 0 || i == 9 ? 0.71 : 1.41] : @"off"]];
    }
    /* Bands overlap, so leave a little more room than the biggest single boost. */
    [pairs addObject:@[@"eq_pre", [NSString stringWithFormat:@"%g", peak > 0 ? -MIN(12, peak + 2) : 0]]];
    [pairs addObject:@[@"eq", @"1"]];
    for (NSString *k in extra) [pairs addObject:@[k, extra[k]]];
    NSMutableString *b = [NSMutableString stringWithString:@"action=set"];
    int n = 1;
    for (NSArray *p in pairs) { [b appendFormat:@"&k%d=%@&v%d=%@", n, p[0], n, ToHex(p[1])]; n++; }
    return b;
}
- (void)apply:(NSDictionary *)s {
    [self confirm:[NSString stringWithFormat:@"Apply “%@” to %lu pods? Volume %d%%.", s[@"name"], (unsigned long)self.live.count, (int)Num(s[@"volume"], 0)]
           action:@"Apply" run:^{
        [self all:@"speaker.cgi" body:[NSString stringWithFormat:@"action=volume&pct=%d", (int)Num(s[@"volume"], 30)]];
        [self all:@"sound.cgi" body:[self eqBody:Arr(s[@"eq"]) extra:@{ @"loudness": Str(s[@"loudness"]).length ? s[@"loudness"] : @"auto" }]];
        [self all:@"glow.cgi" body:Yes(s[@"glow"]) ? @"action=on" : @"action=off"];
        if (Yes(s[@"glow"]) && s[@"brightness"])
            [self all:@"glow.cgi" body:[NSString stringWithFormat:@"action=set&brightness=%d", (int)Num(s[@"brightness"], 100)]];
    }];
}
- (void)saveScene {
    NSString *h = self.leader;
    if (!h) { [self say:@"No pods" text:@"Wait until a pod shows up."]; return; }
    PodCall(self.session, h, @"sound.cgi", nil, ^(NSDictionary *d) {
        PodCall(self.session, h, @"glow.cgi", nil, ^(NSDictionary *g) {
            NSDictionary *s = Dict(d[@"sound"]);
            if (!Yes(d[@"ok"]) || !s.count) { [self problem:@"Could not read the current settings."]; return; }
            NSMutableArray *eq = [NSMutableArray array];
            for (int i = 0; i < 10; i++) {
                NSArray *b = Arr(s[@"eq_bands"]);
                [eq addObject:@(Num(s[@"eq"], 0) == 1 && i < (int)b.count ? Num(Dict(b[i])[@"db"], 0) : 0)];
            }
            [self ask:@"Name this scene" value:@"" secure:NO action:@"Save" then:^(NSString *name) {
                if (!name.length) return;
                NSMutableArray *m = [([NSUserDefaults.standardUserDefaults arrayForKey:kScenes] ?: @[]) mutableCopy];
                [m addObject:@{ @"name": name, @"volume": @(lroundf(self.master.value)), @"eq": eq, @"loudness": Str(s[@"loudness"]),
                                @"glow": @(Yes(g[@"enabled"])), @"brightness": @(Num(g[@"brightness"], 100)) }];
                [NSUserDefaults.standardUserDefaults setObject:m forKey:kScenes];
                [self showScenes];
            }];
        });
    });
}

#pragma mark Copy to all

- (void)copyFrom:(NSString *)what {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Copy from which pod?" message:@"Its settings replace those on the others."
        preferredStyle:UIAlertControllerStyleAlert];
    for (NSString *h in self.live) [a addAction:[UIAlertAction actionWithTitle:PodName(h) style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self copy:what from:h]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)copy:(NSString *)what from:(NSString *)from {
    NSString *script = [what isEqual:@"sound"] ? @"sound.cgi" : [what isEqual:@"glow"] ? @"glow.cgi" : @"settings.cgi";
    PodCall(self.session, from, script, nil, ^(NSDictionary *d) {
        if (!Yes(d[@"ok"])) { [self problem:Str(d[@"error"])]; return; }
        NSMutableArray *bodies = [NSMutableArray array];
        if ([what isEqual:@"sound"]) {
            NSDictionary *s = Dict(d[@"sound"]);
            NSMutableArray *pairs = [NSMutableArray array];
            NSArray *bands = Arr(s[@"eq_bands"]);
            for (NSUInteger i = 0; i < 10; i++) {
                NSDictionary *b = i < bands.count ? Dict(bands[i]) : @{};
                [pairs addObject:@[[NSString stringWithFormat:@"eq%lu", (unsigned long)i], b[@"type"] ?
                    [NSString stringWithFormat:@"%@,%g,%g,%g", b[@"type"], Num(b[@"hz"], 1000), Num(b[@"db"], 0), Num(b[@"q"], 1.41)] : @"off"]];
            }
            [pairs addObject:@[@"eq_pre", [NSString stringWithFormat:@"%g", Num(s[@"eq_pre"], 0)]]];
            [pairs addObject:@[@"eq", [NSString stringWithFormat:@"%d", (int)Num(s[@"eq"], 0)]]];
            [pairs addObject:@[@"reduce_bass", [NSString stringWithFormat:@"%d", (int)Num(s[@"reduce_bass"], 0)]]];
            if (Str(s[@"loudness"]).length) [pairs addObject:@[@"loudness", s[@"loudness"]]];
            NSMutableString *body = [NSMutableString stringWithString:@"action=set"];
            int n = 1;
            for (NSArray *p in pairs) { [body appendFormat:@"&k%d=%@&v%d=%@", n, p[0], n, ToHex(p[1])]; n++; }
            [bodies addObject:body];
        } else if ([what isEqual:@"glow"]) {
            [bodies addObject:Yes(d[@"enabled"]) ? @"action=on" : @"action=off"];
            NSMutableString *body = [NSMutableString stringWithFormat:@"action=set&brightness=%d", (int)Num(d[@"brightness"], 100)];
            if (Str(d[@"color"]).length) [body appendFormat:@"&color=%@", d[@"color"]];
            for (NSString *k in @[@"mode", @"effect", @"palette"]) if (Str(d[k]).length) [body appendFormat:@"&%@=%@", k, d[k]];
            [bodies addObject:body];
        } else {
            [bodies addObject:[NSString stringWithFormat:@"action=set&volume_limit=%d&idle_standby=%d", (int)Num(d[@"volume_limit"], 100), (int)Num(d[@"idle_standby"], 300)]];
        }
        int count = 0;
        for (NSString *h in self.live) {
            if ([h isEqual:from]) continue;
            for (NSString *b in bodies) [self send:h script:script body:b];
            count++;
        }
        [self say:@"Copying" text:[NSString stringWithFormat:@"Sent to %d pod%@. Any problem shows at the top of this screen.", count, count == 1 ? @"" : @"s"]];
    });
}
@end

UIViewController *MakeHouseVC(NSArray<NSString *> *hosts) {
    House *h = [House new];
    h.hosts = hosts;
    h.title = @"All pods";
    return h;
}
