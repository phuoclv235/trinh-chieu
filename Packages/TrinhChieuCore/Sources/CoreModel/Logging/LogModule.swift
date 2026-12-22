import Foundation

/// Mã module trong nhật ký hệ thống và nhật ký sự cố (`docs/ban-do-ma.md` mục 3).
///
/// Mỗi dòng nhật ký của Hệ thống mang subsystem ``LogModule/subsystem`` và mục (category) dạng `<mã>.<tên>`, ví dụ
/// `zoom.ZoomFeed`, nên đọc một dòng là biết mở module nào. Thêm mã mới thì sửa cả bảng mục 3 của bản đồ mã.
public enum LogModule: String, Sendable, Hashable, Codable, CaseIterable {
    /// Khởi động, cửa sổ, cảnh báo, kiểm tra trước buổi nhóm.
    case app
    /// Lệnh trình chiếu, trạng thái, giải cảnh, hành động theo trang.
    case show
    /// Định dạng tệp, migration.
    case doc
    /// Thư viện, chỉ mục, bản nháp, sổ khôi phục.
    case lib
    /// Kinh Thánh.
    case scripture
    /// Nhập lời bài hát, bản dịch Kinh Thánh.
    case importer = "import"
    /// Video, ảnh, khung Media, nhập media.
    case media
    /// Thiết bị âm thanh, lớp Âm thanh, bàn trộn.
    case audio
    /// Vòng vẽ, chữ, bộ trộn, khung đứng.
    case render
    /// Gắn màn, Cảnh đầu ra, Cửa sổ phát, camera ảo.
    case output
    /// Nguồn bắt màn hình, cửa sổ.
    case input
    /// Cầu nối, phòng, luồng hình, Sân khấu, gửi Zoom.
    case zoom
    /// Phiên dịch, phụ đề, gợi ý câu.
    case caption
    /// Trợ lý soạn.
    case compose
    /// Chế độ Soạn thảo.
    case editor
    /// Thao tác màn Trực tiếp, chương trình buổi nhóm.
    case live
    /// Cài đặt, xuất nhập cấu hình.
    case settings
    /// Tự cập nhật.
    case update
    /// Canh treo, sự cố, MetricKit.
    case diag
    /// Máy chủ web nội bộ, remote web (giai đoạn 5).
    case remote
    /// Ghi hình (TG.1): bộ ghi, đổi ổ, chỗ trống, sổ ghi dở.
    case rec
    /// Trang hội chúng (TI.1): trạng thái công khai, bộ phát, lời nhắn.
    case audience
    /// Điều khiển đèn (TL.5): phiên đèn, dây USB-DMX, Cài đặt › Đèn.
    case light
    /// Máy con (TM.5 trở đi): máy chủ phát cảnh, ghép, chép media, Bonjour; phía máy con ở TM.6.
    case node
    /// Kết nối Claude (TY.1): ổ cắm Unix, phiên MCP, công cụ.
    case agent

    /// Subsystem chung của mọi dòng nhật ký trong tiến trình ứng dụng.
    public static let subsystem = "app.trinhchieu"

    /// Mục nhật ký `<mã>.<tên>`.
    public func category(_ name: String) -> String {
        "\(rawValue).\(name)"
    }

    /// Đọc mã từ đầu một mục `<mã>.<tên>`; mục cũ không có mã thì `nil`.
    public init?(category: String) {
        guard let dot = category.firstIndex(of: ".") else { return nil }
        self.init(rawValue: String(category[..<dot]))
    }
}
