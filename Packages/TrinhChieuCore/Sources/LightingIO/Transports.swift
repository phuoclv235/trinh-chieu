import Foundation
import Lighting

/// Sức khoẻ của một đường gửi.
public enum TransportHealth: Sendable, Hashable {
    case ok
    /// Vẫn gửi nhưng vừa bỏ khung (bộ đệm đầy).
    case degraded(DMXIOError.Kind, since: Double)
    /// Không gửi được: mất thiết bị, mất mạng, chưa có quyền Mạng cục bộ.
    case down(DMXIOError.Kind, since: Double)

    public var isUp: Bool {
        if case .down = self { return false }
        return true
    }
}

/// Một đường gửi một Đường DMX ra khỏi máy (TL.2 mục 2.1). `send` không chặn, không ném; lỗi ghi vào `health`.
public protocol DMXTransport: AnyObject, Sendable {
    func send(frame: UniverseFrame, sequence: UInt8)
    var health: TransportHealth { get }
    /// Đóng. `sendFinal`: sACN gửi ba gói "luồng kết thúc" để trả quyền cho bàn khác; mặc định không gửi gì.
    func close(sendFinal: Bool)
}

/// Đồng hồ đơn điệu, giây.
public func monotonicSeconds() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }

/// Phần chung: giữ sức khoẻ dưới khoá. Chỉ các đường gửi trong module kế thừa.
public class HealthHolder: @unchecked Sendable {
    private let healthLock = NSLock()
    private var current: TransportHealth = .ok

    public var health: TransportHealth {
        healthLock.lock()
        defer { healthLock.unlock() }
        return current
    }

    func record(_ error: DMXIOError?, now: Double = monotonicSeconds()) {
        healthLock.lock()
        defer { healthLock.unlock() }
        guard let error else {
            current = .ok
            return
        }
        let since: Double
        switch current {
        case .ok: since = now
        case .degraded(_, let start), .down(_, let start): since = start
        }
        current = error.kind == .wouldBlock ? .degraded(error.kind, since: since) : .down(error.kind, since: since)
    }
}

/// sACN: multicast theo đường, hoặc gửi thẳng một máy.
public final class SACNTransport: HealthHolder, DMXTransport, @unchecked Sendable {
    private let sender: UDPSender?
    private let universe: Int
    private let host: String
    private let priority: UInt8
    private let cid: [UInt8]
    private let sourceName: String
    private let port: UInt16
    private let lock = NSLock()
    private var lastSlots: [UInt8] = []
    private var lastSequence: UInt8 = 0

    /// - Parameters:
    ///   - cid: 16 byte cố định theo máy (lưu ở thiết lập).
    ///   - port: chỉ test đổi (bên nhận giả trên cổng ngẫu nhiên).
    public init(
        universe: Int, unicastHost: String?, priority: Int, cid: [UInt8], sourceName: String = "Hệ thống",
        interface: String? = nil, port: UInt16 = SACNPacket.port
    ) {
        self.universe = universe
        self.port = port
        host = unicastHost ?? SACNPacket.multicastAddress(universe: universe)
        self.priority = UInt8(min(max(priority, 0), 200))
        self.cid = cid
        self.sourceName = sourceName
        var opened: UDPSender?
        var failure: DMXIOError?
        do { opened = try UDPSender(interface: interface) } catch let error as DMXIOError { failure = error } catch {}
        sender = opened
        super.init()
        if let failure { record(failure) }
    }

    public func send(frame: UniverseFrame, sequence: UInt8) {
        guard let sender else { return }
        let packet = SACNPacket.data(
            universe: universe, sequence: sequence, priority: priority, cid: cid, sourceName: sourceName,
            slots: frame.slots)
        record(sender.send(packet, to: host, port: port))
        lock.lock()
        lastSlots = frame.slots
        lastSequence = sequence
        lock.unlock()
    }

    public func close(sendFinal: Bool) {
        if sendFinal, let sender {
            lock.lock()
            let slots = lastSlots
            var sequence = lastSequence
            lock.unlock()
            for _ in 0..<3 {
                sequence = SACNPacket.nextSequence(sequence)
                sender.send(
                    SACNPacket.data(
                        universe: universe, sequence: sequence, priority: priority, cid: cid, sourceName: sourceName,
                        slots: slots, terminated: true), to: host, port: port)
            }
        }
        sender?.close()
    }
}

/// Art-Net: unicast tới bộ chuyển (hoặc địa chỉ phát rộng), cổng 6454.
public final class ArtNetTransport: HealthHolder, DMXTransport, @unchecked Sendable {
    private let sender: UDPSender?
    private let host: String
    private let portAddress: Int
    private let port: UInt16
    private let sequenceLock = NSLock()
    private var artSequence: UInt8 = 0

    public init(host: String, portAddress: Int, interface: String? = nil, port: UInt16 = ArtNetPacket.port) {
        self.host = host
        self.port = port
        self.portAddress = portAddress
        var opened: UDPSender?
        var failure: DMXIOError?
        do { opened = try UDPSender(interface: interface) } catch let error as DMXIOError { failure = error } catch {}
        sender = opened
        super.init()
        if let failure { record(failure) }
    }

    public func send(frame: UniverseFrame, sequence: UInt8) {
        guard let sender else { return }
        // Art-Net đếm 1...255 (0 là "không dùng số thứ tự") nên tự đếm, không theo số 0...255 của vòng gửi.
        sequenceLock.lock()
        artSequence = ArtNetPacket.nextSequence(artSequence)
        let artSequence = artSequence
        sequenceLock.unlock()
        record(
            sender.send(
                ArtNetPacket.dmx(universe: portAddress, sequence: artSequence, slots: frame.slots), to: host,
                port: port))
    }

    public func close(sendFinal: Bool) { sender?.close() }
}

/// Dây ENTTEC DMX USB Pro theo số sê-ri: ghi không chờ; mất thiết bị thì `.down` và tự mở lại mỗi giây (rớt thiết
/// bị ngoại vi thì cắm vào chạy tiếp liền, không phải khởi động lại).
public final class EnttecProTransport: HealthHolder, DMXTransport, @unchecked Sendable {
    /// Tìm đường dẫn cổng theo số sê-ri; ứng dụng truyền vào (macOS: IOKit, Linux test: đường dẫn `openpty`).
    public typealias Locator = @Sendable (String) -> String?

    public static let reopenInterval = 1.0

    private let serial: String
    private let locate: Locator
    private let lock = NSLock()
    private var port: SerialPort?
    private var lastAttempt = -Double.infinity

    public init(serial: String, locate: @escaping Locator) {
        self.serial = serial
        self.locate = locate
        super.init()
        reopenIfNeeded(now: monotonicSeconds())
    }

    public func send(frame: UniverseFrame, sequence: UInt8) {
        let now = monotonicSeconds()
        lock.lock()
        defer { lock.unlock() }
        reopenIfNeeded(now: now)
        guard let port else { return }
        let error = port.write(EnttecProPacket.sendDMX(slots: frame.slots))
        if let error, error.kind != .wouldBlock {
            // Mất thiết bị: đóng, nhịp sau (cách 1 giây) thử mở lại.
            port.close()
            self.port = nil
            lastAttempt = now
        }
        record(error, now: now)
    }

    /// Gọi khi đang giữ `lock` (hoặc trong init).
    private func reopenIfNeeded(now: Double) {
        guard port == nil, now - lastAttempt >= Self.reopenInterval else { return }
        lastAttempt = now
        guard let path = locate(serial) else {
            record(DMXIOError(kind: .deviceMissing, code: ENOENT, operation: "tìm dây \(serial)"), now: now)
            return
        }
        do {
            port = try SerialPort(path: path)
            record(nil, now: now)
        } catch let error as DMXIOError {
            record(error, now: now)
        } catch {
            record(DMXIOError(kind: .other, code: 0, operation: "mở \(path)"), now: now)
        }
    }

    public func close(sendFinal: Bool) {
        lock.lock()
        defer { lock.unlock() }
        port?.close()
        port = nil
        // Không mở lại sau khi đã đóng.
        lastAttempt = .infinity
    }
}

/// Bảng bộ chuyển Art-Net dò bằng ArtPoll (TL.2 mục 2.1). Thuần: ứng dụng gửi ArtPoll mỗi `pollInterval` giây và đưa
/// mọi gói nhận được vào ``process(_:at:)``.
public struct ArtNetDiscovery: Sendable {
    public static let pollInterval = 3.0
    public static let absentAfter = 10.0

    public struct Node: Sendable, Hashable {
        public var info: ArtNetNodeInfo
        public var lastSeen: Double
        public var isPresent: Bool
    }

    private var table: [String: Node] = [:]

    public init() {}

    /// Đưa một gói nhận được vào; gói không phải ArtPollReply hay hỏng thì bỏ qua.
    public mutating func process(_ bytes: [UInt8], at now: Double) {
        guard let info = ArtNetPacket.parsePollReply(bytes) else { return }
        table[info.ip] = Node(info: info, lastSeen: now, isPresent: true)
    }

    /// Các bộ chuyển đã thấy, xếp theo IP; quá `absentAfter` giây không trả lời thì đánh dấu vắng.
    public func nodes(at now: Double) -> [Node] {
        table.values.map { node in
            var copy = node
            copy.isPresent = now - node.lastSeen <= Self.absentAfter
            return copy
        }.sorted { $0.info.ip < $1.info.ip }
    }
}

/// Dò nguồn khác đang gửi vào cùng Đường DMX (PC grandMA2 còn bật, bàn khác): thấy gói sACN có CID khác hoặc ArtDmx từ
/// IP khác trong `window` giây qua thì báo.
public struct SourceConflictDetector: Sendable {
    public static let window = 3.0

    public struct Conflict: Sendable, Hashable {
        /// IP của máy gửi; với sACN kèm CID.
        public var source: String
        public var universe: Int
        public var lastSeen: Double
    }

    private let ownCID: [UInt8]
    private let ownAddresses: Set<String>
    private let universes: Set<Int>
    private var seen: [String: Conflict] = [:]

    /// - Parameters:
    ///   - ownCID: CID sACN của chính Hệ thống.
    ///   - ownAddresses: IP của máy này (gói ArtDmx từ đây là của mình).
    ///   - universes: các đường cần canh (sACN theo số đường, Art-Net theo Port-Address).
    public init(ownCID: [UInt8], ownAddresses: Set<String>, universes: Set<Int>) {
        self.ownCID = ownCID
        self.ownAddresses = ownAddresses
        self.universes = universes
    }

    public mutating func process(_ bytes: [UInt8], from address: String, at now: Double) {
        if bytes.count >= 126, bytes[4..<16].elementsEqual(SACNPacket.packetIdentifier) {
            let cid = Array(bytes[22..<38])
            let universe = Int(bytes[113]) << 8 | Int(bytes[114])
            guard cid != ownCID, universes.contains(universe) else { return }
            let key = "\(address) \(cid.map { String(format: "%02x", $0) }.joined())"
            seen[key] = Conflict(source: key, universe: universe, lastSeen: now)
        } else if bytes.count >= 18, bytes[0..<8].elementsEqual(ArtNetPacket.id), bytes[8] == 0x00, bytes[9] == 0x50 {
            let universe = Int(bytes[15] & 0x7F) << 8 | Int(bytes[14])
            guard !ownAddresses.contains(address), universes.contains(universe) else { return }
            seen[address] = Conflict(source: address, universe: universe, lastSeen: now)
        }
    }

    /// Nguồn lạ thấy trong `window` giây qua.
    public func conflicts(at now: Double) -> [Conflict] {
        seen.values.filter { now - $0.lastSeen <= Self.window }.sorted { $0.source < $1.source }
    }
}
