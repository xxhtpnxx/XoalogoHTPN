#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
// rgba: 4 byte/pixel, sửa trực tiếp. mask: 1 byte/pixel, khác 0 = vùng cần xoá.
// Trả về 1 nếu thành công, 0 nếu không có gì để xoá hoặc vùng xoá quá lớn.
int HTPNInpaint(uint8_t *rgba, int w, int h, int rgbaStride, const uint8_t *mask);
#ifdef __cplusplus
}
#endif
