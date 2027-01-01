#import "HTPNSegment.h"
#import "HTPNLama.h"
#import <CoreVideo/CoreVideo.h>
#include <vector>
#include <algorithm>
#include <cmath>
using std::min; using std::max;
static const int S = 1024, G = 256;

@implementation HTPNSegmenter { MLModel *_enc, *_dec; MLMultiArray *_emb; int _w, _h; }
- (instancetype)initWithFolder:(NSURL *)folder cpuOnly:(BOOL)cpu error:(NSError **)error {
    if ((self = [super init])) {
        _enc = HTPNLamaLoad([folder URLByAppendingPathComponent:@"SamEnc.mlmodelc"], cpu, error);
        _dec = _enc ? HTPNLamaLoad([folder URLByAppendingPathComponent:@"SamDec.mlmodelc"], YES, error) : nil; // phần này rất nhẹ
        if (!_enc || !_dec) return nil;
    }
    return self;
}

- (BOOL)setImage:(CGImageRef)image error:(NSError **)error {
    _emb = nil;
    double w = CGImageGetWidth(image), h = CGImageGetHeight(image), k = S / max(w, h);
    _w = max(1, (int)lround(w * k)); _h = max(1, (int)lround(h * k));
    CVPixelBufferRef b = NULL;
    CVPixelBufferCreate(NULL, S, S, kCVPixelFormatType_32BGRA, (__bridge CFDictionaryRef)@{ (__bridge id)kCVPixelBufferIOSurfacePropertiesKey: @{} }, &b);
    if (!b) return NO;
    CVPixelBufferLockBaseAddress(b, 0);
    CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(CVPixelBufferGetBaseAddress(b), S, S, 8, CVPixelBufferGetBytesPerRow(b), cs, (CGBitmapInfo)kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(cs);
    CGContextSetRGBFillColor(c, 124 / 255.0, 116 / 255.0, 104 / 255.0, 1); // màu trung tính cho phần thừa
    CGContextFillRect(c, CGRectMake(0, 0, S, S));
    CGContextSetInterpolationQuality(c, kCGInterpolationHigh);
    CGContextDrawImage(c, CGRectMake(0, S - _h, _w, _h), image); // dồn lên góc trên-trái
    CGContextRelease(c);
    CVPixelBufferUnlockBaseAddress(b, 0);
    MLDictionaryFeatureProvider *in = [[MLDictionaryFeatureProvider alloc] initWithDictionary:@{ @"image": [MLFeatureValue featureValueWithPixelBuffer:b] } error:error];
    CVPixelBufferRelease(b);
    _emb = in ? [[_enc predictionFromFeatures:in error:error] featureValueForName:@"embedding"].multiArrayValue : nil;
    return _emb != nil;
}

- (NSData *)maskAt:(CGPoint)p width:(int *)ow height:(int *)oh error:(NSError **)error {
    if (!_emb) return nil;
    MLMultiArray *pt = [[MLMultiArray alloc] initWithShape:@[ @1, @1, @2 ] dataType:MLMultiArrayDataTypeFloat32 error:error];
    if (!pt) return nil;
    pt[0] = @(p.x * _w); pt[1] = @(p.y * _h);
    MLDictionaryFeatureProvider *in = [[MLDictionaryFeatureProvider alloc] initWithDictionary:@{ @"embedding": _emb, @"point": pt } error:error];
    id<MLFeatureProvider> r = in ? [_dec predictionFromFeatures:in error:error] : nil;
    MLMultiArray *ms = [r featureValueForName:@"masks"].multiArrayValue, *sc = [r featureValueForName:@"scores"].multiArrayValue;
    if (!ms || !sc || ms.dataType != MLMultiArrayDataTypeFloat32) return nil;
    const float *m = (const float *)ms.dataPointer;
    NSInteger sm = ms.strides[1].integerValue, sy = ms.strides[2].integerValue, sx = ms.strides[3].integerValue;
    int gw = min(G, (_w + 3) / 4), gh = min(G, (_h + 3) / 4), best = -1; float top = 0;
    for (int i = 1; i < 4; i++) top = max(top, [sc objectForKeyedSubscript:@[ @0, @(i) ]].floatValue);
    // AI đưa ra 3 cỡ (chi tiết, một phần, cả vật). Lấy cỡ lớn nhất còn đáng tin, trừ khi nó ăn gần hết ảnh.
    int area = 0;
    for (int i = 1; i < 4; i++) {
        float s = [sc objectForKeyedSubscript:@[ @0, @(i) ]].floatValue; int n = 0;
        if (s < top - 0.1f) continue;
        for (int y = 0; y < gh; y++) for (int x = 0; x < gw; x++) if (m[i * sm + y * sy + x * sx] > 0) n++;
        if (n > area && n < gw * gh * 6 / 10) { area = n; best = i; }
    }
    if (best < 0 || area < 3) return nil;
    const float *q = m + best * sm;
    auto at = [&](int x, int y) { return q[min(max(y, 0), G - 1) * sy + min(max(x, 0), G - 1) * sx]; };
    std::vector<uint8_t> a((size_t)_w * _h, 0), b((size_t)_w * _h, 0);
    for (int y = 0; y < _h; y++) for (int x = 0; x < _w; x++) {
        float u = (x + 0.5f) / 4 - 0.5f, v = (y + 0.5f) / 4 - 0.5f; int X = (int)floorf(u), Y = (int)floorf(v); u -= X; v -= Y;
        a[(size_t)y * _w + x] = (at(X, Y) * (1 - u) + at(X + 1, Y) * u) * (1 - v) + (at(X, Y + 1) * (1 - u) + at(X + 1, Y + 1) * u) * v > 0;
    }
    const int D = 7; // nới ra một chút để ôm cả viền và bóng sát vật
    for (int y = 0; y < _h; y++) { int last = -D - 1; for (int x = 0; x < _w + D; x++) { if (x < _w && a[(size_t)y * _w + x]) last = x; int t = x - D; if (t >= 0 && last >= t - D) b[(size_t)y * _w + t] = 1; } }
    NSMutableData *out = [NSMutableData dataWithLength:(NSUInteger)_w * _h];
    uint8_t *o = (uint8_t *)out.mutableBytes;
    for (int x = 0; x < _w; x++) { int last = -D - 1; for (int y = 0; y < _h + D; y++) { if (y < _h && b[(size_t)y * _w + x]) last = y; int t = y - D; if (t >= 0 && last >= t - D) o[(size_t)t * _w + x] = 255; } }
    *ow = _w; *oh = _h;
    return out;
}
@end
