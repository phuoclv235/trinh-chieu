import Foundation
import IOSurface

/// Dịch vụ dự phòng khi không chuyển được sang thành phần Cầu nối (thiếu, chữ ký hỏng): trả lỗi cho lệnh mở để Hệ
/// thống báo "Thiếu thành phần Cầu nối Zoom", vẫn trả lời ping, bỏ qua mọi lệnh khác.
final class ZoomBridgeFallbackService: NSObject, NSXPCListenerDelegate, ZoomBridgeServiceXPC, @unchecked Sendable {
    private let failure: ZoomBridgeWire.Event

    init(failure: KitLoader.Failure) {
        switch failure {
        case .missing: self.failure = .status("failed", failure: "kitMissing")
        case .invalid: self.failure = .status("failed", failure: "kitInvalid")
        case .outdated: self.failure = .status("failed", failure: "kitOutdated")
        }
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        newConnection.exportedInterface = ZoomBridgeIdentity.makeServiceInterface()
        newConnection.exportedObject = self
        newConnection.invalidationHandler = { exit(0) }
        newConnection.resume()
        return true
    }

    func open(reply: @escaping @Sendable (Data) -> Void) {
        reply(failure.encoded())
    }

    func send(_ command: Data) {}

    func pushFrame(_ surface: IOSurface) {}

    func pushAudio(_ pcm: Data) {}

    func ping(reply: @escaping @Sendable () -> Void) {
        reply()
    }
}
