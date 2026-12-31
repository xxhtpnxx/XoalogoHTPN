#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
#import <PhotosUI/PhotosUI.h>
#import "HTPNEditor.h"

// Chỉ dùng API công khai, không hook class riêng của app Ảnh.
@interface HTPNLauncher : NSObject <PHPickerViewControllerDelegate>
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
    PHPickerConfiguration *c = [[PHPickerConfiguration alloc] initWithPhotoLibrary:PHPhotoLibrary.sharedPhotoLibrary];
    c.selectionLimit = 0; // không giới hạn
    c.filter = [PHPickerFilter imagesFilter];
    PHPickerViewController *p = [[PHPickerViewController alloc] initWithConfiguration:c];
    p.delegate = self;
    [[self top] presentViewController:p animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSMutableArray<NSString *> *ids = [NSMutableArray array];
    for (PHPickerResult *r in results) if (r.assetIdentifier) [ids addObject:r.assetIdentifier];
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!ids.count) return;
        UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:[[HTPNEditor alloc] initWithAssetIDs:ids]];
        n.modalPresentationStyle = UIModalPresentationFullScreen;
        [[self top] presentViewController:n animated:YES completion:nil];
    }];
}
@end

__attribute__((constructor)) static void HTPNInit(void) {
    void (^go)(NSNotification *) = ^(NSNotification *n) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [[HTPNLauncher shared] attach]; });
    };
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:go];
}
