#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
// Làm sáng và chỉnh màu, sửa thẳng trên rgba.
// light: 0 không, 1 tự động theo độ tối của ảnh, 2 nhẹ, 3 vừa, 4 mạnh.
// color: 0 không, 1 tự động (khử ám vừa phải), 2 mạnh.
void HTPNEnhance(uint8_t *rgba, int w, int h, int stride, int light, int color);
#ifdef __cplusplus
}
#endif
