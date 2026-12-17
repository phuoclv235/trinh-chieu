import Foundation

/// Kết quả đọc tiêu đề `Range` của một yêu cầu tải tệp.
public enum HTTPRangeResult: Sendable, Hashable {
    /// Trả cả tệp (`200`): không có tiêu đề, dạng không hiểu, hay nhiều dải.
    case whole
    /// Trả một đoạn (`206`): `length` byte bắt đầu từ `offset`, luôn nằm trong tệp.
    case partial(offset: Int, length: Int)
    /// Dải nằm ngoài tệp (`416`).
    case unsatisfiable
}

/// Đọc tiêu đề `Range: bytes=…` (RFC 9110 mục 14), thuần, không ném lỗi (giai đoạn 2b, TM.3: máy con nối tiếp tệp
/// media đang tải dở).
///
/// Chỉ nhận một dải: `bytes=a-b`, `bytes=a-`, `bytes=-n`. Nhiều dải (`bytes=0-1,5-9`) và mọi dạng không hiểu coi như
/// không có tiêu đề (trả cả tệp), đúng chuẩn cho phép. Số quá lớn không làm tràn số: đầu dải quá lớn là ngoài tệp,
/// cuối dải quá lớn cắt về cuối tệp.
public enum HTTPRange {
    /// Tiêu đề dài hơn chừng này thì bỏ qua (trả cả tệp).
    static let maxHeaderLength = 256

    public static func parse(header: String?, totalBytes: Int) -> HTTPRangeResult {
        guard let header, header.utf8.count <= maxHeaderLength else {
            return .whole
        }
        let total = max(totalBytes, 0)
        let trimmed = trim(Substring(header))
        // Đơn vị không phân biệt hoa thường (`Bytes=` vẫn nhận).
        guard trimmed.count > 6, trimmed.prefix(6).lowercased() == "bytes=" else {
            return .whole
        }
        let spec = trim(trimmed.dropFirst(6))
        guard !spec.contains(","), let dash = spec.firstIndex(of: "-") else {
            return .whole
        }
        let first = trim(spec[spec.startIndex..<dash])
        let last = trim(spec[spec.index(after: dash)...])
        if first.isEmpty {
            // `bytes=-n`: n byte cuối.
            guard let suffix = number(last) else {
                return .whole
            }
            guard total > 0, suffix != .value(0) else {
                return .unsatisfiable
            }
            switch suffix {
            case .value(let count) where count < total:
                return .partial(offset: total - count, length: count)
            default:
                return .partial(offset: 0, length: total)
            }
        }
        guard let start = number(first) else {
            return .whole
        }
        if last.isEmpty {
            // `bytes=a-`: từ a tới cuối.
            guard case .value(let offset) = start, offset < total else {
                return .unsatisfiable
            }
            return .partial(offset: offset, length: total - offset)
        }
        guard let end = number(last) else {
            return .whole
        }
        // `bytes=a-b` với b < a là sai cú pháp: bỏ qua tiêu đề.
        switch (start, end) {
        case (.overflow, .value):
            return .whole
        case (.value(let a), .value(let b)) where b < a:
            return .whole
        default:
            break
        }
        guard case .value(let offset) = start, offset < total else {
            return .unsatisfiable
        }
        let lastByte: Int
        if case .value(let b) = end, b < total {
            lastByte = b
        } else {
            lastByte = total - 1
        }
        return .partial(offset: offset, length: lastByte - offset + 1)
    }

    /// `Content-Range` của trả lời `206`: `bytes a-b/tổng`.
    public static func contentRange(offset: Int, length: Int, totalBytes: Int) -> String {
        let start = max(offset, 0)
        let end = start + max(length, 1) - 1
        return "bytes \(start)-\(end)/\(max(totalBytes, 0))"
    }

    /// `Content-Range` của trả lời `416`: `bytes */tổng`.
    public static func unsatisfiedContentRange(totalBytes: Int) -> String {
        "bytes */\(max(totalBytes, 0))"
    }

    // MARK: - Bên trong

    enum Number: Equatable {
        case value(Int)
        /// Chữ số hợp lệ nhưng vượt `Int`.
        case overflow
    }

    /// Chuỗi chữ số ASCII, không dấu, không rỗng; `nil` khi có ký tự lạ.
    static func number(_ text: Substring) -> Number? {
        guard !text.isEmpty else {
            return nil
        }
        var value = 0
        var overflowed = false
        for scalar in text.unicodeScalars {
            guard scalar.value >= 48, scalar.value <= 57 else {
                return nil
            }
            guard !overflowed else {
                continue
            }
            let (times, o1) = value.multipliedReportingOverflow(by: 10)
            let (sum, o2) = times.addingReportingOverflow(Int(scalar.value - 48))
            if o1 || o2 {
                overflowed = true
            } else {
                value = sum
            }
        }
        return overflowed ? .overflow : .value(value)
    }

    /// Bỏ dấu cách và tab hai đầu (khoảng trắng tuỳ chọn của HTTP).
    static func trim(_ text: Substring) -> Substring {
        var result = text
        while let first = result.first, first == " " || first == "\t" {
            result = result.dropFirst()
        }
        while let last = result.last, last == " " || last == "\t" {
            result = result.dropLast()
        }
        return result
    }
}
