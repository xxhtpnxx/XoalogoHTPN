#import "HTPNPreview.h"
#import "Dehaze.h"
#import "Light.h"
#import "Style.h"
#import "HTPNStyleBar.h"

@interface HTPNPreview ()
@property (nonatomic) NSInteger index, ticket;
@property (nonatomic) CGFloat split; // vị trí thanh so sánh, 0..1
@property (nonatomic, strong) UIImage *original;
@property (nonatomic, strong) UIView *stage, *beforeClip, *line;
@property (nonatomic, strong) UIImageView *before, *after, *knob;
@property (nonatomic, strong) UILabel *tagBefore, *tagAfter, *hazeLabel, *lightLabel, *colorLabel;
@property (nonatomic, strong) UISegmentedControl *hazeBar, *lightBar, *colorBar;
@property (nonatomic, strong) HTPNStyleBar *styles;
@property (nonatomic, strong) UIButton *prev, *next;
@property (nonatomic, strong) UIActivityIndicatorView *spin;
@property (nonatomic, strong) dispatch_queue_t queue;
@end

@implementation HTPNPreview
+ (NSArray<NSString *> *)lightNames { return @[ @"Không", @"Tự động", @"Nhẹ", @"Vừa", @"Mạnh" ]; }
+ (NSArray<NSString *> *)colorNames { return @[ @"Không", @"Tự động", @"Mạnh" ]; }

- (UILabel *)label:(NSString *)t tag:(BOOL)tag {
    UILabel *l = [UILabel new];
    l.text = t;
    l.font = [UIFont preferredFontForTextStyle:tag ? UIFontTextStyleCaption1 : UIFontTextStyleHeadline];
    if (tag) {
        l.textColor = UIColor.whiteColor;
        l.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6];
        l.textAlignment = NSTextAlignmentCenter;
        l.layer.cornerRadius = 6;
        l.clipsToBounds = YES;
    }
    return l;
}
- (UISegmentedControl *)bar:(NSArray *)items value:(NSInteger)v {
    UISegmentedControl *c = [[UISegmentedControl alloc] initWithItems:items];
    c.selectedSegmentIndex = v;
    [c addTarget:self action:@selector(changed) forControlEvents:UIControlEventValueChanged];
    return c;
}
- (UIButton *)arrow:(NSString *)icon label:(NSString *)label action:(SEL)a {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setImage:[UIImage systemImageNamed:icon] forState:UIControlStateNormal];
    b.accessibilityLabel = label;
    [b addTarget:self action:a forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Chạy" style:UIBarButtonItemStyleDone target:self action:@selector(go)];
    self.queue = dispatch_queue_create("com.htpn.xoalogo.preview", DISPATCH_QUEUE_SERIAL);
    self.split = 0.5;

    self.stage = [UIView new];
    self.stage.clipsToBounds = YES;
    self.after = [UIImageView new];
    self.beforeClip = [UIView new];
    self.beforeClip.clipsToBounds = YES;
    self.before = [UIImageView new];
    self.line = [UIView new];
    self.line.backgroundColor = UIColor.whiteColor;
    self.knob = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.left.and.right.circle.fill"]];
    self.knob.tintColor = UIColor.systemBlueColor;
    self.knob.backgroundColor = UIColor.whiteColor;
    self.knob.layer.cornerRadius = 20;
    self.tagBefore = [self label:@"Trước" tag:YES];
    self.tagAfter = [self label:@"Sau" tag:YES];
    self.spin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    [self.beforeClip addSubview:self.before];
    for (UIView *v in @[ self.after, self.beforeClip, self.line, self.knob, self.tagBefore, self.tagAfter ]) [self.stage addSubview:v];
    [self.view addSubview:self.stage];
    [self.view addSubview:self.spin];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
    [self.stage addGestureRecognizer:pan];
    [self.stage addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];

    self.hazeLabel = [self label:@"Khử mờ" tag:NO];
    self.lightLabel = [self label:@"Làm sáng" tag:NO];
    self.colorLabel = [self label:@"Khử ám đèn" tag:NO];
    self.hazeLabel.font = self.lightLabel.font = self.colorLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    self.hazeBar = [self bar:HTPNPreview.lightNames value:self.haze];
    self.lightBar = [self bar:HTPNPreview.lightNames value:self.light];
    self.colorBar = [self bar:HTPNPreview.colorNames value:self.color];
    self.prev = [self arrow:@"chevron.left" label:@"Ảnh trước" action:@selector(goPrev)];
    self.next = [self arrow:@"chevron.right" label:@"Ảnh sau" action:@selector(goNext)];
    for (UIView *v in @[ self.hazeLabel, self.hazeBar, self.lightLabel, self.lightBar, self.colorLabel, self.colorBar, self.prev, self.next ]) [self.view addSubview:v];
    self.styles = [HTPNStyleBar new];
    self.styles.style = self.style;
    self.styles.amount = self.amount;
    __weak typeof(self) ws = self;
    self.styles.onChange = ^{ [ws changed]; };
    [self.view addSubview:self.styles];
    [self show:0];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.navigationController.interactivePopGestureRecognizer.enabled = NO; // dễ đụng với kéo thanh so sánh
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect r = UIEdgeInsetsInsetRect(self.view.bounds, self.view.safeAreaInsets);
    CGFloat x = CGRectGetMinX(r) + 20, w = r.size.width - 40, tag = 92, y = CGRectGetMaxY(r) - HTPNStyleBar.height - 132;
    self.prev.frame = CGRectMake(CGRectGetMinX(r) + 8, y - 48, 64, 44);
    self.next.frame = CGRectMake(CGRectGetMaxX(r) - 72, y - 48, 64, 44);
    self.styles.frame = CGRectMake(x, y, w, HTPNStyleBar.height);
    CGFloat z = y + HTPNStyleBar.height + 6;
    self.hazeLabel.frame = CGRectMake(x, z, tag, 32);
    self.hazeBar.frame = CGRectMake(x + tag, z, w - tag, 32);
    z += 41;
    self.lightLabel.frame = CGRectMake(x, z, tag, 32);
    self.lightBar.frame = CGRectMake(x + tag, z, w - tag, 32);
    self.colorLabel.frame = CGRectMake(x, z + 41, tag, 32);
    self.colorBar.frame = CGRectMake(x + tag, z + 41, w - tag, 32);
    CGRect area = CGRectMake(CGRectGetMinX(r), CGRectGetMinY(r) + 6, r.size.width, MAX(60, y - 54 - CGRectGetMinY(r) - 6));
    self.spin.center = CGPointMake(CGRectGetMidX(area), CGRectGetMidY(area));
    CGSize i = self.original ? self.original.size : area.size;
    CGFloat k = MIN(area.size.width / i.width, area.size.height / i.height);
    CGSize s = CGSizeMake(i.width * k, i.height * k);
    self.stage.frame = CGRectMake(CGRectGetMidX(area) - s.width / 2, CGRectGetMidY(area) - s.height / 2, s.width, s.height);
    self.after.frame = self.before.frame = self.stage.bounds;
    self.tagBefore.frame = CGRectMake(8, 8, 54, 24);
    self.tagAfter.frame = CGRectMake(s.width - 52, 8, 44, 24);
    [self placeLine];
}

- (void)placeLine {
    CGSize s = self.stage.bounds.size;
    CGFloat x = s.width * self.split;
    self.beforeClip.frame = CGRectMake(0, 0, x, s.height);
    self.line.frame = CGRectMake(x - 1, 0, 2, s.height);
    self.knob.frame = CGRectMake(x - 20, s.height / 2 - 20, 40, 40);
    self.tagBefore.hidden = x < 66;
    self.tagAfter.hidden = x > s.width - 56;
}
- (void)drag:(UIGestureRecognizer *)g {
    self.split = MIN(MAX([g locationInView:self.stage].x / MAX(self.stage.bounds.size.width, 1), 0), 1);
    [self placeLine];
}

- (void)goPrev { [self show:self.index - 1]; }
- (void)goNext { [self show:self.index + 1]; }
- (void)show:(NSInteger)i {
    if (i < 0 || i >= (NSInteger)self.sources.count) return;
    self.index = i;
    self.title = [NSString stringWithFormat:@"Xem trước %ld/%lu", (long)i + 1, (unsigned long)self.sources.count];
    self.prev.enabled = i > 0;
    self.next.enabled = i + 1 < (NSInteger)self.sources.count;
    self.original = nil;
    self.stage.hidden = YES;
    [self.spin startAnimating];
    __weak typeof(self) ws = self;
    [self.sources[i] preview:^(UIImage *img) {
        if (ws.index != i) return;
        if (!img) { [ws.spin stopAnimating]; ws.title = @"Không mở được ảnh"; return; }
        // Thu về 1400px và xoay đúng chiều để tính cho nhanh.
        CGFloat k = MIN(1, 1400 / MAX(img.size.width, img.size.height));
        CGSize s = CGSizeMake(MAX(1, round(img.size.width * k)), MAX(1, round(img.size.height * k)));
        UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
        f.scale = 1; f.opaque = YES; f.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
        ws.original = [[[UIGraphicsImageRenderer alloc] initWithSize:s format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) { [img drawInRect:CGRectMake(0, 0, s.width, s.height)]; }];
        ws.before.image = ws.after.image = ws.original;
        ws.styles.image = ws.original;
        ws.stage.hidden = NO;
        [ws.view setNeedsLayout];
        [ws render];
    }];
}

- (void)changed {
    self.haze = self.hazeBar.selectedSegmentIndex;
    self.light = self.lightBar.selectedSegmentIndex;
    self.color = self.colorBar.selectedSegmentIndex;
    self.style = self.styles.style;
    self.amount = self.styles.amount;
    if (self.onChange) self.onChange(self);
    [self render];
}

- (void)render {
    UIImage *img = self.original;
    if (!img) return;
    NSInteger t = ++self.ticket, haze = self.haze, light = self.light, color = self.color, style = self.style;
    float amount = self.amount;
    [self.spin startAnimating];
    dispatch_async(self.queue, ^{ @autoreleasepool {
        if (t != self.ticket) return; // đang kéo thanh độ đậm: chỉ tính lần cuối
        size_t w = CGImageGetWidth(img.CGImage), h = CGImageGetHeight(img.CGImage);
        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, w * 4, cs, (CGBitmapInfo)kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(cs);
        UIImage *out = img;
        if (c) {
            CGContextDrawImage(c, CGRectMake(0, 0, w, h), img.CGImage);
            HTPNDehaze(CGBitmapContextGetData(c), (int)w, (int)h, (int)(w * 4), (int)haze);
            HTPNEnhance(CGBitmapContextGetData(c), (int)w, (int)h, (int)(w * 4), (int)light, (int)color);
            HTPNApplyStyle(CGBitmapContextGetData(c), (int)w, (int)h, (int)(w * 4), (int)style, amount);
            CGImageRef o = CGBitmapContextCreateImage(c);
            if (o) out = [UIImage imageWithCGImage:o];
            CGImageRelease(o);
            CGContextRelease(c);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (t != self.ticket) return; // đã đổi mức hoặc đổi ảnh
            [self.spin stopAnimating];
            if (self.original == img) self.after.image = out;
        });
    } });
}

- (void)go { if (self.onRun) self.onRun(); }
@end
