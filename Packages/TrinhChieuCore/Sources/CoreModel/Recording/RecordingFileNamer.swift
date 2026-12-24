import Foundation

/// Tên tệp của bản ghi (TG.1): `yyyy-MM-dd HH.mm <tên chương trình>.mov`, phần sau khi đổi ổ thêm ` (phần 2)`, trùng
/// tên thì thêm ` 2`, ` 3`. Không bao giờ ghi đè. Hàm thuần.
public enum RecordingFileNamer {
    public static let fileExtension = "mov"
    public static let maxTitleLength = 60
    public static let fallbackTitle = UIText.t("Buổi nhóm")
    /// Ký tự không cho vào tên tệp (Finder, ổ mạng SMB, ổ FAT).
    static let forbidden: Set<Character> = ["/", ":", "\\", "?", "*", "\"", "<", ">", "|"]

    /// Tên tệp không có thư mục. `existing`: tên đã có trong thư mục đích (so không phân biệt hoa thường).
    public static func name(
        start: Date, timeZone: TimeZone, planTitle: String?, part: Int, existing: Set<String>
    ) -> String {
        var stem = "\(stamp(start, timeZone: timeZone)) \(title(planTitle))"
        if part > 1 {
            stem += UIText.s(" (phần %@)", "\(part)")
        }
        let taken = Set(existing.map { $0.lowercased() })
        var candidate = "\(stem).\(fileExtension)"
        var counter = 2
        while taken.contains(candidate.lowercased()) {
            candidate = "\(stem) \(counter).\(fileExtension)"
            counter += 1
        }
        return candidate
    }

    /// Tên chương trình làm sạch: bỏ ký tự điều khiển, ký tự định dạng vô hình và ký tự cấm, gộp khoảng trắng, cắt
    /// ``maxTitleLength`` ký tự; rỗng thì ``fallbackTitle``.
    public static func title(_ raw: String?) -> String {
        let scalars = (raw ?? "").unicodeScalars.map { scalar -> Character in
            let category = scalar.properties.generalCategory
            if category == .control || category == .format || category == .lineSeparator
                || category == .paragraphSeparator
            {
                return " "
            }
            let character = Character(scalar)
            return forbidden.contains(character) ? " " : character
        }
        let words = String(scalars).split(whereSeparator: \.isWhitespace)
        var cleaned = words.joined(separator: " ")
        if cleaned.count > maxTitleLength {
            cleaned = String(cleaned.prefix(maxTitleLength)).trimmingCharacters(in: .whitespaces)
        }
        // Tên tệp bắt đầu bằng dấu chấm thành tệp ẩn trên macOS.
        while cleaned.hasPrefix(".") {
            cleaned.removeFirst()
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? fallbackTitle : cleaned
    }

    /// `yyyy-MM-dd HH.mm` theo lịch Gregory ở múi giờ `timeZone`.
    static func stamp(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        func two(_ value: Int?) -> String {
            let number = value ?? 0
            return number < 10 ? "0\(number)" : "\(number)"
        }
        return "\(parts.year ?? 0)-\(two(parts.month))-\(two(parts.day)) \(two(parts.hour)).\(two(parts.minute))"
    }
}
