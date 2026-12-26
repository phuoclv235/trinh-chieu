import Foundation

/// Một luồng hình Zoom nhận riêng qua Cầu nối (TZ.6), đưa lên như một Nguồn vào có mã cố định. Cảnh đầu ra trỏ vào
/// luồng, không trỏ vào người: mã người dự đổi theo từng cuộc họp.
public enum ZoomFeed: Sendable, Hashable, Codable {
    /// Người đang nói, có quán tính (``ActiveSpeakerTracker``). Mã `zoom-speaker`.
    case speaker
    /// Màn đang chia sẻ. Mã `zoom-share`.
    case share
    /// Khe 1 đến ``slotCount`` do người trực gán người (``ZoomSlotAssignments``). Mã `zoom-slot-N`.
    case slot(Int)
    /// Sân khấu Zoom (TZ.10, TZ.11): lưới, tiêu điểm và chuyển động do Hệ thống dựng. Mã `zoom-stage`.
    case stage
    /// Dải Zoom dưới màn LED (TB.6): người dự thành một hàng khung nhỏ trôi hay đứng yên. Mã `zoom-ribbon`. Không có
    /// trong bảng chọn nguồn: chỉ lớp Zoom ở kiểu Dải (``ShowState/zoomRibbon``) dùng.
    case ribbon

    /// Số khe cố định.
    public static let slotCount = 4
    public static let slots: ClosedRange<Int> = 1...slotCount

    /// Mọi luồng hợp lệ, theo thứ tự hiện trong bảng chọn nguồn.
    public static let all: [ZoomFeed] = [.stage, .speaker, .share] + slots.map { ZoomFeed.slot($0) }
    /// Mọi luồng, kể cả luồng nội bộ không hiện trong bảng chọn nguồn (``ribbon``).
    public static let known: [ZoomFeed] = all + [.ribbon]

    /// `false` cho khe ngoài 1...4.
    public var isValid: Bool {
        if case .slot(let number) = self {
            return Self.slots.contains(number)
        }
        return true
    }

    /// Mã Nguồn vào của luồng; khe sai số thì `nil`.
    public var inputID: InputSourceID? {
        switch self {
        case .speaker:
            return InputSourceID("zoom-speaker")
        case .share:
            return InputSourceID("zoom-share")
        case .stage:
            return InputSourceID("zoom-stage")
        case .ribbon:
            return InputSourceID("zoom-ribbon")
        case .slot(let number):
            return Self.slots.contains(number) ? InputSourceID("zoom-slot-\(number)") : nil
        }
    }

    /// Tên giao diện mặc định.
    public var displayName: String {
        switch self {
        case .speaker:
            return UIText.t("Người đang nói")
        case .share:
            return UIText.t("Màn chia sẻ")
        case .stage:
            return UIText.t("Sân khấu Zoom")
        case .ribbon:
            return UIText.t("Dải Zoom")
        case .slot(let number):
            return UIText.s("Khe %@", "\(number)")
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case slot
    }

    private enum Tag: String, Codable {
        case speaker
        case share
        case slot
        case stage
        case ribbon
    }

    /// Khe sai số thì lỗi giải mã (danh sách chứa nó bỏ phần tử đó).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Tag.self, forKey: .type) {
        case .speaker:
            self = .speaker
        case .share:
            self = .share
        case .stage:
            self = .stage
        case .ribbon:
            self = .ribbon
        case .slot:
            let number = try container.decode(Int.self, forKey: .slot)
            guard Self.slots.contains(number) else {
                throw DecodingError.dataCorruptedError(
                    forKey: .slot, in: container, debugDescription: "Khe Zoom ngoài 1...\(Self.slotCount)")
            }
            self = .slot(number)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .speaker:
            try container.encode(Tag.speaker, forKey: .type)
        case .share:
            try container.encode(Tag.share, forKey: .type)
        case .stage:
            try container.encode(Tag.stage, forKey: .type)
        case .ribbon:
            try container.encode(Tag.ribbon, forKey: .type)
        case .slot(let number):
            try container.encode(Tag.slot, forKey: .type)
            try container.encode(number, forKey: .slot)
        }
    }
}

extension InputSourceID {
    /// Mã Nguồn vào của luồng Zoom `feed`. Khe sai số thì về mã người đang nói.
    public static func zoomFeed(_ feed: ZoomFeed) -> InputSourceID {
        feed.inputID ?? InputSourceID("zoom-speaker")
    }

    /// Luồng Zoom mà mã này trỏ tới; `nil` cho mọi Nguồn vào khác (kể cả `zoom-window` chụp cửa sổ).
    public var zoomFeed: ZoomFeed? {
        ZoomFeed.known.first { $0.inputID == self }
    }

    /// Ghim làm nền thì vẫn vẽ nền trang bên dưới, kể cả khi khung nguồn phủ kín khung vẽ: Zoom nằm trên lớp nền
    /// (Phuoc 2026-12-10). Sân khấu Zoom trong suốt ngoài các ô nên nền lộ ra giữa các ô; luồng khác lộ nền ở dải
    /// viền khi khác tỉ lệ. Các nguồn khác (cửa sổ, camera) đục nên khỏi vẽ nền.
    public var keepsBackgroundUnder: Bool {
        zoomFeed != nil
    }
}
