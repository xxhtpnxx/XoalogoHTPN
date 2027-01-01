#import <UIKit/UIKit.h>
#import "HTPNSource.h"
// So sánh trước/sau phần sáng và màu trên ảnh thật trước khi chạy cả loạt.
@interface HTPNPreview : UIViewController
@property (nonatomic, strong) NSArray<HTPNSource *> *sources;
@property (nonatomic) NSInteger light, color;
@property (nonatomic, copy) void (^onChange)(NSInteger light, NSInteger color);
@property (nonatomic, copy) void (^onRun)(void);
+ (NSArray<NSString *> *)lightNames;
+ (NSArray<NSString *> *)colorNames;
@end
