#import <UIKit/UIKit.h>
#import "HTPNBatch.h"
// Bảng chọn trước khi chạy: sáng, màu, làm nét, cỡ ảnh. Nhớ lựa chọn lần trước.
@interface HTPNRunSheet : UIViewController
// start nhận một việc đã điền sẵn ảnh và các lựa chọn; bên gọi chỉ thêm vùng xoá nếu có.
+ (void)show:(NSArray<HTPNSource *> *)sources erase:(BOOL)erase from:(UIViewController *)vc start:(void (^)(HTPNJob *job))start;
@end
