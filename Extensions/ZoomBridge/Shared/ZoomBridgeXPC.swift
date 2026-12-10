import Foundation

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
}

/// Chiều về: Cầu nối gửi sự kiện cho ứng dụng.
@objc(TCZoomBridgeEvents)
protocol ZoomBridgeEventsXPC {
    func receive(_ event: Data)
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
        NSXPCInterface(with: ZoomBridgeServiceXPC.self)
    }

    static func makeEventsInterface() -> NSXPCInterface {
        NSXPCInterface(with: ZoomBridgeEventsXPC.self)
    }
}
