// Chạy trên máy build: xoá thử logo trên ảnh mẫu bằng đúng code của app.
#import "../HTPNLama.h"
#import "../Inpaint.h"
#import "../HTPNSharp.h"
#import "../HTPNSegment.h"
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#include <vector>
static CGContextRef load(NSString *p) {
    CGImageSourceRef s = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:p], NULL);
    CGImageRef i = CGImageSourceCreateImageAtIndex(s, 0, NULL);
    size_t w = CGImageGetWidth(i), h = CGImageGetHeight(i);
    CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, w * 4, cs, (CGBitmapInfo)kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
    CGContextDrawImage(c, CGRectMake(0, 0, w, h), i); return c;
}
static void save(CGContextRef c, NSString *p) {
    CGImageDestinationRef d = CGImageDestinationCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:p], CFSTR("public.jpeg"), 1, NULL);
    CGImageDestinationAddImage(d, CGBitmapContextCreateImage(c), (__bridge CFDictionaryRef)@{ (__bridge id)kCGImageDestinationLossyCompressionQuality: @0.6, (__bridge id)kCGImageDestinationImageMaxPixelSize: @640 });
    CGImageDestinationFinalize(d);
}
int main(int argc, char **argv) { @autoreleasepool {
    NSString *dir = @(argv[2]); NSError *e = nil;
    MLModel *m = HTPNLamaLoad([NSURL fileURLWithPath:@(argv[1])], YES, &e);
    if (!m) { NSLog(@"load: %@", e); return 1; }
    NSLog(@"%@", m.modelDescription);
    CGContextRef clean = load([dir stringByAppendingPathComponent:@"clean.jpg"]), mc = load([dir stringByAppendingPathComponent:@"mask.png"]);
    int w = (int)CGBitmapContextGetWidth(clean), h = (int)CGBitmapContextGetHeight(clean);
    const uint8_t *cp = (const uint8_t *)CGBitmapContextGetData(clean), *mp = (const uint8_t *)CGBitmapContextGetData(mc);
    std::vector<uint8_t> mask((size_t)w * h); for (size_t i = 0; i < mask.size(); i++) mask[i] = mp[i * 4] > 127;
    int bad = 0;
    for (int k = 0; k < 2; k++) {
        CGContextRef c = load([dir stringByAppendingPathComponent:@"logo.jpg"]); uint8_t *p = (uint8_t *)CGBitmapContextGetData(c);
        std::vector<uint8_t> before(p, p + (size_t)w * h * 4);
        NSDate *t = NSDate.date;
        BOOL ok = k ? HTPNInpaint(p, w, h, w * 4, mask.data()) : HTPNLamaInpaint(m, p, w, h, w * 4, mask.data(), &e);
        double in = 0, was = 0; size_t n = 0, far = 0;
        for (size_t i = 0; i < mask.size(); i++) if (mask[i]) { for (int q = 0; q < 3; q++) { in += abs(p[i*4+q] - cp[i*4+q]); was += abs(before[i*4+q] - cp[i*4+q]); } n += 3; }
            else if (abs(p[i*4] - before[i*4]) > 0) far++;
        printf("RESULT %s ok=%d time=%.1fs err_before=%.2f err_after=%.2f changed_outside=%zu %s\n", k ? "nhanh" : "AI", ok, -t.timeIntervalSinceNow, was / n, in / n, far, ok ? "" : e.description.UTF8String);
        if (!ok || in >= was) bad = 1;
        save(c, k ? @"/tmp/nhanh.jpg" : @"/tmp/ai.jpg");
    }
    { // Làm nét: ảnh nhỏ bị nén, so với phóng to thường
        MLModel *sm = HTPNLamaLoad([NSURL fileURLWithPath:@(argv[3])], YES, &e);
        if (!sm) { NSLog(@"sharp: %@", e); return 1; }
        CGContextRef lo = load([dir stringByAppendingPathComponent:@"small.jpg"]);
        int lw = (int)CGBitmapContextGetWidth(lo), lh = (int)CGBitmapContextGetHeight(lo), W = 0, H = 0;
        NSDate *t = NSDate.date;
        uint8_t *r = HTPNSharpen(sm, (uint8_t *)CGBitmapContextGetData(lo), lw, lh, lw * 4, 2, &W, &H, &e);
        if (!r || W != w || H != h) { NSLog(@"sharp fail %@ %d %d", e, W, H); return 1; }
        CGContextRef up = CGBitmapContextCreate(NULL, w, h, 8, w * 4, CGBitmapContextGetColorSpace(lo), CGBitmapContextGetBitmapInfo(lo));
        CGContextSetInterpolationQuality(up, kCGInterpolationHigh); CGContextDrawImage(up, CGRectMake(0, 0, w, h), CGBitmapContextCreateImage(lo));
        const uint8_t *u = (const uint8_t *)CGBitmapContextGetData(up); double a = 0, b = 0;
        for (size_t i = 0; i < mask.size(); i++) for (int q = 0; q < 3; q++) { a += abs(r[i*4+q] - cp[i*4+q]); b += abs(u[i*4+q] - cp[i*4+q]); }
        printf("RESULT sharp %dx%d->%dx%d time=%.1fs err_ai=%.2f err_phong_thuong=%.2f\n", lw, lh, W, H, -t.timeIntervalSinceNow, a / mask.size() / 3, b / mask.size() / 3);
        // cắt cùng một vùng để xem bằng mắt
        CGContextRef rc = CGBitmapContextCreate(r, w, h, 8, w * 4, CGBitmapContextGetColorSpace(lo), CGBitmapContextGetBitmapInfo(lo));
        CGContextRef cut = CGBitmapContextCreate(NULL, 640, 360, 8, 2560, CGBitmapContextGetColorSpace(lo), CGBitmapContextGetBitmapInfo(lo));
        CGRect z = CGRectMake(1240, 560, 320, 360);
        CGContextDrawImage(cut, CGRectMake(0, 0, 320, 360), CGImageCreateWithImageInRect(CGBitmapContextCreateImage(up), z));
        CGContextDrawImage(cut, CGRectMake(320, 0, 320, 360), CGImageCreateWithImageInRect(CGBitmapContextCreateImage(rc), z));
        save(cut, @"/tmp/net.jpg");
        // Ảnh lớn hơn 2048px phải giữ nguyên cỡ
        std::vector<uint8_t> bigImg((size_t)2600 * 300 * 4, 128);
        uint8_t *g = HTPNSharpen(sm, bigImg.data(), 2600, 300, 2600 * 4, 1, &W, &H, &e);
        printf("RESULT big %d %d mid=%d\n", W, H, g ? g[(150 * 2600 + 1300) * 4] : -1);
        if (!g || W != 2600 || H != 300 || abs(g[(150 * 2600 + 1300) * 4] - 128) > 6) return 1;
    }
    { // Phóng x3, x5 trên một mảnh nhỏ: đúng cỡ và không lệch so với ảnh gốc
        MLModel *sm = HTPNLamaLoad([NSURL fileURLWithPath:@(argv[3])], YES, &e);
        CGContextRef lo = load([dir stringByAppendingPathComponent:@"small.jpg"]);
        int lw = (int)CGBitmapContextGetWidth(lo); const uint8_t *src = (const uint8_t *)CGBitmapContextGetData(lo) + (300 * lw + 500) * 4;
        for (int f = 3; f <= 5; f += 2) {
            int W = 0, H = 0; uint8_t *r = HTPNSharpen(sm, src, 300, 200, lw * 4, f, &W, &H, &e); double d = 0;
            if (!r || W != 300 * f || H != 200 * f) { NSLog(@"x%d fail %@ %d %d", f, e, W, H); return 1; }
            for (int y = 0; y < 200; y++) for (int x = 0; x < 300; x++) d += abs(r[((y * f + f / 2) * W + x * f + f / 2) * 4] - src[(y * lw + x) * 4]);
            printf("RESULT x%d %dx%d lech=%.2f\n", f, W, H, d / 60000);
            if (d / 60000 > 8) return 1;
        }
    }
    { // Chạm vật: so vùng AI khoanh với khung cửa sổ và cửa ra vào đã biết
        HTPNSegmenter *g = [[HTPNSegmenter alloc] initWithFolder:[NSURL fileURLWithPath:@(argv[1])].URLByDeletingLastPathComponent cpuOnly:YES error:&e];
        NSDate *t = NSDate.date;
        if (!g || ![g setImage:CGBitmapContextCreateImage(clean) error:&e]) { NSLog(@"sam: %@", e); return 1; }
        printf("RESULT sam encode %.1fs\n", -t.timeIntervalSinceNow);
        CGContextRef show = load([dir stringByAppendingPathComponent:@"clean.jpg"]); uint8_t *sp = (uint8_t *)CGBitmapContextGetData(show);
        CGPoint tap[] = { { 380, 420 }, { 1435, 480 } }; CGRect want[] = { { { 250, 250 }, { 510, 450 } }, { { 1250, 300 }, { 370, 650 } } };
        for (int k = 0; k < 2; k++) {
            int mw = 0, mh = 0; NSData *d = [g maskAt:CGPointMake(tap[k].x / w, tap[k].y / h) width:&mw height:&mh error:&e];
            if (!d) { NSLog(@"sam tap %d: %@", k, e); return 1; }
            const uint8_t *q = (const uint8_t *)d.bytes; double both = 0, any = 0;
            for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
                bool a = q[(y * mh / h) * mw + x * mw / w] > 0, b = CGRectContainsPoint(want[k], CGPointMake(x, y));
                both += a && b; any += a || b; if (a) sp[(y * w + x) * 4] = 255;
            }
            printf("RESULT cham %d %dx%d trung=%.2f\n", k, mw, mh, both / any);
            if (both / any < 0.4) bad = 1;
        }
        save(show, @"/tmp/cham.jpg");
    }
    return bad;
} }
