#import "HTPNRunSheet.h"

@interface HTPNRunSheet ()
@property (nonatomic) BOOL erase;
@property (nonatomic, copy) void (^start)(NSInteger, NSInteger);
@property (nonatomic, strong) UISegmentedControl *sharp, *size;
@property (nonatomic, strong) UILabel *note;
@end

static const NSInteger kSides[] = { 0, 2048, 1280 };

@implementation HTPNRunSheet
+ (void)show:(NSUInteger)count erase:(BOOL)erase from:(UIViewController *)vc start:(void (^)(NSInteger, NSInteger))start {
    HTPNRunSheet *s = [HTPNRunSheet new];
    s.erase = erase;
    s.start = start;
    s.title = [NSString stringWithFormat:erase ? @"Xoá logo %lu ảnh" : @"Xử lý %lu ảnh", (unsigned long)count];
    UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:s];
    n.sheetPresentationController.detents = @[ [UISheetPresentationControllerDetent mediumDetent] ];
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
    self.sharp = [self choices:@[ @"Không", @"Giữ cỡ", @"x2", @"x3", @"x4", @"x5" ] key:@"sharp" fallback:self.erase ? 0 : 2];
    self.size = [self choices:@[ @"Gốc", @"FB, Zalo 2048", @"Nhẹ 1280" ] key:@"size" fallback:0];
    self.note = [self label:@"" small:YES];
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:@[ [self label:@"Làm nét bằng AI" small:NO], self.sharp, [self label:@"Cỡ ảnh lưu ra (cạnh dài, px)" small:NO], self.size, self.note ]];
    s.axis = UILayoutConstraintAxisVertical;
    s.spacing = 10;
    [s setCustomSpacing:26 afterView:self.sharp];
    [s setCustomSpacing:18 afterView:self.size];
    s.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:s];
    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[ [s.topAnchor constraintEqualToAnchor:g.topAnchor constant:22],
        [s.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:20], [s.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-20] ]];
    [self changed];
}

- (void)changed {
    NSInteger f = self.sharp.selectedSegmentIndex, z = self.size.selectedSegmentIndex;
    self.navigationItem.rightBarButtonItem.enabled = self.erase || f > 0 || z > 0;
    NSString *t = @"Ảnh gốc luôn được giữ nguyên.";
    if (f == 0 && z == 0 && !self.erase) t = @"Chọn làm nét hoặc đổi cỡ để chạy.";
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
    void (^start)(NSInteger, NSInteger) = self.start;
    [self dismissViewControllerAnimated:YES completion:^{ start(f, kSides[z]); }];
}
@end
