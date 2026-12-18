// Bộ máy Cầu nối Zoom (TZ.7) và giao thức XPC phía thành phần ZoomBridgeHost.app. Mọi lời gọi chạy trên luồng chính.
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurfaceObjC.h>
#import <os/log.h>

/// Cầu nối chạy với stderr về /dev/null: NSLog mất hết. Ghi vào nhật ký hệ thống (Console, `log show`, loại ZoomBridge).
#define NSLog(...) os_log(os_log_create("app.trinhchieu.ZoomBridgeHost", "ZoomBridge"), "%{public}@", \
    [NSString stringWithFormat:__VA_ARGS__])

NS_ASSUME_NONNULL_BEGIN

@protocol ZBEngine <NSObject>
/// `sink` nhận từng sự kiện JSON (xem ZoomBridgeWire.swift); gọi trên luồng chính.
- (instancetype)initWithEventSink:(void (^)(NSData *event))sink;
/// Khung mới của một luồng: `surfaces` khác nil khi bể IOSurface của luồng đổi. Gọi trên luồng của SDK.
@property(nonatomic, copy, nullable) void (^frameSink)(NSString *key, NSInteger index, NSArray<IOSurface *> *_Nullable surfaces);
/// Tiếng trộn của cả phòng (PCM 16 bit có dấu, xen kênh): chỉ gọi khi Hệ thống đã xin bằng lệnh `audio` (bản Hệ thống cũ
/// không có hàm nhận). Gọi trên luồng tiếng của SDK.
@property(nonatomic, copy, nullable) void (^audioSink)(NSData *pcm, int sampleRate, int channels);
/// Một lệnh JSON (`configure`, `audio`, `join`, `leave`, `subscribe`, `send`).
- (void)handleCommand:(NSData *)command;
/// Một khung hình gửi lên phòng (TZ.14), BGRA. Gọi từ hàng đợi của XPC; đổi màu và gửi trên hàng đợi riêng.
- (void)pushFrame:(IOSurface *)surface;
/// 10 ms tiếng hội trường gửi lên phòng (TZ.13b): PCM 16 bit, 48 kHz, hai kênh xen kẽ. Gọi từ hàng đợi của XPC.
- (void)pushAudio:(NSData *)pcm;
/// Ứng dụng đã mất (XPC đứt): rời phòng ngay, không để người dự ma.
- (void)shutdown;
@end

/// Trùng bộ chọn với `ZoomBridgeServiceXPC` (Shared/ZoomBridgeXPC.swift), phía ứng dụng.
@protocol TCZoomBridgeService
- (void)openWithReply:(void (^)(NSData *event))reply;
- (void)send:(NSData *)command;
- (void)pingWithReply:(void (^)(void))reply;
- (void)pushFrame:(IOSurface *)surface;
- (void)pushAudio:(NSData *)pcm;
@end

/// Trùng bộ chọn với `ZoomBridgeEventsXPC`.
@protocol TCZoomBridgeEvents
- (void)receive:(NSData *)event;
- (void)frame:(NSString *)key index:(NSInteger)index surfaces:(nullable NSArray<IOSurface *> *)surfaces;
- (void)audio:(NSData *)pcm sampleRate:(NSInteger)sampleRate channels:(NSInteger)channels;
@end

@interface ZBEngine : NSObject <ZBEngine>
@end

NS_ASSUME_NONNULL_END
