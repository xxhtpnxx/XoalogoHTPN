#import <Foundation/Foundation.h>
#import <CoreML/CoreML.h>
#ifdef __cplusplus
extern "C" {
#endif
// Làm nét bằng Real-ESRGAN. Ảnh cạnh dài tới 2048px được phóng gấp đôi, ảnh lớn hơn giữ nguyên cỡ.
// Trả về vùng nhớ rgba mới (stride = *ow * 4), người gọi phải free(). NULL nếu lỗi.
uint8_t *HTPNSharpen(MLModel *model, const uint8_t *rgba, int w, int h, int stride, int *ow, int *oh, NSError **error);
#ifdef __cplusplus
}
#endif
