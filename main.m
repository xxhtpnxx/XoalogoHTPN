#import <UIKit/UIKit.h>
#import "HTPNPicker.h"
#import "HTPNSource.h"

static NSString *HTPNLogPath(void) {
    return [NSTemporaryDirectory() stringByAppendingPathComponent:@"XoalogoHTPN.log"];
}
static void HTPNOnException(NSException *e) {
    NSString *s = [NSString stringWithFormat:@"%@: %@\n%@", e.name, e.reason, [e.callStackSymbols componentsJoinedByString:@"\n"]];
    [s writeToFile:HTPNLogPath() atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

@interface HTPNAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation HTPNAppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    NSSetUncaughtExceptionHandler(HTPNOnException);
    [HTPNInbox purgeFinished];
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:[HTPNPicker new]];
    [self.window makeKeyAndVisible];
    dispatch_async(dispatch_get_main_queue(), ^{ [self showLastCrash]; });
    return YES;
}

// App khác mở thẳng file ảnh, hoặc phần Chia sẻ gọi app lên (xoalogohtpn://). Màn chọn ảnh sẽ tự hỏi khi app hiện lên.
- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary *)options {
    if (url.isFileURL) [HTPNInbox importURL:url];
    return YES;
}

// Lần trước bị văng thì hiện lại lỗi một lần. Chỉ lưu trên máy.
- (void)showLastCrash {
    NSString *log = [NSString stringWithContentsOfFile:HTPNLogPath() encoding:NSUTF8StringEncoding error:nil];
    if (!log.length) return;
    [NSFileManager.defaultManager removeItemAtPath:HTPNLogPath() error:nil];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Lần trước app bị lỗi" message:log.length > 500 ? [log substringToIndex:500] : log preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Sao chép lỗi" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { UIPasteboard.generalPasteboard.string = log; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    [self.window.rootViewController presentViewController:a animated:YES completion:nil];
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass([HTPNAppDelegate class])); }
}
