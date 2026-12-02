import Foundation

/// Một đường dẫn "khó" trên hệ thống tệp: tên lạ, tên dài tối đa, liên kết vòng, thư mục mang tên tệp, tệp thiếu.
public struct FileSystemOddity: Sendable, CustomStringConvertible {
    public var name: String
    public var url: URL
    /// `true` khi đường dẫn đọc được thành nội dung (tên lạ, tên dài); `false` khi mọi lần đọc phải thất bại.
    public var isReadable: Bool

    public var description: String { "\(name) (\(url.lastPathComponent))" }
}

extension CorruptCorpus {
    /// Tạo các đường dẫn khó trong `directory` (thư mục phải có sẵn), đều mang phần mở rộng `fileExtension`:
    ///
    /// - `ten-la`: tên có dấu tiếng Việt dạng tổ hợp (NFD), dấu cách, ngoặc, dấu nháy, `#`, `%`, chứa `content`.
    /// - `ten-255-byte`: tên dài đúng 255 byte (giới hạn của APFS và ext4), chứa `content`.
    /// - `lien-ket-vong`: liên kết tượng trưng trỏ vòng (`a` → `b` → `a`).
    /// - `lien-ket-gay`: liên kết tượng trưng trỏ tới tệp không có.
    /// - `thu-muc`: một thư mục mang tên tệp.
    /// - `thieu`: đường dẫn không có gì.
    ///
    /// Tệp không có quyền đọc không nằm trong danh sách: CI Linux chạy bằng root nên quyền không có tác dụng.
    public static func writeFileSystemOddities(
        in directory: URL, fileExtension: String, content: Data
    ) throws -> [FileSystemOddity] {
        let manager = FileManager.default
        var result: [FileSystemOddity] = []

        let strange = directory.appendingPathComponent(
            "Tha\u{0300}nh ca #1 (ba\u{0309}n 'mo\u{031B}\u{0301}i') 100%.\(fileExtension)")
        try content.write(to: strange)
        result.append(FileSystemOddity(name: "ten-la", url: strange, isReadable: true))

        let suffix = "." + fileExtension
        let stem = String(repeating: "a", count: max(1, 255 - suffix.utf8.count))
        let long = directory.appendingPathComponent(stem + suffix)
        try content.write(to: long)
        result.append(FileSystemOddity(name: "ten-255-byte", url: long, isReadable: true))

        let loopA = directory.appendingPathComponent("vong-a.\(fileExtension)")
        let loopB = directory.appendingPathComponent("vong-b.\(fileExtension)")
        try manager.createSymbolicLink(atPath: loopA.path, withDestinationPath: loopB.path)
        try manager.createSymbolicLink(atPath: loopB.path, withDestinationPath: loopA.path)
        result.append(FileSystemOddity(name: "lien-ket-vong", url: loopA, isReadable: false))

        let dangling = directory.appendingPathComponent("gay.\(fileExtension)")
        try manager.createSymbolicLink(
            atPath: dangling.path, withDestinationPath: directory.appendingPathComponent("khong-co").path)
        result.append(FileSystemOddity(name: "lien-ket-gay", url: dangling, isReadable: false))

        let folder = directory.appendingPathComponent("thu-muc.\(fileExtension)", isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        result.append(FileSystemOddity(name: "thu-muc", url: folder, isReadable: false))

        let missing = directory.appendingPathComponent("thieu.\(fileExtension)")
        result.append(FileSystemOddity(name: "thieu", url: missing, isReadable: false))
        return result
    }
}
