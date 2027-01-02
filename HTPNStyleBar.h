#import <UIKit/UIKit.h>
// Hàng kiểu màu vuốt ngang, mỗi kiểu là một ảnh nhỏ chạy thử thật, kèm thanh độ đậm.
@interface HTPNStyleBar : UIView
@property (nonatomic) NSInteger style;  // 0: gốc
@property (nonatomic) float amount;     // 0..1
@property (nonatomic, strong) UIImage *image; // ảnh dùng làm mẫu
@property (nonatomic, copy) void (^onChange)(void);
+ (CGFloat)height;
@end
