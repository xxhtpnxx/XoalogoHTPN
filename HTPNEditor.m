#import "HTPNEditor.h"
#import <Photos/Photos.h>
#import "HTPNBatch.h"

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

    BOOL ai = self.mode.selectedSegmentIndex == 0;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"Xử lý %lu ảnh", (unsigned long)jobs.count] message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Xoá logo" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [HTPNBatch run:jobs strokes:masks useAI:ai sharpen:NO from:self]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Xoá logo + làm nét" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [HTPNBatch run:jobs strokes:masks useAI:ai sharpen:YES from:self]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

@end
