#import "HTPNSource.h"
#import <ImageIO/ImageIO.h>

@implementation HTPNSource
+ (instancetype)asset:(PHAsset *)a { HTPNSource *s = [self new]; s->_asset = a; return s; }
+ (instancetype)file:(NSString *)name { HTPNSource *s = [self new]; s->_file = [name copy]; return s; }
+ (NSArray<HTPNSource *> *)assets:(NSArray<PHAsset *> *)list {
    NSMutableArray *r = [NSMutableArray array];
    for (PHAsset *a in list) [r addObject:[self asset:a]];
    return r;
}
- (NSURL *)url { return [HTPNInbox.folder URLByAppendingPathComponent:self.file]; }

- (CGSize)pixelSize {
    if (self.asset) return CGSizeMake(MAX(self.asset.pixelWidth, 1), MAX(self.asset.pixelHeight, 1));
    CGImageSourceRef s = CGImageSourceCreateWithURL((__bridge CFURLRef)self.url, NULL);
    NSDictionary *p = s ? CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(s, 0, NULL)) : nil;
    if (s) CFRelease(s);
    CGFloat w = MAX([p[(__bridge id)kCGImagePropertyPixelWidth] doubleValue], 1), h = MAX([p[(__bridge id)kCGImagePropertyPixelHeight] doubleValue], 1);
    return [p[(__bridge id)kCGImagePropertyOrientation] intValue] >= 5 ? CGSizeMake(h, w) : CGSizeMake(w, h);
}

- (void)preview:(void (^)(UIImage *))done {
    if (self.asset) {
        PHImageRequestOptions *o = [PHImageRequestOptions new];
        o.networkAccessAllowed = YES;
        o.deliveryMode = PHImageRequestOptionsDeliveryModeHighQualityFormat;
        o.resizeMode = PHImageRequestOptionsResizeModeFast;
        [PHImageManager.defaultManager requestImageForAsset:self.asset targetSize:CGSizeMake(2400, 2400) contentMode:PHImageContentModeAspectFit options:o resultHandler:^(UIImage *img, NSDictionary *info) { done(img); }];
        return;
    }
    NSURL *u = self.url;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CGImageSourceRef s = CGImageSourceCreateWithURL((__bridge CFURLRef)u, NULL);
        NSDictionary *o = @{ (__bridge id)kCGImageSourceCreateThumbnailFromImageAlways: @YES, (__bridge id)kCGImageSourceCreateThumbnailWithTransform: @YES, (__bridge id)kCGImageSourceThumbnailMaxPixelSize: @2400 };
        CGImageRef c = s ? CGImageSourceCreateThumbnailAtIndex(s, 0, (__bridge CFDictionaryRef)o) : NULL;
        if (s) CFRelease(s);
        UIImage *img = c ? [UIImage imageWithCGImage:c] : nil;
        CGImageRelease(c);
        dispatch_async(dispatch_get_main_queue(), ^{ done(img); });
    });
}

- (NSData *)data {
    if (!self.asset) return [NSData dataWithContentsOfURL:self.url];
    PHImageRequestOptions *o = [PHImageRequestOptions new];
    o.synchronous = YES;
    o.networkAccessAllowed = YES;
    o.version = PHImageRequestOptionsVersionCurrent;
    __block NSData *data = nil;
    [PHImageManager.defaultManager requestImageDataAndOrientationForAsset:self.asset options:o resultHandler:^(NSData *d, NSString *uti, CGImagePropertyOrientation ori, NSDictionary *info) { data = d; }];
    return data;
}
@end

@implementation HTPNInbox
+ (NSURL *)folder {
    NSURL *u = [[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:@"Inbox"];
    [NSFileManager.defaultManager createDirectoryAtURL:u withIntermediateDirectories:YES attributes:nil error:nil];
    return u;
}

+ (void)take:(NSString *)path {
    NSString *ext = path.pathExtension.length ? path.pathExtension : @"jpg";
    // Tên có thời gian ở đầu để giữ đúng thứ tự nhận.
    NSString *name = [NSString stringWithFormat:@"%013.0f-%@.%@", NSDate.date.timeIntervalSince1970 * 1000, [NSUUID.UUID.UUIDString substringToIndex:8], ext];
    NSString *base = path.lastPathComponent.stringByDeletingPathExtension;
    if ([base hasPrefix:@"cp~"])   // ảnh từ CopyHTPN: giữ mã tin + số ảnh để sửa xong gửi trả về đúng tin
        name = [NSString stringWithFormat:@"%013.0f-%@-%@.%@", NSDate.date.timeIntervalSince1970 * 1000, [NSUUID.UUID.UUIDString substringToIndex:8], base, ext];
    NSURL *to = [self.folder URLByAppendingPathComponent:name];
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm moveItemAtPath:path toPath:to.path error:nil]) [fm copyItemAtPath:path toPath:to.path error:nil];
    usleep(1500);
}

+ (void)collect {
    // Phần Chia sẻ chạy trong vùng riêng của nó, app đọc thẳng từ đó.
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray<NSString *> *boxes = [NSMutableArray arrayWithObject:@"/var/mobile/Library/XoalogoInbox"];
    NSString *root = @"/var/mobile/Containers/Data/PluginKitPlugin";
    for (NSString *d in [fm contentsOfDirectoryAtPath:root error:nil])
        for (NSString *sub in @[ @"Library/XoalogoInbox", @"tmp/XoalogoInbox" ]) [boxes addObject:[NSString pathWithComponents:@[ root, d, sub ]]];
    for (NSString *box in boxes) for (NSString *batch in [[fm contentsOfDirectoryAtPath:box error:nil] sortedArrayUsingSelector:@selector(compare:)]) {
        if ([batch hasPrefix:@"tmp-"]) continue; // đang chép dở
        NSString *dir = [box stringByAppendingPathComponent:batch];
        for (NSString *f in [[fm contentsOfDirectoryAtPath:dir error:nil] sortedArrayUsingSelector:@selector(compare:)]) [self take:[dir stringByAppendingPathComponent:f]];
        [fm removeItemAtPath:dir error:nil];
    }
}

+ (void)importURL:(NSURL *)url {
    BOOL s = [url startAccessingSecurityScopedResource];
    [self take:url.path];
    if (s) [url stopAccessingSecurityScopedResource];
}

+ (NSArray<NSString *> *)finished { return [NSUserDefaults.standardUserDefaults stringArrayForKey:@"inboxDone"] ?: @[]; }

+ (NSArray<NSString *> *)names {
    NSMutableArray *r = [([NSFileManager.defaultManager contentsOfDirectoryAtPath:self.folder.path error:nil] ?: @[]) mutableCopy];
    [r removeObjectsInArray:self.finished];
    return [r sortedArrayUsingSelector:@selector(compare:)];
}

// Màn tô có thể vẫn đang mở các ảnh này nên chưa xoá file ngay.
+ (void)finish:(NSArray<HTPNSource *> *)list {
    NSMutableArray *r = [self.finished mutableCopy];
    for (HTPNSource *s in list) if (s.file) [r addObject:s.file];
    [NSUserDefaults.standardUserDefaults setObject:r forKey:@"inboxDone"];
}

+ (void)purgeFinished {
    for (NSString *n in self.finished) [NSFileManager.defaultManager removeItemAtURL:[self.folder URLByAppendingPathComponent:n] error:nil];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"inboxDone"];
}

+ (void)remove:(NSArray<HTPNSource *> *)list {
    for (HTPNSource *s in list) if (s.file) [NSFileManager.defaultManager removeItemAtURL:[self.folder URLByAppendingPathComponent:s.file] error:nil];
}
@end
