#import <UIKit/UIKit.h>
// Bảng chọn nhiều ảnh tự viết, thay cho PHPickerViewController (không ổn định khi chạy bên trong app Ảnh).
@interface HTPNPicker : UIViewController
@property (nonatomic, copy) void (^onDone)(NSArray<NSString *> *ids);
@end
