import Foundation

/// Hộp giữ "Cho nối từ xa qua VPN" đang áp (TM.14, mục 4.1): luồng chính ghi khi cài đặt đổi, hàng đợi mạng của máy chủ
/// web và máy nhận OSC đọc ở từng kết nối, từng gói. Mặc định tắt.
public final class RemoteAccessBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: RemoteAccess

    public init(_ access: RemoteAccess = .off) {
        stored = access
    }

    public var value: RemoteAccess { lock.withLock { stored } }

    /// Đặt bản mới; `false` khi không đổi gì.
    @discardableResult
    public func set(_ access: RemoteAccess) -> Bool {
        lock.withLock {
            guard stored != access else {
                return false
            }
            stored = access
            return true
        }
    }

    /// Máy gọi được gửi lệnh điều khiển (OSC): chỉ mạng nội bộ, dải VPN đang bật thì không. Tắt thì y như
    /// ``PeerPolicy/isLocal(_:)``.
    public func allowsControl(_ address: String) -> Bool {
        PeerPolicy.origin(address, access: value) == .local
    }
}

extension RemoteAccess {
    /// Bản được áp: `testField` (khoá `UserDefaults` để thử khi chưa có giao diện) có mặt thì một mình nó quyết định,
    /// các dải cách nhau dấu phẩy; rỗng hay có dải sai thì **tắt**. Không có khoá thì theo cài đặt đã lưu.
    public static func effective(saved: RemoteAccess, testField: String?) -> RemoteAccess {
        guard let testField else {
            return saved
        }
        guard case .success(let ranges) = parse(testField), !ranges.isEmpty else {
            return .off
        }
        return RemoteAccess(enabled: true, ranges: ranges)
    }
}

/// Trần kết nối của máy gọi ở dải VPN (TM.14, mục 4.4): trước khi biết là máy con nào thì tính theo địa chỉ, xác thực xong
/// thì tính theo thiết bị (bộ định tuyến VPN có thể dồn nhiều máy con về một địa chỉ). Máy nội bộ không đi qua đây.
public final class RemoteConnectionLimiter: @unchecked Sendable {
    /// Luồng sự kiện, đồng hồ, báo cáo, 4 nguồn vào, tiếng, 2 lượt media, dư 2.
    public static let maxConnections = 12

    /// Chỗ của một kết nối.
    public struct Ticket: Sendable, Hashable {
        fileprivate var id: UInt64
    }

    private enum Owner: Hashable {
        case address(String)
        case device(String)
    }

    private let lock = NSLock()
    private let limit: Int
    private var owners: [UInt64: Owner] = [:]
    private var counts: [Owner: Int] = [:]
    private var nextID: UInt64 = 0

    public init(limit: Int = RemoteConnectionLimiter.maxConnections) {
        self.limit = max(limit, 1)
    }

    /// Kết nối mới; `nil` khi địa chỉ đã đủ kết nối chưa xác thực (bên gọi đóng ngay).
    public func open(address: String) -> Ticket? {
        lock.withLock {
            let owner = Owner.address(address)
            guard counts[owner, default: 0] < limit else {
                return nil
            }
            nextID += 1
            owners[nextID] = owner
            counts[owner, default: 0] += 1
            return Ticket(id: nextID)
        }
    }

    /// Kết nối đã xác thực là của thiết bị này: trả chỗ của địa chỉ. `false` khi thiết bị đã đủ kết nối (chỗ giữ theo địa
    /// chỉ tới khi ``close(_:)``) hay kết nối đã đóng.
    public func identify(_ ticket: Ticket, device: String) -> Bool {
        lock.withLock {
            guard let current = owners[ticket.id] else {
                return false
            }
            let owner = Owner.device(device)
            if current == owner {
                return true
            }
            guard counts[owner, default: 0] < limit else {
                return false
            }
            release(current)
            owners[ticket.id] = owner
            counts[owner, default: 0] += 1
            return true
        }
    }

    /// Gọi nhiều lần không sao.
    public func close(_ ticket: Ticket) {
        lock.withLock {
            if let owner = owners.removeValue(forKey: ticket.id) {
                release(owner)
            }
        }
    }

    private func release(_ owner: Owner) {
        let left = counts[owner, default: 0] - 1
        counts[owner] = left > 0 ? left : nil
    }
}

/// Gộp các lần từ chối thành tối đa một dòng nhật ký mỗi phút (TM.14, mục 4.2). Chỉ đếm, không giữ địa chỉ.
public struct RefusalLog: Sendable, Hashable {
    public static let interval: TimeInterval = 60

    private var count = 0
    private var writtenAt: TimeInterval?

    public init() {}

    /// Vừa từ chối một lần: số lần từ dòng trước nếu tới lúc ghi, không thì `nil`.
    public mutating func note(now: TimeInterval) -> Int? {
        count += 1
        if let writtenAt, now - writtenAt < Self.interval {
            return nil
        }
        defer { count = 0 }
        writtenAt = now
        return count
    }
}
