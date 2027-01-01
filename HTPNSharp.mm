#import "HTPNSharp.h"
#import <CoreVideo/CoreVideo.h>
#include <vector>
#include <algorithm>
#include <cmath>
using std::min; using std::max;

static const int T = 512, PAD = 20, CORE = T - 2 * PAD, UP = 4, LIMIT = 2048;

static int mirrorAt(int v, int n) {
    if (n == 1) return 0;
    int p = 2 * (n - 1); v %= p; if (v < 0) v += p;
    return v < n ? v : p - v;
}

uint8_t *HTPNSharpen(MLModel *model, const uint8_t *px, int w, int h, int st, int factor, int *ow, int *oh, NSError **error) {
    // Ảnh quá lớn thì hạ mức phóng cho vừa bộ nhớ.
    double f = min((double)max(1, min(5, factor)), sqrt(80e6 / ((double)w * h)));
    if (f < 1.3) f = 1;
    bool big = f == 1 && max(w, h) > LIMIT;
    double k = big ? (double)LIMIT / max(w, h) : 1;             // giữ cỡ: thu ảnh lớn về 2048 trước khi đưa vào AI
    int iw = max(1, (int)lround(w * k)), ih = max(1, (int)lround(h * k));
    int W = (int)lround(w * f), H = (int)lround(h * f);
    std::vector<uint8_t> small;
    const uint8_t *in = px; int ist = st;
    if (big) {
        small.resize((size_t)iw * ih * 4); ist = iw * 4;
        for (int y = 0; y < ih; y++) for (int x = 0; x < iw; x++) {
            int x0 = (int)((int64_t)x * w / iw), x1 = max(x0 + 1, (int)((int64_t)(x + 1) * w / iw));
            int y0 = (int)((int64_t)y * h / ih), y1 = max(y0 + 1, (int)((int64_t)(y + 1) * h / ih));
            int c[3] = { 0, 0, 0 }, n = (x1 - x0) * (y1 - y0);
            for (int j = y0; j < y1; j++) for (int i = x0; i < x1; i++) for (int q = 0; q < 3; q++) c[q] += px[(size_t)j * st + (size_t)i * 4 + q];
            for (int q = 0; q < 3; q++) small[((size_t)y * iw + x) * 4 + q] = (c[q] + n / 2) / n;
        }
        in = small.data();
    }
    uint8_t *res = (uint8_t *)malloc((size_t)W * H * 4);
    CVPixelBufferRef buf = NULL;
    CVPixelBufferCreate(NULL, T, T, kCVPixelFormatType_32BGRA, (__bridge CFDictionaryRef)@{ (__bridge id)kCVPixelBufferIOSurfacePropertiesKey: @{} }, &buf);
    NSError *err = nil; bool ok = res && buf;
    double sx = (double)iw * UP / W, sy = (double)ih * UP / H; // số pixel AI cho mỗi pixel kết quả
    for (int ty = 0; ok && ty < ih; ty += CORE) for (int tx = 0; ok && tx < iw; tx += CORE) @autoreleasepool {
        CVPixelBufferLockBaseAddress(buf, 0);
        uint8_t *b = (uint8_t *)CVPixelBufferGetBaseAddress(buf); size_t bs = CVPixelBufferGetBytesPerRow(buf);
        for (int y = 0; y < T; y++) { const uint8_t *row = in + (size_t)mirrorAt(ty - PAD + y, ih) * ist;
            for (int x = 0; x < T; x++) { const uint8_t *s = row + mirrorAt(tx - PAD + x, iw) * 4; uint8_t *d = b + y * bs + x * 4; d[0] = s[2]; d[1] = s[1]; d[2] = s[0]; d[3] = 255; } }
        CVPixelBufferUnlockBaseAddress(buf, 0);
        MLDictionaryFeatureProvider *f = [[MLDictionaryFeatureProvider alloc] initWithDictionary:@{ @"image": [MLFeatureValue featureValueWithPixelBuffer:buf] } error:&err];
        id<MLFeatureProvider> r = f ? [model predictionFromFeatures:f error:&err] : nil;
        CVPixelBufferRef out = [r featureValueForName:@"output"].imageBufferValue;
        if (!out || (int)CVPixelBufferGetWidth(out) != T * UP || CVPixelBufferGetPixelFormatType(out) != kCVPixelFormatType_32BGRA) { ok = false; break; }
        CVPixelBufferLockBaseAddress(out, kCVPixelBufferLock_ReadOnly);
        const uint8_t *o = (const uint8_t *)CVPixelBufferGetBaseAddress(out); size_t os = CVPixelBufferGetBytesPerRow(out);
        // Mỗi pixel kết quả thuộc đúng một ô, nên các ô ghép khít nhau.
        int X0 = (int)((int64_t)tx * W / iw), X1 = min(W, (int)((int64_t)min(tx + CORE, iw) * W / iw));
        int Y0 = (int)((int64_t)ty * H / ih), Y1 = min(H, (int)((int64_t)min(ty + CORE, ih) * H / ih));
        for (int y = Y0; y < Y1; y++) for (int x = X0; x < X1; x++) {
            uint8_t *d = res + ((size_t)y * W + x) * 4; d[3] = 255;
            if (sx < 1.6) { // x3, x4, x5: nội suy để không bị răng cưa
                double u = min(max((x + 0.5) * sx - 0.5 - (tx - PAD) * UP, 0.0), T * UP - 1.0), v = min(max((y + 0.5) * sy - 0.5 - (ty - PAD) * UP, 0.0), T * UP - 1.0);
                int X = (int)u, Y = (int)v, X2 = min(X + 1, T * UP - 1), Y2 = min(Y + 1, T * UP - 1); float a = u - X, b = v - Y;
                const uint8_t *p = o + Y * os + X * 4, *p1 = o + Y * os + X2 * 4, *p2 = o + Y2 * os + X * 4, *p3 = o + Y2 * os + X2 * 4;
                for (int q = 0; q < 3; q++) d[q] = (uint8_t)((p[2-q] * (1 - a) + p1[2-q] * a) * (1 - b) + (p2[2-q] * (1 - a) + p3[2-q] * a) * b + 0.5f);
                continue;
            }
            int u0 = (int)(x * sx) - (tx - PAD) * UP, u1 = max(u0 + 1, (int)((x + 1) * sx) - (tx - PAD) * UP);
            int v0 = (int)(y * sy) - (ty - PAD) * UP, v1 = max(v0 + 1, (int)((y + 1) * sy) - (ty - PAD) * UP);
            u0 = min(max(u0, 0), T * UP - 1); v0 = min(max(v0, 0), T * UP - 1); u1 = min(max(u1, u0 + 1), T * UP); v1 = min(max(v1, v0 + 1), T * UP);
            int c[3] = { 0, 0, 0 }, n = (u1 - u0) * (v1 - v0);
            for (int j = v0; j < v1; j++) for (int i = u0; i < u1; i++) { const uint8_t *s = o + j * os + i * 4; c[0] += s[2]; c[1] += s[1]; c[2] += s[0]; }
            for (int q = 0; q < 3; q++) {
                int v = (c[q] + n / 2) / n;
                // Ảnh lớn: trộn lại 40% ảnh gốc để giữ chi tiết thật.
                d[q] = big ? (uint8_t)((v * 6 + px[(size_t)y * st + (size_t)x * 4 + q] * 4 + 5) / 10) : (uint8_t)v;
            }
        }
        CVPixelBufferUnlockBaseAddress(out, kCVPixelBufferLock_ReadOnly);
    }
    if (buf) CVPixelBufferRelease(buf);
    if (!ok) {
        free(res);
        if (error) *error = err ?: [NSError errorWithDomain:@"XoalogoHTPN" code:2 userInfo:@{ NSLocalizedDescriptionKey: @"AI làm nét bị lỗi hoặc thiếu bộ nhớ" }];
        return NULL;
    }
    *ow = W; *oh = H; return res;
}
