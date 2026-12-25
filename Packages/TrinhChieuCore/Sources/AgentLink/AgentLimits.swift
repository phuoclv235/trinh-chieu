import Foundation

/// Giới hạn tốc độ theo cửa sổ trượt cho một kết nối (TY.1 mục 4.9). Đồng hồ truyền vào để test.
public struct AgentRateLimiter: Sendable {
    public struct Rule: Sendable, Hashable {
        public var count: Int
        public var window: TimeInterval
    }

    /// Mọi lệnh: 20 trong 10 giây.
    public static let overall = Rule(count: 20, window: 10)
    /// Nhóm Soạn: 30 mỗi phút.
    public static let compose = Rule(count: 30, window: 60)
    /// Nhóm Lên Màn LED: 2 mỗi giây.
    public static let live = Rule(count: 2, window: 1)

    private var overallTimes: [TimeInterval] = []
    private var groupTimes: [AgentToolGroup: [TimeInterval]] = [:]

    public init() {}

    /// Ghi nhận nếu còn trong hạn mức; `false` thì lệnh bị từ chối và không tính.
    public mutating func admit(_ group: AgentToolGroup?, at now: TimeInterval) -> Bool {
        overallTimes = overallTimes.filter { now - $0 < Self.overall.window }
        guard overallTimes.count < Self.overall.count else { return false }
        if let group, let rule = Self.rule(for: group) {
            let times = (groupTimes[group] ?? []).filter { now - $0 < rule.window }
            guard times.count < rule.count else {
                groupTimes[group] = times
                return false
            }
            groupTimes[group] = times + [now]
        }
        overallTimes.append(now)
        return true
    }

    static func rule(for group: AgentToolGroup) -> Rule? {
        switch group {
        case .compose: compose
        case .live: live
        case .read, .preview: nil
        }
    }
}

/// Hằng số trần của kết nối.
public enum AgentLimits {
    /// Một dòng vào tối đa 1 MiB; quá thì đóng kết nối.
    public static let maxLineBytes = 1 << 20
    /// Chữ trong kết quả công cụ tối đa 64 KiB.
    public static let maxResultTextBytes = 64 << 10
    /// Số kết nối cùng lúc. Claude Desktop giữ tới hai cầu (cửa sổ chat và tác vụ nền), thêm một hai phiên Claude Code;
    /// quá trần thì kết nối mới nhận ``AgentHello/busyLine`` rồi bị đóng (TY.1 mục 4.9).
    public static let maxConnections = 4
    /// Số dòng Hoạt động gần đây giữ trong bộ nhớ.
    public static let activityCapacity = 200
}

/// Một dòng Hoạt động gần đây ở Cài đặt › Claude. Không chứa đối số (lời bài, câu tìm).
public struct AgentActivityEntry: Sendable, Hashable {
    public enum Result: String, Sendable, Hashable {
        case done, ignored, failed, refused
    }

    public var time: Date
    public var client: String
    public var tool: String
    public var result: Result
    /// Câu ngắn hiện cho bạn, ví dụ "Thêm 3 mục vào Buổi nhóm Chúa Nhật".
    public var summary: String

    public init(time: Date, client: String, tool: String, result: Result, summary: String) {
        self.time = time
        self.client = client
        self.tool = tool
        self.result = result
        self.summary = summary
    }
}

/// Vòng đệm Hoạt động gần đây, mới nhất cuối.
public struct AgentActivityLog: Sendable {
    public private(set) var entries: [AgentActivityEntry] = []
    public let capacity: Int

    public init(capacity: Int = AgentLimits.activityCapacity) {
        self.capacity = max(1, capacity)
    }

    public mutating func append(_ entry: AgentActivityEntry) {
        entries.append(entry)
        if entries.count > capacity {
            entries.removeFirst(entries.count - capacity)
        }
    }
}
