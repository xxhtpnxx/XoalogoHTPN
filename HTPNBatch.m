#import <objc/message.h>
#import <notify.h>
#import "HTPNBatch.h"
#import <ImageIO/ImageIO.h>
#import "Inpaint.h"
#import "Dehaze.h"
#import "Light.h"
#import "Style.h"
#import "HTPNLama.h"
#import "HTPNSharp.h"

@interface HTPNJob ()
- (void)save;
- (void)saveProgress;
+ (void)clearState;
@end

@implementation HTPNStroke
@end

void HTPNDrawStrokes(CGContextRef c, NSArray<HTPNStroke *> *strokes, CGSize size) {
    CGContextSetLineCap(c, kCGLineCapRound);
    CGContextSetLineJoin(c, kCGLineJoinRound);
    for (HTPNStroke *s in strokes) {
        if (s.mask) {
            CGDataProviderRef dp = CGDataProviderCreateWithCFData((__bridge CFDataRef)s.mask);
            CGColorSpaceRef g = CGColorSpaceCreateDeviceGray();
            CGImageRef m = CGImageCreate(s.maskW, s.maskH, 8, 8, s.maskW, g, (CGBitmapInfo)kCGImageAlphaNone, dp, NULL, true, kCGRenderingIntentDefault);
            CGColorSpaceRelease(g); CGDataProviderRelease(dp);
            if (!m) continue;
            CGContextSaveGState(c);
            CGContextTranslateCTM(c, 0, size.height); CGContextScaleCTM(c, 1, -1); // CGImage có gốc dưới-trái
            CGRect r = CGRectMake(0, 0, size.width, size.height);
            CGContextClipToMask(c, r, m);
            CGContextFillRect(c, r);
            CGContextRestoreGState(c);
            CGImageRelease(m);
            continue;
        }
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
static NSData *HTPNProcess(NSData *data, NSArray<HTPNStroke *> *strokes, MLModel *model, MLModel *sharp, HTPNJob *job, BOOL *limited, NSError **error) {
    NSInteger factor = job.sharpen, maxSide = job.maxSide;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return nil;
    NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, 0, NULL));
    NSInteger fullSide = MAX([props[(__bridge id)kCGImagePropertyPixelWidth] integerValue], [props[(__bridge id)kCGImagePropertyPixelHeight] integerValue]);
    NSDictionary *opt = @{ (__bridge id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                           (__bridge id)kCGImageSourceCreateThumbnailWithTransform: @YES, // xoay đúng theo EXIF
                           (__bridge id)kCGImageSourceThumbnailMaxPixelSize: @(fullSide) };
    CGImageRef img = fullSide > 0 ? CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opt) : NULL;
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
        CGContextSetGrayFillColor(mc, 1, 1);
        HTPNDrawStrokes(mc, strokes, CGSizeMake(w, h));
        CGContextFlush(mc);
        uint8_t *px = CGBitmapContextGetData(ctx);
        BOOL done = !strokes ? YES : model ? HTPNLamaInpaint(model, px, (int)w, (int)h, (int)(w * 4), mask, error)
                          : HTPNInpaint(px, (int)w, (int)h, (int)(w * 4), mask) != 0;
        if (done) {
            if (mc) { CGContextRelease(mc); mc = NULL; }
            free(mask); mask = NULL;
            HTPNDehaze(px, (int)w, (int)h, (int)(w * 4), (int)job.haze); // khử mờ trước rồi mới tới sáng và màu
            HTPNEnhance(px, (int)w, (int)h, (int)(w * 4), (int)job.light, (int)job.color); // trước khi làm nét, để AI khử luôn hạt nổi lên
            HTPNApplyStyle(px, (int)w, (int)h, (int)(w * 4), (int)job.style, job.amount);
            uint8_t *big = NULL;
            if (sharp) {
                int W = 0, H = 0;
                big = HTPNSharpen(sharp, px, (int)w, (int)h, (int)(w * 4), (int)factor, &W, &H, error);
                if (big && W < (int)w * factor) *limited = YES;
                CGContextRef old = ctx;
                ctx = big ? CGBitmapContextCreate(big, W, H, 8, (size_t)W * 4, CGBitmapContextGetColorSpace(old), CGBitmapContextGetBitmapInfo(old)) : NULL;
                CGContextRelease(old);
            }
            CGImageRef out = ctx ? CGBitmapContextCreateImage(ctx) : NULL;
            // Xuất cỡ nhỏ hơn để đăng mạng xã hội, chuyển luôn về sRGB cho đúng màu ở mọi nơi.
            CGFloat longSide = out ? MAX(CGImageGetWidth(out), CGImageGetHeight(out)) : 0;
            if (out && maxSide > 0 && longSide > maxSide) {
                size_t rw = MAX(1, lround(CGImageGetWidth(out) * maxSide / longSide)), rh = MAX(1, lround(CGImageGetHeight(out) * maxSide / longSide));
                CGColorSpaceRef srgb = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
                CGContextRef rc = CGBitmapContextCreate(NULL, rw, rh, 8, rw * 4, srgb, (CGBitmapInfo)kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
                CGColorSpaceRelease(srgb);
                CGImageRef smaller = NULL;
                if (rc) {
                    CGContextSetInterpolationQuality(rc, kCGInterpolationHigh);
                    CGContextDrawImage(rc, CGRectMake(0, 0, rw, rh), out);
                    smaller = CGBitmapContextCreateImage(rc);
                    CGContextRelease(rc);
                }
                CGImageRelease(out);
                out = smaller;
            }
            NSMutableDictionary *meta = [NSMutableDictionary dictionaryWithDictionary:props ?: @{}];
            meta[(__bridge id)kCGImagePropertyOrientation] = @1;
            NSMutableDictionary *tiff = [NSMutableDictionary dictionaryWithDictionary:meta[(__bridge id)kCGImagePropertyTIFFDictionary] ?: @{}];
            tiff[(__bridge id)kCGImagePropertyTIFFOrientation] = @1;
            meta[(__bridge id)kCGImagePropertyTIFFDictionary] = tiff;
            NSMutableDictionary *exif = [NSMutableDictionary dictionaryWithDictionary:meta[(__bridge id)kCGImagePropertyExifDictionary] ?: @{}];
            [exif removeObjectForKey:(__bridge id)kCGImagePropertyExifPixelXDimension]; // cỡ ảnh có thể đã đổi
            [exif removeObjectForKey:(__bridge id)kCGImagePropertyExifPixelYDimension];
            meta[(__bridge id)kCGImagePropertyExifDictionary] = exif;
            meta[(__bridge id)kCGImageDestinationLossyCompressionQuality] = maxSide > 0 ? @0.9 : @0.95;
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

// ---- ảnh nhận từ CopyHTPN (tên có "cp~<mã tin>~<số ảnh>"): sửa xong ghi trả về, CopyHTPN tự thay vào tin ----
static NSString *const kHTPNReturn = @"/var/mobile/Library/XoalogoReturn";
static BOOL HTPNCPParse(NSString *file, NSString **uid, NSInteger *k) {
    NSRange r = [file rangeOfString:@"cp~"];
    if (r.location == NSNotFound) return NO;
    NSArray *p = [[file.stringByDeletingPathExtension substringFromIndex:r.location + 3] componentsSeparatedByString:@"~"];
    if (p.count < 2 || ![p[0] length]) return NO;
    *uid = p[0]; *k = [p.lastObject integerValue];
    return YES;
}
static BOOL HTPNCPReturn(HTPNSource *orig, NSData *out) {
    NSString *uid; NSInteger k;
    if (!orig.file || !out || !HTPNCPParse(orig.file, &uid, &k)) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *d = [kHTPNReturn stringByAppendingPathComponent:uid];
    [fm createDirectoryAtPath:d withIntermediateDirectories:YES attributes:@{ NSFilePosixPermissions: @0777 } error:nil];
    NSString *tmp = [d stringByAppendingPathComponent:[NSString stringWithFormat:@"tmp-%ld.jpg", (long)k]];
    if (![out writeToFile:tmp atomically:YES]) return NO;
    NSString *dst = [d stringByAppendingPathComponent:[NSString stringWithFormat:@"%ld.jpg", (long)k]];
    [fm removeItemAtPath:dst error:nil];
    return [fm moveItemAtPath:tmp toPath:dst error:nil];
}
static NSString *HTPNCPFrom(NSArray<HTPNSource *> *list) {   // app đã gửi ảnh sang (để có nút quay lại)
    for (HTPNSource *s in list) { NSString *uid; NSInteger k;
        if (s.file && HTPNCPParse(s.file, &uid, &k)) {
            NSString *b = [NSString stringWithContentsOfFile:[[kHTPNReturn stringByAppendingPathComponent:uid] stringByAppendingPathComponent:@"from.txt"] encoding:NSUTF8StringEncoding error:nil];
            return b.length ? b : @"com.apple.springboard";
        } }
    return nil;
}
static void HTPNOpenApp(NSString *bid) {
    if (!bid.length) return;
    id ws = ((id (*)(id, SEL))objc_msgSend)(NSClassFromString(@"LSApplicationWorkspace"), NSSelectorFromString(@"defaultWorkspace"));
    SEL open = NSSelectorFromString(@"openApplicationWithBundleID:");
    if ([ws respondsToSelector:open]) ((BOOL (*)(id, SEL, id))objc_msgSend)(ws, open, bid);
}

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

#pragma mark - Lưu việc đang làm

static NSURL *HTPNStateURL(NSString *name) {
    return [HTPNInbox.folder.URLByDeletingLastPathComponent URLByAppendingPathComponent:name];
}
static void HTPNWrite(id plist, NSString *name) {
    [[NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil] writeToURL:HTPNStateURL(name) atomically:YES];
}
static id HTPNRead(NSString *name) {
    NSData *d = [NSData dataWithContentsOfURL:HTPNStateURL(name)];
    return d ? [NSPropertyListSerialization propertyListWithData:d options:0 format:NULL error:nil] : nil;
}

@implementation HTPNJob
- (void)save {
    NSMutableArray *src = [NSMutableArray array], *pool = [NSMutableArray array], *use = [NSMutableArray array];
    for (HTPNSource *s in self.sources) [src addObject:s.asset ? @{ @"a": s.asset.localIdentifier } : @{ @"f": s.file }];
    // Nét dùng chung cho nhiều ảnh chỉ ghi một lần.
    NSMapTable<HTPNStroke *, NSNumber *> *seen = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality valueOptions:0];
    for (NSArray<HTPNStroke *> *list in self.strokes) {
        NSMutableArray *ids = [NSMutableArray array];
        for (HTPNStroke *s in list) {
            NSNumber *n = [seen objectForKey:s];
            if (!n) {
                n = @(pool.count);
                [seen setObject:n forKey:s];
                if (s.mask) [pool addObject:@{ @"m": [s.mask compressedDataUsingAlgorithm:NSDataCompressionAlgorithmZlib error:nil] ?: NSData.data, @"w": @(s.maskW), @"h": @(s.maskH) }];
                else {
                    NSMutableArray *pts = [NSMutableArray array];
                    for (NSValue *v in s.points) { [pts addObject:@(v.CGPointValue.x)]; [pts addObject:@(v.CGPointValue.y)]; }
                    [pool addObject:@{ @"p": pts, @"w": @(s.width) }];
                }
            }
            [ids addObject:n];
        }
        [use addObject:ids];
    }
    NSMutableDictionary *d = [@{ @"src": src, @"ai": @(self.useAI), @"sharp": @(self.sharpen), @"haze": @(self.haze), @"light": @(self.light), @"color": @(self.color), @"style": @(self.style), @"amount": @(self.amount), @"max": @(self.maxSide) } mutableCopy];
    if (self.strokes) { d[@"pool"] = pool; d[@"use"] = use; }
    [self saveProgress];
    HTPNWrite(d, @"job.plist");
}

- (void)saveProgress {
    HTPNWrite(@{ @"next": @(self.next), @"ok": @(self.ok), @"fail": @(self.fail), @"tries": @(self.tries), @"limited": @(self.limited) }, @"progress.plist");
}

+ (instancetype)saved {
    NSDictionary *d = HTPNRead(@"job.plist"), *g = HTPNRead(@"progress.plist");
    if (!d || !g) return nil;
    HTPNJob *j = [HTPNJob new];
    NSMutableDictionary *byID = [NSMutableDictionary dictionary];
    for (PHAsset *a in [PHAsset fetchAssetsWithLocalIdentifiers:[[d[@"src"] valueForKey:@"a"] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF != nil AND SELF != %@", NSNull.null]] options:nil]) byID[a.localIdentifier] = a;
    NSMutableArray *src = [NSMutableArray array];
    // Ảnh đã bị xoá khỏi máy: giữ chỗ bằng file rỗng để thứ tự không lệch, lúc chạy sẽ tính là lỗi.
    for (NSDictionary *s in d[@"src"]) [src addObject:byID[s[@"a"] ?: @""] ? [HTPNSource asset:byID[s[@"a"]]] : [HTPNSource file:s[@"f"] ?: @"da-xoa"]];
    j.sources = src;
    if (d[@"use"]) {
        NSMutableArray<HTPNStroke *> *pool = [NSMutableArray array];
        for (NSDictionary *p in d[@"pool"]) {
            HTPNStroke *s = [HTPNStroke new];
            if (p[@"m"]) {
                s.mask = [p[@"m"] decompressedDataUsingAlgorithm:NSDataCompressionAlgorithmZlib error:nil];
                s.maskW = [p[@"w"] intValue]; s.maskH = [p[@"h"] intValue];
                if (s.mask.length != (NSUInteger)s.maskW * s.maskH) return nil;
            } else {
                s.points = [NSMutableArray array];
                s.width = [p[@"w"] doubleValue];
                NSArray *v = p[@"p"];
                for (NSUInteger i = 0; i + 1 < v.count; i += 2) [s.points addObject:[NSValue valueWithCGPoint:CGPointMake([v[i] doubleValue], [v[i + 1] doubleValue])]];
            }
            [pool addObject:s];
        }
        NSMutableArray *all = [NSMutableArray array];
        for (NSArray *ids in d[@"use"]) {
            NSMutableArray *list = [NSMutableArray array];
            for (NSNumber *n in ids) [list addObject:pool[n.unsignedIntegerValue]];
            [all addObject:list];
        }
        j.strokes = all;
    }
    j.haze = [d[@"haze"] integerValue];
    j.light = [d[@"light"] integerValue]; j.color = [d[@"color"] integerValue]; j.style = [d[@"style"] integerValue]; j.amount = [d[@"amount"] floatValue];
    j.useAI = [d[@"ai"] boolValue]; j.sharpen = [d[@"sharp"] integerValue]; j.maxSide = [d[@"max"] integerValue];
    j.next = [g[@"next"] unsignedIntegerValue]; j.ok = [g[@"ok"] unsignedIntegerValue]; j.fail = [g[@"fail"] unsignedIntegerValue];
    j.tries = [g[@"tries"] unsignedIntegerValue]; j.limited = [g[@"limited"] unsignedIntegerValue];
    return j.next < j.sources.count ? j : nil;
}

+ (void)clearState {
    for (NSString *n in @[ @"job.plist", @"progress.plist" ]) [NSFileManager.defaultManager removeItemAtURL:HTPNStateURL(n) error:nil];
}
+ (void)discardSaved {
    NSMutableArray *files = [NSMutableArray array];
    for (NSDictionary *s in HTPNRead(@"job.plist")[@"src"]) if (s[@"f"]) [files addObject:[HTPNSource file:s[@"f"]]];
    [HTPNInbox remove:files];
    [self clearState];
}
@end

#pragma mark - Chạy

static volatile BOOL HTPNInBackground = NO;
static volatile NSUInteger HTPNBackgroundCount = 0;
static BOOL HTPNRunning = NO;

// GPU bị cấm khi app xuống nền, nên đợi tới lúc app được mở lại.
static void HTPNWaitActive(void) { while (HTPNInBackground) [NSThread sleepForTimeInterval:0.3]; }

@implementation HTPNBatch
+ (void)load {
    NSNotificationCenter *c = NSNotificationCenter.defaultCenter;
    __block UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
    void (^end)(void) = ^{ if (task != UIBackgroundTaskInvalid) { [UIApplication.sharedApplication endBackgroundTask:task]; task = UIBackgroundTaskInvalid; } };
    [c addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(NSNotification *n) {
        HTPNInBackground = YES; HTPNBackgroundCount++;
        if (HTPNRunning && task == UIBackgroundTaskInvalid) task = [UIApplication.sharedApplication beginBackgroundTaskWithExpirationHandler:end]; // kịp lưu nốt ảnh đang dở
    }];
    [c addObserverForName:UIApplicationWillEnterForegroundNotification object:nil queue:nil usingBlock:^(NSNotification *n) { HTPNInBackground = NO; end(); }];
}
+ (BOOL)running { return HTPNRunning; }

+ (void)run:(HTPNJob *)job from:(UIViewController *)vc {
    if (HTPNRunning) return;
    HTPNRunning = YES;
    __block BOOL cancelled = NO;
    NSUInteger total = job.sources.count;
    BOOL erase = job.strokes != nil, needLama = erase && job.useAI, needSharp = job.sharpen > 0;
    UIAlertController *p = [UIAlertController alertControllerWithTitle:@"Đang xử lý" message:needLama || needSharp ? @"Đang nạp AI, lần đầu hơi lâu..." : @"Đang chuẩn bị..." preferredStyle:UIAlertControllerStyleAlert];
    [p addAction:[UIAlertAction actionWithTitle:@"Dừng" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) { cancelled = YES; }]];
    void (^finish)(void (^)(void)) = ^(void (^show)(void)) {
        dispatch_async(dispatch_get_main_queue(), ^{
            UIApplication.sharedApplication.idleTimerDisabled = NO;
            HTPNRunning = NO;
            if (vc.presentedViewController == p) [p dismissViewControllerAnimated:YES completion:show]; else show();
        });
    };
    UIApplication.sharedApplication.idleTimerDisabled = YES;
    [vc presentViewController:p animated:YES completion:^{
      dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [job save];
        __block MLModel *lama = nil, *sharp = nil;
        __block NSError *loadError = nil;
        BOOL (^load)(BOOL) = ^(BOOL cpu) {
            if (needLama) lama = HTPNModel(@"LaMa", cpu, &loadError);
            if (needSharp) sharp = HTPNModel(@"Sharp", cpu, &loadError);
            return (BOOL)((!needLama || lama) && (!needSharp || sharp));
        };
        if (!load(NO)) {
            [HTPNJob clearState];
            NSString *m = loadError.localizedDescription ?: @"Lỗi không rõ";
            finish(^{ HTPNAlert(vc, @"Không nạp được AI", m); });
            return;
        }
        BOOL onCPU = NO;
        NSString *why = nil;
        __block NSUInteger cpDone = 0;
        NSString *cpFrom = HTPNCPFrom(job.sources);
        // Lần lượt từng ảnh: ảnh 48MP rất tốn RAM nên không chạy song song.
        while (job.next < total && !cancelled) @autoreleasepool {
            HTPNWaitActive();
            NSUInteger i = job.next;
            dispatch_async(dispatch_get_main_queue(), ^{ p.message = [NSString stringWithFormat:@"Ảnh %lu/%lu\nCó thể thoát ra, mở lại app sẽ chạy tiếp.", (unsigned long)i + 1, (unsigned long)total]; });
            HTPNSource *orig = job.sources[i];
            NSError *err = nil;
            BOOL saved = NO, limited = NO;
            NSData *data = nil, *out = nil;
            if (job.tries >= 2) why = why ?: @"ảnh này làm app bị tắt nên được bỏ qua"; // tránh văng đi văng lại ở một ảnh
            else {
                job.tries++;
                [job saveProgress];
                data = [orig data];
                for (int k = 0; data && k < 4; k++) {
                    NSUInteger bg = HTPNBackgroundCount;
                    err = nil;
                    out = HTPNProcess(data, erase ? job.strokes[i] : nil, lama, sharp, job, &limited, &err);
                    if (out || !err) break;
                    if (bg != HTPNBackgroundCount) { HTPNWaitActive(); load(onCPU); continue; } // hỏng vì app xuống nền: làm lại
                    if (onCPU) break;
                    onCPU = YES; // GPU lỗi thì chuyển hẳn sang CPU, chậm hơn nhưng chắc
                    if (!load(YES)) break;
                }
                if (out && HTPNCPReturn(orig, out)) { saved = YES; cpDone++; } // ảnh của CopyHTPN: trả về tin, không thêm vào thư viện
                else if (out) saved = [PHPhotoLibrary.sharedPhotoLibrary performChangesAndWait:^{ // ảnh mới, ảnh gốc giữ nguyên
                    PHAssetCreationRequest *r = [PHAssetCreationRequest creationRequestForAsset];
                    [r addResourceWithType:PHAssetResourceTypePhoto data:out options:nil];
                    if (orig.asset.creationDate) r.creationDate = orig.asset.creationDate;
                    if (orig.asset.location) r.location = orig.asset.location;
                } error:&err];
                if (!saved && !why) why = !data ? @"không tải được ảnh gốc" : err.localizedDescription ?: (!out ? @"không xử lý được ảnh này" : @"không lưu được");
            }
            if (saved) job.ok++; else job.fail++;
            if (saved && limited) job.limited++;
            job.next++;
            job.tries = 0;
            [job saveProgress];
        }
        if (cpDone) notify_post("com.htpn.xoalogo/returned");   // CopyHTPN nhận ảnh về thay vào tin
        NSMutableString *m = cpFrom ? [NSMutableString stringWithFormat:@"Đã gửi %lu ảnh đã sửa về tin trong CopyHTPN. Ảnh gốc của tin vẫn giữ để lấy lại.", (unsigned long)job.ok]
                                    : [NSMutableString stringWithFormat:@"Đã lưu %lu ảnh mới. Ảnh gốc vẫn giữ nguyên.", (unsigned long)job.ok];
        if (job.fail) [m appendFormat:@"\nLỗi %lu ảnh: %@.", (unsigned long)job.fail, why ?: @"không rõ"];
        if (job.limited) [m appendFormat:@"\n%lu ảnh quá lớn nên chỉ phóng tới mức máy chịu được.", (unsigned long)job.limited];
        if (job.next >= total) {
            [HTPNInbox finish:job.sources];
            [HTPNJob clearState];
            if (cpFrom) finish(^{   // có nút quay lại app đang đăng tin
                UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Xong" message:m preferredStyle:UIAlertControllerStyleAlert];
                [a addAction:[UIAlertAction actionWithTitle:@"↩︎ Quay lại app" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { HTPNOpenApp(cpFrom); }]];
                [a addAction:[UIAlertAction actionWithTitle:@"Ở lại" style:UIAlertActionStyleCancel handler:nil]];
                [vc presentViewController:a animated:YES completion:nil];
            });
            else finish(^{ HTPNAlert(vc, @"Xong", m); });
            return;
        }
        finish(^{
            UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Đã dừng" message:[m stringByAppendingFormat:@"\nCòn %lu ảnh chưa làm.", (unsigned long)(total - job.next)] preferredStyle:UIAlertControllerStyleAlert];
            [a addAction:[UIAlertAction actionWithTitle:@"Làm tiếp" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self run:job from:vc]; }]];
            [a addAction:[UIAlertAction actionWithTitle:@"Để lần sau mở app" style:UIAlertActionStyleDefault handler:nil]];
            [a addAction:[UIAlertAction actionWithTitle:@"Bỏ phần còn lại" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { [HTPNJob discardSaved]; }]];
            [vc presentViewController:a animated:YES completion:nil];
        });
      });
    }];
}
@end
