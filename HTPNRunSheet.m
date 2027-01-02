#import "HTPNRunSheet.h"
#import "HTPNPreview.h"
#import "HTPNStyleBar.h"

@interface HTPNRunSheet ()
@property (nonatomic) BOOL erase;
@property (nonatomic, strong) NSArray<HTPNSource *> *sources;
@property (nonatomic, copy) void (^start)(HTPNJob *);
@property (nonatomic, strong) UISegmentedControl *haze, *light, *color, *sharp, *size;
@property (nonatomic, strong) HTPNStyleBar *styles;
@property (nonatomic, strong) UILabel *note;
@end

static const NSInteger kSides[] = { 0, 2048, 1280 };

@implementation HTPNRunSheet
+ (void)show:(NSArray<HTPNSource *> *)sources erase:(BOOL)erase from:(UIViewController *)vc start:(void (^)(HTPNJob *))start {
    HTPNRunSheet *s = [HTPNRunSheet new];
    s.erase = erase;
    s.sources = sources;
    s.start = start;
    s.title = [NSString stringWithFormat:erase ? @"Xoá logo %lu ảnh" : @"Làm đẹp %lu ảnh", (unsigned long)sources.count];
    UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:s];
    n.sheetPresentationController.detents = @[ [UISheetPresentationControllerDetent largeDetent] ];
    [vc presentViewController:n animated:YES completion:nil];
}

- (NSString *)key:(NSString *)k { return [k stringByAppendingString:self.erase ? @"Erase" : @"Only"]; }
- (UILabel *)label:(NSString *)t small:(BOOL)small {
    UILabel *l = [UILabel new];
    l.text = t;
    l.numberOfLines = 0;
    l.font = [UIFont preferredFontForTextStyle:small ? UIFontTextStyleFootnote : UIFontTextStyleHeadline];
    if (small) l.textColor = UIColor.secondaryLabelColor;
    return l;
}
- (UISegmentedControl *)choices:(NSArray *)items key:(NSString *)key fallback:(NSInteger)f {
    UISegmentedControl *c = [[UISegmentedControl alloc] initWithItems:items];
    NSNumber *v = [NSUserDefaults.standardUserDefaults objectForKey:[self key:key]];
    c.selectedSegmentIndex = MIN(MAX(v ? v.integerValue : f, 0), (NSInteger)items.count - 1);
    [c addTarget:self action:@selector(changed) forControlEvents:UIControlEventValueChanged];
    return c;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Huỷ" style:UIBarButtonItemStylePlain target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Chạy" style:UIBarButtonItemStyleDone target:self action:@selector(go)];
    self.styles = [HTPNStyleBar new];
    self.styles.style = [NSUserDefaults.standardUserDefaults integerForKey:[self key:@"style"]];
    NSNumber *am = [NSUserDefaults.standardUserDefaults objectForKey:[self key:@"amount"]];
    if (am) self.styles.amount = am.floatValue;
    __weak typeof(self) ws = self;
    self.styles.onChange = ^{ [ws changed]; };
    [self.sources.firstObject preview:^(UIImage *img) { if (img && !ws.styles.image) ws.styles.image = img; }];
    self.haze = [self choices:HTPNPreview.lightNames key:@"haze" fallback:0];
    self.light = [self choices:HTPNPreview.lightNames key:@"light" fallback:0];
    self.color = [self choices:HTPNPreview.colorNames key:@"color" fallback:0];
    self.sharp = [self choices:@[ @"Không", @"Giữ cỡ", @"x2", @"x3", @"x4", @"x5" ] key:@"sharp" fallback:0];
    self.size = [self choices:@[ @"Gốc", @"FB, Zalo 2048", @"Nhẹ 1280" ] key:@"size" fallback:0];
    self.note = [self label:@"" small:YES];
    UIButton *look = [UIButton buttonWithType:UIButtonTypeSystem];
    [look setTitle:@"Xem trước trên ảnh ›" forState:UIControlStateNormal];
    look.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    look.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    [look addTarget:self action:@selector(preview) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:@[ [self label:@"Kiểu màu" small:NO], self.styles, look, [self label:@"Khử mờ (sương, chói)" small:NO], self.haze, [self label:@"Làm sáng" small:NO], self.light, [self label:@"Khử ám đèn" small:NO], self.color, [self label:@"Làm nét bằng AI" small:NO], self.sharp, [self label:@"Cỡ ảnh lưu ra (cạnh dài, px)" small:NO], self.size, self.note ]];
    s.axis = UILayoutConstraintAxisVertical;
    s.spacing = 10;
    for (UIView *v in @[ look, self.haze, self.light, self.color, self.sharp ]) [s setCustomSpacing:20 afterView:v];
    [s setCustomSpacing:18 afterView:self.size];
    s.translatesAutoresizingMaskIntoConstraints = NO;
    UIScrollView *sc = [UIScrollView new]; // máy màn nhỏ vẫn cuộn xuống được
    sc.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:sc];
    [sc addSubview:s];
    UILayoutGuide *g = self.view.safeAreaLayoutGuide, *c = sc.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[ [sc.topAnchor constraintEqualToAnchor:g.topAnchor], [sc.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [sc.leadingAnchor constraintEqualToAnchor:g.leadingAnchor], [sc.trailingAnchor constraintEqualToAnchor:g.trailingAnchor],
        [s.topAnchor constraintEqualToAnchor:c.topAnchor constant:16], [s.bottomAnchor constraintEqualToAnchor:c.bottomAnchor constant:-24],
        [s.leadingAnchor constraintEqualToAnchor:c.leadingAnchor constant:20], [s.trailingAnchor constraintEqualToAnchor:c.trailingAnchor constant:-20],
        [s.widthAnchor constraintEqualToAnchor:sc.frameLayoutGuide.widthAnchor constant:-40] ]];
    [self changed];
}

- (void)preview {
    HTPNPreview *p = [HTPNPreview new];
    p.sources = self.sources;
    p.haze = self.haze.selectedSegmentIndex;
    p.light = self.light.selectedSegmentIndex;
    p.color = self.color.selectedSegmentIndex;
    p.style = self.styles.style;
    p.amount = self.styles.amount;
    __weak typeof(self) ws = self;
    p.onChange = ^(HTPNPreview *q) {
        ws.haze.selectedSegmentIndex = q.haze; ws.light.selectedSegmentIndex = q.light; ws.color.selectedSegmentIndex = q.color;
        ws.styles.style = q.style; ws.styles.amount = q.amount;
        [ws changed];
    };
    p.onRun = ^{ if (ws.navigationItem.rightBarButtonItem.enabled) [ws go]; else [ws.navigationController popViewControllerAnimated:YES]; };
    [self.navigationController pushViewController:p animated:YES];
}

- (void)changed {
    NSInteger f = self.sharp.selectedSegmentIndex, z = self.size.selectedSegmentIndex;
    BOOL tone = self.haze.selectedSegmentIndex > 0 || self.light.selectedSegmentIndex > 0 || self.color.selectedSegmentIndex > 0 || self.styles.style > 0;
    self.navigationItem.rightBarButtonItem.enabled = self.erase || tone || f > 0 || z > 0;
    NSString *t = @"Ảnh gốc luôn được giữ nguyên.";
    if (!self.navigationItem.rightBarButtonItem.enabled) t = @"Chọn ít nhất một mục để chạy.";
    else if (f >= 2 && z > 0) t = @"Đang chọn cả phóng to lẫn thu nhỏ: ảnh ra không vượt quá cỡ bên dưới.";
    else if (f >= 4) t = @"x4, x5 hợp với ảnh nhỏ, mờ. File ra rất nặng và chạy lâu; ảnh chụp 12MP trở lên sẽ tự hạ mức phóng.";
    else if (f >= 2) t = @"Ảnh to ra và nét hơn, file nặng hơn. Hợp với ảnh tải từ Zalo, Facebook.";
    else if (z > 0) t = @"Chỉ thu nhỏ ảnh lớn hơn cỡ này, không phóng to ảnh nhỏ.";
    self.note.text = t;
}
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)go {
    NSInteger f = self.sharp.selectedSegmentIndex, z = self.size.selectedSegmentIndex;
    [NSUserDefaults.standardUserDefaults setInteger:f forKey:[self key:@"sharp"]];
    [NSUserDefaults.standardUserDefaults setInteger:z forKey:[self key:@"size"]];
    [NSUserDefaults.standardUserDefaults setInteger:self.haze.selectedSegmentIndex forKey:[self key:@"haze"]];
    [NSUserDefaults.standardUserDefaults setInteger:self.light.selectedSegmentIndex forKey:[self key:@"light"]];
    [NSUserDefaults.standardUserDefaults setInteger:self.color.selectedSegmentIndex forKey:[self key:@"color"]];
    [NSUserDefaults.standardUserDefaults setInteger:self.styles.style forKey:[self key:@"style"]];
    [NSUserDefaults.standardUserDefaults setFloat:self.styles.amount forKey:[self key:@"amount"]];
    HTPNJob *j = [HTPNJob new];
    j.style = self.styles.style; j.amount = self.styles.amount;
    j.sources = self.sources;
    j.haze = self.haze.selectedSegmentIndex;
    j.light = self.light.selectedSegmentIndex; j.color = self.color.selectedSegmentIndex;
    j.sharpen = f; j.maxSide = kSides[z];
    void (^start)(HTPNJob *) = self.start;
    [self dismissViewControllerAnimated:YES completion:^{ start(j); }];
}
@end
