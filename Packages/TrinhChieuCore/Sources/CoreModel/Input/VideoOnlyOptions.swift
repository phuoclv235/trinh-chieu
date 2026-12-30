import Foundation

/// Tuỳ chọn "Chỉ video" của một Nguồn trang web có địa chỉ là video YouTube (TH.2 mục 4): Hệ thống mở trang trình phát
/// nhúng chính thức thay cho trang xem. Đọc khoan dung, chỉ ghi trường khác mặc định; bản cũ không biết khoá này thì mở
/// trang xem như trước.
public struct VideoOnlyOptions: Sendable, Hashable, Codable {
    public enum AtEnd: String, Sendable, Hashable, Codable, CaseIterable {
        /// Dừng ở khung cuối (LED giữ hình).
        case holdLastFrame
        /// Tua về chỗ bắt đầu và phát lại.
        case loop
    }

    /// Dừng sớm tối đa 120 giây; mặc định 20 giây (thẻ cuối video dài nhất 20 giây).
    public static let stopEarlyRange = 0...120
    public static let defaultStopEarly = 20

    /// Giây bắt đầu (lấy từ link, sửa được), kẹp `0...YouTubeLink.maxStart`.
    public var start: Int
    /// Dừng trước khi hết bấy nhiêu giây, kẹp ``stopEarlyRange``.
    public var stopEarly: Int
    public var atEnd: AtEnd
    /// Lên màn thì tự phát.
    public var autoplayOnAir: Bool
    /// Gỡ khỏi màn thì dừng, giữ vị trí.
    public var pauseOffAir: Bool

    public init(
        start: Int = 0, stopEarly: Int = VideoOnlyOptions.defaultStopEarly, atEnd: AtEnd = .holdLastFrame,
        autoplayOnAir: Bool = true, pauseOffAir: Bool = true
    ) {
        self.start = min(max(start, 0), YouTubeLink.maxStart)
        self.stopEarly = min(max(stopEarly, Self.stopEarlyRange.lowerBound), Self.stopEarlyRange.upperBound)
        self.atEnd = atEnd
        self.autoplayOnAir = autoplayOnAir
        self.pauseOffAir = pauseOffAir
    }

    private enum CodingKeys: String, CodingKey {
        case start, stopEarly, atEnd, autoplayOnAir, pauseOffAir
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func int(_ key: CodingKeys) -> Int? { (try? container.decodeIfPresent(Int.self, forKey: key)) ?? nil }
        func flag(_ key: CodingKeys, _ fallback: Bool) -> Bool {
            ((try? container.decodeIfPresent(Bool.self, forKey: key)) ?? nil) ?? fallback
        }
        let atEnd = ((try? container.decodeIfPresent(String.self, forKey: .atEnd)) ?? nil).flatMap(
            AtEnd.init(rawValue:))
        self.init(
            start: int(.start) ?? 0, stopEarly: int(.stopEarly) ?? Self.defaultStopEarly,
            atEnd: atEnd ?? .holdLastFrame, autoplayOnAir: flag(.autoplayOnAir, true),
            pauseOffAir: flag(.pauseOffAir, true))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if start != 0 { try container.encode(start, forKey: .start) }
        if stopEarly != Self.defaultStopEarly { try container.encode(stopEarly, forKey: .stopEarly) }
        if atEnd != .holdLastFrame { try container.encode(atEnd.rawValue, forKey: .atEnd) }
        if !autoplayOnAir { try container.encode(false, forKey: .autoplayOnAir) }
        if !pauseOffAir { try container.encode(false, forKey: .pauseOffAir) }
    }
}
