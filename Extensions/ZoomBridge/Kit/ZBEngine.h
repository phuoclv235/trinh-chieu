// Bộ máy Cầu nối Zoom (TZ.7) và giao thức XPC phía thành phần ZoomBridgeHost.app. Mọi lời gọi chạy trên luồng chính.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@protocol ZBEngine <NSObject>
/// `sink` nhận từng sự kiện JSON (xem ZoomBridgeWire.swift); gọi trên luồng chính.
- (instancetype)initWithEventSink:(void (^)(NSData *event))sink;
/// Một lệnh JSON (`configure`, `join`, `leave`).
- (void)handleCommand:(NSData *)command;
/// Ứng dụng đã mất (XPC đứt): rời phòng ngay, không để người dự ma.
- (void)shutdown;
@end

/// Trùng bộ chọn với `ZoomBridgeServiceXPC` (Shared/ZoomBridgeXPC.swift), phía ứng dụng.
@protocol TCZoomBridgeService
- (void)openWithReply:(void (^)(NSData *event))reply;
- (void)send:(NSData *)command;
- (void)pingWithReply:(void (^)(void))reply;
@end

/// Trùng bộ chọn với `ZoomBridgeEventsXPC`.
@protocol TCZoomBridgeEvents
- (void)receive:(NSData *)event;
@end

@interface ZBEngine : NSObject <ZBEngine>
@end

NS_ASSUME_NONNULL_END
