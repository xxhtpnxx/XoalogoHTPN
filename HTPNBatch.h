#import <UIKit/UIKit.h>
#import "HTPNSource.h"

// Một vùng cần xoá: nét cọ, hoặc vùng AI khoanh. Lưu theo tỉ lệ 0..1 nên dùng lại được cho ảnh khác kích thước.
@interface HTPNStroke : NSObject
@property (nonatomic, strong) NSMutableArray<NSValue *> *points;
@property (nonatomic) CGFloat width; // so với chiều rộng ảnh
@property (nonatomic, strong) NSData *mask; // 1 byte/pixel, 255 = xoá
@property (nonatomic) int maskW, maskH;
@end

// Vẽ bằng màu nét và màu tô hiện tại. Ngữ cảnh có gốc toạ độ trên-trái.
void HTPNDrawStrokes(CGContextRef c, NSArray<HTPNStroke *> *strokes, CGSize size);

@interface HTPNJob : NSObject
@property (nonatomic, strong) NSArray<HTPNSource *> *sources;
@property (nonatomic, strong) NSArray<NSArray<HTPNStroke *> *> *strokes; // nil: không xoá gì
@property (nonatomic) BOOL useAI;
@property (nonatomic) NSInteger haze;    // xem Dehaze.h
@property (nonatomic) NSInteger light;   // xem Light.h
@property (nonatomic) NSInteger color;
@property (nonatomic) NSInteger style;   // xem Style.h
@property (nonatomic) float amount;
@property (nonatomic) NSInteger sharpen; // 0: không, 1: giữ cỡ, 2..5: phóng to
@property (nonatomic) NSInteger maxSide; // 0: giữ cỡ
// Tiến độ, lưu sau mỗi ảnh để chạy tiếp được khi app bị tắt giữa chừng.
@property (nonatomic) NSUInteger next, ok, fail, tries, limited;
+ (instancetype)saved;
+ (void)discardSaved; // bỏ việc dở, xoá luôn ảnh đã nhận của việc đó
@end

@interface HTPNBatch : NSObject
// Có bảng tiến độ và nút Dừng, ảnh kết quả lưu thành ảnh mới.
+ (void)run:(HTPNJob *)job from:(UIViewController *)vc;
+ (BOOL)running;
@end
