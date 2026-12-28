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

    /// Bọc hàm trong kiểu có tên. Không để thẳng kiểu hàm làm tham số của `Mutex`: mỗi lần `withLock({ $0 })` trả hàm ra,
    /// trình biên dịch bọc thêm một lớp vào hàm đang cất, gọi nhiều thì chậm dần rồi tràn ngăn xếp (N1, 2026-12-25).
    private struct LookupBox: Sendable {
        let run: Lookup
    }

    private static let lookup = Mutex<LookupBox?>(nil)
    private static let englishFlag = Mutex(false)

    /// Giao diện đang tiếng Anh: cho chữ có sẵn hai bản trong mã (bảng mã sự kiện ``EventCatalog``) chọn bản. Chưa gắn
    /// thì `false` (tiếng Việt).
    public static var isEnglish: Bool { englishFlag.withLock { $0 } }

    /// Gắn cùng lúc với ``setLookup(_:)``.
    public static func setEnglish(_ english: Bool) {
        englishFlag.withLock { $0 = english }
    }

    /// Gắn bộ tra (gọi một lần lúc mở app); `nil` trở về tiếng Việt nguyên gốc.
    public static func setLookup(_ lookup: Lookup?) {
        let box = lookup.map(LookupBox.init(run:))
        self.lookup.withLock { $0 = box }
    }

    /// Câu không có chỗ điền.
    public static func t(_ key: String) -> String {
        guard let found = lookup.withLock({ $0 })?.run(key), !found.isEmpty else { return key }
        return found
    }

    /// Câu có chỗ điền kiểu `String(format:)` (`%@`, `%lld`, `%.1f`, `%1$@`): tra mẫu rồi điền. Bản dịch lệch số chỗ
    /// điền thì dùng mẫu tiếng Việt, không bao giờ làm hỏng câu hay dừng app.
    public static func f(_ key: String, _ arguments: any CVarArg...) -> String {
        let template = t(key)
        let chosen = placeholderCount(template) == placeholderCount(key) ? template : key
        return String(format: chosen, locale: Locale.current, arguments: arguments)
    }

    /// Câu có chỗ điền là chữ đã dựng sẵn (`%@`, hay `%1$@`, `%2$@` khi bản dịch đổi thứ tự): tra mẫu rồi thay từng chỗ
    /// điền bằng `arguments` theo thứ tự. Không qua `String(format:)` nên chạy như nhau trên Linux và Mac, nhận mọi kiểu
    /// đã đổi sang chữ ở nơi gọi (`"\(count)"`). Bản dịch lệch số chỗ điền thì dùng mẫu tiếng Việt.
    public static func s(_ key: String, _ arguments: String...) -> String {
        s(key, arguments: arguments)
    }

    /// Như ``s(_:_:)`` nhưng nhận mảng; dùng để gắn bộ tra cho target lõi không phụ thuộc `CoreModel` (`Lighting`,
    /// `AgentLink`).
    public static func s(_ key: String, arguments: [String]) -> String {
        let template = t(key)
        let chosen = placeholderCount(template) == placeholderCount(key) ? template : key
        return fill(chosen, arguments)
    }

    /// Thay `%@` (lần lượt) và `%N$@` (theo số) bằng chữ; `%%` thành `%`. Chỗ điền thiếu đối số thì để trống.
    static func fill(_ template: String, _ arguments: [String]) -> String {
        var result = ""
        var next = 0
        var index = template.startIndex
        while index < template.endIndex {
            let c = template[index]
            index = template.index(after: index)
            guard c == "%", index < template.endIndex else {
                result.append(c)
                continue
            }
            if template[index] == "%" {
                result.append("%")
                index = template.index(after: index)
                continue
            }
            if template[index] == "@" {
                result += next < arguments.count ? arguments[next] : ""
                next += 1
                index = template.index(after: index)
                continue
            }
            var digits = ""
            var probe = index
            while probe < template.endIndex, template[probe].isASCII, template[probe].isNumber {
                digits.append(template[probe])
                probe = template.index(after: probe)
            }
            let dollar = probe < template.endIndex ? template.index(after: probe) : probe
            if !digits.isEmpty, probe < template.endIndex, template[probe] == "$", dollar < template.endIndex,
                template[dollar] == "@", let number = Int(digits)
            {
                result += number >= 1 && number <= arguments.count ? arguments[number - 1] : ""
                index = template.index(after: dollar)
                continue
            }
            result.append(c)
        }
        return result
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
