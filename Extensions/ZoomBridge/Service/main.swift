import Darwin
import Foundation

// Dịch vụ XPC Cầu nối Zoom (TZ.7): kiểm chữ ký thành phần ZoomBridgeHost.app rồi chuyển hẳn tiến trình sang tệp chạy
// của nó. Kết nối XPC đang chờ đi theo tiến trình; tệp chạy mới tự nhận kết nối. Không chuyển được thì ở lại làm dịch
// vụ dự phòng, trả lỗi cho Hệ thống.
let failure: KitLoader.Failure
if let problem = KitLoader.verify(ZoomBridgeIdentity.kitApp) {
    failure = problem
    if case .invalid(let reason) = problem {
        NSLog("Cầu nối Zoom: thành phần không đạt: %@", reason)
    }
} else {
    let path = ZoomBridgeIdentity.kitExecutable.path
    execv(path, CommandLine.unsafeArgv)
    NSLog("Cầu nối Zoom: không chuyển được sang thành phần (errno %d)", errno)
    failure = .invalid("execv \(errno)")
}
let fallback = ZoomBridgeFallbackService(failure: failure)
let listener = NSXPCListener.service()
listener.delegate = fallback
listener.resume()
