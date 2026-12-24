import ControlLink
import CoreModel
import Foundation
import Network
import Synchronization
import os

/// Bộ gửi VISCA tới một camera PTZ (TV.4 mục 5). Mỗi lệnh một lượt nối riêng (UDP không giữ kết nối; TCP nối khi cần
/// nên camera rớt mạng rồi cắm lại thì lệnh kế tự nối), cả lượt có hạn ``DeviceTransport/timeout``. Lệnh của cùng một
/// camera chạy **lần lượt** (lệnh dừng không bao giờ vượt lệnh quay). Số thứ tự của kiểu có đầu 8 byte giữ theo
/// camera; camera báo sai số thứ tự thì gửi khung đặt lại rồi gửi lại một lần (luật ở ``VISCAExchange``).
final class VISCALink: Sendable {
    let host: String
    let port: UInt16
    let transport: VISCATransport
    let framing: VISCAFraming

    private let sequence = Mutex(VISCASequence())
    /// Lượt đang chạy cuối cùng: lượt mới chờ nó xong rồi mới gửi.
    private let tail = Mutex<Task<DeviceSendResult, Never>?>(nil)
    private let logger = Logger(.remote, "VISCA")

    init(host: String, port: UInt16, transport: VISCATransport, framing: VISCAFraming) {
        self.host = host
        self.port = port
        self.transport = transport
        self.framing = framing
    }

    func send(_ command: VISCACommand) async -> DeviceSendResult {
        guard VISCAExchange.allows(host: host) else {
            return .failed(String(localized: "Camera PTZ chỉ dùng địa chỉ mạng nội bộ."), .unreachable)
        }
        let task = tail.withLock { last -> Task<DeviceSendResult, Never> in
            let previous = last
            let next = Task { [self] in
                _ = await previous?.value
                return await run(command)
            }
            last = next
            return next
        }
        return await task.value
    }

    private func run(_ command: VISCACommand) async -> DeviceSendResult {
        let payloads = VISCACodec.payloads(command)
        let result = await VISCARequest(link: self).send(payloads)
        if case .failed(let message, _) = result {
            // Không ghi địa chỉ camera (TV.4 mục 6).
            logger.notice("Lệnh camera PTZ không thành: \(message, privacy: .public)")
        }
        return result
    }

    /// Đóng khung `payload` với số thứ tự kế tiếp của camera này.
    fileprivate func frame(_ payload: [UInt8]) -> [UInt8] {
        let number = sequence.withLock { $0.next() }
        return VISCACodec.frame(payload, framing: framing, sequence: number)
    }

    fileprivate func resetSequence() {
        sequence.withLock { $0.reset() }
    }
}

/// Bảng bộ gửi theo địa chỉ, để số thứ tự và hàng lệnh giữ qua các lần gửi.
final class VISCALinks: Sendable {
    static let shared = VISCALinks()

    private let links = Mutex<[String: VISCALink]>([:])

    func link(host: String, port: UInt16, transport: VISCATransport, framing: VISCAFraming) -> VISCALink {
        let key = "\(host.lowercased()):\(port):\(transport.rawValue):\(framing.rawValue)"
        return links.withLock { map in
            if let link = map[key] { return link }
            let link = VISCALink(host: host, port: port, transport: transport, framing: framing)
            map[key] = link
            return link
        }
    }
}

/// Một lượt: nối, gửi lần lượt từng khung và chờ "đã nhận", đóng. Không bao giờ treo: hết hạn là huỷ kết nối.
private final class VISCARequest: @unchecked Sendable {
    private let link: VISCALink
    private let queue = DispatchQueue(label: "TrinhChieu.device.visca")
    private let once = KeychainOnce<DeviceSendResult>()
    // Chỉ đụng trên `queue`.
    private var connection: NWConnection?
    private var pending: [[UInt8]] = []
    private var current: [UInt8] = []
    private var retried = false
    private var buffer: [UInt8] = []

    init(link: VISCALink) {
        self.link = link
    }

    func send(_ payloads: [[UInt8]]) async -> DeviceSendResult {
        guard !link.host.isEmpty, let nwPort = NWEndpoint.Port(rawValue: link.port), link.port > 0 else {
            return .failed(String(localized: "Địa chỉ hay cổng không hợp lệ."), .other)
        }
        guard !payloads.isEmpty else { return .ok(reply: nil) }
        let parameters: NWParameters = link.transport == .tcp ? .tcp : .udp
        let connection = NWConnection(host: NWEndpoint.Host(link.host), port: nwPort, using: parameters)
        return await withCheckedContinuation { continuation in
            once.set(continuation)
            queue.async { [self] in
                self.connection = connection
                pending = payloads
                connection.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready: sendNext()
                    case .failed(let error), .waiting(let error): finish(DeviceTransport.failure(error))
                    default: break
                    }
                }
                connection.start(queue: queue)
                queue.asyncAfter(deadline: .now() + DeviceTransport.timeout) { [weak self] in
                    self?.finish(.failed(String(localized: "camera không trả lời sau 2 giây"), .noAnswer))
                }
            }
        }
    }

    private func finish(_ result: DeviceSendResult) {
        if once.resume(result) { connection?.cancel() }
    }

    private func sendNext() {
        guard !pending.isEmpty else {
            finish(.ok(reply: nil))
            return
        }
        current = pending.removeFirst()
        retried = false
        write(link.frame(current))
    }

    private func write(_ bytes: [UInt8]) {
        connection?.send(
            content: Data(bytes),
            completion: .contentProcessed { [weak self] error in
                guard let self else { return }
                if let error {
                    finish(DeviceTransport.failure(error))
                    return
                }
                receive()
            })
    }

    private func receive() {
        guard let connection else { return }
        let handle: @Sendable (Data?, Error?) -> Void = { [weak self] data, error in
            guard let self else { return }
            queue.async { self.handle(data, error) }
        }
        if link.transport == .udp {
            connection.receiveMessage { data, _, _, error in handle(data, error) }
        } else {
            connection.receive(minimumIncompleteLength: 1, maximumLength: VISCACodec.maxReplyLength) {
                data, _, _, error in handle(data, error)
            }
        }
    }

    private func handle(_ data: Data?, _ error: Error?) {
        if let error = error as? NWError {
            finish(DeviceTransport.failure(error))
            return
        }
        guard let data, !data.isEmpty else {
            if link.transport == .tcp {
                finish(.failed(String(localized: "camera đóng kết nối"), .noAnswer))
            } else {
                receive()
            }
            return
        }
        let replies: [VISCAReply]
        if link.transport == .udp {
            replies = [VISCACodec.decodeReply(Array(data), framing: link.framing)]
        } else {
            let split = VISCACodec.splitReplies(buffer + Array(data), framing: link.framing)
            buffer = split.rest
            replies = split.replies
        }
        for reply in replies {
            switch VISCAExchange.step(after: reply, retried: retried) {
            case .done:
                sendNext()
                return
            case .resetAndRetry:
                retried = true
                link.resetSequence()
                if let reset = VISCACodec.resetSequence(framing: link.framing) {
                    connection?.send(content: Data(reset), completion: .idempotent)
                }
                write(link.frame(current))
                return
            case .failed(let failure):
                let fault: DeviceSendFault = failure == .busy ? .busy : .rejected
                finish(.failed(VISCAExchange.message(for: failure), fault))
                return
            case .wait:
                continue
            }
        }
        receive()
    }
}
