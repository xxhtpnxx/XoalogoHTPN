#import "HTPNPicker.h"
#import "HTPNEditor.h"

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

@interface HTPNPicker () <UICollectionViewDataSource, UICollectionViewDelegate>
@property (nonatomic, strong) PHFetchResult<PHAsset *> *assets;
@property (nonatomic, strong) UICollectionView *grid;
@property (nonatomic, strong) UIButton *deniedButton;
@property (nonatomic) BOOL needsReload;
@end

@implementation HTPNPicker
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Bỏ chọn" style:UIBarButtonItemStylePlain target:self action:@selector(clear)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Tiếp" style:UIBarButtonItemStyleDone target:self action:@selector(next)];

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
    [self.view addSubview:self.grid];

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
            if (ok) [self reload];
        });
    }];
}

- (void)reload {
    PHFetchOptions *o = [PHFetchOptions new];
    o.predicate = [NSPredicate predicateWithFormat:@"mediaType == %d", (int)PHAssetMediaTypeImage];
    PHAssetCollection *recent = [PHAssetCollection fetchAssetCollectionsWithType:PHAssetCollectionTypeSmartAlbum subtype:PHAssetCollectionSubtypeSmartAlbumUserLibrary options:nil].firstObject;
    self.assets = recent ? [PHAsset fetchAssetsInAssetCollection:recent options:o] : [PHAsset fetchAssetsWithOptions:o];
    [self.grid reloadData];
    [self refresh];
}

- (void)openSettings {
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:UIApplicationOpenSettingsURLString] options:@{} completionHandler:nil];
}

// Ảnh mới nhất lên đầu.
- (PHAsset *)assetAt:(NSInteger)item { return self.assets[self.assets.count - 1 - (NSUInteger)item]; }

- (void)refresh {
    NSUInteger n = self.grid.indexPathsForSelectedItems.count;
    self.title = n ? [NSString stringWithFormat:@"Đã chọn %lu", (unsigned long)n] : @"Chọn ảnh";
    self.navigationItem.rightBarButtonItem.enabled = n > 0;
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

- (void)next {
    NSMutableArray<PHAsset *> *picked = [NSMutableArray array];
    for (NSIndexPath *ip in [self.grid.indexPathsForSelectedItems sortedArrayUsingSelector:@selector(compare:)])
        [picked addObject:[self assetAt:ip.item]];
    if (!picked.count) return;
    self.needsReload = YES;
    [self.navigationController pushViewController:[[HTPNEditor alloc] initWithAssets:picked] animated:YES];
}
@end
