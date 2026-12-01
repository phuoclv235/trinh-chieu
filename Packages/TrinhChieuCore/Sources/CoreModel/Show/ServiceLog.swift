import Foundation

/// Loại sự kiện trong nhật ký buổi nhóm.
public enum ServiceLogEventType: String, Sendable, Hashable, Codable, CaseIterable {
    case goLive
    case clearLayer
    case clearAll
    case freeze
    case rehearsal
    /// Đổi Cảnh đầu ra của một đầu ra (TB.1).
    case setLook
    /// Bật phiên dịch (TP.1). Nhật ký không ghi nội dung phụ đề.
    case captionsStart
    /// Tắt phiên dịch.
    case captionsStop
    /// Tạm dừng (`enabled` = `true`) hoặc tiếp tục (`false`) phiên dịch.
    case captionsPause
}

/// Một sự kiện trong nhật ký buổi nhóm (xem `docs/dinh-dang-tep.md` mục 8).
public struct ServiceLogEvent: Sendable, Hashable, Codable {
    public var at: Date
    public var type: ServiceLogEventType
    public var itemID: UUID?
    public var presentationID: UUID?
    public var slideID: UUID?
    public var layer: LayerKind?
    /// Bật hay tắt, với `freeze`, `rehearsal` và `captionsPause`.
    public var enabled: Bool?
    /// Đầu ra đích, với `setLook`.
    public var target: OutputTarget?
    /// Mã Cảnh đầu ra, với `setLook`.
    public var lookID: UUID?
    /// Tên Cảnh đầu ra lúc đổi, với `setLook`.
    public var lookName: String?

    public init(
        at: Date, type: ServiceLogEventType, itemID: UUID? = nil, presentationID: UUID? = nil, slideID: UUID? = nil,
        layer: LayerKind? = nil, enabled: Bool? = nil, target: OutputTarget? = nil, lookID: UUID? = nil,
        lookName: String? = nil
    ) {
        self.at = at
        self.type = type
        self.itemID = itemID
        self.presentationID = presentationID
        self.slideID = slideID
        self.layer = layer
        self.enabled = enabled
        self.target = target
        self.lookID = lookID
        self.lookName = lookName
    }
}

/// Tệp nhật ký buổi nhóm (`logs/<yyyy-mm-dd>-<uuid>.json`).
public struct ServiceLog: Sendable, Hashable, Codable {
    public var schemaVersion: Int
    public var planID: UUID?
    public var startedAt: Date
    public var events: [ServiceLogEvent]

    public init(
        schemaVersion: Int = DocumentMigration.currentSchemaVersion, planID: UUID? = nil, startedAt: Date,
        events: [ServiceLogEvent] = []
    ) {
        self.schemaVersion = schemaVersion
        self.planID = planID
        self.startedAt = startedAt
        self.events = events
    }
}

/// Nơi nhận sự kiện nhật ký. Bản ghi đĩa làm ở T1.3.
@MainActor public protocol ServiceLogSink: AnyObject {
    func record(_ event: ServiceLogEvent)
}

/// Nhật ký giữ trong bộ nhớ, dùng cho test.
@MainActor public final class InMemoryServiceLog: ServiceLogSink {
    public private(set) var events: [ServiceLogEvent] = []

    public init() {}

    public func record(_ event: ServiceLogEvent) {
        events.append(event)
    }
}
