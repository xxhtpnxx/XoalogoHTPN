#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
// Chạm vào một vật để AI (MobileSAM) tự khoanh. Không gọi từ nhiều luồng cùng lúc.
@interface HTPNSegmenter : NSObject
- (instancetype)initWithFolder:(NSURL *)folder cpuOnly:(BOOL)cpu error:(NSError **)error; // chứa SamEnc/SamDec.mlmodelc
- (BOOL)setImage:(CGImageRef)image error:(NSError **)error;                                 // ảnh đã xoay đúng chiều
// point theo tỉ lệ 0..1, gốc trên-trái. Trả về mask 1 byte/pixel (255 = vật), nil nếu không thấy vật.
- (NSData *)maskAt:(CGPoint)point width:(int *)w height:(int *)h error:(NSError **)error;
@end
