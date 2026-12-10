extension StringProtocol {
    /// Như `trimmingCharacters(in: .whitespaces)` của Foundation (bỏ khoảng trắng loại Zs và TAB ở hai đầu), nhưng
    /// không qua `NSString`: dòng không có gì để bỏ thì trả ngay, không cấp phát chuỗi mới. Dùng cho các vòng xử lý
    /// từng dòng của lời bài hát và chương trình (TA.2).
    public func trimmingSpaces() -> String {
        let scalars = unicodeScalars
        guard let first = scalars.first, let last = scalars.last else { return "" }
        if !Self.isSpace(first) && !Self.isSpace(last) { return String(self) }
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, Self.isSpace(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let before = scalars.index(before: end)
            guard Self.isSpace(scalars[before]) else { break }
            end = before
        }
        var result = String.UnicodeScalarView()
        result.append(contentsOf: scalars[start..<end])
        return String(result)
    }

    static func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        if scalar == " " || scalar == "\t" { return true }
        return scalar.value >= 0x80 && scalar.properties.generalCategory == .spaceSeparator
    }
}

extension String {
    /// Như `components(separatedBy: "\n")` của Foundation (tách ở mọi ký tự LF, giữ dòng rỗng), nhưng không qua
    /// `NSString`.
    public func splitLines() -> [String] {
        unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }
}
