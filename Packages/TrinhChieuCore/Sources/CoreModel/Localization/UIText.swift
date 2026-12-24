import Foundation
import Synchronization

/// Chữ giao diện sinh ở lõi (cảnh báo, phép kiểm trước buổi nhóm, thông báo) theo ngôn ngữ giao diện đã chọn (TQ.1,
/// `plans/giai-doan-8/TQ.1-giao-dien-anh-viet.md` mục 3.2).
///
/// Lõi viết câu tiếng Việt làm khoá, như trong `Localizable.xcstrings` của App. Lõi không biết bảng chuỗi: tầng Mac
/// gắn bộ tra lúc mở app (``setLookup(_:)``). Chưa gắn (Linux, công cụ dòng lệnh, test) thì trả nguyên câu tiếng Việt.
/// Không dùng cho nhật ký (`Logger`), tên người dùng đặt, lời bài hát, Kinh Thánh hay chữ lên đầu ra.
public enum UIText {
    /// Nhận câu tiếng Việt (khoá), trả câu theo ngôn ngữ giao diện; không có bản dịch thì trả lại khoá.
    public typealias Lookup = @Sendable (_ key: String) -> String

    private static let lookup = Mutex<Lookup?>(nil)

    /// Gắn bộ tra (gọi một lần lúc mở app); `nil` trở về tiếng Việt nguyên gốc.
    public static func setLookup(_ lookup: Lookup?) {
        self.lookup.withLock { $0 = lookup }
    }

    /// Câu không có chỗ điền.
    public static func t(_ key: String) -> String {
        guard let found = lookup.withLock({ $0 })?(key), !found.isEmpty else { return key }
        return found
    }

    /// Câu có chỗ điền kiểu `String(format:)` (`%@`, `%lld`, `%.1f`, `%1$@`): tra mẫu rồi điền. Bản dịch lệch số chỗ
    /// điền thì dùng mẫu tiếng Việt, không bao giờ làm hỏng câu hay dừng app.
    public static func f(_ key: String, _ arguments: any CVarArg...) -> String {
        let template = t(key)
        let chosen = placeholderCount(template) == placeholderCount(key) ? template : key
        return String(format: chosen, locale: Locale.current, arguments: arguments)
    }

    /// Số chỗ điền trong mẫu (bỏ `%%`).
    static func placeholderCount(_ template: String) -> Int {
        var count = 0
        var chars = template.makeIterator()
        while let c = chars.next() {
            guard c == "%" else { continue }
            guard let next = chars.next() else { break }
            if next != "%" { count += 1 }
        }
        return count
    }
}
