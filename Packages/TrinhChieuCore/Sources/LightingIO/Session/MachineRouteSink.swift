import Foundation
import Lighting

/// Nằm giữa bộ điều phối và vòng gửi (TL.5 mục 3.3): dây là của máy, không phải của thư viện, nên trước khi giao ảnh
/// chụp, thay `rig.routes` bằng **một** đường xuất cố định (mã hằng, Đường DMX 1, `.enttecPro` theo tên dây đang chọn).
/// `rig.routes` trong tệp giữ nguyên, không dùng ở bản gọn.
///
/// Đổi dây thì giao lại ảnh chụp cuối với đường xuất mới để vòng gửi dựng lại đường gửi; chưa từng có ảnh chụp thì không
/// giao gì (quy tắc an toàn 2).
public final class MachineRouteSink: LightingSnapshotSink, @unchecked Sendable {
    /// Mã cố định của đường xuất máy: vòng gửi không dựng lại đường gửi qua các ảnh chụp.
    public static let routeID = UUID(uuidString: "6C1A0000-0000-4000-8005-000000000001") ?? UUID()
    /// Bản gọn chỉ gửi Đường DMX 1.
    public static let universe = 1

    private let target: any LightingSnapshotSink
    private let lock = NSLock()
    private var cableName = ""
    private var last: LightingSnapshot?

    public init(target: any LightingSnapshotSink) {
        self.target = target
    }

    /// Đường xuất máy cho dây `name` (chuỗi rỗng: chưa có dây, đường gửi báo vắng).
    public static func route(cable name: String) -> OutputRoute {
        OutputRoute(id: routeID, universe: universe, destination: .enttecPro(serial: name, port: 1))
    }

    /// Đã giao ít nhất một ảnh chụp (đã có nguồn).
    public var hasSubmitted: Bool {
        lock.lock()
        defer { lock.unlock() }
        return last != nil
    }

    /// Dây đang gắn vào đường xuất máy.
    public var cable: String {
        lock.lock()
        defer { lock.unlock() }
        return cableName
    }

    public func submit(_ snapshot: LightingSnapshot) {
        lock.lock()
        last = snapshot
        let name = cableName
        lock.unlock()
        target.submit(Self.rewrite(snapshot, cable: name))
    }

    /// Đổi dây. Có ảnh chụp thì giao lại ngay với đường xuất mới.
    public func setCable(_ name: String) {
        lock.lock()
        guard name != cableName else {
            lock.unlock()
            return
        }
        cableName = name
        let snapshot = last
        lock.unlock()
        if let snapshot { target.submit(Self.rewrite(snapshot, cable: name)) }
    }

    static func rewrite(_ snapshot: LightingSnapshot, cable: String) -> LightingSnapshot {
        var copy = snapshot
        copy.rig.routes = [route(cable: cable)]
        return copy
    }
}

/// Bọc đường gửi để phiên biết khi nào vòng gửi đã đóng hết, và chặn mọi gói sau khi phiên dừng (vòng gửi có thể còn dở
/// một nhịp lúc dừng: gói của nhịp đó bị bỏ, không ra dây).
final class TrackedTransport: DMXTransport, @unchecked Sendable {
    private let inner: any DMXTransport
    private let counter: OpenTransportCounter

    init(_ inner: any DMXTransport, counter: OpenTransportCounter) {
        self.inner = inner
        self.counter = counter
        counter.opened()
    }

    var health: TransportHealth { inner.health }

    func send(frame: UniverseFrame, sequence: UInt8) {
        counter.whileOpen { inner.send(frame: frame, sequence: sequence) }
    }

    func close(sendFinal: Bool) {
        inner.close(sendFinal: sendFinal)
        counter.closed()
    }
}

/// Đếm đường gửi đang mở và giữ cổng chặn gói của phiên.
final class OpenTransportCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var gateClosed = false

    var open: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    /// Phiên đã dừng: không dựng đường gửi mới, không gửi gói nào nữa.
    var isGateClosed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return gateClosed
    }

    func opened() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    func closed() {
        lock.lock()
        count = max(0, count - 1)
        lock.unlock()
    }

    /// Chạy `body` khi cổng còn mở; giữ khoá để sau ``closeGate()`` không còn gói nào đang dở.
    func whileOpen(_ body: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard !gateClosed else { return }
        body()
    }

    func closeGate() {
        lock.lock()
        gateClosed = true
        lock.unlock()
    }
}
