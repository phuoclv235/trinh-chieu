// Tệp chạy của ZoomBridgeHost.app (TZ.7). Tiến trình được dịch vụ XPC TrinhChieuZoomBridge chuyển sang (execv) sau khi
// kiểm chữ ký, nên nhận kết nối XPC của Hệ thống như một dịch vụ XPC bình thường.
#import <AppKit/AppKit.h>
#import "ZBEngine.h"

@interface ZBHost : NSObject <NSXPCListenerDelegate, TCZoomBridgeService>
@end

@implementation ZBHost {
    NSXPCConnection *_connection;
    ZBEngine *_engine;
}

- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)connection {
    // Một Hệ thống một Cầu nối.
    if (_connection) return NO;
    connection.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(TCZoomBridgeService)];
    connection.exportedObject = self;
    connection.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(TCZoomBridgeEvents)];
    __weak ZBHost *weakSelf = self;
    // Hệ thống chết hoặc đóng kết nối: rời phòng ngay rồi thoát, không để người dự ma trong phòng.
    void (^lost)(void) = ^{
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf shutdown]; });
    };
    connection.invalidationHandler = lost;
    connection.interruptionHandler = lost;
    _connection = connection;
    [connection resume];
    return YES;
}

- (void)openWithReply:(void (^)(NSData *))reply {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_engine) {
            __weak ZBHost *weakSelf = self;
            self->_engine = [[ZBEngine alloc] initWithEventSink:^(NSData *event) { [weakSelf forward:event]; }];
        }
        reply([@"{\"ev\":\"status\",\"state\":\"loaded\"}" dataUsingEncoding:NSUTF8StringEncoding]);
    });
}

- (void)send:(NSData *)command {
    dispatch_async(dispatch_get_main_queue(), ^{ [self->_engine handleCommand:command]; });
}

- (void)pingWithReply:(void (^)(void))reply {
    // Trả lời từ luồng chính: luồng chính kẹt (SDK treo) thì không trả lời, Hệ thống biết là treo.
    dispatch_async(dispatch_get_main_queue(), ^{ reply(); });
}

- (void)forward:(NSData *)event {
    [[_connection remoteObjectProxyWithErrorHandler:^(NSError *error) {}] receive:event];
}

- (void)shutdown {
    [_engine shutdown];
    // Cho SDK 2 giây báo rời phòng tới máy chủ Zoom rồi thoát (thoát kiểu thường làm SDK treo, xem bản thử TZ.5).
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ _exit(0); });
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        app.activationPolicy = NSApplicationActivationPolicyProhibited;
        ZBHost *host = [ZBHost new];
        // Vòng sự kiện AppKit (SDK cần) chạy lồng trong run loop của XPC. Dùng khối của run loop, không dùng hàng đợi
        // chính: chạy lồng trong một khối của hàng đợi chính thì hàng đợi chính không được rút nữa.
        CFRunLoopPerformBlock(CFRunLoopGetMain(), kCFRunLoopCommonModes, ^{ [app run]; });
        NSXPCListener *listener = [NSXPCListener serviceListener];
        listener.delegate = host;
        [listener resume];
    }
    return 0;
}
