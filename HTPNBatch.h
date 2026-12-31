#import <UIKit/UIKit.h>
#import <Photos/Photos.h>

// Nét cọ lưu theo tỉ lệ 0..1 nên dùng lại được cho ảnh khác kích thước.
@interface HTPNStroke : NSObject
@property (nonatomic, strong) NSMutableArray<NSValue *> *points;
@property (nonatomic) CGFloat width; // so với chiều rộng ảnh
@end

void HTPNDrawStrokes(CGContextRef c, NSArray<HTPNStroke *> *strokes, CGSize size);

@interface HTPNBatch : NSObject
// strokes nil: không xoá gì, chỉ làm nét. Có bảng tiến độ và nút Dừng, ảnh kết quả lưu thành ảnh mới.
+ (void)run:(NSArray<PHAsset *> *)assets strokes:(NSArray<NSArray<HTPNStroke *> *> *)strokes useAI:(BOOL)ai sharpen:(BOOL)sharpen from:(UIViewController *)vc;
@end
