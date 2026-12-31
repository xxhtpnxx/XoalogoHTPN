#import "HTPNLama.h"
#import <CoreVideo/CoreVideo.h>
#include <vector>
#include <algorithm>
#include <cmath>
using std::vector; using std::min; using std::max;

static const int N = 800; // cỡ ảnh vào cố định của model

MLModel *HTPNLamaLoad(NSURL *url, BOOL cpuOnly, NSError **error) {
    MLModelConfiguration *c = [MLModelConfiguration new];
    // Phép FFT trong LaMa không chạy được trên Neural Engine nên dùng GPU.
    c.computeUnits = cpuOnly ? MLComputeUnitsCPUOnly : MLComputeUnitsCPUAndGPU;
    return [MLModel modelWithContentsOfURL:url configuration:c error:error];
}

struct Box { int x0, y0, x1, y1; int side() const { return max(x1 - x0, y1 - y0) + 1; } };

static Box join(const Box &a, const Box &b) { return { min(a.x0,b.x0), min(a.y0,b.y0), max(a.x1,b.x1), max(a.y1,b.y1) }; }

// Tìm các vùng tô, gộp những vùng nằm gần nhau để đỡ phải chạy AI nhiều lần.
static vector<Box> regions(const uint8_t *m, int w, int h) {
    vector<uint8_t> seen((size_t)w * h, 0);
    vector<int> q; vector<Box> bs;
    for (size_t i = 0; i < seen.size(); i++) {
        if (!m[i] || seen[i]) continue;
        q.assign(1, (int)i); seen[i] = 1;
        Box b = { w, h, 0, 0 };
        while (!q.empty()) {
            int t = q.back(); q.pop_back();
            int x = t % w, y = t / w;
            b = join(b, { x, y, x, y });
            const int dx[] = { 1, -1, 0, 0 }, dy[] = { 0, 0, 1, -1 };
            for (int k = 0; k < 4; k++) {
                int X = x + dx[k], Y = y + dy[k];
                if (X < 0 || Y < 0 || X >= w || Y >= h) continue;
                size_t n = (size_t)Y * w + X;
                if (m[n] && !seen[n]) { seen[n] = 1; q.push_back((int)n); }
            }
        }
        bs.push_back(b);
    }
    for (bool again = true; again;) {
        again = false;
        for (size_t i = 0; i < bs.size() && !again; i++) for (size_t j = i + 1; j < bs.size(); j++) {
            Box u = join(bs[i], bs[j]);
            if (u.side() > max(400, max(bs[i].side(), bs[j].side()) * 5 / 4)) continue;
            bs[i] = u; bs.erase(bs.begin() + j); again = true; break;
        }
    }
    return bs;
}

// Toạ độ ngoài ảnh thì soi gương vào trong.
static int mirror(int v, int n) {
    if (n == 1) return 0;
    int p = 2 * (n - 1); v %= p; if (v < 0) v += p;
    return v < n ? v : p - v;
}

static CVPixelBufferRef makeBuffer(OSType type) CF_RETURNS_RETAINED {
    CVPixelBufferRef b = NULL;
    NSDictionary *a = @{ (__bridge id)kCVPixelBufferIOSurfacePropertiesKey: @{} };
    CVPixelBufferCreate(NULL, N, N, type, (__bridge CFDictionaryRef)a, &b);
    return b;
}

static NSError *fail(NSString *s) { return [NSError errorWithDomain:@"XoalogoHTPN" code:1 userInfo:@{ NSLocalizedDescriptionKey: s }]; }

static BOOL fill(MLModel *model, uint8_t *px, int w, int h, int st, const uint8_t *M, Box b, NSError **error) {
    // Khung vuông quanh vùng xoá, đủ rộng để AI nhìn thấy bối cảnh. Từ 800px trở lên nên không phải phóng to.
    int S = max(N, b.side() * 2);
    auto origin = [&](int lo, int hi, int n) { int o = (lo + hi) / 2 - S / 2; return n <= S ? (n - S) / 2 : min(max(o, 0), n - S); };
    int ox = origin(b.x0, b.x1, w), oy = origin(b.y0, b.y1, h);

    CVPixelBufferRef img = makeBuffer(kCVPixelFormatType_32BGRA), msk = makeBuffer(kCVPixelFormatType_OneComponent8);
    if (!img || !msk) { if (img) CVPixelBufferRelease(img); if (msk) CVPixelBufferRelease(msk); if (error) *error = fail(@"không đủ bộ nhớ"); return NO; }
    vector<uint8_t> hole((size_t)N * N, 0);
    CVPixelBufferLockBaseAddress(img, 0); CVPixelBufferLockBaseAddress(msk, 0);
    uint8_t *ip = (uint8_t *)CVPixelBufferGetBaseAddress(img), *mp = (uint8_t *)CVPixelBufferGetBaseAddress(msk);
    size_t is = CVPixelBufferGetBytesPerRow(img), ms = CVPixelBufferGetBytesPerRow(msk);
    for (int y = 0; y < N; y++) for (int x = 0; x < N; x++) {
        int i0 = (int)((int64_t)x * S / N), i1 = max(i0 + 1, (int)((int64_t)(x + 1) * S / N));
        int j0 = (int)((int64_t)y * S / N), j1 = max(j0 + 1, (int)((int64_t)(y + 1) * S / N));
        int c[3] = { 0, 0, 0 }, n = 0; bool hit = false;
        for (int j = j0; j < j1; j++) { int Y = mirror(j + oy, h); for (int i = i0; i < i1; i++) {
            int X = mirror(i + ox, w);
            const uint8_t *s = px + (size_t)Y * st + (size_t)X * 4;
            c[0] += s[0]; c[1] += s[1]; c[2] += s[2]; n++;
            if (M[(size_t)Y * w + X]) hit = true;
        } }
        uint8_t *d = ip + y * is + x * 4;
        d[0] = c[2] / n; d[1] = c[1] / n; d[2] = c[0] / n; d[3] = 255;
        hole[(size_t)y * N + x] = hit;
    }
    // Nới vùng xoá thêm vài pixel để không sót viền logo.
    const int D = 4;
    vector<uint8_t> t((size_t)N * N, 0), wide((size_t)N * N, 0);
    for (int y = 0; y < N; y++) for (int x = 0; x < N; x++) if (hole[(size_t)y * N + x])
        for (int k = max(0, x - D); k <= min(N - 1, x + D); k++) t[(size_t)y * N + k] = 1;
    for (int y = 0; y < N; y++) for (int x = 0; x < N; x++) if (t[(size_t)y * N + x])
        for (int k = max(0, y - D); k <= min(N - 1, y + D); k++) wide[(size_t)k * N + x] = 1;
    for (int y = 0; y < N; y++) for (int x = 0; x < N; x++) mp[y * ms + x] = wide[(size_t)y * N + x] ? 255 : 0;
    CVPixelBufferUnlockBaseAddress(img, 0); CVPixelBufferUnlockBaseAddress(msk, 0);

    NSError *err = nil;
    MLDictionaryFeatureProvider *in = [[MLDictionaryFeatureProvider alloc] initWithDictionary:@{
        @"image": [MLFeatureValue featureValueWithPixelBuffer:img], @"mask": [MLFeatureValue featureValueWithPixelBuffer:msk] } error:&err];
    CVPixelBufferRelease(img); CVPixelBufferRelease(msk);
    id<MLFeatureProvider> res = in ? [model predictionFromFeatures:in error:&err] : nil;
    CVPixelBufferRef out = [res featureValueForName:@"output"].imageBufferValue;
    if (!out || (int)CVPixelBufferGetWidth(out) != N || (int)CVPixelBufferGetHeight(out) != N || CVPixelBufferGetPixelFormatType(out) != kCVPixelFormatType_32BGRA) {
        if (error) *error = err ?: fail(@"AI trả về kết quả lạ");
        return NO;
    }

    // Độ mờ mép: 1 trong vùng tô, giảm dần ra tới hết phần nới.
    vector<float> al((size_t)N * N, 0), tmp((size_t)N * N, 0);
    const int F = D / 2;
    for (int y = 0; y < N; y++) for (int x = 0; x < N; x++) { float s = 0; for (int k = -F; k <= F; k++) s += wide[(size_t)y * N + min(max(x + k, 0), N - 1)]; tmp[(size_t)y * N + x] = s / (2 * F + 1); }
    for (int y = 0; y < N; y++) for (int x = 0; x < N; x++) { float s = 0; for (int k = -F; k <= F; k++) s += tmp[(size_t)min(max(y + k, 0), N - 1) * N + x]; al[(size_t)y * N + x] = s / (2 * F + 1); }

    CVPixelBufferLockBaseAddress(out, kCVPixelBufferLock_ReadOnly);
    const uint8_t *op = (const uint8_t *)CVPixelBufferGetBaseAddress(out); size_t os = CVPixelBufferGetBytesPerRow(out);
    int pad = (D + F + 1) * (S + N - 1) / N;
    double k = (double)N / S;
    for (int y = max(0, b.y0 - pad); y <= min(h - 1, b.y1 + pad); y++) for (int x = max(0, b.x0 - pad); x <= min(w - 1, b.x1 + pad); x++) {
        float u = min(max((float)((x - ox + 0.5) * k - 0.5), 0.f), N - 1.f), v = min(max((float)((y - oy + 0.5) * k - 0.5), 0.f), N - 1.f);
        int X = (int)u, Y = (int)v, X2 = min(X + 1, N - 1), Y2 = min(Y + 1, N - 1);
        float fx = u - X, fy = v - Y;
        float w00 = (1 - fx) * (1 - fy), w10 = fx * (1 - fy), w01 = (1 - fx) * fy, w11 = fx * fy;
        float a = M[(size_t)y * w + x] ? 1.f : al[(size_t)Y*N+X]*w00 + al[(size_t)Y*N+X2]*w10 + al[(size_t)Y2*N+X]*w01 + al[(size_t)Y2*N+X2]*w11;
        if (a < 0.004f) continue;
        const uint8_t *p00 = op + Y*os + X*4, *p10 = op + Y*os + X2*4, *p01 = op + Y2*os + X*4, *p11 = op + Y2*os + X2*4;
        uint8_t *d = px + (size_t)y * st + (size_t)x * 4;
        for (int c = 0; c < 3; c++) {
            float g = p00[2-c]*w00 + p10[2-c]*w10 + p01[2-c]*w01 + p11[2-c]*w11;
            d[c] = (uint8_t)min(255.f, max(0.f, d[c] * (1 - a) + g * a + 0.5f));
        }
    }
    CVPixelBufferUnlockBaseAddress(out, kCVPixelBufferLock_ReadOnly);
    return YES;
}

BOOL HTPNLamaInpaint(MLModel *model, uint8_t *px, int w, int h, int st, const uint8_t *mask, NSError **error) {
    if (!model || !px || !mask || w < 1 || h < 1) { if (error) *error = fail(@"dữ liệu ảnh không hợp lệ"); return NO; }
    vector<Box> bs = regions(mask, w, h);
    if (bs.empty()) { if (error) *error = fail(@"vùng tô nằm ngoài ảnh"); return NO; }
    for (const Box &b : bs) {
        NSError *e = nil; BOOL ok;
        @autoreleasepool { NSError *inner = nil; ok = fill(model, px, w, h, st, mask, b, &inner); e = inner; }
        if (!ok) { if (error) *error = e; return NO; }
    }
    return YES;
}
