#import <Foundation/Foundation.h>
#import <CoreML/CoreML.h>
#ifdef __cplusplus
extern "C" {
#endif
// Làm nét bằng Real-ESRGAN. factor 1: giữ nguyên cỡ, 2..5: phóng to bấy nhiêu lần (tối đa khoảng 80 triệu pixel).
// Trả về vùng nhớ rgba mới (stride = *ow * 4), người gọi phải free(). NULL nếu lỗi.
uint8_t *HTPNSharpen(MLModel *model, const uint8_t *rgba, int w, int h, int stride, int factor, int *ow, int *oh, NSError **error);
#ifdef __cplusplus
}
#endif
