import Foundation

// Tệp nguy hiểm: tên case là hợp đồng cho remote, nhật ký và `AppSettings`.

/// Đầu ra đích: nơi một cảnh được đưa tới.
public enum OutputTarget: String, Sendable, Hashable, Codable, CaseIterable {
    /// Đầu ra chính: màn LED, máy chiếu.
    case program
    /// Cửa sổ phát gửi vào Zoom và phát trực tuyến.
    case broadcast
    /// Màn hình nhắc.
    case stage
}
