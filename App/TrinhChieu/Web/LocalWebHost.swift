import AudienceWeb
import ControlWeb
import Foundation
import LocalWeb
import Observation

/// Chủ của máy chủ web nội bộ (TP.7 PR 2): remote web (``RemoteBridge``), trang phụ đề trên điện thoại
/// (``CaptionWebBridge``) và máy con (``NodeBridge``, TM.5, đường `/node/…` kèm quảng bá Bonjour) dùng chung một
/// ``LocalWebServer``, một cổng, một địa chỉ. Máy chủ chạy khi có ít nhất một trang bật, dừng khi mọi trang tắt; bật
/// tắt một trang không làm rớt kết nối của trang khác.
///
/// Độ bền: không mở được cổng chỉ đổi ``status``; mỗi trang tự báo cảnh báo của mình. Đầu ra không đổi.
@MainActor @Observable final class LocalWebHost {
    private(set) var status: LocalWebServer.Status = .stopped
    /// "Cho nối từ xa qua VPN" đang áp (TM.14), dùng chung cho máy chủ web và máy nhận OSC. Mặc định tắt.
    @ObservationIgnored let access = RemoteAccessBox()

    @ObservationIgnored private var server: LocalWebServer?
    @ObservationIgnored private var routes = LocalWebServer.Routes()
    @ObservationIgnored private var advertisement: LocalWebServer.Advertisement?
    @ObservationIgnored private var listeners: [String: (LocalWebServer.Status) -> Void] = [:]
    @ObservationIgnored private var captions: RemoteConnection.OtherRoutes?
    /// Trang hội chúng (TI.1 PR 3), dưới `/live/`.
    @ObservationIgnored private var audience: RemoteConnection.OtherRoutes?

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
        captions = other
        composeOther()
    }

    /// Gắn hay gỡ trang hội chúng (`nil`). Đường `/live/…` tới trang hội chúng, đường khác tới trang phụ đề.
    func setAudience(_ other: RemoteConnection.OtherRoutes?) {
        audience = other
        composeOther()
    }

    private func composeOther() {
        switch (captions, audience) {
        case (nil, nil):
            routes.other = nil
        case (let captions?, nil):
            routes.other = captions
        case (let captions, let audience?):
            routes.other = { request, peer in
                if AudienceRouter.handles(request.path) { return await audience(request, peer) }
                return await captions?(request, peer)
            }
        }
        apply()
    }

    /// Gắn hay gỡ máy con (`nil`): đường `/node/…` và quảng bá Bonjour. Quảng bá chỉ có khi máy con bật.
    func setNodes(_ node: RemoteConnection.Takeover?, advertisement: LocalWebServer.Advertisement?) {
        routes.node = node
        self.advertisement = node == nil ? nil : advertisement
        apply()
    }

    /// Áp "Cho nối từ xa qua VPN" (TM.14): kết nối mới theo ngay, kết nối từ dải không còn mở bị đóng, mạng nội bộ không
    /// đổi. `false` khi không có gì đổi.
    @discardableResult
    func setRemoteAccess(_ next: RemoteAccess) -> Bool {
        guard access.set(next) else { return false }
        server?.accessChanged()
        return true
    }

    /// Đổi quảng bá (tên máy đổi) mà không đụng đường; bỏ qua khi máy con tắt.
    func advertise(_ advertisement: LocalWebServer.Advertisement?) {
        guard routes.node != nil else { return }
        self.advertisement = advertisement
        server?.advertise(advertisement)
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
            server.advertise(advertisement)
            return
        }
        let created = LocalWebServer(routes: routes, access: access) { [weak self] status in
            Task { @MainActor in self?.update(status) }
        }
        server = created
        created.advertise(advertisement)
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
