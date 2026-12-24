import Foundation

/// Đọc tệp media ở nền, có thời hạn, dùng chung cho cả tiến trình (TR.6 mục 3.1, quy tắc độ bền 1).
///
/// Ảnh nằm trên ổ NAS hay ổ ngoài bị treo: lần đọc đầu trả ``BoundedReadError/timedOut(seconds:)`` sau 5 giây, từ đó mọi
/// lần đọc trên cùng ổ trả ``BoundedReadError/volumeUnresponsive(volume:)`` ngay cho tới khi ổ trả lời. Các nơi đọc ảnh
/// (lõi dựng hình, ô xem trước của khung Media, ảnh đại diện) dùng chung các bộ đọc này, để dấu "ổ đang treo" có hiệu
/// lực cho mọi nơi và mỗi ổ treo chỉ giữ một luồng ngủ thay vì mỗi ảnh một luồng.
public enum MediaFileAccess {
    /// Trần dung lượng một tệp ảnh đọc vào bộ nhớ: 256 MB (ảnh TIFF, PSD rất lớn vẫn vừa).
    public static let imageMaxBytes = 256 * 1_024 * 1_024
    /// Phần đầu tệp đủ để đọc thuộc tính ảnh (kích thước, kênh trong suốt): 512 KB.
    public static let headerBytes = 512 * 1_024

    /// Bộ đọc cả tệp ảnh.
    public static let images = BoundedFileReader(maxBytes: imageMaxBytes)

    /// Bộ đọc phần đầu tệp ảnh: hỏi thuộc tính mà không đọc cả ảnh gốc.
    public static let imageHeaders = BoundedFileReader(maxBytes: headerBytes) { url in
        try readPrefix(of: url, bytes: headerBytes)
    }

    /// Bộ kiểm tệp có mặt (không đọc nội dung): hỏi ổ trước khi đụng tới tệp bằng lời gọi không có thời hạn.
    public static let existence = BoundedFileReader.existenceProbe()

    /// Đọc tối đa `bytes` byte đầu của tệp (không ánh xạ bộ nhớ).
    static func readPrefix(of url: URL, bytes: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: bytes) ?? Data()
    }

    /// Lời báo cho màn điều khiển khi không đọc được tệp ảnh.
    public static func imageMessage(for error: BoundedReadError) -> String {
        switch error {
        case .timedOut, .volumeUnresponsive:
            return UIText.t("Không đọc được ổ chứa ảnh")
        case .tooLarge:
            return UIText.t("Ảnh quá lớn, không mở")
        case .unreadable:
            return UIText.t("Không mở được ảnh")
        }
    }
}
