import Foundation

/// Khung phụ đề mà dịch vụ phiên dịch đẩy vào lõi (TP.1): mã ngôn ngữ ("vi", "en") tới các dòng chữ, dòng cũ trước.
/// Đặt ở `CoreModel` để `ShowState` và `ShowCommand` không phụ thuộc `LiveCaption`; `LiveCaption` chuyển
/// `CaptionFrame` thành kiểu này. Mã hoá JSON là một từ điển phẳng, ví dụ `{"en":["..."],"vi":["..."]}`.
public struct CaptionFrameSnapshot: Sendable, Hashable, Codable {
    public var lines: [String: [String]]

    public init(lines: [String: [String]] = [:]) {
        self.lines = lines
    }

    /// Các dòng có chữ của một ngôn ngữ (bỏ dòng chỉ có khoảng trắng), dòng cũ trước.
    public func lines(for language: String) -> [String] {
        (lines[language] ?? []).filter { !$0.allSatisfy(\.isWhitespace) }
    }

    /// Không ngôn ngữ nào có dòng có chữ.
    public var isEmpty: Bool {
        lines.keys.allSatisfy { self.lines(for: $0).isEmpty }
    }

    public init(from decoder: any Decoder) throws {
        lines = try decoder.singleValueContainer().decode([String: [String]].self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(lines)
    }
}

/// Kiểu phụ đề trên một đầu ra (Phuoc chốt 2026-12-01). Giá trị chuỗi là hợp đồng JSON của lệnh, không đổi.
public enum CaptionStyle: String, Sendable, Hashable, Codable, CaseIterable {
    /// "Dải ngang": dải than chì 70% suốt bề rộng khung vẽ, cao bằng vùng phụ đề, chữ căn giữa. Mặc định.
    case band
    /// "Chữ viền": không có dải, chữ có viền đen và bóng.
    case outline
    /// "Khối": ô than chì 85% phủ đúng vùng phụ đề của Cảnh đầu ra, lề 4%; dàn trên màn LED như một mô-đun.
    case block
    /// "Hai cột" (Phuoc duyệt 2026-12-02, mẫu `design/captions-two-way.html`): trái tiếng Việt, phải tiếng Anh, mỗi
    /// cột chỉ bản dịch sang ngôn ngữ của cột, khối tối bo góc trong vùng phụ đề, dòng mới nhất ở đáy. Bỏ qua ngôn
    /// ngữ riêng của nơi đó.
    case columns
    /// "Lớp hiệu ứng" (Phuoc chọn 2026-12-02): cảnh không vẽ phụ đề; ứng dụng vẽ hai cột kính có hiệu ứng (trượt
    /// lên, hiện từng từ) bằng một lớp riêng phủ trên cửa sổ đầu ra, đúng vùng phụ đề
    /// (``SceneResolver/captionPlacement(for:state:provider:)``). Màn hình nhắc không có lớp này: vẽ như Khối.
    case overlay
}

/// Trạng thái phụ đề trực tiếp trong ``ShowState``. Mặc định: tắt, không nơi nào hiện.
public struct CaptionState: Sendable, Equatable {
    /// Phiên dịch đang chạy.
    public var isRunning: Bool
    /// Tạm dừng: không thu, không gửi tiếng; khung mới bị bỏ qua.
    public var isPaused: Bool
    /// Nơi phụ đề được hiện. Mặc định rỗng: phải bật có chủ ý.
    public var visible: Set<OutputTarget>
    /// Ngôn ngữ đích của từng nơi ("vi", "en").
    public var language: [OutputTarget: String]
    /// Khung phụ đề mới nhất.
    public var frame: CaptionFrameSnapshot
    /// Kiểu phụ đề của từng nơi; thiếu khoá là ``CaptionStyle/band``.
    public var style: [OutputTarget: CaptionStyle]

    /// Ngôn ngữ mặc định: tiếng Việt trên đầu ra chính và màn hình nhắc, tiếng Anh trên cửa sổ phát.
    public static let defaultLanguages: [OutputTarget: String] = [.program: "vi", .broadcast: "en", .stage: "vi"]

    public init(
        isRunning: Bool = false, isPaused: Bool = false, visible: Set<OutputTarget> = [],
        language: [OutputTarget: String] = CaptionState.defaultLanguages, frame: CaptionFrameSnapshot = .init(),
        style: [OutputTarget: CaptionStyle] = [:]
    ) {
        self.isRunning = isRunning
        self.isPaused = isPaused
        self.visible = visible
        self.language = language
        self.frame = frame
        self.style = style
    }

    /// Kiểu phụ đề của `target`.
    public func style(for target: OutputTarget) -> CaptionStyle {
        style[target] ?? .band
    }

    /// Các dòng của cột tiếng Việt và cột tiếng Anh trên `target` (kiểu Hai cột); rỗng khi nơi đó tắt phụ đề.
    public func columns(for target: OutputTarget) -> (vietnamese: [String], english: [String]) {
        guard visible.contains(target) else { return ([], []) }
        return (frame.lines(for: "vi"), frame.lines(for: "en"))
    }

    /// Các dòng phụ đề sẽ hiện trên `target`: rỗng khi nơi đó tắt phụ đề hoặc không có dòng cho ngôn ngữ của nó.
    public func lines(for target: OutputTarget) -> [String] {
        guard visible.contains(target), let language = language[target] else {
            return []
        }
        return frame.lines(for: language)
    }
}
