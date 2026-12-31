#import "HTPNEditor.h"
#import <Photos/Photos.h>
#import <ImageIO/ImageIO.h>
#import "Inpaint.h"
#import "HTPNLama.h"

// Nét cọ lưu theo tỉ lệ 0..1 nên dùng lại được cho ảnh khác kích thước.
@interface HTPNStroke : NSObject
@property (nonatomic, strong) NSMutableArray<NSValue *> *points;
@property (nonatomic) CGFloat width; // so với chiều rộng ảnh
@end
@implementation HTPNStroke
@end

static void HTPNDrawStrokes(CGContextRef c, NSArray<HTPNStroke *> *strokes, CGSize size) {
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

@interface HTPNCanvas : UIView
@property (nonatomic, strong) NSMutableArray<HTPNStroke *> *strokes;
@property (nonatomic, strong) HTPNStroke *current;
@property (nonatomic) CGFloat brush; // điểm trên màn hình
@property (nonatomic, weak) UIScrollView *scroll;
@end
@implementation HTPNCanvas
- (void)add:(UITouch *)t {
    CGPoint p = [t locationInView:self];
    CGSize s = self.bounds.size;
    [self.current.points addObject:[NSValue valueWithCGPoint:CGPointMake(p.x / s.width, p.y / s.height)]];
    [self setNeedsDisplay];
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    if (self.current || self.bounds.size.width < 1) return;
    self.current = [HTPNStroke new];
    self.current.points = [NSMutableArray array];
    self.current.width = self.brush / self.scroll.zoomScale / self.bounds.size.width;
    [self.strokes addObject:self.current];
    [self add:touches.anyObject];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    if (self.current) [self add:touches.anyObject];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e { self.current = nil; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    // Đang tô mà chuyển sang chụm 2 ngón để phóng: bỏ nét dở.
    if (self.current) [self.strokes removeObject:self.current];
    self.current = nil;
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSetAlpha(c, 0.5);
    CGContextBeginTransparencyLayer(c, NULL);
    [UIColor.systemRedColor setStroke];
    HTPNDrawStrokes(c, self.strokes, self.bounds.size);
    CGContextEndTransparencyLayer(c);
}
@end

#pragma mark - Xử lý ảnh

// Trả về JPEG đã xoá, giữ metadata và không gian màu. nil nếu lỗi.
// model nil: dùng cách nhanh (PatchMatch).
static NSData *HTPNProcess(NSData *data, NSArray<HTPNStroke *> *strokes, MLModel *model, NSError **error) {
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
        BOOL done = model ? HTPNLamaInpaint(model, px, (int)w, (int)h, (int)(w * 4), mask, error)
                          : HTPNInpaint(px, (int)w, (int)h, (int)(w * 4), mask) != 0;
        if (done) {
            CGImageRef out = CGBitmapContextCreateImage(ctx);
            NSMutableDictionary *meta = [NSMutableDictionary dictionaryWithDictionary:props ?: @{}];
            meta[(__bridge id)kCGImagePropertyOrientation] = @1;
            NSMutableDictionary *tiff = [NSMutableDictionary dictionaryWithDictionary:meta[(__bridge id)kCGImagePropertyTIFFDictionary] ?: @{}];
            tiff[(__bridge id)kCGImagePropertyTIFFOrientation] = @1;
            meta[(__bridge id)kCGImagePropertyTIFFDictionary] = tiff;
            meta[(__bridge id)kCGImageDestinationLossyCompressionQuality] = @0.95;
            NSMutableData *d = [NSMutableData data];
            CGImageDestinationRef dst = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)d, CFSTR("public.jpeg"), 1, NULL);
            if (dst && out) {
                CGImageDestinationAddImage(dst, out, (__bridge CFDictionaryRef)meta);
                if (CGImageDestinationFinalize(dst)) result = d;
            }
            if (dst) CFRelease(dst);
            CGImageRelease(out);
        }
    }
    if (mc) CGContextRelease(mc);
    if (ctx) CGContextRelease(ctx);
    free(mask);
    CGImageRelease(img);
    return result;
}

#pragma mark - Màn hình sửa

@interface HTPNEditor () <UIScrollViewDelegate>
@property (nonatomic, strong) NSArray<PHAsset *> *assets;
@property (nonatomic, strong) NSMutableArray<NSMutableArray<HTPNStroke *> *> *strokes; // mỗi ảnh một danh sách
@property (nonatomic) NSInteger index;
@property (nonatomic) CGSize laidOut;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIView *page;
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) HTPNCanvas *canvas;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) UISegmentedControl *mode;
@property (nonatomic) BOOL cancelled;
@end

@implementation HTPNEditor
- (instancetype)initWithAssets:(NSArray<PHAsset *> *)assets {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _assets = [assets copy];
        _strokes = [NSMutableArray array];
        for (NSUInteger i = 0; i < assets.count; i++) [_strokes addObject:[NSMutableArray array]];
    }
    return self;
}

// Vuốt từ mép trái sẽ đụng với nét tô nên tắt cử chỉ quay lại ở màn này.
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.navigationController.interactivePopGestureRecognizer.enabled = NO;
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setToolbarHidden:NO animated:animated];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (!self.isMovingFromParentViewController) return;
    self.navigationController.interactivePopGestureRecognizer.enabled = YES;
    [self.navigationController setToolbarHidden:YES animated:animated];
}

- (UIBarButtonItem *)icon:(NSString *)name label:(NSString *)label action:(SEL)a {
    UIBarButtonItem *b = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:name] style:UIBarButtonItemStylePlain target:self action:a];
    b.accessibilityLabel = label;
    return b;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Ảnh khác" style:UIBarButtonItemStylePlain target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Xoá hết" style:UIBarButtonItemStyleDone target:self action:@selector(run)];

    self.scroll = [UIScrollView new];
    self.scroll.delegate = self;
    self.scroll.maximumZoomScale = 10;
    self.scroll.delaysContentTouches = NO;
    self.scroll.panGestureRecognizer.minimumNumberOfTouches = 2; // 1 ngón tô, 2 ngón kéo/phóng
    self.scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.page = [UIView new];
    self.imageView = [UIImageView new];
    self.canvas = [HTPNCanvas new];
    self.canvas.backgroundColor = UIColor.clearColor;
    self.canvas.opaque = NO;
    self.canvas.brush = 30;
    self.canvas.scroll = self.scroll;
    [self.page addSubview:self.imageView];
    [self.page addSubview:self.canvas];
    [self.scroll addSubview:self.page];
    [self.view addSubview:self.scroll];

    self.slider = [UISlider new];
    self.slider.minimumValue = 8; self.slider.maximumValue = 90; self.slider.value = 30;
    self.slider.accessibilityLabel = @"Cỡ cọ";
    [self.slider addTarget:self action:@selector(brushChanged) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.slider];

    self.mode = [[UISegmentedControl alloc] initWithItems:@[ @"AI đẹp", @"Nhanh" ]];
    self.mode.selectedSegmentIndex = [NSUserDefaults.standardUserDefaults integerForKey:@"mode"] == 1 ? 1 : 0;
    [self.mode addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.mode];

    UIBarButtonItem *(^gap)(void) = ^{ return [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil]; };
    self.toolbarItems = @[ [self icon:@"chevron.left" label:@"Ảnh trước" action:@selector(prev)], gap(),
                           [self icon:@"arrow.uturn.backward" label:@"Hoàn tác" action:@selector(undo)], gap(),
                           [[UIBarButtonItem alloc] initWithTitle:@"Áp dụng cho tất cả" style:UIBarButtonItemStylePlain target:self action:@selector(applyAll)], gap(),
                           [self icon:@"chevron.right" label:@"Ảnh sau" action:@selector(next)] ];
    if (self.assets.count) [self show:0];
    else { self.title = @"Không mở được ảnh"; self.navigationItem.rightBarButtonItem.enabled = NO; }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect r = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
    self.slider.frame = CGRectMake(CGRectGetMinX(r) + 24, CGRectGetMaxY(r) - 44, r.size.width - 48, 40);
    self.mode.frame = CGRectMake(CGRectGetMinX(r) + 24, CGRectGetMaxY(r) - 80, r.size.width - 48, 32);
    r.size.height -= 88;
    if (CGSizeEqualToSize(r.size, self.laidOut)) return;
    self.laidOut = r.size;
    self.scroll.zoomScale = 1;
    self.scroll.frame = r;
    [self fit];
}

- (void)fit {
    if (!self.assets.count || self.laidOut.width < 1) return;
    PHAsset *a = self.assets[self.index];
    CGSize s = self.laidOut, i = CGSizeMake(MAX(a.pixelWidth, 1), MAX(a.pixelHeight, 1));
    if (self.imageView.image) i = self.imageView.image.size;
    CGFloat k = MIN(s.width / i.width, s.height / i.height);
    self.scroll.zoomScale = 1;
    self.page.frame = CGRectMake(0, 0, i.width * k, i.height * k);
    self.imageView.frame = self.canvas.frame = self.page.bounds;
    self.scroll.contentSize = self.page.bounds.size;
    [self center];
    [self.canvas setNeedsDisplay];
}

- (void)center {
    CGSize b = self.scroll.bounds.size, c = self.scroll.contentSize;
    CGFloat x = MAX(0, (b.width - c.width) / 2), y = MAX(0, (b.height - c.height) / 2);
    self.scroll.contentInset = UIEdgeInsetsMake(y, x, y, x);
}
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)s { return self.page; }
- (void)scrollViewDidZoom:(UIScrollView *)s { [self center]; }

- (void)show:(NSInteger)i {
    if (i < 0 || i >= (NSInteger)self.assets.count) return;
    self.index = i;
    self.title = [NSString stringWithFormat:@"%ld/%lu", (long)i + 1, (unsigned long)self.assets.count];
    self.imageView.image = nil;
    self.canvas.current = nil;
    self.canvas.strokes = self.strokes[i];
    [self fit];
    PHImageRequestOptions *o = [PHImageRequestOptions new];
    o.networkAccessAllowed = YES;
    o.deliveryMode = PHImageRequestOptionsDeliveryModeHighQualityFormat;
    o.resizeMode = PHImageRequestOptionsResizeModeFast;
    __weak typeof(self) ws = self;
    [PHImageManager.defaultManager requestImageForAsset:self.assets[i] targetSize:CGSizeMake(2400, 2400) contentMode:PHImageContentModeAspectFit options:o resultHandler:^(UIImage *img, NSDictionary *info) {
        if (ws.index != i || !img) return;
        ws.imageView.image = img;
        [ws fit];
    }];
}
- (void)prev { [self show:self.index - 1]; }
- (void)next { [self show:self.index + 1]; }
- (void)undo { [self.canvas.strokes removeLastObject]; [self.canvas setNeedsDisplay]; }
- (void)modeChanged { [NSUserDefaults.standardUserDefaults setInteger:self.mode.selectedSegmentIndex forKey:@"mode"]; }
- (void)brushChanged { self.canvas.brush = self.slider.value; }
- (void)close { [self.navigationController popViewControllerAnimated:YES]; }

- (void)alert:(NSString *)t message:(NSString *)m {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:t message:m preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)applyAll {
    if (!self.assets.count) return;
    NSArray *cur = [self.strokes[self.index] copy];
    if (!cur.count) { [self alert:@"Chưa tô vùng nào" message:@"Tô lên logo ở ảnh này trước."]; return; }
    // Thay vùng tô của mọi ảnh. HTPNStroke không bị sửa sau khi vẽ xong nên dùng chung được.
    for (NSUInteger i = 0; i < self.strokes.count; i++)
        if ((NSInteger)i != self.index) [self.strokes[i] setArray:cur];
    [self alert:@"Đã áp dụng" message:@"Dùng nút mũi tên xem từng ảnh để kiểm tra, rồi bấm Xoá hết."];
}

- (void)run {
    NSMutableArray<PHAsset *> *jobs = [NSMutableArray array];
    NSMutableArray<NSArray<HTPNStroke *> *> *masks = [NSMutableArray array];
    for (NSUInteger i = 0; i < self.assets.count; i++)
        if (self.strokes[i].count) { [jobs addObject:self.assets[i]]; [masks addObject:[self.strokes[i] copy]]; }
    if (!jobs.count) { [self alert:@"Chưa tô vùng nào" message:@"Tô lên vật cần xoá trước."]; return; }

    self.cancelled = NO;
    UIAlertController *p = [UIAlertController alertControllerWithTitle:@"Đang xoá" message:[NSString stringWithFormat:@"0/%lu", (unsigned long)jobs.count] preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) ws = self;
    [p addAction:[UIAlertAction actionWithTitle:@"Dừng" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) { ws.cancelled = YES; }]];
    [self presentViewController:p animated:YES completion:^{ [self process:jobs masks:masks progress:p]; }];
}

- (void)process:(NSArray<PHAsset *> *)jobs masks:(NSArray<NSArray<HTPNStroke *> *> *)masks progress:(UIAlertController *)p {
    BOOL useAI = self.mode.selectedSegmentIndex == 0;
    if (useAI) p.message = @"Đang nạp AI, lần đầu hơi lâu...";
    UIApplication.sharedApplication.idleTimerDisabled = YES; // giữ màn hình sáng, GPU không chạy được dưới nền
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSUInteger ok = 0, fail = 0;
        NSString *why = nil;
        NSURL *modelURL = [NSBundle.mainBundle URLForResource:@"LaMa" withExtension:@"mlmodelc"];
        MLModel *model = nil;
        BOOL onCPU = NO;
        if (useAI) {
            NSError *e = nil;
            model = modelURL ? HTPNLamaLoad(modelURL, NO, &e) : nil;
            if (!model && modelURL) { model = HTPNLamaLoad(modelURL, YES, &e); onCPU = YES; }
            if (!model) {
                NSString *m = [NSString stringWithFormat:@"%@\nBạn có thể chuyển sang chế độ Nhanh.", e.localizedDescription ?: @"Thiếu file AI trong app."];
                dispatch_async(dispatch_get_main_queue(), ^{
                    UIApplication.sharedApplication.idleTimerDisabled = NO;
                    void (^show)(void) = ^{ [self alert:@"Không nạp được AI" message:m]; };
                    if (self.presentedViewController == p) [p dismissViewControllerAnimated:YES completion:show]; else show();
                });
                return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{ p.message = [NSString stringWithFormat:@"0/%lu", (unsigned long)jobs.count]; });
        }
        // Lần lượt từng ảnh: ảnh 48MP rất tốn RAM nên không chạy song song.
        for (NSUInteger i = 0; i < jobs.count && !self.cancelled; i++) @autoreleasepool {
            PHImageRequestOptions *o = [PHImageRequestOptions new];
            o.synchronous = YES;
            o.networkAccessAllowed = YES;
            o.version = PHImageRequestOptionsVersionCurrent;
            __block NSData *data = nil;
            [PHImageManager.defaultManager requestImageDataAndOrientationForAsset:jobs[i] options:o resultHandler:^(NSData *d, NSString *uti, CGImagePropertyOrientation ori, NSDictionary *info) { data = d; }];
            BOOL saved = NO;
            NSError *err = nil;
            NSData *out = data ? HTPNProcess(data, masks[i], model, &err) : nil;
            if (data && !out && model && !onCPU) { // GPU lỗi thì chuyển hẳn sang CPU, chậm hơn nhưng chắc
                MLModel *cpu = HTPNLamaLoad(modelURL, YES, NULL);
                if (cpu) { model = cpu; onCPU = YES; err = nil; out = HTPNProcess(data, masks[i], model, &err); }
            }
            if (out) {
                PHAsset *orig = jobs[i];
                // Lưu thành ảnh mới, ảnh gốc giữ nguyên.
                saved = [PHPhotoLibrary.sharedPhotoLibrary performChangesAndWait:^{
                    PHAssetCreationRequest *r = [PHAssetCreationRequest creationRequestForAsset];
                    [r addResourceWithType:PHAssetResourceTypePhoto data:out options:nil];
                    r.creationDate = orig.creationDate;
                    r.location = orig.location;
                } error:&err];
            }
            if (saved) ok++;
            else {
                fail++;
                if (!why) why = !data ? @"không tải được ảnh gốc" : !out ? (err.localizedDescription ?: @"không xoá được vùng này (vùng tô quá lớn?)") : (err.localizedDescription ?: @"không lưu được");
            }
            dispatch_async(dispatch_get_main_queue(), ^{ p.message = [NSString stringWithFormat:@"%lu/%lu", (unsigned long)i + 1, (unsigned long)jobs.count]; });
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            UIApplication.sharedApplication.idleTimerDisabled = NO;
            NSString *m = [NSString stringWithFormat:@"Đã lưu %lu ảnh mới%@. Ảnh gốc vẫn giữ nguyên.", (unsigned long)ok, fail ? [NSString stringWithFormat:@", lỗi %lu ảnh: %@", (unsigned long)fail, why] : @""];
            void (^done)(void) = ^{ [self alert:self.cancelled ? @"Đã dừng" : @"Xong" message:m]; };
            if (self.presentedViewController == p) [p dismissViewControllerAnimated:YES completion:done];
            else done();
        });
    });
}
@end
