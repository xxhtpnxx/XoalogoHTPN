#import <UIKit/UIKit.h>
#import "HTPNEditor.h"
#import "HTPNPicker.h"

static NSString *HTPNLogPath(void) {
    return [NSTemporaryDirectory() stringByAppendingPathComponent:@"XoalogoHTPN.log"];
}
static NSUncaughtExceptionHandler *HTPNOldHandler;
static void HTPNOnException(NSException *e) {
    NSString *s = [NSString stringWithFormat:@"%@: %@\n%@", e.name, e.reason, [e.callStackSymbols componentsJoinedByString:@"\n"]];
    if ([s containsString:@"HTPN"]) [s writeToFile:HTPNLogPath() atomically:YES encoding:NSUTF8StringEncoding error:nil];
    if (HTPNOldHandler) HTPNOldHandler(e);
}

// Chỉ dùng API công khai, không hook class riêng của app Ảnh.
@interface HTPNLauncher : NSObject
@property (nonatomic, strong) UIButton *button;
@end

@implementation HTPNLauncher
+ (instancetype)shared {
    static HTPNLauncher *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [HTPNLauncher new]; });
    return s;
}

- (UIWindow *)window {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows)
            if (w.isKeyWindow) return w;
    }
    return nil;
}

- (void)attach {
    UIWindow *w = [self window];
    if (!w || self.button.window == w) return;
    [self.button removeFromSuperview];
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setImage:[UIImage systemImageNamed:@"wand.and.stars"] forState:UIControlStateNormal];
    b.accessibilityLabel = @"Xoá vật thể hàng loạt";
    b.tintColor = UIColor.whiteColor;
    b.backgroundColor = UIColor.systemBlueColor;
    b.layer.cornerRadius = 25;
    CGSize s = w.bounds.size;
    b.frame = CGRectMake(s.width - 66, s.height - 220, 50, 50);
    b.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin;
    [b addTarget:self action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
    [b addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];
    [w addSubview:b];
    self.button = b;
}

- (void)drag:(UIPanGestureRecognizer *)g {
    UIView *v = g.view;
    CGPoint t = [g translationInView:v.superview];
    CGRect r = CGRectInset(v.superview.bounds, 30, 70);
    v.center = CGPointMake(MIN(MAX(v.center.x + t.x, CGRectGetMinX(r)), CGRectGetMaxX(r)),
                           MIN(MAX(v.center.y + t.y, CGRectGetMinY(r)), CGRectGetMaxY(r)));
    [g setTranslation:CGPointZero inView:v.superview];
}

- (UIViewController *)top {
    UIViewController *vc = [self window].rootViewController;
    while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) vc = vc.presentedViewController;
    return vc;
}

- (void)open {
    @try {
        HTPNPicker *p = [HTPNPicker new];
        UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:p];
        n.modalPresentationStyle = UIModalPresentationFullScreen;
        __weak UINavigationController *wn = n;
        p.onDone = ^(NSArray<NSString *> *ids) {
            [wn setViewControllers:@[ [[HTPNEditor alloc] initWithAssetIDs:ids] ] animated:YES];
        };
        [[self top] presentViewController:n animated:YES completion:nil];
    } @catch (NSException *e) {
        [self showLog:[NSString stringWithFormat:@"%@: %@", e.name, e.reason]];
    }
}

- (void)showLog:(NSString *)log {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"XoalogoHTPN gặp lỗi" message:log.length > 600 ? [log substringToIndex:600] : log preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Sao chép lỗi" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { UIPasteboard.generalPasteboard.string = log; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    [[self top] presentViewController:a animated:YES completion:nil];
}

// Lỗi của lần chạy trước (nếu app bị văng) được hiện lại một lần. Chỉ lưu trên máy.
- (void)showLastCrash {
    NSString *path = HTPNLogPath();
    NSString *log = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    if (!log.length) return;
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    [self showLog:log];
}
@end

__attribute__((constructor)) static void HTPNInit(void) {
    void (^go)(NSNotification *) = ^(NSNotification *n) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [[HTPNLauncher shared] attach];
            static dispatch_once_t once;
            dispatch_once(&once, ^{
                HTPNOldHandler = NSGetUncaughtExceptionHandler();
                NSSetUncaughtExceptionHandler(HTPNOnException);
                [[HTPNLauncher shared] showLastCrash];
            });
        });
    };
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:go];
}
