// TrinhChieu (TX.1 PR 3): lớp bọc máy chủ Metal của Syphon cho Swift.
//
// Mọi lời gọi vào Syphon nằm trong @try/@catch: Swift không bao giờ nhận ngoại lệ Objective-C. An toàn đa luồng
// như `SyphonMetalServer`.

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

NS_ASSUME_NONNULL_BEGIN

@interface TCSyphonPublisherShim : NSObject

/// Tạo và bật máy chủ tên `name` (app nhận thấy "Tên app – name"). Lỗi thì trả nil và ghi lý do vào `errorMessage`.
+ (nullable instancetype)publisherWithName:(NSString *)name
                                    device:(id<MTLDevice>)device
                              errorMessage:(NSString *_Nullable *_Nullable)errorMessage;

- (instancetype)init NS_UNAVAILABLE;

/// Có app đang nhận.
@property (readonly) BOOL hasClients;

/// Ghi lệnh chép `texture` (BGRA, không lật) vào `commandBuffer`; Syphon báo app nhận khi lệnh xong. Bên gọi tự
/// commit. Trả NO nếu Syphon ném ngoại lệ hay máy chủ đã dừng.
- (BOOL)publishTexture:(id<MTLTexture>)texture onCommandBuffer:(id<MTLCommandBuffer>)commandBuffer;

/// Dừng máy chủ: app nhận báo mất nguồn. Gọi nhiều lần không sao.
- (void)stop;

@end

NS_ASSUME_NONNULL_END
