/* Room tab with the layout editor. Writes the same request as the web page, and additionally
   keeps the room's lead speaker and timing hold as they are. */
#import "common.h"

@interface RoomEditor : Screen
@property UIStackView *body;
@property NSDictionary *state;
@property NSMutableDictionary<NSString *, NSString *> *roles, *sparts;     // unit -> part
@property NSMutableArray<NSMutableDictionary *> *dests;                   // other AirPlay speakers
@property NSString *roomName, *shown;
@property BOOL edited, extOn, scanning;
@end

static NSArray *Roles(void) { return @[@"", @"stereo", @"left", @"right", @"mono", @"fl", @"fr", @"c", @"lfe", @"sl", @"sr", @"hl", @"hr"]; }
static NSArray *ExtParts(void) { return @[@"", @"stereo", @"left", @"right", @"mono", @"fp", @"sp", @"hp", @"fl", @"fr", @"c", @"lfe", @"sl", @"sr", @"hl", @"hr"]; }
static BOOL Single(NSString *part) { return part.length && ![@[@"stereo", @"left", @"right", @"mono"] containsObject:part]; }
static NSString *Part(NSString *k) {
    NSDictionary *n = @{ @"": @"Not used", @"stereo": @"Everything", @"left": @"Left", @"right": @"Right", @"mono": @"Mono",
        @"fp": @"Front pair", @"sp": @"Surround pair", @"hp": @"Height pair", @"auto": @"Fills in its side", @"bass": @"Bass only",
        @"off": @"Stays silent" };
    if ([k hasPrefix:@"x"]) return @"Custom mix";
    return n[k] ?: Title(k);
}
static UIButton *Pick(NSArray *keys, NSString *current, void (^pick)(NSString *)) {
    UIButton *b = MenuButton();
    if (current.length > 1 && ![keys containsObject:current]) keys = [keys arrayByAddingObject:current];   // keep a custom mix
    NSMutableArray *items = [NSMutableArray array];
    __weak UIButton *weak = b;
    for (NSString *k in keys) {
        UIAction *a = [UIAction actionWithTitle:Part(k) image:nil identifier:nil handler:^(UIAction *x) { SetTitle(weak, Part(k)); pick(k); }];
        a.state = [k isEqual:current] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [items addObject:a];
    }
    b.menu = [UIMenu menuWithChildren:items];
    b.showsMenuAsPrimaryAction = YES;
    SetTitle(b, Part(current));
    return b;
}

@implementation RoomEditor
- (void)build {
    self.body = [self card:@"Room" views:@[]];
}
- (void)refresh {
    if (self.edited || self.scanning) return;      // your unsent choices win over the pod's state
    [self get:@"room.cgi" then:^(NSDictionary *d) {
        if (self.edited || self.scanning) return;
        if (!Yes(d[@"running"])) { [self problem:@"The room service is not running on this pod."]; return; }
        [self load:Dict(d[@"state"])];
    }];
}
/* Pods it can hear, plus members that are not answering. */
- (NSArray<NSDictionary *> *)pods {
    NSMutableArray *a = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    NSString *mine = Str(self.state[@"unit"]);
    [a addObject:@{ @"unit": mine, @"name": TextFromHex(self.state[@"name_hex"]), @"ip": self.host ?: @"", @"room": Str(self.state[@"room"]),
                    @"role": Str(self.state[@"role"]) }];
    [seen addObject:mine];
    for (id x in Arr(self.state[@"peers"])) {
        NSDictionary *p = Dict(x);
        if (Num(p[@"age_s"], 99) >= 15 || [seen containsObject:Str(p[@"unit"])]) continue;
        [a addObject:@{ @"unit": Str(p[@"unit"]), @"name": TextFromHex(p[@"name_hex"]), @"ip": Str(p[@"ip"]), @"room": Str(p[@"room"]),
                        @"role": Str(p[@"role"]) }];
        [seen addObject:Str(p[@"unit"])];
    }
    for (id x in Arr(self.state[@"members"])) {
        NSDictionary *m = Dict(x);
        if (![seen containsObject:Str(m[@"unit"])])
            [a addObject:@{ @"unit": Str(m[@"unit"]), @"name": @"", @"ip": @"", @"room": Str(self.state[@"room"]), @"role": Str(m[@"role"]), @"gone": @YES }];
    }
    return a;
}
- (void)load:(NSDictionary *)st {
    self.state = st;
    self.roomName = TextFromHex(st[@"room_name_hex"]);
    self.roles = [NSMutableDictionary dictionary];
    self.sparts = [NSMutableDictionary dictionary];
    for (id x in Arr(st[@"members"])) {
        self.roles[Str(Dict(x)[@"unit"])] = Str(Dict(x)[@"role"]);
        self.sparts[Str(Dict(x)[@"unit"])] = Str(Dict(x)[@"spart"]);
    }
    NSDictionary *ext = Dict(st[@"ext"]);
    self.extOn = Yes(ext[@"on"]);
    self.dests = [NSMutableArray array];
    for (id x in Arr(ext[@"dests"])) [self.dests addObject:[Dict(x) mutableCopy]];
    [self rebuild:NO];
}
- (void)changed { self.edited = YES; [self rebuild:YES]; }
- (void)rebuild:(BOOL)force {
    NSArray *pods = [self pods];
    NSMutableString *sig = [NSMutableString stringWithFormat:@"%@|%@|%@|%d|%@", self.roomName, self.roles, self.sparts, self.extOn, self.dests];
    for (NSDictionary *p in pods) [sig appendFormat:@"|%@%@%@", p[@"unit"], p[@"name"], p[@"ip"]];
    if (!force && [sig isEqual:self.shown]) return;
    self.shown = sig;
    NSArray *old = self.body.arrangedSubviews;
    for (NSUInteger i = 1; i < old.count; i++) [old[i] removeFromSuperview];
    __weak RoomEditor *me = self;
    BOOL exists = Str(self.state[@"room"]).length > 0;

    UIButton *name = Button(self.roomName.length ? self.roomName : @"Name the room", @"pencil", NO, ^{
        [me ask:@"Room name" value:me.roomName secure:NO action:@"OK" then:^(NSString *n) { me.roomName = n; [me changed]; }];
    });
    [self.body addArrangedSubview:Row(@"Name", name)];
    for (NSDictionary *p in pods) {
        NSString *unit = p[@"unit"], *ip = p[@"ip"], *role = self.roles[unit] ?: @"";
        NSString *title = ip.length && ![PodName(ip) isEqual:ip] ? PodName(ip) : ([p[@"name"] length] ? p[@"name"] : unit);
        NSString *sub = [NSString stringWithFormat:@"%@%@%@", unit, [unit isEqual:Str(self.state[@"unit"])] ? @" · this pod" :
            (p[@"gone"] ? @" · not answering" : @""), [unit isEqual:Str(self.state[@"ref"])] ? @" · receives AirPlay" : @""];
        UIButton *ding = Button(nil, @"bell.fill", NO, ^{
            [me post:@"room.cgi" body:[@"action=identify&unit=" stringByAppendingString:unit] then:nil];
        });
        UIButton *part = Pick(Roles(), role, ^(NSString *k) { me.roles[unit] = k; [me changed]; });
        UIStackView *who = VStack(@[Label(title, [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline], UIColor.labelColor),
                                    Label(sub, Small(), UIColor.secondaryLabelColor)], 2);
        [self.body addArrangedSubview:HStack(@[who, part, ding], 8)];
        if (Single(role))
            [self.body addArrangedSubview:Row(@"   With stereo music", Pick(@[@"auto", @"left", @"right", @"mono", @"bass", @"off"],
                self.sparts[unit].length ? self.sparts[unit] : @"auto", ^(NSString *k) { me.sparts[unit] = k; [me changed]; }))];
    }

    if (Yes(Dict(self.state[@"ext"])[@"available"])) {
        UISwitch *sw = Switch(^(BOOL on) { me.extOn = on; [me changed]; });
        sw.on = self.extOn;
        [self.body addArrangedSubview:Row(@"Other AirPlay speakers", sw)];
        if (self.extOn) {
            for (NSMutableDictionary *dest in self.dests) {
                NSString *n = TextFromHex(dest[@"name_hex"]);
                [self.body addArrangedSubview:Row(n.length ? n : Str(dest[@"id"]),
                    Pick(ExtParts(), Str(dest[@"part"]), ^(NSString *k) { dest[@"part"] = k; [me changed]; }))];
                for (NSArray *num in @[@[@"trim_ms", @"   Timing trim", @"ms", @500, @5], @[@"level", @"   Volume offset", @"dB", @50, @1]]) {
                    UILabel *v = Label([NSString stringWithFormat:@"%d %@", (int)Num(dest[num[0]], 0), num[2]], Small(), UIColor.secondaryLabelColor);
                    UIStepper *s = [UIStepper new];
                    s.minimumValue = -[num[3] intValue]; s.maximumValue = [num[3] intValue]; s.stepValue = [num[4] intValue];
                    s.value = Num(dest[num[0]], 0);
                    [s addAction:[UIAction actionWithHandler:^(UIAction *x) {
                        int val = (int)((UIStepper *)x.sender).value;
                        dest[num[0]] = @(val); v.text = [NSString stringWithFormat:@"%d %@", val, num[2]]; me.edited = YES;
                    }] forControlEvents:UIControlEventValueChanged];
                    [self.body addArrangedSubview:Row(num[1], HStack(@[v, s], 8))];
                }
            }
            [self.body addArrangedSubview:Button(self.scanning ? @"Looking…" : @"Look for AirPlay speakers", @"magnifyingglass", NO, ^{ [me scan]; })];
        }
    }
    UIButton *apply = Button(exists ? @"Apply changes" : @"Create room", @"checkmark", YES, ^{ [me apply]; });
    apply.enabled = self.edited;
    [self.body addArrangedSubview:apply];
    if (self.edited) [self.body addArrangedSubview:Button(@"Discard changes", @"arrow.uturn.backward", NO, ^{
        me.edited = NO; me.shown = nil; [me refresh];
    })];
    if (exists) [self.body addArrangedSubview:Button(@"Take the room apart", @"xmark", NO, ^{
        [me confirm:@"Every pod goes back to playing by itself." action:@"Take apart" run:^{
            [me post:@"room.cgi" body:@"action=dissolve" then:^(NSDictionary *d) { if (Yes(d[@"ok"])) { me.edited = NO; me.shown = nil; } }];
        }];
    })];
}
- (void)scan {
    if (self.scanning) return;
    self.scanning = YES;
    [self rebuild:YES];
    PodCall(self.session, self.host, @"room.cgi?action=scan", nil, ^(NSDictionary *d) {
        self.scanning = NO;
        if (!Yes(d[@"ok"])) [self problem:Str(d[@"error"])];
        for (id x in Arr(d[@"speakers"])) {
            NSDictionary *f = Dict(x);
            BOOL have = NO;
            for (NSDictionary *o in self.dests) if ([o[@"id"] isEqual:f[@"id"]]) have = YES;
            if (!have && Yes(f[@"ok"]))
                [self.dests addObject:[@{ @"id": Str(f[@"id"]), @"name_hex": Str(f[@"name_hex"]), @"part": @"", @"spart": @"auto", @"trim_ms": @0, @"level": @0 } mutableCopy]];
        }
        [self rebuild:YES];
    });
}
/* The request exactly as room.cgi parses it. */
- (NSString *)pushBody {
    NSMutableArray *members = [NSMutableArray array], *stereo = [NSMutableArray array], *dests = [NSMutableArray array];
    for (NSDictionary *p in [self pods]) {
        NSString *unit = p[@"unit"], *role = self.roles[unit];
        if (!role.length) continue;
        [members addObject:[NSString stringWithFormat:@"%@-%@", unit, role]];
        NSString *how = self.sparts[unit];
        if (Single(role) && how.length && ![how isEqual:@"auto"]) [stereo addObject:[NSString stringWithFormat:@"%@-%@", unit, how]];
    }
    NSString *(^n)(id) = ^(id v) { int i = (int)Num(v, 0); return [NSString stringWithFormat:@"%@%d", i < 0 ? @"n" : @"", abs(i)]; };
    for (NSDictionary *d in self.dests) {
        NSString *part = Str(d[@"part"]), *how = Str(d[@"spart"]), *hex = Str(d[@"name_hex"]);
        if (!part.length) continue;
        if (hex.length > 160) hex = [hex substringToIndex:160];
        [dests addObject:[NSString stringWithFormat:@"%@-%@-%@-%@-%@-%@", d[@"id"], part, n(d[@"trim_ms"]), n(d[@"level"]), hex,
                          Single(part) && how.length ? how : @"auto"]];
    }
    int hold = (int)Num(Dict(self.state[@"ext"])[@"hold_ms"], 0);
    NSString *name = self.roomName.length ? self.roomName : @"Room";
    if (name.length > 40) name = [name substringToIndex:40];
    return [NSString stringWithFormat:@"action=push&name=%@&members=%@&stereo=%@&ext=%@&dests=%@&ref=%@&room=%@%@",
        ToHex(name), [members componentsJoinedByString:@"."], [stereo componentsJoinedByString:@"."], self.extOn && dests.count ? @"on" : @"off",
        [dests componentsJoinedByString:@"."], Str(self.state[@"ref"]), Str(self.state[@"room"]),
        hold ? [NSString stringWithFormat:@"&hold=%d", hold] : @""];
}
- (void)apply {
    int used = 0, ext = 0;
    for (NSDictionary *p in [self pods]) if (self.roles[p[@"unit"]].length) used++;
    for (NSDictionary *d in self.dests) if (Str(d[@"part"]).length && self.extOn) ext++;
    if (!self.roles[Str(self.state[@"unit"])].length) { [self say:@"This pod needs a part" text:@"Or open the page of a pod that stays in the room."]; return; }
    if (used < 2 && !ext) { [self say:@"Not enough speakers" text:@"Give at least two speakers a part."]; return; }
    NSString *body = [self pushBody];
    if (body.length > 4000) { [self say:@"Too much for one request" text:@"Use fewer speakers or shorter names."]; return; }
    [self confirm:@"Change the room? Every pod in it gets the new layout, and playback may stop for a moment."
           action:@"Apply" run:^{
        [self post:@"room.cgi" body:body then:^(NSDictionary *d) {
            if (!Yes(d[@"ok"])) return;
            self.edited = NO; self.shown = nil;
            if (d[@"all_reached"] && !Yes(d[@"all_reached"])) [self say:@"One pod did not answer" text:@"Apply again when it is back."];
        }];
    }];
}
- (NSTimeInterval)interval { return 4; }
@end

UIViewController *MakeRoomScreen(void) { return [RoomEditor new]; }
