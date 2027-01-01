#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
// Một ảnh cần xử lý: nằm trong thư viện, hoặc là file nhận từ app khác qua nút Chia sẻ.
@interface HTPNSource : NSObject
@property (nonatomic, readonly) PHAsset *asset;
@property (nonatomic, readonly) NSString *file; // tên file trong hộp nhận
+ (instancetype)asset:(PHAsset *)a;
+ (instancetype)file:(NSString *)name;
+ (NSArray<HTPNSource *> *)assets:(NSArray<PHAsset *> *)list;
- (CGSize)pixelSize;
- (void)preview:(void (^)(UIImage *img))done; // gọi lại ở luồng chính
- (NSData *)data;                             // chờ đồng bộ, không gọi ở luồng chính
@end

@interface HTPNInbox : NSObject
+ (NSURL *)folder;
+ (void)collect;                        // gom ảnh mà phần Chia sẻ vừa nhận về hộp của app
+ (void)importURL:(NSURL *)url;         // app khác mở thẳng file
+ (NSArray<NSString *> *)names;         // mọi file đang nằm trong hộp
+ (void)finish:(NSArray<HTPNSource *> *)list; // đã xử lý xong: không hỏi lại nữa, xoá file ở lần mở app sau
+ (void)purgeFinished;
+ (void)remove:(NSArray<HTPNSource *> *)list;
@end
