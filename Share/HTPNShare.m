#import <UIKit/UIKit.h>
#import <objc/message.h>
// Nút XoalogoHTPN trong bảng Chia sẻ: chép ảnh vào hộp chờ rồi gọi app lên. Không giải nén ảnh vì phần này chỉ được dùng rất ít RAM.
@interface HTPNShare : UIViewController
@property (nonatomic, strong) UILabel *label;
@property (nonatomic, strong) UIButton *button;
@property (nonatomic, strong) NSMutableArray<NSItemProvider *> *queue;
@property (nonatomic, copy) NSString *box, *batch;
@property (nonatomic) NSUInteger total, got;
@end

@implementation HTPNShare
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.label = [UILabel new];
    self.label.numberOfLines = 0;
    self.label.textAlignment = NSTextAlignmentCenter;
    self.label.text = @"Đang nhận ảnh...";
    self.button = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.button setTitle:@"Đóng" forState:UIControlStateNormal];
    self.button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    [self.button addTarget:self action:@selector(done) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:@[ self.label, self.button ]];
    s.axis = UILayoutConstraintAxisVertical;
    s.spacing = 24;
    s.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:s];
    [NSLayoutConstraint activateConstraints:@[ [s.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [s.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:28], [s.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-28] ]];

    self.queue = [NSMutableArray array];
    for (NSExtensionItem *i in self.extensionContext.inputItems)
        for (NSItemProvider *p in i.attachments) if ([p hasItemConformingToTypeIdentifier:@"public.image"]) [self.queue addObject:p];
    self.total = self.queue.count;
    self.batch = [NSString stringWithFormat:@"%013.0f", NSDate.date.timeIntervalSince1970 * 1000];
    for (NSString *d in @[ [NSHomeDirectory() stringByAppendingPathComponent:@"Library"], NSTemporaryDirectory() ]) {
        NSString *b = [d stringByAppendingPathComponent:@"XoalogoInbox"];
        if ([NSFileManager.defaultManager createDirectoryAtPath:[self dir:b tmp:YES] withIntermediateDirectories:YES attributes:nil error:nil]) { self.box = b; break; }
    }
    if (!self.box) { self.label.text = @"Không có chỗ để lưu tạm ảnh."; return; }
    [self takeNext];
}

- (NSString *)dir:(NSString *)box tmp:(BOOL)t { return [box stringByAppendingPathComponent:t ? [@"tmp-" stringByAppendingString:self.batch] : self.batch]; }

- (void)takeNext {
    NSItemProvider *p = self.queue.firstObject;
    if (!p) { [self finish]; return; }
    [self.queue removeObjectAtIndex:0];
    NSUInteger n = self.total - self.queue.count;
    self.label.text = [NSString stringWithFormat:@"Đang nhận ảnh %lu/%lu...", (unsigned long)n, (unsigned long)self.total];
    NSString *dir = [self dir:self.box tmp:YES];
    void (^step)(BOOL) = ^(BOOL ok) { dispatch_async(dispatch_get_main_queue(), ^{ if (ok) self.got++; [self takeNext]; }); };
    NSString *(^path)(NSString *) = ^(NSString *ext) { return [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%04lu.%@", (unsigned long)n, ext.length ? ext : @"jpg"]]; };
    [p loadFileRepresentationForTypeIdentifier:@"public.image" completionHandler:^(NSURL *u, NSError *e) {
        if (u && [NSFileManager.defaultManager copyItemAtPath:u.path toPath:path(u.pathExtension) error:nil]) { step(YES); return; }
        // Có app chỉ đưa ảnh trực tiếp chứ không đưa file.
        [p loadItemForTypeIdentifier:@"public.image" options:nil completionHandler:^(id item, NSError *e2) {
            BOOL ok = NO;
            if ([item isKindOfClass:NSURL.class]) ok = [NSFileManager.defaultManager copyItemAtPath:[item path] toPath:path([item pathExtension]) error:nil];
            else if ([item isKindOfClass:NSData.class]) ok = [item writeToFile:path(@"jpg") atomically:YES];
            else if ([item isKindOfClass:UIImage.class]) ok = [UIImageJPEGRepresentation(item, 0.97) writeToFile:path(@"jpg") atomically:YES];
            step(ok);
        }];
    }];
}

- (void)finish {
    // Đổi tên khi đã chép xong hết, để app không đọc phải loạt đang chép dở.
    if (!self.got || ![NSFileManager.defaultManager moveItemAtPath:[self dir:self.box tmp:YES] toPath:[self dir:self.box tmp:NO] error:nil]) {
        [NSFileManager.defaultManager removeItemAtPath:[self dir:self.box tmp:YES] error:nil];
        self.label.text = @"Không nhận được ảnh nào.";
        return;
    }
    self.label.text = [NSString stringWithFormat:@"Đã nhận %lu ảnh.\nMở app XoalogoHTPN để làm tiếp.", (unsigned long)self.got];
    SEL open = NSSelectorFromString(@"openURL:options:completionHandler:");
    for (UIResponder *r = self; r; r = r.nextResponder) {
        if (![r isKindOfClass:NSClassFromString(@"UIApplication")] || ![r respondsToSelector:open]) continue;
        void (^after)(BOOL) = ^(BOOL ok) { if (ok) [self done]; };
        ((void (*)(id, SEL, NSURL *, NSDictionary *, void (^)(BOOL)))objc_msgSend)(r, open, [NSURL URLWithString:@"xoalogohtpn://nhan"], @{}, after);
        break;
    }
}
- (void)done { [self.extensionContext completeRequestReturningItems:@[] completionHandler:nil]; }
@end
