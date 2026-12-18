import Foundation
import IOSurface

/// Giao thức XPC giữa Hệ thống và Cầu nối Zoom (TZ.7), biên dịch vào cả ứng dụng lẫn dịch vụ `TrinhChieuZoomBridge`.
///
/// Dịch vụ XPC nhỏ, không liên kết ZoomSDK: nó kiểm chữ ký `ZoomBridgeHost.app` (thành phần tải riêng, mang SDK) rồi
/// chuyển hẳn tiến trình sang tệp chạy của thành phần (`execv`). Tiến trình mới nhận kết nối XPC này và nói cùng giao
/// thức (Kit/ZBEngine.h). Lệnh và sự kiện là JSON (``ZoomBridgeWire``).
///
/// Vì sao không nạp dạng bundle: ZoomSDK tìm thư viện của nó theo tệp chạy chính (`@executable_path`), nạp như bundle
/// thì khởi tạo được nhưng xác thực trả lỗi tham số (đo trên Mac 2026-12-10).
@objc(TCZoomBridgeService)
protocol ZoomBridgeServiceXPC {
    /// Mở bộ máy (một lần). Trả một sự kiện JSON: `loaded`, hoặc lỗi thiếu hay hỏng thành phần.
    func open(reply: @escaping @Sendable (Data) -> Void)
    /// Gửi một lệnh JSON tới bộ máy. Lệnh hỏng thì bỏ qua.
    func send(_ command: Data)
    /// Kiểm còn sống (bảng chịu lỗi 5.4: không trả lời 3 giây là treo).
    func ping(reply: @escaping @Sendable () -> Void)
    /// Một khung hình gửi lên phòng (TZ.14): IOSurface BGRA của đầu ra "hình gửi Zoom". Cầu nối đổi sang I420 và gửi
    /// ngay; chưa được gửi thì bỏ khung.
    func pushFrame(_ surface: IOSurface)
    /// 10 ms tiếng hội trường gửi lên phòng (TZ.13b): PCM 16 bit, 48 kHz, hai kênh xen kẽ (trái, phải).
    func pushAudio(_ pcm: Data)
}

/// Chiều về: Cầu nối gửi sự kiện cho ứng dụng.
@objc(TCZoomBridgeEvents)
protocol ZoomBridgeEventsXPC {
    func receive(_ event: Data)
    /// Khung mới của luồng `key` (`p:<mã người dự>`, `s:<mã chia sẻ>`) ở ô `index` của bể. `surfaces` khác nil khi bể
    /// của luồng đổi (lần đầu, đổi cỡ): IOSurface BGRA, gửi trước khung.
    func frame(_ key: String, index: Int, surfaces: [IOSurface]?)
    /// Tiếng trộn của cả phòng (TZ.13a): PCM 16 bit có dấu, xen kênh, khoảng 10 ms mỗi tin. Chỉ tới khi Hệ thống đã
    /// gửi lệnh `audio`.
    func audio(_ pcm: Data, sampleRate: Int, channels: Int)
}

enum ZoomBridgeIdentity {
    /// Mã gói của dịch vụ XPC Cầu nối chính: mã gói ứng dụng thêm `.ZoomBridge`.
    static func serviceName(hostBundleID: String?) -> String {
        (hostBundleID ?? "app.trinhchieu.TrinhChieu") + ".ZoomBridge"
    }

    /// Thư mục thành phần tải riêng: `~/Library/Application Support/TrinhChieu/ZoomBridge`.
    static var kitDirectory: URL {
        let base =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("TrinhChieu/ZoomBridge", isDirectory: true)
    }

    static var kitApp: URL {
        kitDirectory.appendingPathComponent("ZoomBridgeHost.app", isDirectory: true)
    }

    static var kitExecutable: URL {
        kitApp.appendingPathComponent("Contents/MacOS/ZoomBridgeHost")
    }

    static func makeServiceInterface() -> NSXPCInterface {
        let interface = NSXPCInterface(with: ZoomBridgeServiceXPC.self)
        let classes = NSSet(array: [IOSurface.self]) as? Set<AnyHashable> ?? []
        interface.setClasses(
            classes, for: #selector(ZoomBridgeServiceXPC.pushFrame(_:)), argumentIndex: 0, ofReply: false)
        return interface
    }

    static func makeEventsInterface() -> NSXPCInterface {
        let interface = NSXPCInterface(with: ZoomBridgeEventsXPC.self)
        let classes = NSSet(array: [NSArray.self, IOSurface.self]) as? Set<AnyHashable> ?? []
        interface.setClasses(
            classes, for: #selector(ZoomBridgeEventsXPC.frame(_:index:surfaces:)), argumentIndex: 2, ofReply: false)
        return interface
    }
}
