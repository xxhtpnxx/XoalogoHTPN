#import <UIKit/UIKit.h>
#import "HTPNSource.h"
// So sánh trước/sau phần sáng và màu trên ảnh thật trước khi chạy cả loạt.
@interface HTPNPreview : UIViewController
@property (nonatomic, strong) NSArray<HTPNSource *> *sources;
@property (nonatomic) NSInteger haze, light, color, style;
@property (nonatomic) float amount;
@property (nonatomic, copy) void (^onChange)(HTPNPreview *p); // đọc haze, light, color, style, amount từ p
@property (nonatomic, copy) void (^onRun)(void);
+ (NSArray<NSString *> *)lightNames;
+ (NSArray<NSString *> *)colorNames;
@end
