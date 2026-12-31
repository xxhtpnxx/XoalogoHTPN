#import "HTPNPicker.h"
#import "HTPNEditor.h"
#import "HTPNBatch.h"
#import "HTPNDateRange.h"

typedef NS_ENUM(NSInteger, HTPNFilter) { HTPNFilterAll, HTPNFilterToday, HTPNFilterYesterday, HTPNFilterWeek, HTPNFilterMonth, HTPNFilterRange };

@interface HTPNCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *photo;
@property (nonatomic, strong) UIImageView *check;
@property (nonatomic, copy) NSString *assetID;
@end
@implementation HTPNCell
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        _photo = [[UIImageView alloc] initWithFrame:self.contentView.bounds];
        _photo.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _photo.contentMode = UIViewContentModeScaleAspectFill;
        _photo.clipsToBounds = YES;
        [self.contentView addSubview:_photo];
        _check = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.circle.fill"]];
        _check.frame = CGRectMake(f.size.width - 30, f.size.height - 30, 26, 26);
        _check.tintColor = UIColor.systemBlueColor;
        _check.backgroundColor = UIColor.whiteColor;
        _check.layer.cornerRadius = 13;
        _check.hidden = YES;
        [self.contentView addSubview:_check];
    }
    return self;
}
- (void)setSelected:(BOOL)s {
    [super setSelected:s];
    self.check.hidden = !s;
    self.photo.alpha = s ? 0.6 : 1;
}
@end

@interface HTPNPicker () <UICollectionViewDataSource, UICollectionViewDelegate, PHPhotoLibraryChangeObserver>
@property (nonatomic, strong) PHFetchResult<PHAsset *> *assets;
@property (nonatomic, strong) UICollectionView *grid;
@property (nonatomic, strong) UIButton *deniedButton;
@property (nonatomic) BOOL needsReload;
@property (nonatomic) BOOL observing;
@property (nonatomic) HTPNFilter filter;
@property (nonatomic, strong) NSDate *rangeFrom;
@property (nonatomic, strong) NSDate *rangeTo;
@property (nonatomic, strong) UIScrollView *bar;
@property (nonatomic, strong) UIStackView *chips;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIBarButtonItem *eraseItem;
@property (nonatomic, strong) UIBarButtonItem *sharpItem;
@end

@implementation HTPNPicker
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Bỏ chọn" style:UIBarButtonItemStylePlain target:self action:@selector(clear)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Chọn hết" style:UIBarButtonItemStylePlain target:self action:@selector(selectAllShown)];
    self.eraseItem = [[UIBarButtonItem alloc] initWithTitle:@"Xoá logo" style:UIBarButtonItemStyleDone target:self action:@selector(next)];
    self.sharpItem = [[UIBarButtonItem alloc] initWithTitle:@"Làm nét AI" style:UIBarButtonItemStyleDone target:self action:@selector(sharpen)];
    UIBarButtonItem *(^gap)(void) = ^{ return [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil]; };
    self.toolbarItems = @[ gap(), self.eraseItem, gap(), self.sharpItem, gap() ];
    self.navigationController.toolbarHidden = NO;

    CGFloat side = floor((MIN(self.view.bounds.size.width, self.view.bounds.size.height) - 4) / 3);
    UICollectionViewFlowLayout *l = [UICollectionViewFlowLayout new];
    l.itemSize = CGSizeMake(side, side);
    l.minimumInteritemSpacing = 2;
    l.minimumLineSpacing = 2;
    self.grid = [[UICollectionView alloc] initWithFrame:self.view.bounds collectionViewLayout:l];
    self.grid.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.grid.backgroundColor = UIColor.systemBackgroundColor;
    self.grid.dataSource = self;
    self.grid.delegate = self;
    self.grid.allowsMultipleSelection = YES;
    [self.grid registerClass:[HTPNCell class] forCellWithReuseIdentifier:@"c"];
    self.grid.alwaysBounceVertical = YES;
    [self.view addSubview:self.grid];

    self.emptyLabel = [UILabel new];
    self.emptyLabel.text = @"Không có ảnh trong khoảng ngày này";
    self.emptyLabel.textColor = UIColor.secondaryLabelColor;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.hidden = YES;
    self.grid.backgroundView = self.emptyLabel;

    self.bar = [UIScrollView new];
    self.bar.showsHorizontalScrollIndicator = NO;
    self.bar.contentInset = UIEdgeInsetsMake(0, 12, 0, 12);
    self.bar.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.chips = [UIStackView new];
    self.chips.spacing = 8;
    for (NSInteger i = HTPNFilterAll; i <= HTPNFilterRange; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.tag = i;
        [b addTarget:self action:@selector(chipTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.chips addArrangedSubview:b];
    }
    [self.bar addSubview:self.chips];
    [self.view addSubview:self.bar];
    [self styleChips];

    self.deniedButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.deniedButton.frame = self.view.bounds;
    self.deniedButton.autoresizingMask = self.grid.autoresizingMask;
    self.deniedButton.titleLabel.numberOfLines = 0;
    self.deniedButton.titleLabel.textAlignment = NSTextAlignmentCenter;
    [self.deniedButton setTitle:@"Chưa có quyền xem ảnh.\nChạm để mở Cài đặt và cho phép." forState:UIControlStateNormal];
    [self.deniedButton addTarget:self action:@selector(openSettings) forControlEvents:UIControlEventTouchUpInside];
    self.deniedButton.hidden = YES;
    [self.view addSubview:self.deniedButton];

    [self refresh];
    self.needsReload = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(becameActive) name:UIApplicationDidBecomeActiveNotification object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.needsReload) [self askAndReload]; // lần đầu, hoặc vừa quay lại từ màn sửa
    self.needsReload = NO;
}

// Có thể vừa chụp hoặc lưu ảnh mới ở app khác. Đang chọn dở thì không tải lại để khỏi mất lựa chọn.
- (void)becameActive {
    if (self.navigationController.topViewController == self && !self.grid.indexPathsForSelectedItems.count) [self askAndReload];
}

- (void)askAndReload {
    [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelReadWrite handler:^(PHAuthorizationStatus st) {
        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL ok = st == PHAuthorizationStatusAuthorized || st == PHAuthorizationStatusLimited;
            self.deniedButton.hidden = ok;
            if (!ok) return;
            if (!self.observing) { self.observing = YES; [PHPhotoLibrary.sharedPhotoLibrary registerChangeObserver:self]; }
            [self reload];
        });
    }];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect v = self.view.bounds;
    CGFloat top = self.view.safeAreaInsets.top;
    self.bar.frame = CGRectMake(0, top, v.size.width, 50);
    CGSize c = [self.chips systemLayoutSizeFittingSize:UILayoutFittingCompressedSize];
    self.chips.frame = CGRectMake(0, 8, c.width, 34);
    self.bar.contentSize = CGSizeMake(c.width, 50);
    self.grid.frame = CGRectMake(0, top + 50, v.size.width, v.size.height - top - 50);
}

- (void)styleChips {
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateFormat = @"dd/MM";
    NSString *range = @"Chọn ngày…";
    if (self.filter == HTPNFilterRange) {
        NSString *x = [f stringFromDate:self.rangeFrom], *y = [f stringFromDate:self.rangeTo];
        range = [x isEqualToString:y] ? x : [NSString stringWithFormat:@"%@ – %@", x, y];
    }
    NSArray<NSString *> *names = @[ @"Tất cả", @"Hôm nay", @"Hôm qua", @"7 ngày", @"30 ngày", range ];
    for (UIButton *b in self.chips.arrangedSubviews) {
        UIButtonConfiguration *c = b.tag == self.filter ? [UIButtonConfiguration filledButtonConfiguration] : [UIButtonConfiguration grayButtonConfiguration];
        c.title = names[b.tag];
        c.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
        c.buttonSize = UIButtonConfigurationSizeSmall;
        if (b.tag == HTPNFilterRange) { c.image = [UIImage systemImageNamed:@"calendar"]; c.imagePadding = 4; }
        b.configuration = c;
    }
    [self.view setNeedsLayout];
}

- (void)boundsFrom:(NSDate **)from to:(NSDate **)to {
    NSCalendar *cal = NSCalendar.currentCalendar;
    NSDate *today = [cal startOfDayForDate:NSDate.date];
    NSDate *(^day)(NSDate *, NSInteger) = ^(NSDate *d, NSInteger n) { return [cal dateByAddingUnit:NSCalendarUnitDay value:n toDate:d options:0]; };
    NSDate *a = nil, *b = day(today, 1);
    switch (self.filter) {
        case HTPNFilterAll: break;
        case HTPNFilterToday: a = today; break;
        case HTPNFilterYesterday: a = day(today, -1); b = today; break;
        case HTPNFilterWeek: a = day(today, -6); break;
        case HTPNFilterMonth: a = day(today, -29); break;
        case HTPNFilterRange: a = [cal startOfDayForDate:self.rangeFrom]; b = day([cal startOfDayForDate:self.rangeTo], 1); break;
    }
    *from = a; *to = b;
}

- (void)chipTapped:(UIButton *)b {
    if (b.tag != HTPNFilterRange) { [self apply:(HTPNFilter)b.tag]; return; }
    HTPNDateRange *r = [HTPNDateRange new];
    r.from = self.rangeFrom; r.to = self.rangeTo;
    __weak typeof(self) ws = self;
    r.onApply = ^(NSDate *x, NSDate *y) { ws.rangeFrom = x; ws.rangeTo = y; [ws apply:HTPNFilterRange]; };
    UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:r];
    n.sheetPresentationController.detents = @[ [UISheetPresentationControllerDetent mediumDetent] ];
    [self presentViewController:n animated:YES completion:nil];
}

- (void)apply:(HTPNFilter)f {
    self.filter = f;
    [self styleChips];
    [self.view layoutIfNeeded];
    [self.bar scrollRectToVisible:CGRectInset(self.chips.arrangedSubviews[f].frame, -12, 0) animated:YES]; // nút đang chọn không bị khuất
    if (!self.deniedButton.hidden) return; // chưa có quyền xem ảnh
    [self reload];
    [self.grid setContentOffset:CGPointMake(0, -self.grid.adjustedContentInset.top) animated:NO];
}

- (void)selectAllShown {
    for (NSInteger i = 0; i < (NSInteger)self.assets.count; i++)
        [self.grid selectItemAtIndexPath:[NSIndexPath indexPathForItem:i inSection:0] animated:NO scrollPosition:UICollectionViewScrollPositionNone];
    [self refresh];
}

- (void)reload {
    PHFetchOptions *o = [PHFetchOptions new];
    NSDate *from = nil, *to = nil; // lấy ảnh có from <= ngày chụp < to
    [self boundsFrom:&from to:&to];
    o.predicate = from ? [NSPredicate predicateWithFormat:@"mediaType == %d AND creationDate >= %@ AND creationDate < %@", (int)PHAssetMediaTypeImage, from, to]
                       : [NSPredicate predicateWithFormat:@"mediaType == %d", (int)PHAssetMediaTypeImage];
    PHAssetCollection *recent = [PHAssetCollection fetchAssetCollectionsWithType:PHAssetCollectionTypeSmartAlbum subtype:PHAssetCollectionSubtypeSmartAlbumUserLibrary options:nil].firstObject;
    self.assets = recent ? [PHAsset fetchAssetsInAssetCollection:recent options:o] : [PHAsset fetchAssetsWithOptions:o];
    [self.grid reloadData];
    [self refresh];
}

- (void)photoLibraryDidChange:(PHChange *)change {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.assets && [change changeDetailsForFetchResult:self.assets] && !self.grid.indexPathsForSelectedItems.count) [self reload];
    });
}

- (void)openSettings {
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:UIApplicationOpenSettingsURLString] options:@{} completionHandler:nil];
}

// Ảnh mới nhất lên đầu.
- (PHAsset *)assetAt:(NSInteger)item { return self.assets[self.assets.count - 1 - (NSUInteger)item]; }

- (void)refresh {
    NSUInteger n = self.grid.indexPathsForSelectedItems.count;
    self.title = n ? [NSString stringWithFormat:@"Đã chọn %lu", (unsigned long)n] : (self.filter != HTPNFilterAll && self.assets ? [NSString stringWithFormat:@"%lu ảnh", (unsigned long)self.assets.count] : @"Chọn ảnh");
    self.eraseItem.enabled = self.sharpItem.enabled = n > 0;
    // Chỉ cho chọn hết khi đang lọc, tránh lỡ tay chọn cả thư viện.
    self.navigationItem.rightBarButtonItem.enabled = self.filter != HTPNFilterAll && n < self.assets.count;
    self.emptyLabel.hidden = !self.assets || self.assets.count > 0;
    self.navigationItem.leftBarButtonItem.enabled = n > 0;
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return (NSInteger)self.assets.count; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    HTPNCell *c = [cv dequeueReusableCellWithReuseIdentifier:@"c" forIndexPath:ip];
    PHAsset *a = [self assetAt:ip.item];
    NSString *key = a.localIdentifier;
    c.assetID = key;
    c.photo.image = nil;
    PHImageRequestOptions *o = [PHImageRequestOptions new];
    o.networkAccessAllowed = YES;
    o.resizeMode = PHImageRequestOptionsResizeModeFast;
    [PHImageManager.defaultManager requestImageForAsset:a targetSize:CGSizeMake(360, 360) contentMode:PHImageContentModeAspectFill options:o resultHandler:^(UIImage *img, NSDictionary *info) {
        if (img && [c.assetID isEqualToString:key]) c.photo.image = img;
    }];
    return c;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip { [self refresh]; }
- (void)collectionView:(UICollectionView *)cv didDeselectItemAtIndexPath:(NSIndexPath *)ip { [self refresh]; }
// Vuốt ngang để chọn liền nhiều ảnh.
- (BOOL)collectionView:(UICollectionView *)cv shouldBeginMultipleSelectionInteractionAtIndexPath:(NSIndexPath *)ip { return YES; }

- (void)clear {
    for (NSIndexPath *ip in self.grid.indexPathsForSelectedItems) [self.grid deselectItemAtIndexPath:ip animated:NO];
    [self refresh];
}

- (NSArray<PHAsset *> *)picked {
    NSMutableArray<PHAsset *> *list = [NSMutableArray array];
    for (NSIndexPath *ip in [self.grid.indexPathsForSelectedItems sortedArrayUsingSelector:@selector(compare:)])
        [list addObject:[self assetAt:ip.item]];
    return list;
}

- (void)next {
    NSArray<PHAsset *> *list = [self picked];
    if (!list.count) return;
    self.needsReload = YES;
    [self.navigationController pushViewController:[[HTPNEditor alloc] initWithAssets:list] animated:YES];
}

- (void)sharpen {
    NSArray<PHAsset *> *list = [self picked];
    if (!list.count) return;
    [self clear]; // bỏ chọn để lưới tự cập nhật khi có ảnh mới
    [HTPNBatch run:list strokes:nil useAI:NO sharpen:YES from:self];
}
@end
