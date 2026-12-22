import Foundation

/// "Độ trễ phát" máy chủ lưu cho một máy con (TM.16, mục 5). Thiếu là tự chỉnh, chưa có mức nào. Đọc khoan dung.
public struct NodePlayoutSetting: Sendable, Hashable, Codable {
    public var mode: NodePlayoutMode
    /// Mili giây: số bạn chọn khi chỉnh tay, mức gần nhất Hệ thống đặt khi tự chỉnh; 0 là chưa đặt lần nào.
    public var delayMs: Int {
        didSet { delayMs = Self.clamped(delayMs) }
    }

    public init(mode: NodePlayoutMode = .auto, delayMs: Int = 0) {
        self.mode = mode
        self.delayMs = Self.clamped(delayMs)
    }

    private static func clamped(_ value: Int) -> Int {
        let range = NodePlayoutAdvisor.range
        return value <= 0 ? 0 : min(max(value, range.lowerBound), range.upperBound)
    }

    private enum CodingKeys: String, CodingKey {
        case mode = "playoutMode"
        case delayMs = "playoutMs"
    }

    public init(from decoder: any Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
            self.init()
            return
        }
        self.init(
            mode: ((try? container.decodeIfPresent(NodePlayoutMode.self, forKey: .mode)) ?? nil) ?? .auto,
            delayMs: ((try? container.decodeIfPresent(Int.self, forKey: .delayMs)) ?? nil) ?? 0)
    }
}

/// Máy chủ chọn độ trễ phát cho mọi máy con (TM.16), thuần: mỗi máy con đường xa một ``NodePlayoutAdvisor``. Tầng ứng
/// dụng gọi ``plan(nodes:settings:testDelayMs:isLive:now:)`` mỗi 5 giây, đưa từng ``Change`` vào
/// ``NodeHub/setPlayout(_:for:)`` và lưu ``Change/setting``. Máy con mạng nội bộ không bao giờ có trong kết quả.
public struct NodePlayoutPlanner: Sendable {
    public struct Node: Sendable, Hashable {
        public var nodeID: NodeID
        public var link: NodeLink
        /// `nil` khi chưa đo.
        public var stats: NodeLinkStats?

        public init(nodeID: NodeID, link: NodeLink, stats: NodeLinkStats? = nil) {
            self.nodeID = nodeID
            self.link = link
            self.stats = stats
        }

        /// Máy con không nối thì báo cáo cũ không nói gì về đường truyền lúc này.
        public init(status: NodeStatus) {
            self.init(nodeID: status.nodeID, link: status.link, stats: status.connected ? status.linkStats : nil)
        }
    }

    public struct Change: Sendable, Hashable {
        public var nodeID: NodeID
        public var delayMs: Int
        /// Mức đã đưa cho hub trước đó; `nil` là lần đầu.
        public var previousMs: Int?
        public var reason: NodePlayoutAdvisor.Reason
        /// Cài đặt cần lưu; `nil` khi không đổi (hay đang dùng khoá thử).
        public var setting: NodePlayoutSetting?

        public init(
            nodeID: NodeID, delayMs: Int, previousMs: Int? = nil, reason: NodePlayoutAdvisor.Reason = .unchanged,
            setting: NodePlayoutSetting? = nil
        ) {
            self.nodeID = nodeID
            self.delayMs = delayMs
            self.previousMs = previousMs
            self.reason = reason
            self.setting = setting
        }
    }

    private var advisors: [NodeID: NodePlayoutAdvisor] = [:]
    /// Mức gần nhất đã đưa cho hub.
    private var applied: [NodeID: Int] = [:]

    public init() {}

    /// Giá trị khoá thử (mili giây, số hay chữ số) cho mọi máy con đường xa; `nil` khi vắng hay không phải số.
    public static func testDelay(_ raw: Any?) -> Int? {
        let value = (raw as? Int) ?? (raw as? String).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        return value.map { NodePlayout.clamped($0) }
    }

    /// Có máy con đường xa chưa được đặt lần nào: lập ngay, không chờ nhịp 5 giây.
    public func needsFirstDelay(_ nodes: [Node]) -> Bool {
        nodes.contains { $0.link == .far && applied[$0.nodeID] == nil }
    }

    /// Lúc mở máy chủ, trước khi máy con nối: mức đã lưu, để lời chào đầu tiên đã mang đúng độ trễ. Hub tự bỏ qua máy
    /// nội bộ.
    public static func restore(
        nodes: [NodeID], settings: [NodeID: NodePlayoutSetting], testDelayMs: Int? = nil
    ) -> [Change] {
        var changes: [Change] = []
        for id in nodes.sorted() {
            guard let delayMs = testDelayMs ?? settings[id]?.delayMs, delayMs > 0 else {
                continue
            }
            changes.append(Change(nodeID: id, delayMs: delayMs))
        }
        return changes
    }

    /// Một lần xét mọi máy con. Chỉ trả máy con có gì đổi.
    public mutating func plan(
        nodes: [Node], settings: [NodeID: NodePlayoutSetting], testDelayMs: Int? = nil, isLive: Bool, now: Date
    ) -> [Change] {
        let far = nodes.filter { $0.link == .far }.sorted { $0.nodeID < $1.nodeID }
        let known = Set(far.map(\.nodeID))
        advisors = advisors.filter { known.contains($0.key) }
        applied = applied.filter { known.contains($0.key) }
        var changes: [Change] = []
        for node in far {
            let id = node.nodeID
            let previous = applied[id]
            if let testDelayMs {
                advisors[id] = nil
                applied[id] = testDelayMs
                if testDelayMs != previous {
                    changes.append(Change(nodeID: id, delayMs: testDelayMs, previousMs: previous))
                }
                continue
            }
            let setting = settings[id] ?? NodePlayoutSetting()
            var advisor = advisors[id] ?? NodePlayoutAdvisor()
            let advice = advisor.update(
                link: .far, stats: node.stats, current: setting.delayMs, mode: setting.mode, isLive: isLive, now: now)
            advisors[id] = advisor
            applied[id] = advice.delayMs
            var saved: NodePlayoutSetting?
            if advice.delayMs != setting.delayMs {
                saved = NodePlayoutSetting(mode: setting.mode, delayMs: advice.delayMs)
            }
            if saved != nil || advice.delayMs != previous {
                changes.append(
                    Change(
                        nodeID: id, delayMs: advice.delayMs, previousMs: previous, reason: advice.reason,
                        setting: saved))
            }
        }
        return changes
    }
}
