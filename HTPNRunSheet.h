#import <UIKit/UIKit.h>
// Bảng chọn trước khi chạy: mức làm nét và cỡ ảnh lưu ra. Nhớ lựa chọn lần trước.
@interface HTPNRunSheet : UIViewController
+ (void)show:(NSUInteger)count erase:(BOOL)erase from:(UIViewController *)vc start:(void (^)(NSInteger sharpen, NSInteger maxSide))start;
@end
