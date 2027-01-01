#import "HTPNEditor.h"
#import "HTPNBatch.h"
#import "HTPNRunSheet.h"
#import "HTPNSegment.h"

@interface HTPNCanvas : UIView
@property (nonatomic, strong) NSMutableArray<HTPNStroke *> *strokes;
@property (nonatomic, strong) HTPNStroke *current;
@property (nonatomic) CGFloat brush; // điểm trên màn hình
@property (nonatomic, weak) UIScrollView *scroll;
@property (nonatomic) BOOL tapMode;              // chạm để AI khoanh vật, không tô
@property (nonatomic) CGPoint down;
@property (nonatomic, copy) void (^onTap)(CGPoint p); // theo tỉ lệ 0..1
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
    self.down = [touches.anyObject locationInView:self];
    if (self.tapMode) return;
    self.current = [HTPNStroke new];
    self.current.points = [NSMutableArray array];
    self.current.width = self.brush / self.scroll.zoomScale / self.bounds.size.width;
    [self.strokes addObject:self.current];
    [self add:touches.anyObject];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    if (self.current) [self add:touches.anyObject];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)e {
    if (self.tapMode && self.onTap && e.allTouches.count == 1) {
        CGPoint p = [touches.anyObject locationInView:self];
        CGFloat moved = hypot(p.x - self.down.x, p.y - self.down.y) * self.scroll.zoomScale;
        if (moved < 14 && CGRectContainsPoint(self.bounds, p)) self.onTap(CGPointMake(p.x / self.bounds.size.width, p.y / self.bounds.size.height));
    }
    self.current = nil;
}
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
    [UIColor.systemRedColor set];
    HTPNDrawStrokes(c, self.strokes, self.bounds.size);
    CGContextEndTransparencyLayer(c);
}
@end

#pragma mark - Màn hình sửa

@interface HTPNEditor () <UIScrollViewDelegate>
@property (nonatomic, strong) NSArray<HTPNSource *> *assets;
@property (nonatomic, strong) NSMutableArray<NSMutableArray<HTPNStroke *> *> *strokes; // mỗi ảnh một danh sách
@property (nonatomic) NSInteger index;
@property (nonatomic) CGSize laidOut;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIView *page;
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) HTPNCanvas *canvas;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) UISegmentedControl *mode;
@property (nonatomic, strong) UISegmentedControl *tool; // cọ hoặc chạm vật
@property (nonatomic, strong) UILabel *hint;
@property (nonatomic, strong) UIActivityIndicatorView *spin;
@property (nonatomic, strong) HTPNSegmenter *segmenter; // chỉ đụng tới trong aiQueue
@property (nonatomic) NSInteger encoded;               // ảnh mà segmenter đang giữ, -1 nếu chưa có
@property (nonatomic, strong) dispatch_queue_t aiQueue;
@property (nonatomic) BOOL busy;
@end

@implementation HTPNEditor
- (instancetype)initWithSources:(NSArray<HTPNSource *> *)assets {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _assets = [assets copy];
        _encoded = -1;
        _aiQueue = dispatch_queue_create("com.htpn.xoalogo.segment", DISPATCH_QUEUE_SERIAL);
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
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (!self.isMovingFromParentViewController) return;
    self.navigationController.interactivePopGestureRecognizer.enabled = YES;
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

    self.tool = [[UISegmentedControl alloc] initWithItems:@[ @"Cọ tô", @"Chạm vật" ]];
    self.tool.selectedSegmentIndex = 0;
    [self.tool addTarget:self action:@selector(toolChanged) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.tool];
    self.hint = [UILabel new];
    self.hint.text = @"Chạm vào vật cần xoá, AI sẽ tự khoanh";
    self.hint.textAlignment = NSTextAlignmentCenter;
    self.hint.textColor = UIColor.secondaryLabelColor;
    self.hint.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.hint.hidden = YES;
    [self.view addSubview:self.hint];
    self.spin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    self.spin.color = UIColor.systemRedColor;
    [self.view addSubview:self.spin];
    __weak typeof(self) ws = self;
    self.canvas.onTap = ^(CGPoint p) { [ws pick:p]; };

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
    self.hint.frame = self.slider.frame;
    CGFloat half = (r.size.width - 36) / 2;
    self.tool.frame = CGRectMake(CGRectGetMinX(r) + 12, CGRectGetMaxY(r) - 80, half, 32);
    self.mode.frame = CGRectMake(CGRectGetMinX(r) + 24 + half, CGRectGetMaxY(r) - 80, half, 32);
    self.spin.center = CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r));
    r.size.height -= 88;
    if (CGSizeEqualToSize(r.size, self.laidOut)) return;
    self.laidOut = r.size;
    self.scroll.zoomScale = 1;
    self.scroll.frame = r;
    [self fit];
}

- (void)fit {
    if (!self.assets.count || self.laidOut.width < 1) return;
    CGSize s = self.laidOut, i = self.imageView.image ? self.imageView.image.size : [self.assets[self.index] pixelSize];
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
    __weak typeof(self) ws = self;
    [self.assets[i] preview:^(UIImage *img) {
        if (ws.index != i || !img) return;
        ws.imageView.image = img;
        [ws fit];
    }];
}
- (void)prev { [self show:self.index - 1]; }
- (void)next { [self show:self.index + 1]; }
- (void)undo { [self.canvas.strokes removeLastObject]; [self.canvas setNeedsDisplay]; }
- (void)modeChanged { [NSUserDefaults.standardUserDefaults setInteger:self.mode.selectedSegmentIndex forKey:@"mode"]; }
- (void)toolChanged {
    BOOL tap = self.tool.selectedSegmentIndex == 1;
    self.canvas.tapMode = tap;
    self.slider.hidden = tap;
    self.hint.hidden = !tap;
}

// AI khoanh vật tại điểm vừa chạm rồi thêm vào vùng xoá của ảnh đang mở.
- (void)pick:(CGPoint)p {
    UIImage *img = self.imageView.image;
    if (self.busy || !img) return;
    self.busy = YES;
    [self.spin startAnimating];
    NSInteger index = self.index;
    dispatch_async(self.aiQueue, ^{ @autoreleasepool {
        NSError *err = nil;
        NSURL *dir = NSBundle.mainBundle.resourceURL;
        NSData *mask = nil;
        int w = 0, h = 0;
        for (int cpu = 0; cpu < 2 && !mask; cpu++) { // GPU lỗi thì thử lại bằng CPU
            if (cpu) { self.segmenter = nil; self.encoded = -1; }
            err = nil;
            if (!self.segmenter) self.segmenter = [[HTPNSegmenter alloc] initWithFolder:dir cpuOnly:cpu error:&err];
            if (self.segmenter && self.encoded != index) {
                CGFloat k = 1024 / MAX(img.size.width, img.size.height);
                CGSize s = CGSizeMake(MAX(1, round(img.size.width * k)), MAX(1, round(img.size.height * k)));
                UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
                f.scale = 1;
                UIImage *up = [[[UIGraphicsImageRenderer alloc] initWithSize:s format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) { [img drawInRect:CGRectMake(0, 0, s.width, s.height)]; }];
                self.encoded = [self.segmenter setImage:up.CGImage error:&err] ? index : -1;
            }
            if (self.encoded == index) mask = [self.segmenter maskAt:p width:&w height:&h error:&err];
            if (!err) break;
        }
        NSString *problem = mask ? nil : err.localizedDescription ?: @"Không nhận ra vật ở chỗ này. Thử chạm vào giữa vật, hoặc dùng Cọ tô.";
        dispatch_async(dispatch_get_main_queue(), ^{
            self.busy = NO;
            [self.spin stopAnimating];
            if (!mask) { [self alert:@"Chưa khoanh được" message:problem]; return; }
            HTPNStroke *s = [HTPNStroke new];
            s.mask = mask; s.maskW = w; s.maskH = h;
            [self.strokes[index] addObject:s];
            [self.canvas setNeedsDisplay];
        });
    } });
}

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
    if (self.busy) return;
    NSMutableArray<HTPNSource *> *jobs = [NSMutableArray array];
    NSMutableArray<NSArray<HTPNStroke *> *> *masks = [NSMutableArray array];
    for (NSUInteger i = 0; i < self.assets.count; i++)
        if (self.strokes[i].count) { [jobs addObject:self.assets[i]]; [masks addObject:[self.strokes[i] copy]]; }
    if (!jobs.count) { [self alert:@"Chưa tô vùng nào" message:@"Tô hoặc chạm vào vật cần xoá trước."]; return; }
    [HTPNRunSheet show:jobs.count erase:YES from:self start:^(NSInteger sharpen, NSInteger maxSide) {
        dispatch_async(self.aiQueue, ^{ self.segmenter = nil; self.encoded = -1; }); // nhường RAM cho AI xoá
        HTPNJob *j = [HTPNJob new];
        j.sources = jobs; j.strokes = masks;
        j.useAI = self.mode.selectedSegmentIndex == 0;
        j.sharpen = sharpen; j.maxSide = maxSide;
        [HTPNBatch run:j from:self];
    }];
}

@end
