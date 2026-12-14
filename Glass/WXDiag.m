#import "WXDiag.h"
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <dlfcn.h>
#import <sys/utsname.h>

#if defined(__arm64e__)
#define WX_DIAG_ARCH @"arm64e"
#elif defined(__arm64__)
#define WX_DIAG_ARCH @"arm64"
#else
#define WX_DIAG_ARCH @"unknown"
#endif

static NSString *const WXDiagVersion = @"0.1.1";

static void WXDiagNoopFunction(void) {}

@interface WXDiag ()
@property (nonatomic, strong) NSMutableArray<NSString *> *writablePaths;
@property (nonatomic, strong) UIWindow *diagWindow;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *countLabel;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, assign) NSInteger navHits;
@property (nonatomic, assign) NSInteger tabHits;
@property (nonatomic, assign) BOOL overlayDismissed;
@property (nonatomic, assign) BOOL classDumpScheduled;
@end

@implementation WXDiag

+ (instancetype)shared {
    static WXDiag *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[WXDiag alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _writablePaths = [NSMutableArray array];
    }
    return self;
}

#pragma mark - 路径与环境

- (NSArray<NSString *> *)candidatePaths {
    NSString *home = NSHomeDirectory();
    return @[
        [home stringByAppendingPathComponent:@"Documents/WXLiquid_diag.txt"],
        [home stringByAppendingPathComponent:@"tmp/WXLiquid_diag.txt"],
        @"/var/mobile/Library/Logs/WeChatLiquidTheme.log",
        @"/var/mobile/Library/Logs/WXLiquid_diag.txt",
        @"/tmp/WXLiquid_diag.txt",
        @"/var/jb/tmp/WXLiquid_diag.txt",
    ];
}

- (NSString *)currentDylibPath {
    Dl_info info;
    if (dladdr((void *)WXDiagNoopFunction, &info) && info.dli_fname) {
        return [NSString stringWithUTF8String:info.dli_fname];
    }
    return @"?";
}

- (void)boot {
    @try {
        NSMutableArray<NSString *> *ok = [NSMutableArray array];
        for (NSString *p in [self candidatePaths]) {
            @try {
                NSString *dir = [p stringByDeletingLastPathComponent];
                [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                          withIntermediateDirectories:YES
                                                           attributes:nil
                                                                error:nil];
                NSString *probe = [NSString stringWithFormat:@"# writable probe %@\n", [NSDate date]];
                if ([probe writeToFile:p atomically:YES encoding:NSUTF8StringEncoding error:nil]) {
                    [ok addObject:p];
                }
            } @catch (__unused NSException *e) {}
        }
        self.writablePaths = ok;

        struct utsname u;
        memset(&u, 0, sizeof(u));
        uname(&u);
        NSString *machine = [NSString stringWithCString:u.machine encoding:NSUTF8StringEncoding] ?: @"?";
        NSString *procName = NSProcessInfo.processInfo.processName ?: @"?";
        NSString *bundleID = NSBundle.mainBundle.bundleIdentifier ?: @"?";
        NSString *osVer = [UIDevice currentDevice].systemVersion ?: @"?";

        [self log:@"================ WXLiquid 诊断启动 ================"];
        [self log:@"version=%@ arch=%@", WXDiagVersion, WX_DIAG_ARCH];
        [self log:@"process=%@ bundleID=%@", procName, bundleID];
        [self log:@"iOS=%@ machine=%@", osVer, machine];
        [self log:@"dylib=%@", [self currentDylibPath]];
        [self log:@"mainBundle=%@", NSBundle.mainBundle.bundlePath ?: @"?"];
        [self log:@"home=%@", NSHomeDirectory()];
        [self log:@"writablePaths=%@", ok.count ? [ok componentsJoinedByString:@"; "] : @"NONE"];
        [self logInjectedImages];
        [self log:@"=================================================="];
    } @catch (__unused NSException *e) {}
}

- (void)logInjectedImages {
    @try {
        NSMutableArray<NSString *> *found = [NSMutableArray array];
        uint32_t n = _dyld_image_count();
        for (uint32_t i = 0; i < n; i++) {
            const char *name = _dyld_get_image_name(i);
            if (!name) continue;
            NSString *s = [NSString stringWithUTF8String:name];
            NSString *low = s.lowercaseString;
            if ([low containsString:@"substrate"] || [low containsString:@"ellekit"] ||
                [low containsString:@"hooker"] || [low containsString:@"roothide"] ||
                [low containsString:@"wechatliquidtheme"]) {
                [found addObject:s];
            }
        }
        [self log:@"injectedImages(%lu)=%@", (unsigned long)found.count,
            found.count ? [found componentsJoinedByString:@"; "] : @"NONE"];
    } @catch (__unused NSException *e) {}
}

- (void)log:(NSString *)format, ... {
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);

    NSLog(@"[WXDiag] %@", msg);

    @try {
        NSString *line = [NSString stringWithFormat:@"%@ %@\n", [NSDate date], msg];
        NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
        for (NSString *p in self.writablePaths) {
            @try {
                NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:p];
                if (h) {
                    [h seekToEndOfFile];
                    [h writeData:data];
                    [h closeFile];
                } else {
                    [data writeToFile:p atomically:YES];
                }
            } @catch (__unused NSException *e) {}
        }
    } @catch (__unused NSException *e) {}
}

#pragma mark - 悬浮诊断条

- (CGFloat)topInset {
    CGFloat inset = 47.0;
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                CGFloat sb = ws.statusBarManager.statusBarFrame.size.height;
                if (sb > 0) {
                    inset = sb + 6.0;
                    break;
                }
            }
        }
    }
    return inset;
}

- (void)showOverlay {
    @try {
        if (self.overlayDismissed) return;
        if (self.diagWindow) {
            [self updateOverlay];
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                if (self.diagWindow || self.overlayDismissed) return;

                const CGFloat w = 236.0;
                const CGFloat h = 48.0;
                CGFloat screenW = [UIScreen mainScreen].bounds.size.width;

                UIWindow *win = [[UIWindow alloc] initWithFrame:CGRectMake((screenW - w) / 2.0,
                                                                          [self topInset], w, h)];
                win.windowLevel = UIWindowLevelAlert + 5;
                win.backgroundColor = [UIColor clearColor];
                win.userInteractionEnabled = YES;

                UIViewController *vc = [UIViewController new];
                vc.view.backgroundColor = [UIColor clearColor];
                win.rootViewController = vc;

                UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(8, 0, w - 16, h)];
                bar.backgroundColor = [UIColor colorWithRed:0.04 green:0.11 blue:0.07 alpha:0.94];
                bar.layer.cornerRadius = 12;
                bar.layer.borderWidth = 1.0;
                bar.layer.borderColor = [UIColor colorWithRed:0.25 green:1.0 blue:0.55 alpha:0.95].CGColor;
                bar.clipsToBounds = YES;
                [vc.view addSubview:bar];

                UILabel *status = [[UILabel alloc] initWithFrame:CGRectMake(12, 5, w - 16 - 56, 18)];
                status.text = @"● WXLiquid 0.1.1 已注入";
                status.textColor = [UIColor colorWithRed:0.40 green:1.0 blue:0.62 alpha:1.0];
                status.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
                [bar addSubview:status];
                self.statusLabel = status;

                UILabel *count = [[UILabel alloc] initWithFrame:CGRectMake(12, 25, w - 16 - 56, 17)];
                count.text = @"导航栏 0 · 标签栏 0";
                count.textColor = [UIColor whiteColor];
                count.font = [UIFont monospacedDigitSystemFontOfSize:11 weight:UIFontWeightRegular];
                [bar addSubview:count];
                self.countLabel = count;

                UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
                close.frame = CGRectMake(w - 16 - 34, 7, 28, 28);
                [close setTitle:@"×" forState:UIControlStateNormal];
                close.titleLabel.font = [UIFont systemFontOfSize:21 weight:UIFontWeightBold];
                [close setTitleColor:[UIColor colorWithWhite:0.85 alpha:1.0] forState:UIControlStateNormal];
                [close addTarget:self action:@selector(closeOverlay) forControlEvents:UIControlEventTouchUpInside];
                [bar addSubview:close];

                UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self
                                                                                      action:@selector(onBarTap)];
                [bar addGestureRecognizer:tap];

                UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self
                                                                                     action:@selector(onPan:)];
                [bar addGestureRecognizer:pan];

                win.hidden = NO;
                self.diagWindow = win;

                __weak typeof(self) weakSelf = self;
                self.timer = [NSTimer scheduledTimerWithTimeInterval:0.5
                                                             repeats:YES
                                                               block:^(NSTimer *t) {
                    [weakSelf updateOverlay];
                }];

                [self log:@"overlay shown, windows=%lu", (unsigned long)[UIApplication sharedApplication].windows.count];

                if (!self.classDumpScheduled) {
                    self.classDumpScheduled = YES;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                                   dispatch_get_main_queue(), ^{
                        [weakSelf dumpClasses];
                    });
                }
            } @catch (__unused NSException *e) {}
        });
    } @catch (__unused NSException *e) {}
}

- (void)updateOverlay {
    if (!self.diagWindow) return;
    self.countLabel.text = [NSString stringWithFormat:@"导航栏 %ld · 标签栏 %ld",
                            (long)self.navHits, (long)self.tabHits];
}

- (void)closeOverlay {
    self.overlayDismissed = YES;
    [self.timer invalidate];
    self.timer = nil;
    self.diagWindow.hidden = YES;
    self.diagWindow = nil;
    [self log:@"overlay dismissed by user"];
}

- (void)onBarTap {
    [self dumpClasses];
    self.statusLabel.text = @"● 已重新扫描，见诊断文件";
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        weakSelf.statusLabel.text = @"● WXLiquid 0.1.1 已注入";
    });
}

- (void)onPan:(UIPanGestureRecognizer *)pan {
    UIWindow *win = self.diagWindow;
    if (!win) return;
    CGPoint translation = [pan translationInView:win];
    CGPoint center = win.center;
    center.x += translation.x;
    center.y += translation.y;
    win.center = center;
    [pan setTranslation:CGPointZero inView:win];
}

- (void)noteNavBarHit {
    self.navHits++;
}

- (void)noteTabBarHit {
    self.tabHits++;
}

#pragma mark - 微信 UI 类侦察

- (void)dumpClasses {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @try {
            unsigned int outCount = 0;
            __unsafe_unretained Class *classes = objc_copyClassList(&outCount);
            if (!classes) {
                [self log:@"dumpClasses: objc_copyClassList returned NULL"];
                return;
            }

            NSArray<NSString *> *keywords = @[
                @"NavigationBar", @"NavBar", @"TabBar", @"Tabbar", @"ToolBar", @"Toolbar",
                @"NavigationItem", @"InputBar", @"InputView", @"InputAccessory", @"InputTool",
                @"Keyboard", @"Chat", @"Conversation", @"Message", @"Bubble", @"Msg",
                @"Timeline", @"Moment", @"Contact", @"Friend", @"Session", @"Profile",
                @"Menu", @"ActionSheet", @"Alert", @"Popover", @"ContextMenu",
                @"Blur", @"Glass", @"Vibrancy", @"VisualEffect", @"Backdrop",
                @"MM", @"WC", @"WX"
            ];

            NSMutableArray<NSString *> *hits = [NSMutableArray array];
            for (unsigned int i = 0; i < outCount; i++) {
                Class cls = classes[i];
                NSString *name = NSStringFromClass(cls);
                if (!name || name.length == 0) continue;

                BOOL matched = NO;
                for (NSString *kw in keywords) {
                    if ([name rangeOfString:kw options:NSCaseInsensitiveSearch].location != NSNotFound) {
                        matched = YES;
                        break;
                    }
                }
                if (!matched) continue;

                NSMutableArray<NSString *> *chain = [NSMutableArray array];
                Class cur = cls;
                int depth = 0;
                while (cur && depth < 6) {
                    [chain addObject:NSStringFromClass(cur)];
                    cur = class_getSuperclass(cur);
                    depth++;
                }

                BOOL overridesLayout = NO;
                Method own = class_getInstanceMethod(cls, @selector(layoutSubviews));
                Class sup = class_getSuperclass(cls);
                Method supM = sup ? class_getInstanceMethod(sup, @selector(layoutSubviews)) : NULL;
                if (own && own != supM) {
                    overridesLayout = YES;
                }

                NSString *line = [NSString stringWithFormat:@"%@  |  %@%@",
                                  name,
                                  [chain componentsJoinedByString:@" -> "],
                                  overridesLayout ? @"  [重写layoutSubviews]" : @""];
                [hits addObject:line];
            }
            free(classes);

            [hits sortUsingSelector:@selector(compare:)];

            NSMutableArray<NSString *> *report = [NSMutableArray array];
            [report addObject:[NSString stringWithFormat:@"===== WXLiquid 类侦察 %@ =====", [NSDate date]]];
            [report addObject:[NSString stringWithFormat:@"runtime classes total=%u, matched=%lu",
                               outCount, (unsigned long)hits.count]];
            [report addObjectsFromArray:hits];
            [report addObject:@"===== END ====="];

            NSString *text = [report componentsJoinedByString:@"\n"];
            [self writeReport:text];

            [self log:@"dumpClasses done: total=%u matched=%lu", outCount, (unsigned long)hits.count];
            // 主日志里只放前 25 个，避免刷屏；完整清单在 WXLiquid_classes.txt
            NSUInteger preview = MIN(25, hits.count);
            for (NSUInteger i = 0; i < preview; i++) {
                [self log:@"  class[%lu] %@", (unsigned long)i, hits[i]];
            }
        } @catch (NSException *e) {
            [self log:@"dumpClasses error: %@", e.reason];
        }
    });
}

- (void)writeReport:(NSString *)report {
    @try {
        NSString *fname = @"WXLiquid_classes.txt";
        for (NSString *p in [self candidatePaths]) {
            @try {
                NSString *dir = [p stringByDeletingLastPathComponent];
                NSString *cp = [dir stringByAppendingPathComponent:fname];
                [report writeToFile:cp atomically:YES encoding:NSUTF8StringEncoding error:nil];
            } @catch (__unused NSException *e) {}
        }
    } @catch (__unused NSException *e) {}
}

@end
