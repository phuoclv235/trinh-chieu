import ControlWeb
import Foundation
import LocalWeb
import Network
import SystemConfiguration
import os

/// Máy chủ web nội bộ (giai đoạn 5, X3): một `NWListener` trên cổng 8717 (bận thì 8718 tới 8726), mỗi kết nối giao
/// cho ``RemoteConnection`` (lõi, đã test trên Linux). Chạy trên hàng đợi riêng; luồng chính không chờ mạng. Remote,
/// trang phụ đề trên điện thoại (TP.7 PR 2) và máy con (TM.5) dùng chung máy chủ này qua ``LocalWebHost``: ``Routes``
/// đổi được khi đang chạy, kết nối mới đọc bản mới nhất. Quảng bá Bonjour của máy con (`advertise`) gán vào listener
/// đang nghe, không nghe lại cổng.
///
/// Độ bền: cổng bận thì thử cổng kế; hết cổng hay máy chủ lỗi chỉ báo qua `onStatus`, đầu ra không đổi. Mạng đổi
/// (rớt Wi-Fi, đổi mạng) thì nghe lại trong 2 giây; thiết bị đã ghép nối lại bằng mã cũ. Máy ngoài mạng nội bộ bị
/// đóng ngay; mỗi địa chỉ tối đa `ConnectionPolicy.maxConnectionsPerAddress` kết nối.
final class LocalWebServer: @unchecked Sendable {
    enum Status: Equatable, Sendable {
        case stopped
        case listening(port: Int)
        /// Mọi cổng trong dải đều bận hoặc lỗi.
        case failed(String)
    }

    /// Các trang đang mở: remote (`nil` là tắt, `/remote/…` trả 404), trang khác (trang phụ đề) và máy con (`/node/…`,
    /// giữ trọn kết nối, xem `RemoteConnection.Takeover`).
    struct Routes: Sendable {
        var remote: ControlWebRouter?
        var other: RemoteConnection.OtherRoutes?
        var node: RemoteConnection.Takeover?

        var isEmpty: Bool { remote == nil && other == nil && node == nil }
    }

    /// Quảng bá Bonjour (máy con, TM.5). Chỉ giữ chữ (Sendable); `NWListener.Service` dựng trên `queue`.
    struct Advertisement: Sendable, Equatable {
        var name: String
        var type: String
        var txt: [String: String]

        var service: NWListener.Service {
            NWListener.Service(name: name, type: type, domain: nil, txtRecord: NWTXTRecord(txt))
        }
    }

    private let queue = DispatchQueue(label: "app.trinhchieu.localweb", qos: .userInitiated)
    private let routesLock = NSLock()
    private var routesValue: Routes
    private let policy: ConnectionPolicy
    private let onStatus: @Sendable (Status) -> Void
    private let logger = Logger(.remote, "LocalWebServer")
    // Mọi trạng thái dưới đây chỉ đụng trên `queue`.
    private var listener: NWListener?
    private var portIndex = 0
    private var running = false
    private var perAddress: [String: Int] = [:]
    private var pathMonitor: NWPathMonitor?
    private var restartPending = false
    private var lastPathStatus: NWPath.Status?
    /// Quảng bá Bonjour của máy con (chỉ đụng trên `queue`).
    private var advertisement: Advertisement?

    init(routes: Routes, policy: ConnectionPolicy = .standard, onStatus: @escaping @Sendable (Status) -> Void) {
        routesValue = routes
        self.policy = policy
        self.onStatus = onStatus
    }

    /// Đổi trang đang mở; kết nối đang giữ (luồng SSE) chạy tiếp tới khi đóng.
    func setRoutes(_ routes: Routes) {
        routesLock.withLock { routesValue = routes }
    }

    private var routes: Routes { routesLock.withLock { routesValue } }

    /// Bật, đổi hay tắt quảng bá Bonjour của máy con (`nil`). Gán lại `service` của listener đang nghe, không nghe lại
    /// cổng (mã QR của remote vẫn đúng cổng); listener mở lại (mạng đổi) nhận bản mới nhất.
    func advertise(_ advertisement: Advertisement?) {
        queue.async { [self] in
            guard self.advertisement != advertisement else { return }
            self.advertisement = advertisement
            listener?.service = advertisement?.service
        }
    }

    func start() {
        queue.async { [self] in
            guard !running else { return }
            running = true
            portIndex = 0
            listen()
            watchNetwork()
        }
    }

    func stop() {
        queue.async { [self] in
            running = false
            pathMonitor?.cancel()
            pathMonitor = nil
            listener?.cancel()
            listener = nil
            onStatus(.stopped)
        }
    }

    // MARK: - Nghe

    private var ports: [Int] { Array(policy.ports) }

    private func listen() {
        guard running else { return }
        guard portIndex < ports.count, let port = NWEndpoint.Port(rawValue: UInt16(ports[portIndex])) else {
            logger.error("Không mở được máy chủ web: mọi cổng đều bận")
            onStatus(.failed("Cổng \(policy.ports.lowerBound) tới \(policy.ports.upperBound) đều bận."))
            return
        }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.includePeerToPeer = false
        let created: NWListener
        do {
            created = try NWListener(using: parameters, on: port)
        } catch {
            logger.warning("Cổng \(port.rawValue, privacy: .public) không dùng được, thử cổng kế")
            portIndex += 1
            listen()
            return
        }
        created.service = advertisement?.service
        listener = created
        created.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        created.stateUpdateHandler = { [weak self, weak created] state in
            guard let self, let created, created === self.listener else { return }
            switch state {
            case .ready:
                self.logger.notice("Máy chủ web nghe ở cổng \(port.rawValue, privacy: .public)")
                self.onStatus(.listening(port: Int(port.rawValue)))
            case .failed(let error):
                created.cancel()
                self.listener = nil
                if case .posix(let code) = error, code == .EADDRINUSE {
                    self.logger.warning("Cổng \(port.rawValue, privacy: .public) bận, thử cổng kế")
                    self.portIndex += 1
                    self.listen()
                } else {
                    self.logger.error("Máy chủ web lỗi: \(String(describing: error), privacy: .public)")
                    self.scheduleRestart()
                }
            default:
                break
            }
        }
        created.start(queue: queue)
    }

    /// Nghe lại sau 2 giây (mạng đổi, máy chủ lỗi). Giữ cổng đang dùng nếu được để mã QR đã in vẫn đúng.
    private func scheduleRestart() {
        guard running, !restartPending else { return }
        restartPending = true
        queue.asyncAfter(deadline: .now() + 2) { [self] in
            restartPending = false
            guard running else { return }
            listener?.cancel()
            listener = nil
            portIndex = 0
            listen()
        }
    }

    private func watchNetwork() {
        let monitor = NWPathMonitor()
        lastPathStatus = nil
        monitor.pathUpdateHandler = { [weak self] path in
            // Chạy trên `queue` (monitor.start(queue:)).
            guard let self else { return }
            let previous = self.lastPathStatus
            self.lastPathStatus = path.status
            // Mạng có lại sau khi rớt: nghe lại để nhận địa chỉ mới.
            if let previous, previous != .satisfied, path.status == .satisfied {
                self.logger.notice("Mạng có lại: nghe lại")
                self.scheduleRestart()
            }
        }
        monitor.start(queue: queue)
        pathMonitor = monitor
    }

    // MARK: - Kết nối

    private func accept(_ connection: NWConnection) {
        let address = Self.address(of: connection.endpoint)
        guard let address, PeerPolicy.isLocal(address) else {
            // Máy ngoài mạng nội bộ: đóng ngay, không ghi địa chỉ (mục 2.3 bước 5).
            connection.cancel()
            return
        }
        let count = perAddress[address, default: 0]
        guard count < policy.maxConnectionsPerAddress else {
            connection.cancel()
            return
        }
        perAddress[address] = count + 1
        let transport = NWTransport(connection: connection, queue: queue, writeTimeout: policy.writeTimeout)
        let peer = RemotePeer(
            address: address, localAddresses: LocalAddresses.current(), hostName: Self.localHostName)
        let routes = routes
        let policy = policy
        connection.start(queue: queue)
        Task.detached(priority: .userInitiated) { [weak self] in
            _ = await RemoteConnection.serve(
                transport, peer: peer, router: routes.remote, policy: policy, other: routes.other,
                takeover: routes.node)
            self?.queue.async {
                guard let self else { return }
                let left = (self.perAddress[address] ?? 1) - 1
                self.perAddress[address] = left > 0 ? left : nil
            }
        }
    }

    static func address(of endpoint: NWEndpoint) -> String? {
        guard case .hostPort(let host, _) = endpoint else { return nil }
        switch host {
        case .ipv4(let value): return LocalAddresses.normalize("\(value)")
        case .ipv6(let value): return LocalAddresses.normalize("\(value)")
        case .name(let name, _): return LocalAddresses.normalize(name)
        @unknown default: return nil
        }
    }

    /// Tên máy trong mạng (`<tên>.local`) để kiểm tiêu đề `Host`. Đọc từ cấu hình hệ thống (nhanh, không hỏi DNS
    /// như `ProcessInfo.hostName`).
    static var localHostName: String? {
        guard let name = SCDynamicStoreCopyLocalHostName(nil) as String?, !name.isEmpty else { return nil }
        return name + ".local"
    }
}

/// `WebTransport` trên một `NWConnection`. Ghi không xong trong `writeTimeout` giây thì coi như máy kia đã đi.
final class NWTransport: WebTransport, @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let writeTimeout: TimeInterval
    private let lock = NSLock()
    private var closed = false

    init(connection: NWConnection, queue: DispatchQueue, writeTimeout: TimeInterval) {
        self.connection = connection
        self.queue = queue
        self.writeTimeout = writeTimeout
    }

    func receive(maximum: Int) async -> [UInt8]? {
        guard !isClosed else { return nil }
        return await withCheckedContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: max(maximum, 1)) { data, _, complete, error in
                if let data, !data.isEmpty {
                    continuation.resume(returning: [UInt8](data))
                } else if complete || error != nil {
                    continuation.resume(returning: nil)
                } else {
                    continuation.resume(returning: [])
                }
            }
        }
    }

    func send(_ data: Data) async -> Bool {
        guard !isClosed else { return false }
        let once = TransportOnce()
        let ok = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            once.set(continuation)
            connection.send(content: data, completion: .contentProcessed { error in once.resume(error == nil) })
            queue.asyncAfter(deadline: .now() + writeTimeout) { once.resume(false) }
        }
        if !ok {
            await close()
        }
        return ok
    }

    func close() async {
        let first = lock.withLock { () -> Bool in
            defer { closed = true }
            return !closed
        }
        if first {
            connection.cancel()
        }
    }

    private var isClosed: Bool { lock.withLock { closed } }
}

/// Continuation tiếp tục đúng một lần (ghi xong hay hết hạn, ai tới trước thắng).
private final class TransportOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?
    private var pending: Bool?

    func set(_ continuation: CheckedContinuation<Bool, Never>) {
        lock.lock()
        if let pending {
            lock.unlock()
            continuation.resume(returning: pending)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func resume(_ value: Bool) {
        lock.lock()
        guard pending == nil else {
            lock.unlock()
            return
        }
        pending = value
        let waiting = continuation
        continuation = nil
        lock.unlock()
        waiting?.resume(returning: value)
    }
}
