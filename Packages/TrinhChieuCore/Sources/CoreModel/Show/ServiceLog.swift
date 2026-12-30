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
    /// Bật (`enabled` = `true`) hoặc tắt nguồn vào làm nền (TZ.3); `inputID` là mã nguồn.
    case inputLive
    /// Tắt (`enabled` = `true`) hoặc bật lại (`false`) tiếng media (T1.15).
    case mediaMuted
    /// Bật (`enabled` = `true`) hoặc tắt Khoá khi đang nhóm (TD.2).
    case lock
    /// Bắt đầu phát một bản ở lớp Âm thanh (T1.18); `mediaID` là bản, `itemID` là mục khi nhạc của mục tự phát.
    case audioPlay
    /// Dừng lớp Âm thanh bằng lệnh; `mediaID` là bản đang phát (nếu có).
    case audioStop
    /// Ghim media vào lớp (T1.17): `layer` là `background` hoặc `overlay`, `mediaID` là media; thiếu `mediaID` là bỏ
    /// ghim. Nền tự nhả khi sang mục có nền riêng cũng ghi (không `mediaID`).
    case layerMedia
    /// Một video phát hết hoặc hỏng hẳn (T1.19): `layer` là nơi chạy (`slide` là phần tử trong trang), `mediaID` là
    /// video, `endAction` là việc đã làm, `failed` là `true` khi hỏng.
    case mediaEnd
    /// Tạm dừng (`enabled` = `true`) hoặc phát tiếp (`false`) video ghim ở `layer` (T1.22); `mediaID` là video,
    /// `position` là vị trí (giây từ đầu clip) lúc bấm.
    case layerPause
    /// Tua video ghim ở `layer` (T1.24); `mediaID` là video, `position` là đích, `fromPosition` là vị trí lúc bấm.
    case layerSeek
}

/// Một sự kiện trong nhật ký buổi nhóm (xem `docs/dinh-dang-tep.md` mục 8).
public struct ServiceLogEvent: Sendable, Hashable, Codable {
    public var at: Date
    public var type: ServiceLogEventType
    public var itemID: UUID?
    public var presentationID: UUID?
    public var slideID: UUID?
    public var layer: LayerKind?
    /// Bật hay tắt, với `freeze`, `rehearsal`, `captionsPause`, `inputLive`, `mediaMuted` và `lock`.
    public var enabled: Bool?
    /// Đầu ra đích, với `setLook`.
    public var target: OutputTarget?
    /// Mã Cảnh đầu ra, với `setLook`.
    public var lookID: UUID?
    /// Tên Cảnh đầu ra lúc đổi, với `setLook`.
    public var lookName: String?
    /// Mã nguồn vào, với `inputLive`.
    public var inputID: InputSourceID?
    /// Mã bản nhạc, với `audioPlay` và `audioStop`; mã media, với `layerMedia`.
    public var mediaID: MediaID?
    /// `true` khi sự kiện do hành động theo trang, Thao tác nhanh gắn vào trang hay tự sang trang gây ra (TD.4).
    /// Thiếu là bấm tay.
    public var fromSlide: Bool?
    /// Việc đã làm khi video phát hết, với `mediaEnd` (T1.19).
    public var endAction: EndAction?
    /// `true` khi video hỏng hẳn, với `mediaEnd`.
    public var failed: Bool?
    /// Vị trí (giây từ đầu clip), với `layerPause`; đích tua, với `layerSeek`.
    public var position: Double?
    /// Vị trí lúc bấm tua (giây từ đầu clip), với `layerSeek` (T1.24).
    public var fromPosition: Double?
    /// Địa chỉ Kinh Thánh chiếu nhanh (ngoài chương trình), với `goLive` (L6). Media chiếu thẳng ghi ở `mediaID`.
    public var reference: String?

    public init(
        at: Date, type: ServiceLogEventType, itemID: UUID? = nil, presentationID: UUID? = nil, slideID: UUID? = nil,
        layer: LayerKind? = nil, enabled: Bool? = nil, target: OutputTarget? = nil, lookID: UUID? = nil,
        lookName: String? = nil, inputID: InputSourceID? = nil, mediaID: MediaID? = nil, fromSlide: Bool? = nil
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
        self.inputID = inputID
        self.mediaID = mediaID
        self.fromSlide = fromSlide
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

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, planID, startedAt, events
    }

    /// Một sự kiện đọc ra lỗi (kiểu lạ của bản mới hơn, trường hỏng) chỉ bỏ sự kiện đó; cả buổi không mất khỏi lịch
    /// sử (L16).
    private struct Lossy: Decodable {
        var event: ServiceLogEvent?
        init(from decoder: any Decoder) throws {
            event = try? ServiceLogEvent(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        planID = try container.decodeIfPresent(UUID.self, forKey: .planID)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        events = (try container.decodeIfPresent([Lossy].self, forKey: .events) ?? []).compactMap(\.event)
    }
}

/// Nơi nhận sự kiện nhật ký. Bản ghi đĩa làm ở T1.3.
@MainActor public protocol ServiceLogSink: AnyObject {
    func record(_ event: ServiceLogEvent)
    /// Như ``record(_:)``, kèm chương trình đang lên màn (`ShowState.activePlanID`) để nhật ký gắn với chương trình
    /// (dò lỗi 25/12, T9). Mặc định bỏ qua chương trình.
    func record(_ event: ServiceLogEvent, planID: UUID?)
}

extension ServiceLogSink {
    public func record(_ event: ServiceLogEvent, planID: UUID?) {
        record(event)
    }
}

/// Nhật ký giữ trong bộ nhớ, dùng cho test.
@MainActor public final class InMemoryServiceLog: ServiceLogSink {
    public private(set) var events: [ServiceLogEvent] = []

    public init() {}

    public func record(_ event: ServiceLogEvent) {
        events.append(event)
    }
}
