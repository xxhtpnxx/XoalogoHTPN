#import "HTPNDateRange.h"

@interface HTPNDateRange ()
@property (nonatomic, strong) UIDatePicker *a;
@property (nonatomic, strong) UIDatePicker *b;
@end

@implementation HTPNDateRange
- (UIDatePicker *)picker:(NSDate *)d {
    UIDatePicker *p = [UIDatePicker new];
    p.datePickerMode = UIDatePickerModeDate;
    p.preferredDatePickerStyle = UIDatePickerStyleCompact;
    p.locale = [NSLocale localeWithLocaleIdentifier:@"vi_VN"];
    p.maximumDate = NSDate.date;
    p.date = d ?: NSDate.date;
    return p;
}
- (UIStackView *)row:(NSString *)title picker:(UIDatePicker *)p {
    UILabel *l = [UILabel new];
    l.text = title;
    l.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:@[ l, p ]];
    s.distribution = UIStackViewDistributionEqualSpacing;
    s.alignment = UIStackViewAlignmentCenter;
    return s;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Chọn khoảng ngày";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Huỷ" style:UIBarButtonItemStylePlain target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Lọc" style:UIBarButtonItemStyleDone target:self action:@selector(apply)];
    self.a = [self picker:self.from];
    self.b = [self picker:self.to];
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:@[ [self row:@"Từ ngày" picker:self.a], [self row:@"Đến hết ngày" picker:self.b] ]];
    s.axis = UILayoutConstraintAxisVertical;
    s.spacing = 20;
    s.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:s];
    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[ [s.topAnchor constraintEqualToAnchor:g.topAnchor constant:28],
        [s.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:24], [s.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-24] ]];
}
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)apply {
    NSDate *x = [self.a.date earlierDate:self.b.date], *y = [self.a.date laterDate:self.b.date]; // chọn ngược vẫn hiểu
    void (^done)(NSDate *, NSDate *) = self.onApply;
    [self dismissViewControllerAnimated:YES completion:^{ if (done) done(x, y); }];
}
@end
