import ControlWeb
import Foundation
import LocalWeb
import Observation

/// Chủ của máy chủ web nội bộ (TP.7 PR 2): remote web (``RemoteBridge``) và trang phụ đề trên điện thoại
/// (``CaptionWebBridge``) dùng chung một ``LocalWebServer``, một cổng, một địa chỉ. Máy chủ chạy khi có ít nhất một trang
/// bật, dừng khi cả hai tắt; bật tắt một trang không làm rớt kết nối của trang kia.
///
/// Độ bền: không mở được cổng chỉ đổi ``status``; mỗi trang tự báo cảnh báo của mình. Đầu ra không đổi.
@MainActor @Observable final class LocalWebHost {
    private(set) var status: LocalWebServer.Status = .stopped

    @ObservationIgnored private var server: LocalWebServer?
    @ObservationIgnored private var routes = LocalWebServer.Routes()
    @ObservationIgnored private var listeners: [String: (LocalWebServer.Status) -> Void] = [:]

    var port: Int? {
        if case .listening(let port) = status { port } else { nil }
    }

    /// Gắn hay gỡ remote (`nil`).
    func setRemote(_ router: ControlWebRouter?) {
        routes.remote = router
        apply()
    }

    /// Gắn hay gỡ trang phụ đề (`nil`).
    func setCaptions(_ other: RemoteConnection.OtherRoutes?) {
        routes.other = other
        apply()
    }

    /// Nghe tình trạng máy chủ; gọi ngay một lần với tình trạng hiện tại.
    func listen(_ name: String, _ handler: @escaping (LocalWebServer.Status) -> Void) {
        listeners[name] = handler
        handler(status)
    }

    func stopListening(_ name: String) {
        listeners[name] = nil
    }

    private func apply() {
        if routes.isEmpty {
            server?.stop()
            server = nil
            update(.stopped)
            return
        }
        if let server {
            server.setRoutes(routes)
            return
        }
        let created = LocalWebServer(routes: routes) { [weak self] status in
            Task { @MainActor in self?.update(status) }
        }
        server = created
        created.start()
    }

    private func update(_ status: LocalWebServer.Status) {
        // Máy chủ cũ báo `stopped` muộn sau khi máy chủ mới đã chạy: bỏ qua.
        if status == .stopped, server != nil { return }
        self.status = status
        for handler in listeners.values {
            handler(status)
        }
    }
}
