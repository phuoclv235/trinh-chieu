import CoreModel
import Foundation

/// Điều người dự được thấy trên trang hội chúng (TI.1 mục 3.1). Chỉ gồm thứ đang hiện trên Màn LED: không ghi chú
/// trang, không trang kế, không chữ Màn hình nhắc, lớp phủ hay phụ đề.
public struct AudienceState: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Hashable, Codable {
        case song, scripture, text, blank
    }

    /// Tăng mỗi khi nội dung đổi; trang dùng làm `ETag` của `/live/state`.
    public var revision: Int
    public var kind: Kind
    /// Tên bài hát hoặc địa chỉ Kinh Thánh ("Giăng 3:16-17"); `nil` khi `blank`.
    public var title: String?
    /// Chữ của trang đang chiếu, mỗi phần tử một dòng; rỗng khi `blank`.
    public var lines: [String]
    /// Dòng song ngữ (phần sau dòng `//`), nếu có.
    public var secondary: [String]
    /// Mục chương trình đang diễn ra.
    public var itemTitle: String?
    /// Tên các mục chương trình, khi cài đặt cho hiện.
    public var program: [String]?
    public var programIndex: Int?
    /// Đường dẫn trang phụ đề dịch (TP.7) khi trang đó bật.
    public var captionsPath: String?
    /// Đang nhận lời nhắn hội chúng (PR 2).
    public var messagesOpen: Bool
    /// Tên Hội Thánh ở đầu trang (TP.7, Cài đặt › Tương tác); `nil` thì trang ghi "Buổi nhóm".
    public var church: String?

    public init(
        revision: Int = 0, kind: Kind = .blank, title: String? = nil, lines: [String] = [], secondary: [String] = [],
        itemTitle: String? = nil, program: [String]? = nil, programIndex: Int? = nil, captionsPath: String? = nil,
        messagesOpen: Bool = false, church: String? = nil
    ) {
        self.revision = revision
        self.kind = kind
        self.title = title
        self.lines = lines
        self.secondary = secondary
        self.itemTitle = itemTitle
        self.program = program
        self.programIndex = programIndex
        self.captionsPath = captionsPath
        self.messagesOpen = messagesOpen
        self.church = church
    }

    /// Trạng thái lúc chưa có gì: trang hiện "Đang chờ nội dung".
    public static let empty = AudienceState()

    /// Cùng nội dung (bỏ qua `revision`).
    public func sameContent(as other: AudienceState) -> Bool {
        var copy = other
        copy.revision = revision
        return copy == self
    }

    /// JSON một dòng, khoá xếp theo tên (ổn định cho test và `ETag`).
    public var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else {
            return "{}"
        }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Cài đặt của trang hội chúng. Giải mã khoan dung: thiếu hay sai trường nào thì lấy mặc định trường đó.
public struct AudienceSettings: Sendable, Hashable, Codable {
    public static let viewerRange = 10...1_000

    public var enabled = false
    public var showSongs = true
    public var showScripture = true
    /// Trang thường (thông báo...) mặc định không phát.
    public var showOtherSlides = false
    public var showProgram = false
    /// Nhận lời nhắn hội chúng (PR 2).
    public var messagesEnabled = false
    public var maxViewers = 300 {
        didSet { maxViewers = Self.clampViewers(maxViewers) }
    }
    /// Tên Hội Thánh ở đầu trang phụ đề và trang hội chúng (TP.7, mẫu `design/settings-church-name.html` phương án A,
    /// Phuoc chọn 2026-12-23). Lưu theo máy; trống thì trang chỉ hiện tên buổi nhóm.
    public var churchName = ""

    /// Quá số ký tự này thì ô đếm chuyển vàng chanh (điện thoại nhỏ cắt bớt).
    public static let churchNameSuggested = 48
    /// Trần số ký tự ô nhập nhận.
    public static let churchNameLimit = 80

    public init(
        enabled: Bool = false, showSongs: Bool = true, showScripture: Bool = true, showOtherSlides: Bool = false,
        showProgram: Bool = false, messagesEnabled: Bool = false, maxViewers: Int = 300, churchName: String = ""
    ) {
        self.enabled = enabled
        self.showSongs = showSongs
        self.showScripture = showScripture
        self.showOtherSlides = showOtherSlides
        self.showProgram = showProgram
        self.messagesEnabled = messagesEnabled
        self.maxViewers = Self.clampViewers(maxViewers)
        self.churchName = Self.clampChurchName(churchName)
    }

    /// Cắt ô nhập về ``churchNameLimit`` ký tự.
    public static func clampChurchName(_ value: String) -> String {
        String(value.prefix(churchNameLimit))
    }

    /// Tên gửi lên trang: bỏ ký tự điều khiển, gộp khoảng trắng, bỏ khoảng trắng hai đầu; trống thì `nil`.
    public var displayChurchName: String? {
        let cleaned = churchName.precomposedStringWithCanonicalMapping.unicodeScalars
            .map { CharacterSet.controlCharacters.contains($0) ? " " : String($0) }
            .joined()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return cleaned.isEmpty ? nil : String(cleaned.prefix(Self.churchNameLimit))
    }

    static func clampViewers(_ value: Int) -> Int {
        min(max(value, viewerRange.lowerBound), viewerRange.upperBound)
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, showSongs, showScripture, showOtherSlides, showProgram, messagesEnabled, maxViewers, churchName
    }

    public init(from decoder: any Decoder) throws {
        let fallback = AudienceSettings()
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
            self = fallback
            return
        }
        func flag(_ key: CodingKeys, _ value: Bool) -> Bool {
            (try? container.decodeIfPresent(Bool.self, forKey: key)) ?? value
        }
        self.init(
            enabled: flag(.enabled, fallback.enabled), showSongs: flag(.showSongs, fallback.showSongs),
            showScripture: flag(.showScripture, fallback.showScripture),
            showOtherSlides: flag(.showOtherSlides, fallback.showOtherSlides),
            showProgram: flag(.showProgram, fallback.showProgram),
            messagesEnabled: flag(.messagesEnabled, fallback.messagesEnabled),
            maxViewers: (try? container.decodeIfPresent(Int.self, forKey: .maxViewers)) ?? fallback.maxViewers,
            churchName: (try? container.decodeIfPresent(String.self, forKey: .churchName)) ?? fallback.churchName)
    }
}

/// Bản chép gọn do ứng dụng điền khi trang chiếu đổi (giống `RemoteStateInput`). Không có trường ghi chú hay chữ Màn
/// hình nhắc: dựng từ `Slide` thì chỉ lấy ``CoreModel/Slide/plainText``.
public struct AudienceInput: Sendable, Hashable {
    public enum ItemKind: String, Sendable, Hashable {
        case song, scripture, other
    }

    public var itemKind: ItemKind
    /// Tên bài hát hoặc địa chỉ Kinh Thánh.
    public var title: String?
    /// Chữ trang đang lên Màn LED.
    public var text: String
    public var itemTitle: String?
    public var program: [String]
    public var programIndex: Int?
    public var captionsPath: String?
    public var messagesOpen: Bool
    /// Đóng băng.
    public var frozen: Bool
    /// Tập dượt: không phát gì.
    public var rehearsal: Bool
    /// Lớp Trang chiếu trống (đã xoá chữ).
    public var slideLayerEmpty: Bool

    public init(
        itemKind: ItemKind = .other, title: String? = nil, text: String = "", itemTitle: String? = nil,
        program: [String] = [], programIndex: Int? = nil, captionsPath: String? = nil, messagesOpen: Bool = false,
        frozen: Bool = false, rehearsal: Bool = false, slideLayerEmpty: Bool = false
    ) {
        self.itemKind = itemKind
        self.title = title
        self.text = text
        self.itemTitle = itemTitle
        self.program = program
        self.programIndex = programIndex
        self.captionsPath = captionsPath
        self.messagesOpen = messagesOpen
        self.frozen = frozen
        self.rehearsal = rehearsal
        self.slideLayerEmpty = slideLayerEmpty
    }

    /// Dựng từ trang đang lên: chỉ chữ các phần tử chữ, không ghi chú trang.
    public init(
        slide: Slide?, itemKind: ItemKind, title: String? = nil, itemTitle: String? = nil, program: [String] = [],
        programIndex: Int? = nil, frozen: Bool = false, rehearsal: Bool = false
    ) {
        self.init(
            itemKind: itemKind, title: title, text: slide?.plainText ?? "", itemTitle: itemTitle, program: program,
            programIndex: programIndex, frozen: frozen, rehearsal: rehearsal, slideLayerEmpty: slide == nil)
    }
}

/// Dựng ``AudienceState`` từ ``AudienceInput`` (thuần, rẻ: chạy mỗi lần trang chiếu đổi).
public enum AudienceStateBuilder {
    /// Trần số ký tự chữ trang (cả hai phần song ngữ).
    public static let maxCharacters = 1_200
    /// Trần độ dài tên bài, tên mục.
    public static let maxTitle = 120
    /// Trần số mục chương trình gửi đi.
    public static let maxProgram = 60

    public static func build(
        _ input: AudienceInput, settings: AudienceSettings, previous: AudienceState?
    ) -> AudienceState {
        var state = content(input, settings: settings)
        state.church = settings.displayChurchName
        let base = previous ?? .empty
        state.revision = state.sameContent(as: base) ? base.revision : base.revision + 1
        return state
    }

    static func content(_ input: AudienceInput, settings: AudienceSettings) -> AudienceState {
        // Tập dượt: không phát gì, kể cả tên mục và chương trình.
        guard !input.rehearsal else {
            return .empty
        }
        var state = AudienceState()
        state.itemTitle = clip(input.itemTitle, maxTitle)
        if settings.showProgram, !input.program.isEmpty {
            let program = input.program.prefix(maxProgram).map { String($0.prefix(maxTitle)) }
            state.program = program
            state.programIndex = input.programIndex.flatMap { program.indices.contains($0) ? $0 : nil }
        }
        state.captionsPath = input.captionsPath.flatMap(safePath)
        state.messagesOpen = settings.messagesEnabled && input.messagesOpen

        let kind: AudienceState.Kind
        switch input.itemKind {
        case .song: kind = settings.showSongs ? .song : .blank
        case .scripture: kind = settings.showScripture ? .scripture : .blank
        case .other: kind = settings.showOtherSlides ? .text : .blank
        }
        let text = input.text.precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard kind != .blank, !input.frozen, !input.slideLayerEmpty, !text.isEmpty else {
            return state
        }
        var budget = maxCharacters
        if let parts = BilingualLyrics.split(text) {
            state.lines = lines(parts.main, budget: &budget)
            state.secondary = lines(parts.translation, budget: &budget)
        } else {
            state.lines = lines(text, budget: &budget)
        }
        guard !state.lines.isEmpty else {
            return state
        }
        state.kind = kind
        state.title = clip(input.title, maxTitle)
        return state
    }

    /// Tách dòng, bỏ dòng trống, bỏ ký tự điều khiển; cắt khi hết `budget` ký tự.
    static func lines(_ text: String, budget: inout Int) -> [String] {
        var result: [String] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            guard budget > 0 else { break }
            let line = String(String.UnicodeScalarView(raw.unicodeScalars.filter { !isControl($0) }))
                .trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let kept = String(line.prefix(budget))
            budget -= kept.count
            result.append(kept)
        }
        return result
    }

    static func clip(_ text: String?, _ limit: Int) -> String? {
        guard let text else { return nil }
        let cleaned = String(String.UnicodeScalarView(text.unicodeScalars.filter { !isControl($0) }))
            .trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        return cleaned.isEmpty ? nil : String(cleaned.prefix(limit))
    }

    /// Chỉ nhận đường dẫn tương đối trong cùng máy chủ (bắt đầu bằng một `/`, không `//`, không ký tự lạ).
    static func safePath(_ path: String) -> String? {
        guard path.hasPrefix("/"), !path.hasPrefix("//"), path.count <= 200,
            path.unicodeScalars.allSatisfy({ $0.isASCII && $0.value > 0x20 && $0 != "\\" && $0 != "\"" })
        else { return nil }
        return path
    }

    static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format: true
        default: false
        }
    }
}
