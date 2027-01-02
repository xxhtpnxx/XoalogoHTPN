#import "HTPNStyleBar.h"
#import "Style.h"

static const CGFloat kW = 72, kH = 72, kGap = 10;

@interface HTPNStyleBar ()
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) NSArray<UIButton *> *tiles;
@property (nonatomic, strong) NSArray<UIImageView *> *pics;
@property (nonatomic, strong) NSArray<UILabel *> *names;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, strong) UILabel *amountLabel;
@property (nonatomic) NSInteger ticket;
@property (nonatomic, strong) dispatch_queue_t queue;
@end

@implementation HTPNStyleBar
+ (CGFloat)height { return 140; }

- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        _amount = 0.8;
        _queue = dispatch_queue_create("com.htpn.xoalogo.styles", DISPATCH_QUEUE_SERIAL);
        _scroll = [UIScrollView new];
        _scroll.showsHorizontalScrollIndicator = NO;
        _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        [self addSubview:_scroll];
        NSMutableArray *tiles = [NSMutableArray array], *pics = [NSMutableArray array], *names = [NSMutableArray array];
        for (int i = 0; i <= HTPNStyleCount; i++) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
            b.tag = i;
            b.frame = CGRectMake(2 + i * (kW + kGap), 0, kW, kH + 24);
            [b addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
            UIImageView *p = [[UIImageView alloc] initWithFrame:CGRectMake(0, 3, kW, kH - 3)];
            p.contentMode = UIViewContentModeScaleAspectFill;
            p.clipsToBounds = YES;
            p.layer.cornerRadius = 10;
            p.layer.borderColor = UIColor.systemBlueColor.CGColor;
            p.backgroundColor = UIColor.secondarySystemFillColor;
            UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(-4, kH + 3, kW + 8, 18)];
            l.text = @(HTPNStyleName(i));
            l.textAlignment = NSTextAlignmentCenter;
            l.adjustsFontSizeToFitWidth = YES;
            l.minimumScaleFactor = 0.8;
            b.accessibilityLabel = l.text;
            [b addSubview:p];
            [b addSubview:l];
            [_scroll addSubview:b];
            [tiles addObject:b]; [pics addObject:p]; [names addObject:l];
        }
        _tiles = tiles; _pics = pics; _names = names;
        _scroll.contentSize = CGSizeMake(4 + (HTPNStyleCount + 1) * (kW + kGap) - kGap, kH + 24);
        _slider = [UISlider new];
        _slider.minimumValue = 0.1;
        _slider.accessibilityLabel = @"Độ đậm của kiểu màu";
        [_slider addTarget:self action:@selector(slid) forControlEvents:UIControlEventValueChanged];
        [self addSubview:_slider];
        _amountLabel = [UILabel new];
        _amountLabel.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightRegular];
        _amountLabel.textColor = UIColor.secondaryLabelColor;
        [self addSubview:_amountLabel];
        [self mark];
    }
    return self;
}
- (CGSize)intrinsicContentSize { return CGSizeMake(UIViewNoIntrinsicMetric, HTPNStyleBar.height); }

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    BOOL first = self.scroll.frame.size.width < 1;
    self.scroll.frame = CGRectMake(0, 0, w, kH + 24);
    self.amountLabel.frame = CGRectMake(0, kH + 32, 96, 32);
    self.slider.frame = CGRectMake(100, kH + 32, MAX(0, w - 100), 32);
    if (first) [self reveal:NO];
}

- (void)setStyle:(NSInteger)s { _style = MIN(MAX(s, 0), HTPNStyleCount); [self mark]; [self reveal:NO]; }
- (void)setAmount:(float)a { _amount = MIN(MAX(a, 0.1f), 1); [self mark]; }
- (void)reveal:(BOOL)animated {
    if (self.scroll.frame.size.width > 1) [self.scroll scrollRectToVisible:CGRectInset(self.tiles[self.style].frame, -50, 0) animated:animated];
}
- (void)mark {
    for (NSInteger i = 0; i < (NSInteger)self.tiles.count; i++) {
        BOOL on = i == self.style;
        self.pics[i].layer.borderWidth = on ? 3 : 0;
        self.names[i].font = [UIFont systemFontOfSize:12 weight:on ? UIFontWeightSemibold : UIFontWeightRegular];
        self.names[i].textColor = on ? UIColor.labelColor : UIColor.secondaryLabelColor;
        self.tiles[i].selected = on;
    }
    self.slider.value = self.amount;
    self.slider.enabled = self.style > 0;
    self.amountLabel.text = self.style ? [NSString stringWithFormat:@"Độ đậm %d%%", (int)lroundf(self.amount * 100)] : @"Độ đậm";
}
- (void)tapped:(UIButton *)b {
    _style = b.tag;
    [self mark];
    [self reveal:YES];
    if (self.onChange) self.onChange();
}
- (void)slid {
    _amount = self.slider.value;
    self.amountLabel.text = [NSString stringWithFormat:@"Độ đậm %d%%", (int)lroundf(_amount * 100)];
    if (self.onChange) self.onChange();
}

// Chạy thử 20 kiểu trên bản thu nhỏ của ảnh.
- (void)setImage:(UIImage *)img {
    _image = img;
    NSInteger t = ++self.ticket;
    if (!img) { for (UIImageView *p in self.pics) p.image = nil; return; }
    CGFloat k = 220 / MAX(MIN(img.size.width, img.size.height), 1);
    CGSize s = CGSizeMake(MIN(660, MAX(1, round(img.size.width * k))), MIN(660, MAX(1, round(img.size.height * k))));
    dispatch_async(self.queue, ^{ @autoreleasepool {
        int w = (int)s.width, h = (int)s.height;
        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGBitmapInfo info = (CGBitmapInfo)kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big;
        NSMutableData *base = [NSMutableData dataWithLength:(NSUInteger)w * h * 4];
        CGContextRef c = CGBitmapContextCreate(base.mutableBytes, w, h, 8, w * 4, cs, info);
        if (c) { UIGraphicsPushContext(c); CGContextTranslateCTM(c, 0, h); CGContextScaleCTM(c, 1, -1); [img drawInRect:CGRectMake(0, 0, w, h)]; UIGraphicsPopContext(); CGContextRelease(c); }
        for (int i = 0; i <= HTPNStyleCount && t == self.ticket; i++) {
            NSMutableData *d = [base mutableCopy];
            HTPNApplyStyle(d.mutableBytes, w, h, w * 4, i, 1);
            CGContextRef o = CGBitmapContextCreate(d.mutableBytes, w, h, 8, w * 4, cs, info);
            CGImageRef g = o ? CGBitmapContextCreateImage(o) : NULL;
            UIImage *u = g ? [UIImage imageWithCGImage:g] : nil;
            CGImageRelease(g);
            if (o) CGContextRelease(o);
            dispatch_async(dispatch_get_main_queue(), ^{ if (t == self.ticket) self.pics[i].image = u; });
        }
        CGColorSpaceRelease(cs);
    } });
}
@end
