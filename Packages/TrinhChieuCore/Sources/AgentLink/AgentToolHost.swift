import Foundation

/// Cài đặt Kết nối Claude (TY.1 mục 4). Ứng dụng lưu ở `AppSettings.agentLink`; không vào `.tccfg`.
public struct AgentLinkSettings: Sendable, Hashable, Codable {
    /// Công tắc tổng. Mặc định tắt.
    public var enabled: Bool
    public var groups: Set<AgentToolGroup>
    /// Khách được "Luôn cho phép" (theo `clientInfo.name`).
    public var trustedClients: [String]

    public init(
        enabled: Bool = false, groups: Set<AgentToolGroup> = AgentToolGroup.defaultEnabled,
        trustedClients: [String] = []
    ) {
        self.enabled = enabled
        self.groups = groups
        self.trustedClients = trustedClients
    }

    public static let off = AgentLinkSettings()

    enum CodingKeys: String, CodingKey {
        case enabled, groups, trustedClients
    }

    /// Thiếu trường nào lấy mặc định của trường đó; nhóm lạ (bản mới hơn) bị bỏ.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? container.decode(Bool.self, forKey: .enabled)) ?? false
        let raw = (try? container.decode([String].self, forKey: .groups))
        groups = raw.map { Set($0.compactMap(AgentToolGroup.init(rawValue:))) } ?? AgentToolGroup.defaultEnabled
        trustedClients = (try? container.decode([String].self, forKey: .trustedClients)) ?? []
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(AgentToolGroup.allCases.filter(groups.contains).map(\.rawValue), forKey: .groups)
        try container.encode(trustedClients, forKey: .trustedClients)
    }
}

/// Điều phiên cần biết trước mỗi lệnh. Ứng dụng đọc từ `AppSettings` và `ShowState`.
public struct AgentGate: Sendable, Hashable {
    public var settings: AgentLinkSettings
    public var locked: Bool

    public init(settings: AgentLinkSettings, locked: Bool = false) {
        self.settings = settings
        self.locked = locked
    }
}

/// Người dùng đã cho khách này kết nối chưa (thẻ "Claude muốn kết nối").
public enum AgentApproval: Sendable, Hashable {
    case allowed
    /// Thẻ đang hiện, chờ bạn bấm.
    case pending
    case denied
}

/// Kết quả một lời gọi công cụ.
public struct AgentToolOutcome: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        case done
        /// Hệ thống không làm, lý do là mã ngắn (`locked`, `unavailable`, `not-found`…).
        case ignored(reason: String)
        case failed
    }

    public var kind: Kind
    /// Một hai câu tiếng Việt cho Claude đọc lại cho bạn.
    public var text: String
    public var structured: AgentJSON
    /// Mục chương trình vừa thêm (để `remove_plan_item` chỉ gỡ được mục của phiên).
    public var addedItems: [AgentPlanItemRef]

    public init(kind: Kind, text: String, structured: AgentJSON = [:], addedItems: [AgentPlanItemRef] = []) {
        self.kind = kind
        self.text = text
        self.structured = structured
        self.addedItems = addedItems
    }

    public static func done(_ text: String, _ structured: AgentJSON = [:], added: [AgentPlanItemRef] = []) -> Self {
        AgentToolOutcome(kind: .done, text: text, structured: structured, addedItems: added)
    }

    public static func ignored(_ reason: String, _ text: String) -> Self {
        AgentToolOutcome(
            kind: .ignored(reason: reason), text: text, structured: ["result": "ignored", "reason": .string(reason)])
    }

    public static func failed(_ text: String) -> Self {
        AgentToolOutcome(kind: .failed, text: text, structured: ["result": "failed"])
    }

    public var isError: Bool {
        if case .done = kind { return false }
        return true
    }
}

public struct AgentPlanItemRef: Sendable, Hashable {
    public var planID: UUID
    public var itemID: UUID

    public init(planID: UUID, itemID: UUID) {
        self.planID = planID
        self.itemID = itemID
    }
}

/// Phần ứng dụng cài đặt: đọc thư viện, sửa chương trình, gửi lệnh trình chiếu (PR 2).
///
/// Mọi hàm chạy được từ luồng nền; ứng dụng tự chuyển việc sang luồng chính và có hạn giờ (TY.1, độ bền).
public protocol AgentToolHost: Sendable {
    func gate() async -> AgentGate
    /// Gọi mỗi lệnh cho tới khi trả `.allowed`; lần đầu thì hiện thẻ cho phép.
    func approval(for client: AgentClientInfo) async -> AgentApproval
    func run(_ call: AgentCall, client: AgentClientInfo) async -> AgentToolOutcome
}
