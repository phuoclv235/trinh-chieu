// Một luồng hình nhận từ Zoom (TZ.7 PR 2): một ZoomSDKRenderer, khung YUV420p đổi sang BGRA vào bể 3 IOSurface.
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurfaceObjC.h>
#import <ZoomSDK/ZoomSDK.h>

NS_ASSUME_NONNULL_BEGIN

/// Báo khung mới: `surfaces` khác nil khi bể đổi (lần đầu, đổi cỡ), khi đó gửi trước khung.
typedef void (^ZBFrameSink)(NSString *key, NSInteger index, NSArray<IOSurface *> *_Nullable surfaces);

@interface ZBStream : NSObject <ZoomSDKRendererDelegate>
/// `p:<mã người dự>` hoặc `s:<mã nguồn chia sẻ>`.
@property(nonatomic, readonly, copy) NSString *key;
@property(nonatomic, readonly) unsigned int targetID;
@property(nonatomic, readonly) ZoomSDKRawDataType type;
@property(nonatomic, readonly) int resolution;
/// Mốc khung cuối hoặc lần đăng ký cuối (giây, đồng hồ đơn điệu).
@property(atomic, readonly) double lastActivity;

/// `error` (có thể NULL) nhận mã lỗi của SDK khi trả nil (`createRender` hoặc `subscribe` bị từ chối).
+ (nullable instancetype)streamWithKey:(NSString *)key targetID:(unsigned int)targetID type:(ZoomSDKRawDataType)type
                            resolution:(int)resolution frameSink:(ZBFrameSink)sink
                                 error:(ZoomSDKError *_Nullable)error;
/// Đổi cỡ trên cùng bộ nhận (hạ luôn được; nâng có thể bị SDK từ chối, giữ cỡ cũ). Trả mã của SDK
/// (`ZoomSDKError_Success` khi cỡ đã đúng hoặc là luồng chia sẻ).
- (ZoomSDKError)setResolution:(int)resolution;
/// Đăng ký lại khi lâu không có khung (người đó bật camera sau khi đã đăng ký).
- (void)resubscribe;
- (void)destroy;
@end

NS_ASSUME_NONNULL_END
