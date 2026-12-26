import Foundation

/// Dấu việc đang chạy trên luồng chính (TR.4 mục 1.2): việc nặng tự đặt một nhãn ("mở thư viện", "lưu bài hát"); bộ
/// canh đọc nhãn đang mở từ luồng khác khi phát hiện nghẽn.
///
/// Chỉ nhận `StaticString`, nên không ai lỡ đưa nội dung người dùng (tên bài, tên tệp) vào nhãn. Lồng nhau được;
/// nhãn trong cùng là nhãn được báo. Ghi và đọc an toàn từ nhiều luồng.
public final class ActivityMarker: @unchecked Sendable {
    /// Phiếu của một lần `begin`, đưa lại cho `end`.
    public struct Token: Sendable, Hashable {
        fileprivate let id: UInt64
    }

    private let lock = NSLock()
    private var open: [(id: UInt64, label: StaticString, module: LogModule?)] = []
    private var nextID: UInt64 = 1

    public init() {
        open.reserveCapacity(16)
    }

    /// Mở một nhãn việc. `module` là module làm việc này (`docs/ban-do-ma.md` mục 3), ghi vào bản ghi sự cố.
    public func begin(_ label: StaticString, module: LogModule? = nil) -> Token {
        lock.lock()
        defer { lock.unlock() }
        let id = nextID
        nextID &+= 1
        open.append((id, label, module))
        return Token(id: id)
    }

    /// Đóng nhãn. Đóng sai thứ tự hoặc đóng hai lần thì bỏ qua phần thừa, không sập.
    public func end(_ token: Token) {
        lock.lock()
        defer { lock.unlock() }
        if let last = open.last, last.id == token.id {
            open.removeLast()
        } else if let index = open.lastIndex(where: { $0.id == token.id }) {
            open.remove(at: index)
        }
    }

    /// Chạy `body` trong một nhãn việc.
    public func run<T>(_ label: StaticString, module: LogModule? = nil, _ body: () throws -> T) rethrows -> T {
        let token = begin(label, module: module)
        defer { end(token) }
        return try body()
    }

    /// Nhãn trong cùng đang mở, `nil` khi không có việc nào gắn nhãn.
    public var current: String? {
        lock.lock()
        let label = open.last?.label
        lock.unlock()
        return label.map { $0.description }
    }

    /// Module của nhãn trong cùng đang mở, `nil` khi không có nhãn hoặc nhãn không ghi module.
    public var currentModule: LogModule? {
        lock.lock()
        let module = open.last?.module
        lock.unlock()
        return module
    }

    /// Số nhãn đang mở (cho test).
    public var depth: Int {
        lock.lock()
        defer { lock.unlock() }
        return open.count
    }
}

/// Nhận lệnh gửi tới `ShowController`, trước khi lệnh được xử lý (TR.4). Mặc định không có ai nhận. Được gọi trên luồng
/// chính, nên phải trả về ngay.
public protocol CommandObserving: AnyObject, Sendable {
    func willApply(_ command: ShowCommand)
}

/// Bộ đệm vòng 20 lệnh gần nhất cho nhật ký sự cố (TR.4 mục 2).
///
/// Đường nóng (`record`) chỉ chép giá trị lệnh vào ô có sẵn, không cấp phát. Tên loại lệnh chỉ được tính khi đọc
/// (lúc có sự cố), và chỉ là tên trường hợp của `ShowCommand` (`goLive`, `next`), không bao giờ kèm tham số.
public final class CommandBreadcrumbs: @unchecked Sendable {
    public static let capacity = 20

    private let lock = NSLock()
    private var slots: [ShowCommand?]
    private var nextSlot = 0
    private var filled = 0

    public init() {
        slots = Array(repeating: nil, count: Self.capacity)
    }

    /// Ghi một lệnh.
    public func record(_ command: ShowCommand) {
        lock.lock()
        // Nhạc lặp sang vòng mới liên tục: một dấu là đủ, để 20 lệnh gần nhất vẫn còn lệnh của người điều khiển (B3).
        if case .advanceAudio = command, filled > 0,
            case .advanceAudio? = slots[(nextSlot - 1 + Self.capacity) % Self.capacity]
        {
            lock.unlock()
            return
        }
        slots[nextSlot] = command
        nextSlot = (nextSlot + 1) % Self.capacity
        filled = min(filled + 1, Self.capacity)
        lock.unlock()
    }

    /// Tên loại các lệnh đã ghi, cũ nhất trước, mới nhất ở cuối.
    public func names() -> [String] {
        lock.lock()
        let start = (nextSlot - filled + Self.capacity) % Self.capacity
        let commands = (0..<filled).compactMap { slots[(start + $0) % Self.capacity] }
        lock.unlock()
        return commands.map(Self.name(of:))
    }

    /// Tên trường hợp của lệnh, không kèm tham số.
    public static func name(of command: ShowCommand) -> String {
        if let label = Mirror(reflecting: command).children.first?.label {
            return label
        }
        // Trường hợp không có tham số: mô tả chính là tên.
        let text = String(describing: command)
        return String(text.prefix { $0 != "(" })
    }
}

extension CommandBreadcrumbs: CommandObserving {
    public func willApply(_ command: ShowCommand) {
        record(command)
    }
}
