import Foundation

// Tệp nguy hiểm: định dạng tệp (trường `cues` của `media/<id>.json`; docs/dinh-dang-tep.md mục 23). Chỉ cộng thêm.

/// Mốc trên video (N3b, ĐC10; `plans/giai-doan-3/N3-chinh-hinh-nguon-va-moc-video.md` phần B): tại một thời điểm
/// trong clip, Hệ thống tự gửi lời nhắn lên màn hình nhắc, chạy một Thao tác nhanh, sang trang hay sang mục kế.
///
/// Mốc lưu theo clip (`MediaAssetInfo.cues`), đặt một lần dùng mọi tuần. Chạy trong `ShowController` theo đồng hồ
/// trạng thái, bằng lệnh có sẵn; không thêm lệnh, không vào `ShowState`.
public struct MediaCue: Sendable, Hashable, Codable, Identifiable {
    /// Thời điểm của mốc.
    public enum Anchor: Sendable, Hashable {
        /// Giây tính từ đầu clip.
        case fromStart(Double)
        /// Giây tính lùi từ cuối clip ("còn 30 giây"); cần biết thời lượng.
        case fromEnd(Double)
    }

    /// Việc mốc làm.
    public enum Effect: Sendable, Hashable {
        /// Lời nhắn lên màn hình nhắc (không lên LED), tự xoá sau `hold` giây nếu lời nhắn vẫn là nó.
        case stageMessage(String, hold: Double)
        /// Chạy một Thao tác nhanh.
        case runMacro(UUID)
        /// Sang trang kế (như phím mũi tên phải).
        case nextSlide
        /// Sang mục chiếu được kế tiếp của chương trình đang chiếu.
        case nextItem
    }

    public static let maxCues = 32
    public static let maxMessageLength = 200
    public static let maxLabelLength = 60
    public static let holdRange: ClosedRange<Double> = 3...120
    public static let defaultHold: Double = 10

    public var id: UUID
    public var anchor: Anchor
    /// Nhãn hiện trên dải tua, tối đa 60 ký tự.
    public var label: String
    public var effect: Effect
    public var enabled: Bool
    /// Clip lặp: chạy ở mọi vòng hay chỉ vòng đầu (mặc định chỉ vòng đầu).
    public var everyLoop: Bool

    public init(
        id: UUID = UUID(), anchor: Anchor, label: String = "", effect: Effect, enabled: Bool = true,
        everyLoop: Bool = false
    ) {
        self.id = id
        self.anchor = anchor
        self.label = String(label.prefix(Self.maxLabelLength))
        self.effect = Self.normalized(effect)
        self.enabled = enabled
        self.everyLoop = everyLoop
    }

    static func normalized(_ effect: Effect) -> Effect {
        guard case .stageMessage(let text, let hold) = effect else { return effect }
        let seconds = hold.isFinite ? min(max(hold, holdRange.lowerBound), holdRange.upperBound) : defaultHold
        return .stageMessage(String(text.prefix(maxMessageLength)), hold: seconds)
    }

    /// Thời điểm tính từ đầu clip; `nil` khi mốc tính từ cuối mà chưa biết thời lượng, hoặc nằm ngoài clip.
    public func time(duration: Double?) -> Double? {
        let validDuration = duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let value: Double
        switch anchor {
        case .fromStart(let seconds):
            value = seconds
        case .fromEnd(let seconds):
            guard let validDuration else { return nil }
            value = validDuration - seconds
        }
        guard value.isFinite, value >= 0 else { return nil }
        if let validDuration, value > validDuration {
            return nil
        }
        return value
    }

    // MARK: - Mã hoá

    private enum CodingKeys: String, CodingKey {
        case id
        case at
        case fromEnd
        case label
        case effect
        case enabled
        case everyLoop
    }

    private enum EffectKeys: String, CodingKey {
        case type
        case text
        case hold
        case macroID
    }

    private enum EffectKind: String, Codable {
        case stageMessage
        case runMacro
        case nextSlide
        case nextItem
    }

    /// Mốc hỏng hoặc kiểu việc lạ (bản mới hơn ghi) ném lỗi; ``MediaAssetInfo`` bỏ riêng mốc đó.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let at = try container.decode(Double.self, forKey: .at)
        let fromEnd = (try? container.decodeIfPresent(Bool.self, forKey: .fromEnd)) ?? nil ?? false
        let effects = try container.nestedContainer(keyedBy: EffectKeys.self, forKey: .effect)
        let effect: Effect
        switch try effects.decode(EffectKind.self, forKey: .type) {
        case .stageMessage:
            let hold = ((try? effects.decodeIfPresent(Double.self, forKey: .hold)) ?? nil) ?? Self.defaultHold
            effect = .stageMessage(try effects.decode(String.self, forKey: .text), hold: hold)
        case .runMacro:
            effect = .runMacro(try effects.decode(UUID.self, forKey: .macroID))
        case .nextSlide:
            effect = .nextSlide
        case .nextItem:
            effect = .nextItem
        }
        self.init(
            id: ((try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? nil) ?? UUID(),
            anchor: fromEnd ? .fromEnd(at) : .fromStart(at),
            label: ((try? container.decodeIfPresent(String.self, forKey: .label)) ?? nil) ?? "",
            effect: effect,
            enabled: ((try? container.decodeIfPresent(Bool.self, forKey: .enabled)) ?? nil) ?? true,
            everyLoop: ((try? container.decodeIfPresent(Bool.self, forKey: .everyLoop)) ?? nil) ?? false)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        switch anchor {
        case .fromStart(let seconds):
            try container.encode(seconds, forKey: .at)
        case .fromEnd(let seconds):
            try container.encode(seconds, forKey: .at)
            try container.encode(true, forKey: .fromEnd)
        }
        try container.encode(label, forKey: .label)
        var effects = container.nestedContainer(keyedBy: EffectKeys.self, forKey: .effect)
        switch effect {
        case .stageMessage(let text, let hold):
            try effects.encode(EffectKind.stageMessage, forKey: .type)
            try effects.encode(text, forKey: .text)
            try effects.encode(hold, forKey: .hold)
        case .runMacro(let id):
            try effects.encode(EffectKind.runMacro, forKey: .type)
            try effects.encode(id, forKey: .macroID)
        case .nextSlide:
            try effects.encode(EffectKind.nextSlide, forKey: .type)
        case .nextItem:
            try effects.encode(EffectKind.nextItem, forKey: .type)
        }
        try container.encode(enabled, forKey: .enabled)
        if everyLoop {
            try container.encode(true, forKey: .everyLoop)
        }
    }
}

/// Lịch mốc thuần (N3b): mốc nào tới hạn khi vị trí phát đi từ `previous` tới `current`.
public enum MediaCueSchedule {
    /// Một mốc đã tính ra giây từ đầu clip.
    public struct ResolvedCue: Sendable, Hashable {
        public var cue: MediaCue
        public var time: Double
    }

    /// Mốc bật, tính được thời điểm, sắp theo thời điểm (bằng nhau thì theo thứ tự trong tệp).
    public static func resolved(_ cues: [MediaCue], duration: Double?) -> [ResolvedCue] {
        cues.enumerated()
            .compactMap { index, cue -> (Int, ResolvedCue)? in
                guard cue.enabled, let time = cue.time(duration: duration) else { return nil }
                return (index, ResolvedCue(cue: cue, time: time))
            }
            .sorted { $0.1.time == $1.1.time ? $0.0 < $1.0 : $0.1.time < $1.1.time }
            .map(\.1)
    }

    /// Mốc tới hạn trong `(previous, current]` theo vị trí **chưa quấn vòng**. `loopLength` (clip lặp) cho mốc
    /// `everyLoop` chạy ở mọi vòng; mốc khác chỉ vòng đầu. Lùi lại (`current <= previous`) không có mốc nào.
    public static func due(
        _ cues: [ResolvedCue], from previous: Double, to current: Double, loopLength: Double?
    ) -> [ResolvedCue] {
        guard previous.isFinite, current.isFinite, current > previous else { return [] }
        var result: [(Double, ResolvedCue)] = []
        let loop = loopLength.flatMap { $0.isFinite && $0 > 0.5 ? $0 : nil }
        for cue in cues {
            if cue.time > previous, cue.time <= current {
                result.append((cue.time, cue))
            }
            guard cue.cue.everyLoop, let loop else { continue }
            let firstLoop = max(1, Int(((previous - cue.time) / loop).rounded(.down)))
            var k = firstLoop
            while k <= firstLoop + 10_000 {
                let at = cue.time + Double(k) * loop
                if at > current { break }
                if at > previous {
                    result.append((at, cue))
                }
                k += 1
            }
        }
        return result.sorted { $0.0 < $1.0 }.map(\.1)
    }
}
