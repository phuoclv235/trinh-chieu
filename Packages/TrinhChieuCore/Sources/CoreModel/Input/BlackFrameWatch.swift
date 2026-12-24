import Foundation

/// Canh khung đen của Nguồn bắt hình (TH.1 mục 9, ý từ TZ.19): trình duyệt ngoài bị che thì thường cho khung đen hoàn
/// toàn. Nguồn cho khung đen liền quá ``threshold`` giây thì báo một lần, kèm gợi ý thêm trang đó làm Nguồn trang web;
/// có khung không đen thì hết báo. Thuần: tầng Mac đưa vào độ sáng trung bình của khung đã thu nhỏ.
public struct BlackFrameWatch: Sendable, Hashable {
    /// Khung có độ sáng trung bình (0...1) dưới mức này và độ lệch dưới ``flatness`` là "đen".
    public static let darkness = 0.02
    public static let flatness = 0.01
    public static let threshold: TimeInterval = 3

    public enum Event: Sendable, Hashable {
        /// Vừa đủ ``threshold`` giây đen: hiện cảnh báo nhẹ.
        case turnedBlack
        /// Đang báo mà có khung không đen: gỡ cảnh báo.
        case recovered
    }

    private var blackSince: Date?
    public private(set) var isBlack = false

    public init() {}

    /// Khung có phải khung đen không, theo độ sáng trung bình và độ lệch chuẩn (0...1) của khung thu nhỏ.
    public static func isBlackFrame(meanLuma: Double, deviation: Double) -> Bool {
        meanLuma.isFinite && deviation.isFinite && meanLuma < darkness && deviation < flatness
    }

    /// Nhận một khung ở thời điểm `now`; trả sự kiện khi trạng thái đổi.
    public mutating func observe(meanLuma: Double, deviation: Double, at now: Date) -> Event? {
        guard Self.isBlackFrame(meanLuma: meanLuma, deviation: deviation) else {
            blackSince = nil
            guard isBlack else { return nil }
            isBlack = false
            return .recovered
        }
        let since = blackSince ?? now
        blackSince = since
        guard !isBlack, now.timeIntervalSince(since) >= Self.threshold else { return nil }
        isBlack = true
        return .turnedBlack
    }

    /// Nguồn dừng hay đổi cửa sổ: bắt đầu lại.
    public mutating func reset() {
        blackSince = nil
        isBlack = false
    }
}
