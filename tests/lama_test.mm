// Chạy trên máy build: xoá thử logo trên ảnh mẫu bằng đúng code của app.
#import "../HTPNLama.h"
#import "../Inpaint.h"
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
    return bad;
} }
