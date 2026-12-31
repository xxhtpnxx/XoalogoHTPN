#import <UIKit/UIKit.h>
// Bảng chọn khoảng ngày.
@interface HTPNDateRange : UIViewController
@property (nonatomic, strong) NSDate *from;
@property (nonatomic, strong) NSDate *to;
@property (nonatomic, copy) void (^onApply)(NSDate *from, NSDate *to);
@end
