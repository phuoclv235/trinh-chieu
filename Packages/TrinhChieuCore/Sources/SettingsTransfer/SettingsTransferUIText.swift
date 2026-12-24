import Foundation
import Synchronization

/// Chữ giao diện sinh ở `SettingsTransfer` theo ngôn ngữ giao diện (TQ.1). `SettingsTransfer` không phụ thuộc
/// `CoreModel` nên có bộ tra riêng, cùng cách với `UIText` của `CoreModel`: khoá là câu tiếng Việt, App gắn bộ tra
/// lúc mở app (`InterfaceLanguage.installCoreLookup`). Chưa gắn (Linux, test) thì trả nguyên câu tiếng Việt.
public enum SettingsTransferUIText {
    /// Nhận mẫu tiếng Việt và chữ điền, trả câu đã điền theo ngôn ngữ giao diện.
    public typealias Lookup = @Sendable (_ key: String, _ arguments: [String]) -> String

    private static let lookup = Mutex<Lookup?>(nil)

    /// Gắn bộ tra (gọi một lần lúc mở app); `nil` trở về tiếng Việt nguyên gốc.
    public static func setLookup(_ lookup: Lookup?) {
        self.lookup.withLock { $0 = lookup }
    }

    /// Câu không có chỗ điền.
    public static func t(_ key: String) -> String { s(key) }

    /// Câu có chỗ điền `%@` là chữ đã dựng ở nơi gọi.
    public static func s(_ key: String, _ arguments: String...) -> String {
        if let lookup = lookup.withLock({ $0 }) { return lookup(key, arguments) }
        return fill(key, arguments)
    }

    /// Điền `%@` lần lượt, `%%` thành `%` (bản Việt không dùng `%N$@`).
    static func fill(_ template: String, _ arguments: [String]) -> String {
        var result = ""
        var next = 0
        var chars = template.makeIterator()
        while let c = chars.next() {
            guard c == "%" else {
                result.append(c)
                continue
            }
            switch chars.next() {
            case "@":
                result += next < arguments.count ? arguments[next] : ""
                next += 1
            case "%": result.append("%")
            case let other?:
                result.append(c)
                result.append(other)
            case nil: result.append(c)
            }
        }
        return result
    }
}
