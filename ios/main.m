#import <UIKit/UIKit.h>
#import "common.h"
#import <arpa/inet.h>
#import <ifaddrs.h>
#import <net/if.h>

static NSString *const kSaved = @"savedPods";   // addresses added by hand or opened before
static NSString *const kLast  = @"lastPod";
static NSString *const kNames = @"podNames";    // address -> name the user chose

static NSDictionary *Names(void) { return [NSUserDefaults.standardUserDefaults dictionaryForKey:kNames] ?: @{}; }
static void SetName(NSString *host, NSString *name) {
    NSMutableDictionary *d = [Names() mutableCopy];
    name = [name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    d[host] = name.length ? name : nil;
    [NSUserDefaults.standardUserDefaults setObject:d forKey:kNames];
}

/* Accepts "192.168.1.5", "name.local" or a pasted URL; returns host[:port] or nil. */
static NSString *CleanHost(NSString *s) {
    s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!s.length) return nil;
    if (![s containsString:@"://"]) s = [@"http://" stringByAppendingString:s];
    NSURLComponents *c = [NSURLComponents componentsWithString:s];
    if (!c.host.length) return nil;
    NSString *h = c.host.lowercaseString;
    return c.port ? [NSString stringWithFormat:@"%@:%@", h, c.port] : h;
}
NSString *PodName(NSString *host) {
    if (Names()[host]) return Names()[host];
    return [host hasSuffix:@".local"] ? [host substringToIndex:host.length - 6] : host;
}

#pragma mark - Pod list

@interface ListVC : UITableViewController <NSNetServiceBrowserDelegate, NSNetServiceDelegate>
@property NSNetServiceBrowser *browser;
@property NSMutableSet<NSNetService *> *services;
@property NSMutableDictionary<NSString *, NSDictionary *> *found;   // IP (or .local) -> host, name
@property NSURLSession *session;
@end

@implementation ListVC
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Nicotine";
    UIView *back = [UIView new];
    self.tableView.backgroundView = back;
    [Backdrop fill:back];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(add)];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"hifispeaker.2.fill"]
        style:UIBarButtonItemStylePlain target:self action:@selector(house)];
    NSURLSessionConfiguration *c = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    c.timeoutIntervalForRequest = 4;
    c.HTTPMaximumConnectionsPerHost = 2;
    self.session = [NSURLSession sessionWithConfiguration:c];
    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(search) forControlEvents:UIControlEventValueChanged];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(search)
        name:UIApplicationWillEnterForegroundNotification object:nil];
    [self search];
}
- (NSArray<NSString *> *)saved { return [NSUserDefaults.standardUserDefaults stringArrayForKey:kSaved] ?: @[]; }
- (NSArray<NSString *> *)foundKeys {
    return [self.found.allKeys sortedArrayUsingComparator:^(NSString *a, NSString *b){ return [a compare:b options:NSNumericSearch]; }];
}
- (NSArray<NSString *> *)otherHosts {
    NSMutableArray *a = [self.saved mutableCopy];
    [a removeObjectsInArray:self.found.allKeys];
    for (NSDictionary *p in self.found.allValues) [a removeObject:p[@"host"]];
    return a;
}
- (void)search {
    [self.browser stop];
    self.services = [NSMutableSet set];
    self.found = [NSMutableDictionary dictionary];
    self.browser = [NSNetServiceBrowser new];
    self.browser.delegate = self;
    [self.browser searchForServicesOfType:@"_airplay._tcp." inDomain:@"local."];
    [self.tableView reloadData];
    [self scan];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [self.refreshControl endRefreshing];
    });
}
- (void)netServiceBrowser:(NSNetServiceBrowser *)b didFindService:(NSNetService *)s moreComing:(BOOL)more {
    [self.services addObject:s];
    s.delegate = self;
    [s resolveWithTimeout:8];
}
- (void)netServiceDidResolveAddress:(NSNetService *)svc {
    NSString *host = svc.hostName.lowercaseString;
    if ([host hasSuffix:@"."]) host = [host substringToIndex:host.length - 1];
    if (!host.length) return;
    NSString *ip = nil;
    for (NSData *d in svc.addresses) {
        const struct sockaddr *sa = d.bytes;
        char buf[INET_ADDRSTRLEN];
        if (sa->sa_family == AF_INET &&
            inet_ntop(AF_INET, &((const struct sockaddr_in *)sa)->sin_addr, buf, sizeof buf)) { ip = @(buf); break; }
    }
    [self probe:ip ?: host host:host name:svc.name done:nil];
}
/* Only a Nicotine pod answers on port 80 with a page that says so. */
- (void)probe:(NSString *)address host:(NSString *)host name:(NSString *)name done:(void (^)(void))done {
    NSMutableDictionary *found = self.found;   // a new search replaces it, so stale answers are dropped
    NSURL *u = [NSURL URLWithString:[NSString stringWithFormat:@"http://%@/", address]];
    if (!u) { if (done) done(); return; }
    [[self.session dataTaskWithURL:u completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        NSString *page = d ? [[NSString alloc] initWithData:d encoding:NSISOLatin1StringEncoding] : nil;
        if (page && [page rangeOfString:@"nicotine" options:NSCaseInsensitiveSearch].location != NSNotFound) {
            dispatch_async(dispatch_get_main_queue(), ^{
                /* Bonjour's name and .local address win over a bare IP from the scan. */
                if (name || !found[address])
                    found[address] = @{ @"host": host, @"name": name ?: @"Nicotine pod" };
                [self.tableView reloadData];
            });
        }
        if (done) done();
    }] resume];
}
/* Fallback for when Bonjour shows nothing: ask every address in the Wi-Fi's /24. */
- (void)scan {
    struct ifaddrs *list = NULL;
    uint32_t mine = 0;
    if (getifaddrs(&list) == 0) {
        for (struct ifaddrs *i = list; i; i = i->ifa_next) {
            if (i->ifa_addr && i->ifa_addr->sa_family == AF_INET && !strcmp(i->ifa_name, "en0"))
                mine = ntohl(((struct sockaddr_in *)i->ifa_addr)->sin_addr.s_addr);
        }
        freeifaddrs(list);
    }
    if (!mine) return;
    NSMutableDictionary *found = self.found;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        dispatch_semaphore_t slots = dispatch_semaphore_create(32);
        for (uint32_t n = 1; n < 255; n++) {
            uint32_t a = (mine & 0xffffff00u) | n;
            if (a == mine) continue;
            dispatch_semaphore_wait(slots, DISPATCH_TIME_FOREVER);
            NSString *ip = [NSString stringWithFormat:@"%u.%u.%u.%u", a >> 24, (a >> 16) & 255, (a >> 8) & 255, a & 255];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (found != self.found) { dispatch_semaphore_signal(slots); return; }
                [self probe:ip host:ip name:nil done:^{ dispatch_semaphore_signal(slots); }];
            });
        }
    });
}
- (void)house {
    NSMutableArray *a = [self.foundKeys mutableCopy];
    [a addObjectsFromArray:self.otherHosts];
    [self.navigationController pushViewController:MakeHouseVC(a) animated:YES];
}
- (void)shortcuts {
    NSMutableArray *items = [NSMutableArray arrayWithObject:[[UIApplicationShortcutItem alloc] initWithType:@"house" localizedTitle:@"All pods"
        localizedSubtitle:nil icon:[UIApplicationShortcutIcon iconWithSystemImageName:@"hifispeaker.2.fill"] userInfo:nil]];
    for (NSString *h in self.saved) {
        if (items.count == 4) break;
        [items addObject:[[UIApplicationShortcutItem alloc] initWithType:@"pod" localizedTitle:PodName(h) localizedSubtitle:h
            icon:[UIApplicationShortcutIcon iconWithSystemImageName:@"hifispeaker.fill"] userInfo:@{ @"host": h }]];
    }
    UIApplication.sharedApplication.shortcutItems = items;
}
- (void)run:(UIApplicationShortcutItem *)item {
    [self.navigationController popToRootViewControllerAnimated:NO];
    [self loadViewIfNeeded];
    if ([item.type isEqual:@"house"]) [self.navigationController pushViewController:MakeHouseVC(self.saved) animated:NO];
    else if ([(id)item.userInfo[@"host"] isKindOfClass:NSString.class]) [self open:(NSString *)item.userInfo[@"host"] animated:NO];
}
- (void)open:(NSString *)host animated:(BOOL)animated {
    NSMutableArray *a = [self.saved mutableCopy];
    if (![a containsObject:host]) [a addObject:host];
    [NSUserDefaults.standardUserDefaults setObject:a forKey:kSaved];
    [NSUserDefaults.standardUserDefaults setObject:host forKey:kLast];
    [self shortcuts];
    [self.navigationController pushViewController:MakePodVC(host) animated:animated];
    [self.tableView reloadData];
}
- (void)add {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Add a pod"
        message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *t){
        t.placeholder = @"Name (optional), e.g. Kitchen";
        t.autocapitalizationType = UITextAutocapitalizationTypeWords;
    }];
    [a addTextFieldWithConfigurationHandler:^(UITextField *t){
        t.placeholder = @"IP address or .local name";
        t.keyboardType = UIKeyboardTypeURL;
        t.autocorrectionType = UITextAutocorrectionTypeNo;
        t.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Add" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
        NSString *h = CleanHost(a.textFields[1].text);
        if (!h) return;
        SetName(h, a.textFields[0].text);
        [self open:h animated:YES];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)renamePod:(NSString *)host {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Name this pod"
        message:host preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *t){
        t.text = Names()[host];
        t.placeholder = @"e.g. Kitchen";
        t.autocapitalizationType = UITextAutocapitalizationTypeWords;
        t.clearButtonMode = UITextFieldViewModeAlways;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
        SetName(host, a.textFields[0].text);
        [self.tableView reloadData];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
/* The address a row opens: a found pod that was saved or named by IP keeps using it. */
- (NSString *)hostAt:(NSIndexPath *)p {
    if (p.section == 1) return self.otherHosts[p.row];
    NSString *key = self.foundKeys[p.row];
    if (Names()[key] || [self.saved containsObject:key]) return key;
    return self.found[key][@"host"];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    return s == 0 ? self.found.count : self.otherHosts.count;
}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    if (s == 0) return @"On this network";
    return self.otherHosts.count ? @"Saved" : nil;
}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0 && !self.found.count)
        return @"Searching… If nothing shows up, check that Local Network is allowed for this app in Settings, pull down to retry, or tap + to type an address.";
    return nil;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"c"]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"c"];
    NSString *host = [self hostAt:p];
    NSString *fallback = p.section == 0 ? self.found[self.foundKeys[p.row]][@"name"] : PodName(host);
    c.textLabel.text = Names()[host] ?: fallback;
    c.detailTextLabel.text = host;
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    UIBackgroundConfiguration *bg = UIBackgroundConfiguration.listGroupedCellConfiguration;
    bg.backgroundColor = [UIColor colorWithWhite:1 alpha:0.07];
    bg.visualEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
    c.backgroundConfiguration = bg;
    c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p {
    [t deselectRowAtIndexPath:p animated:YES];
    [self open:[self hostAt:p] animated:YES];
}
- (UISwipeActionsConfiguration *)tableView:(UITableView *)t trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)p {
    NSString *host = [self hostAt:p];
    UIContextualAction *ren = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Rename"
        handler:^(UIContextualAction *x, UIView *v, void (^done)(BOOL)){ done(YES); [self renamePod:host]; }];
    ren.backgroundColor = UIColor.systemBlueColor;
    NSMutableArray *actions = [NSMutableArray array];
    if (p.section == 1) {
        [actions addObject:[UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Delete"
            handler:^(UIContextualAction *x, UIView *v, void (^done)(BOOL)){
                NSMutableArray *a = [self.saved mutableCopy];
                [a removeObject:host];
                [NSUserDefaults.standardUserDefaults setObject:a forKey:kSaved];
                SetName(host, @"");
                done(YES);
                [t reloadData];
            }]];
    }
    [actions addObject:ren];
    UISwipeActionsConfiguration *cfg = [UISwipeActionsConfiguration configurationWithActions:actions];
    cfg.performsFirstActionWithFullSwipe = NO;
    return cfg;
}
@end

#pragma mark - App

@interface SceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation SceneDelegate
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)o {
    if (![scene isKindOfClass:UIWindowScene.class]) return;
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.window.tintColor = Accent();
    ListVC *list = [[ListVC alloc] initWithStyle:UITableViewStyleInsetGrouped];
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:list];
    [self.window makeKeyAndVisible];
    [list shortcuts];
    if (o.shortcutItem) { [list run:o.shortcutItem]; return; }
    NSString *last = [NSUserDefaults.standardUserDefaults stringForKey:kLast];
    if (last && [list.saved containsObject:last]) [list open:last animated:NO];
}
- (void)windowScene:(UIWindowScene *)scene performActionForShortcutItem:(UIApplicationShortcutItem *)item completionHandler:(void (^)(BOOL))done {
    UINavigationController *nav = (UINavigationController *)self.window.rootViewController;
    [(ListVC *)nav.viewControllers.firstObject run:item];
    done(YES);
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@end
@implementation AppDelegate
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class)); }
}
