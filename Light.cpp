#include "Light.h"
#include <vector>
#include <algorithm>
#include <cmath>
using std::vector; using std::min; using std::max;
typedef vector<float> F;

// Trung bình trong ô vuông bán kính r.
static F box(const F &a, int w, int h, int r) {
    vector<double> s((size_t)(w + 1) * (h + 1), 0);
    for (int y = 0; y < h; y++) { double row = 0; for (int x = 0; x < w; x++) { row += a[(size_t)y * w + x]; s[(size_t)(y + 1) * (w + 1) + x + 1] = s[(size_t)y * (w + 1) + x + 1] + row; } }
    F o((size_t)w * h);
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        int x0 = max(0, x - r), x1 = min(w, x + r + 1), y0 = max(0, y - r), y1 = min(h, y + r + 1);
        o[(size_t)y * w + x] = (float)((s[(size_t)y1 * (w + 1) + x1] - s[(size_t)y0 * (w + 1) + x1] - s[(size_t)y1 * (w + 1) + x0] + s[(size_t)y0 * (w + 1) + x0]) / ((double)(x1 - x0) * (y1 - y0)));
    }
    return o;
}

void HTPNEnhance(uint8_t *px, int w, int h, int st, int light, int color) {
    if (!px || w < 1 || h < 1 || (light <= 0 && color <= 0)) return;
    // Bản thu nhỏ để đo độ sáng và màu, nên ảnh to hay nhỏ đều ra kết quả như nhau.
    double k = min(1.0, 512.0 / max(w, h));
    int sw = max(1, (int)lround(w * k)), sh = max(1, (int)lround(h * k));
    size_t n = (size_t)sw * sh;
    F R(n), G(n), B(n), I(n), II(n);
    double mean = 0;
    for (int y = 0; y < sh; y++) for (int x = 0; x < sw; x++) {
        int x0 = (int)((int64_t)x * w / sw), x1 = max(x0 + 1, (int)((int64_t)(x + 1) * w / sw)), y0 = (int)((int64_t)y * h / sh), y1 = max(y0 + 1, (int)((int64_t)(y + 1) * h / sh));
        double c[3] = { 0, 0, 0 }, m = 255.0 * (x1 - x0) * (y1 - y0);
        for (int j = y0; j < y1; j++) for (int i = x0; i < x1; i++) for (int q = 0; q < 3; q++) c[q] += px[(size_t)j * st + (size_t)i * 4 + q];
        size_t t = (size_t)y * sw + x;
        R[t] = c[0] / m; G[t] = c[1] / m; B[t] = c[2] / m;
        I[t] = max(R[t], max(G[t], B[t])); II[t] = I[t] * I[t];
        mean += 0.299 * R[t] + 0.587 * G[t] + 0.114 * B[t];
    }
    mean /= n;

    // Khử ám: tìm những vùng đáng lẽ phải trắng hoặc xám (tường, trần), xem chúng lệch về màu nào.
    float g[3] = { 1, 1, 1 };
    if (color > 0) {
        F s(I); size_t mid = n * 45 / 100; std::nth_element(s.begin(), s.begin() + mid, s.end());
        float lo = max(0.12f, s[mid]); double c[3] = { 0, 0, 0 }, W = 0;
        for (size_t t = 0; t < n; t++) {
            float mx = I[t], mn = min(R[t], min(G[t], B[t])), sat = mx > 0 ? (mx - mn) / mx : 1;
            if (mx < lo || mx > 0.97f || sat > 0.62f) continue;
            float e = (1 - sat / 0.62f) * mx * mx; c[0] += e * R[t]; c[1] += e * G[t]; c[2] += e * B[t]; W += e;
        }
        if (W > 0.01 * n) {
            // Ánh đèn chủ yếu lệch trên trục vàng - xanh, rất ít lệch xanh lá - hồng, nên giới hạn riêng từng trục.
            double r = log(max(c[0], 1e-6)), q = log(max(c[1], 1e-6)), u = log(max(c[2], 1e-6)), p = color >= 2 ? 1.0 : 0.75, top = color >= 2 ? 0.34 : 0.24;
            double warm = min(top, max(-top, (r - u) / 2 * p)), tint = min(0.09, max(-0.09, (q - (r + u) / 2) * p));
            g[0] = (float)exp(-warm); g[1] = (float)exp(-tint); g[2] = (float)exp(warm);
            double y = 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2], v = 0.299 * g[0] * c[0] + 0.587 * g[1] * c[1] + 0.114 * g[2] * c[2]; // giữ nguyên độ sáng chung
            for (int i = 0; i < 3; i++) g[i] *= (float)(y / v);
        }
    }

    float s = light == 1 ? (float)min(0.6, max(0.0, (0.46 - mean) * 2.0)) : light == 2 ? 0.3f : light == 3 ? 0.5f : light >= 4 ? 0.68f : 0;
    F a, b;
    if (s > 0.02f) { // ước lượng ánh sáng từng vùng, giữ mép vật (guided filter)
        int r = max(4, min(sw, sh) / 24);
        F m = box(I, sw, sh, r), v = box(II, sw, sh, r); a.resize(n); b.resize(n);
        for (size_t t = 0; t < n; t++) { float d = max(0.f, v[t] - m[t] * m[t]); a[t] = d / (d + 0.004f); b[t] = m[t] * (1 - a[t]); }
        a = box(a, sw, sh, r); b = box(b, sw, sh, r);
    } else s = 0;
    float lut[1025]; for (int i = 0; i <= 1024; i++) lut[i] = min(5.f, powf(max(i / 1024.f, 0.02f), -s));

    for (int y = 0; y < h; y++) {
        float v = min(max((y + 0.5f) * sh / h - 0.5f, 0.f), sh - 1.f); int Y = (int)v, Y2 = min(Y + 1, sh - 1); v -= Y;
        uint8_t *p = px + (size_t)y * st;
        for (int x = 0; x < w; x++, p += 4) {
            float c[3] = { p[0] / 255.f, p[1] / 255.f, p[2] / 255.f }, gain = 1;
            if (s > 0) {
                float u = min(max((x + 0.5f) * sw / w - 0.5f, 0.f), sw - 1.f); int X = (int)u, X2 = min(X + 1, sw - 1); u -= X;
                size_t i0 = (size_t)Y * sw + X, i1 = (size_t)Y * sw + X2, i2 = (size_t)Y2 * sw + X, i3 = (size_t)Y2 * sw + X2;
                float A = (a[i0] * (1 - u) + a[i1] * u) * (1 - v) + (a[i2] * (1 - u) + a[i3] * u) * v, Bb = (b[i0] * (1 - u) + b[i1] * u) * (1 - v) + (b[i2] * (1 - u) + b[i3] * u) * v;
                float T = A * max(c[0], max(c[1], c[2])) + Bb;
                gain = lut[(int)(min(max(T, 0.f), 1.f) * 1024)];
            }
            for (int q = 0; q < 3; q++) c[q] *= g[q] * gain;
            float L = 0.299f * c[0] + 0.587f * c[1] + 0.114f * c[2];
            float sat = 1 - 0.12f * s - 0.14f * min(1.f, (gain - 1) / 3); // chỗ được nâng nhiều thì bớt đậm, đỡ nổi hạt màu
            for (int q = 0; q < 3; q++) {
                float z = L + (c[q] - L) * sat;
                if (z > 0.85f) z = 0.85f + 0.15f * tanhf((z - 0.85f) / 0.15f); // không để cháy trắng
                if (s == 0 && g[0] == 1 && g[1] == 1 && g[2] == 1) continue;
                p[q] = (uint8_t)(min(max(z, 0.f), 1.f) * 255 + 0.5f);
            }
        }
    }
}
