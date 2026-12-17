import ControlWeb
import Foundation
import Network
import Observation

/// Giữ một ``LocalWebServer`` dùng chung cho remote web (``RemoteBridge``) và máy con (``NodeBridge``, TM.5): cùng
/// cổng 8717, máy chủ chạy khi ít nhất một bên bật, dừng khi cả hai tắt. Mỗi bên chỉ gắn, gỡ phần của mình; bên kia
/// không bị ngắt.
@MainActor @Observable final class LocalWebHost {
    static let shared = LocalWebHost()

    private(set) var status: LocalWebServer.Status = .stopped
    @ObservationIgnored private var server: LocalWebServer?
    @ObservationIgnored private var remote: ControlWebRouter?
    @ObservationIgnored private var nodes: RemoteConnection.Takeover?
    @ObservationIgnored private var service: NWListener.Service?
    @ObservationIgnored private var observers: [ObjectIdentifier: (LocalWebServer.Status) -> Void] = [:]

    /// Gắn (hay gỡ, `nil`) đường `/remote/…`.
    func setRemote(_ router: ControlWebRouter?) {
        remote = router
        apply()
    }

    /// Gắn (hay gỡ, `nil`) đường `/node/…` và quảng bá Bonjour của máy con.
    func setNodes(_ takeover: RemoteConnection.Takeover?, service: NWListener.Service?) {
        nodes = takeover
        self.service = takeover == nil ? nil : service
        apply()
    }

    /// Đổi quảng bá (tên máy chủ đổi) mà không đụng đường.
    func advertise(_ service: NWListener.Service?) {
        guard nodes != nil else { return }
        self.service = service
        server?.advertise(service)
    }

    /// Nhận tình trạng máy chủ (trên luồng chính). Gọi ngay một lần với tình trạng hiện tại.
    func observe(_ owner: AnyObject, _ handler: @escaping (LocalWebServer.Status) -> Void) {
        observers[ObjectIdentifier(owner)] = handler
        handler(status)
    }

    private func apply() {
        guard remote != nil || nodes != nil else {
            server?.stop()
            server = nil
            update(.stopped)
            return
        }
        if let server {
            server.setRoutes(remote: remote, takeover: nodes)
            server.advertise(service)
            return
        }
        let created = LocalWebServer { [weak self] status in
            Task { @MainActor in self?.update(status) }
        }
        created.setRoutes(remote: remote, takeover: nodes)
        created.advertise(service)
        server = created
        created.start()
    }

    private func update(_ status: LocalWebServer.Status) {
        // Máy chủ cũ (đã dừng) báo muộn thì bỏ qua khi đã có máy chủ mới.
        if case .stopped = status, server != nil { return }
        self.status = status
        for handler in observers.values {
            handler(status)
        }
    }
}
