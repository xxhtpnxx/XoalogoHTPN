#import <Foundation/Foundation.h>
#import <CoreML/CoreML.h>
#ifdef __cplusplus
extern "C" {
#endif
// Nạp LaMa.mlmodelc. Trả về nil và error nếu không nạp được.
MLModel *HTPNLamaLoad(NSURL *url, BOOL cpuOnly, NSError **error);
// Xoá vùng mask khác 0 bằng AI, sửa thẳng trên rgba (4 byte/pixel).
BOOL HTPNLamaInpaint(MLModel *model, uint8_t *rgba, int w, int h, int stride, const uint8_t *mask, NSError **error);
#ifdef __cplusplus
}
#endif
