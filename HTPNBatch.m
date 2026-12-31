#import "HTPNBatch.h"
#import <ImageIO/ImageIO.h>
#import "Inpaint.h"
#import "HTPNLama.h"
#import "HTPNSharp.h"

@implementation HTPNStroke
@end

void HTPNDrawStrokes(CGContextRef c, NSArray<HTPNStroke *> *strokes, CGSize size) {
    CGContextSetLineCap(c, kCGLineCapRound);
    CGContextSetLineJoin(c, kCGLineJoinRound);
    for (HTPNStroke *s in strokes) {
        CGContextSetLineWidth(c, s.width * size.width);
        CGContextBeginPath(c);
        BOOL first = YES;
        for (NSValue *v in s.points) {
            CGPoint p = v.CGPointValue;
            p.x *= size.width; p.y *= size.height;
            if (first) { CGContextMoveToPoint(c, p.x, p.y); CGContextAddLineToPoint(c, p.x + 0.01, p.y); }
            else CGContextAddLineToPoint(c, p.x, p.y);
            first = NO;
        }
        CGContextStrokePath(c);
    }
}

#pragma mark - Xử lý ảnh

// Trả về JPEG đã xoá, giữ metadata và không gian màu. nil nếu lỗi.
// model nil: dùng cách nhanh (PatchMatch).
static NSData *HTPNProcess(NSData *data, NSArray<HTPNStroke *> *strokes, MLModel *model, MLModel *sharp, NSError **error) {
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return nil;
    NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, 0, NULL));
    NSInteger maxSide = MAX([props[(__bridge id)kCGImagePropertyPixelWidth] integerValue], [props[(__bridge id)kCGImagePropertyPixelHeight] integerValue]);
    NSDictionary *opt = @{ (__bridge id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                           (__bridge id)kCGImageSourceCreateThumbnailWithTransform: @YES, // xoay đúng theo EXIF
                           (__bridge id)kCGImageSourceThumbnailMaxPixelSize: @(maxSide) };
    CGImageRef img = maxSide > 0 ? CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opt) : NULL;
    CFRelease(src);
    if (!img) return nil;

    size_t w = CGImageGetWidth(img), h = CGImageGetHeight(img);
    CGColorSpaceRef cs = CGImageGetColorSpace(img);
    if (cs && CGColorSpaceGetModel(cs) == kCGColorSpaceModelRGB && CGColorSpaceSupportsOutput(cs)) CGColorSpaceRetain(cs);
    else cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4, cs, (CGBitmapInfo)kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    uint8_t *mask = calloc(w * h, 1);
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef mc = mask ? CGBitmapContextCreate(mask, w, h, 8, w, gray, (CGBitmapInfo)kCGImageAlphaNone) : NULL;
    CGColorSpaceRelease(gray);

    NSData *result = nil;
    if (ctx && mc) {
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), img);
        CGImageRelease(img); img = NULL; // trả bớt RAM trước khi chạy AI
        CGContextTranslateCTM(mc, 0, h); CGContextScaleCTM(mc, 1, -1); // gốc toạ độ trên-trái như UIKit
        CGContextSetGrayStrokeColor(mc, 1, 1);
        HTPNDrawStrokes(mc, strokes, CGSizeMake(w, h));
        CGContextFlush(mc);
        uint8_t *px = CGBitmapContextGetData(ctx);
        BOOL done = !strokes ? YES : model ? HTPNLamaInpaint(model, px, (int)w, (int)h, (int)(w * 4), mask, error)
                          : HTPNInpaint(px, (int)w, (int)h, (int)(w * 4), mask) != 0;
        if (done) {
            if (mc) { CGContextRelease(mc); mc = NULL; }
            free(mask); mask = NULL;
            uint8_t *big = NULL;
            if (sharp) {
                int W = 0, H = 0;
                big = HTPNSharpen(sharp, px, (int)w, (int)h, (int)(w * 4), &W, &H, error);
                CGContextRef old = ctx;
                ctx = big ? CGBitmapContextCreate(big, W, H, 8, (size_t)W * 4, CGBitmapContextGetColorSpace(old), CGBitmapContextGetBitmapInfo(old)) : NULL;
                CGContextRelease(old);
            }
            CGImageRef out = ctx ? CGBitmapContextCreateImage(ctx) : NULL;
            NSMutableDictionary *meta = [NSMutableDictionary dictionaryWithDictionary:props ?: @{}];
            meta[(__bridge id)kCGImagePropertyOrientation] = @1;
            NSMutableDictionary *tiff = [NSMutableDictionary dictionaryWithDictionary:meta[(__bridge id)kCGImagePropertyTIFFDictionary] ?: @{}];
            tiff[(__bridge id)kCGImagePropertyTIFFOrientation] = @1;
            meta[(__bridge id)kCGImagePropertyTIFFDictionary] = tiff;
            NSMutableDictionary *exif = [NSMutableDictionary dictionaryWithDictionary:meta[(__bridge id)kCGImagePropertyExifDictionary] ?: @{}];
            [exif removeObjectForKey:(__bridge id)kCGImagePropertyExifPixelXDimension]; // cỡ ảnh có thể đã đổi
            [exif removeObjectForKey:(__bridge id)kCGImagePropertyExifPixelYDimension];
            meta[(__bridge id)kCGImagePropertyExifDictionary] = exif;
            meta[(__bridge id)kCGImageDestinationLossyCompressionQuality] = @0.95;
            NSMutableData *d = [NSMutableData data];
            CGImageDestinationRef dst = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)d, CFSTR("public.jpeg"), 1, NULL);
            if (dst && out) {
                CGImageDestinationAddImage(dst, out, (__bridge CFDictionaryRef)meta);
                if (CGImageDestinationFinalize(dst)) result = d;
            }
            if (dst) CFRelease(dst);
            CGImageRelease(out);
            if (ctx && big) { CGContextRelease(ctx); ctx = NULL; }
            free(big);
        }
    }
    if (mc) CGContextRelease(mc);
    if (ctx) CGContextRelease(ctx);
    free(mask);
    CGImageRelease(img);
    return result;
}

#pragma mark - Chạy hàng loạt

static void HTPNAlert(UIViewController *vc, NSString *t, NSString *m) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:t message:m preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}

// Nạp model trong app. GPU/Neural Engine không được thì thử CPU.
static MLModel *HTPNModel(NSString *name, BOOL cpu, NSError **error) {
    NSURL *u = [NSBundle.mainBundle URLForResource:name withExtension:@"mlmodelc"];
    if (!u) { if (error) *error = [NSError errorWithDomain:@"XoalogoHTPN" code:3 userInfo:@{ NSLocalizedDescriptionKey: @"Thiếu file AI trong app." }]; return nil; }
    MLModel *m = cpu ? nil : HTPNLamaLoad(u, NO, error);
    return m ?: HTPNLamaLoad(u, YES, error);
}

@implementation HTPNBatch
+ (void)run:(NSArray<PHAsset *> *)jobs strokes:(NSArray<NSArray<HTPNStroke *> *> *)strokes useAI:(BOOL)ai sharpen:(BOOL)sharpen from:(UIViewController *)vc {
    __block BOOL cancelled = NO;
    BOOL needsModel = sharpen || (strokes && ai);
    UIAlertController *p = [UIAlertController alertControllerWithTitle:@"Đang xử lý" message:needsModel ? @"Đang nạp AI, lần đầu hơi lâu..." : @"Đang chuẩn bị..." preferredStyle:UIAlertControllerStyleAlert];
    [p addAction:[UIAlertAction actionWithTitle:@"Dừng" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) { cancelled = YES; }]];
    void (^finish)(NSString *, NSString *) = ^(NSString *t, NSString *m) {
        dispatch_async(dispatch_get_main_queue(), ^{
            UIApplication.sharedApplication.idleTimerDisabled = NO;
            if (vc.presentedViewController == p) [p dismissViewControllerAnimated:YES completion:^{ HTPNAlert(vc, t, m); }];
            else HTPNAlert(vc, t, m);
        });
    };
    UIApplication.sharedApplication.idleTimerDisabled = YES; // GPU không chạy được khi app xuống nền
    [vc presentViewController:p animated:YES completion:^{
      dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *loadError = nil;
        MLModel *lama = strokes && ai ? HTPNModel(@"LaMa", NO, &loadError) : nil;
        MLModel *sharp = sharpen ? HTPNModel(@"Sharp", NO, &loadError) : nil;
        if ((strokes && ai && !lama) || (sharpen && !sharp)) {
            finish(@"Không nạp được AI", loadError.localizedDescription ?: @"Lỗi không rõ");
            return;
        }
        BOOL onCPU = NO;
        NSUInteger ok = 0, fail = 0;
        NSString *why = nil;
        // Lần lượt từng ảnh: ảnh 48MP rất tốn RAM nên không chạy song song.
        for (NSUInteger i = 0; i < jobs.count && !cancelled; i++) @autoreleasepool {
            dispatch_async(dispatch_get_main_queue(), ^{ p.message = [NSString stringWithFormat:@"Ảnh %lu/%lu\nGiữ app mở trong lúc chạy.", (unsigned long)i + 1, (unsigned long)jobs.count]; });
            PHAsset *orig = jobs[i];
            PHImageRequestOptions *o = [PHImageRequestOptions new];
            o.synchronous = YES;
            o.networkAccessAllowed = YES;
            o.version = PHImageRequestOptionsVersionCurrent;
            __block NSData *data = nil;
            [PHImageManager.defaultManager requestImageDataAndOrientationForAsset:orig options:o resultHandler:^(NSData *d, NSString *uti, CGImagePropertyOrientation ori, NSDictionary *info) { data = d; }];
            NSError *err = nil;
            NSData *out = data ? HTPNProcess(data, strokes ? strokes[i] : nil, lama, sharp, &err) : nil;
            if (data && !out && err && !onCPU) { // GPU lỗi thì chuyển hẳn sang CPU, chậm hơn nhưng chắc
                onCPU = YES;
                if (lama) lama = HTPNModel(@"LaMa", YES, NULL) ?: lama;
                if (sharp) sharp = HTPNModel(@"Sharp", YES, NULL) ?: sharp;
                err = nil;
                out = HTPNProcess(data, strokes ? strokes[i] : nil, lama, sharp, &err);
            }
            BOOL saved = NO;
            if (out) saved = [PHPhotoLibrary.sharedPhotoLibrary performChangesAndWait:^{ // ảnh mới, ảnh gốc giữ nguyên
                PHAssetCreationRequest *r = [PHAssetCreationRequest creationRequestForAsset];
                [r addResourceWithType:PHAssetResourceTypePhoto data:out options:nil];
                r.creationDate = orig.creationDate;
                r.location = orig.location;
            } error:&err];
            if (saved) ok++;
            else {
                fail++;
                if (!why) why = !data ? @"không tải được ảnh gốc" : err.localizedDescription ?: (!out ? @"không xử lý được ảnh này" : @"không lưu được");
            }
        }
        finish(cancelled ? @"Đã dừng" : @"Xong", [NSString stringWithFormat:@"Đã lưu %lu ảnh mới%@. Ảnh gốc vẫn giữ nguyên.", (unsigned long)ok, fail ? [NSString stringWithFormat:@", lỗi %lu ảnh: %@", (unsigned long)fail, why] : @""]);
      });
    }];
}
@end
