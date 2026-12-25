import ControlLink
import ControlWeb
import CoreModel
import Foundation
import Network
import os

/// Nhận OSC qua UDP trong mạng nội bộ (N11.3, đặc tả `plans/giai-doan-5/N11-midi-osc-stream-deck.md` mục 2.3). Mọi
/// việc mạng chạy trên hàng đợi riêng; mỗi gói qua ``OSCInboundPolicy`` (mạng nội bộ, danh sách máy được phép, trần 30
/// thông điệp mỗi giây mỗi máy) rồi mới giải mã và chuyển sang luồng chính. Máy ở dải VPN đang bật (TM.14,
/// ``RemoteAccessBox``) không gửi lệnh được, kể cả khi dải đó thuộc địa chỉ nội bộ; soát lại ở từng gói.
///
/// Độ bền: cổng bận hay máy chủ lỗi thì báo qua `onStatus` và thử lại sau 1, 2, 5 giây (rồi 5 giây mãi); mạng có lại
/// thì nghe lại. Gói hỏng, cụt, quá 4 KB bị ``OSCCodec`` bỏ. Tối đa 32 máy gửi giữ kết nối; quá thì đóng máy cũ nhất.
final class OSCServer: @unchecked Sendable {
    enum Status: Equatable, Sendable {
        case stopped
        case listening(port: UInt16)
        case failed(String)
    }

    /// Thông điệp đã qua cổng chính sách, kèm địa chỉ máy gửi.
    typealias Handler = @MainActor @Sendable (OSCMessage, String) -> Void

    static let retryDelays: [Double] = [1, 2, 5]
    static let maxPeers = 32

    private let queue = DispatchQueue(label: "app.trinhchieu.osc", qos: .userInitiated)
    private let logger = Logger(.remote, "OSC")
    private let handler: Handler
    private let access: RemoteAccessBox
    private let onStatus: @Sendable (Status) -> Void
    // Mọi trạng thái dưới đây chỉ đụng trên `queue`.
    private var policy: OSCInboundPolicy
    private var listener: NWListener?
    private var peers: [NWConnection] = []
    private var running = false
    private var attempt = 0
    private var restartPending = false
    private var pathMonitor: NWPathMonitor?
    private var lastPathStatus: NWPath.Status?
    private var dropped = 0

    init(
        settings: OSCInboundSettings, access: RemoteAccessBox = RemoteAccessBox(), handler: @escaping Handler,
        onStatus: @escaping @Sendable (Status) -> Void = { _ in }
    ) {
        self.policy = OSCInboundPolicy(settings: settings, isLocalAddress: { access.allowsControl($0) })
        self.access = access
        self.handler = handler
        self.onStatus = onStatus
    }

    func start() {
        queue.async { [self] in
            guard !running, policy.settings.enabled else { return }
            running = true
            attempt = 0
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
            for peer in peers { peer.cancel() }
            peers.removeAll()
            onStatus(.stopped)
        }
    }

    // MARK: - Nghe

    private func listen() {
        guard running else { return }
        let rawPort = policy.settings.port
        guard let port = NWEndpoint.Port(rawValue: rawPort) else {
            onStatus(.failed(UIText.s("Cổng OSC %@ không hợp lệ.", "\(rawPort)")))
            return
        }
        let parameters = NWParameters.udp
        parameters.allowLocalEndpointReuse = true
        parameters.includePeerToPeer = false
        let created: NWListener
        do {
            created = try NWListener(using: parameters, on: port)
        } catch {
            logger.warning("Không mở được cổng OSC \(rawPort, privacy: .public): thử lại sau")
            onStatus(.failed(UIText.s("Cổng OSC %@ đang bận.", "\(rawPort)")))
            scheduleRestart()
            return
        }
        listener = created
        created.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        created.stateUpdateHandler = { [weak self, weak created] state in
            guard let self, let created, created === self.listener else { return }
            switch state {
            case .ready:
                self.attempt = 0
                self.logger.notice("Nhận OSC ở cổng \(rawPort, privacy: .public)")
                self.onStatus(.listening(port: rawPort))
            case .failed(let error):
                created.cancel()
                self.listener = nil
                self.logger.error("Máy nhận OSC lỗi: \(String(describing: error), privacy: .public)")
                self.onStatus(.failed(UIText.s("Cổng OSC %@ đang bận hoặc lỗi.", "\(rawPort)")))
                self.scheduleRestart()
            default:
                break
            }
        }
        created.start(queue: queue)
    }

    private func scheduleRestart() {
        guard running, !restartPending else { return }
        restartPending = true
        let delay = Self.retryDelays[min(attempt, Self.retryDelays.count - 1)]
        attempt += 1
        queue.asyncAfter(deadline: .now() + delay) { [self] in
            restartPending = false
            guard running else { return }
            listener?.cancel()
            listener = nil
            listen()
        }
    }

    private func watchNetwork() {
        let monitor = NWPathMonitor()
        lastPathStatus = nil
        monitor.pathUpdateHandler = { [weak self] path in
            // Chạy trên `queue`.
            guard let self else { return }
            let previous = self.lastPathStatus
            self.lastPathStatus = path.status
            if let previous, previous != .satisfied, path.status == .satisfied {
                self.logger.notice("Mạng có lại: nghe OSC lại")
                self.attempt = 0
                self.scheduleRestart()
            }
        }
        monitor.start(queue: queue)
        pathMonitor = monitor
    }

    // MARK: - Nhận

    private func accept(_ connection: NWConnection) {
        guard let host = LocalWebServer.address(of: connection.endpoint), access.allowsControl(host) else {
            connection.cancel()
            return
        }
        peers.append(connection)
        if peers.count > Self.maxPeers {
            peers.removeFirst().cancel()
        }
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection else { return }
            switch state {
            case .failed, .cancelled:
                self.peers.removeAll { $0 === connection }
            default:
                break
            }
        }
        connection.start(queue: queue)
        receive(on: connection, host: host)
    }

    private func receive(on connection: NWConnection, host: String) {
        connection.receiveMessage { [weak self, weak connection] data, _, _, error in
            guard let self, let connection else { return }
            if let data { self.handle(data, from: host) }
            if error == nil, self.running {
                self.receive(on: connection, host: host)
            } else {
                connection.cancel()
            }
        }
    }

    private func handle(_ data: Data, from host: String) {
        // D13: giải mã trước để tính trần theo số thông điệp (một bundle tới 64 thông điệp), không theo số gói.
        let messages = OSCCodec.decode(data)
        let decision = policy.admit(
            host: host, at: ProcessInfo.processInfo.systemUptime, count: max(1, messages.count))
        guard decision == .accept else {
            dropped += 1
            if dropped == 1 || dropped % 100 == 0 {
                logger.notice(
                    "Bỏ gói OSC (\(String(describing: decision), privacy: .public)), đã bỏ \(self.dropped, privacy: .public)"
                )
            }
            return
        }
        guard !messages.isEmpty else { return }
        let handler = self.handler
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                for message in messages { handler(message, host) }
            }
        }
    }
}
