import CoreModel
import Foundation

/// Bộ nhập một định dạng tài liệu (lời bài hát, OpenLyrics) thành bộ trình chiếu.
public protocol DocumentImporter: Sendable {
    /// Tên định dạng hiện trên giao diện: "OpenLyrics", "Văn bản lời bài hát".
    static var displayName: String { get }
    /// Đuôi tệp thường gặp, chữ thường, không có dấu chấm.
    static var fileExtensions: [String] { get }
    /// Dò nội dung, không chỉ dựa vào đuôi tệp.
    static func canImport(_ data: Data, filename: String) -> Bool
    /// Nhập một tệp. Tệp hỏng thì ném ``ImportError`` có tên tệp, không bao giờ làm ứng dụng dừng.
    func importDocuments(from data: Data, filename: String) throws -> ImportOutcome
}

/// Kết quả nhập một tệp.
public struct ImportOutcome: Sendable {
    public var presentations: [Presentation]
    /// Cảnh báo tiếng Việt, có tên tệp và vị trí.
    public var warnings: [ImportWarning]

    public init(presentations: [Presentation], warnings: [ImportWarning] = []) {
        self.presentations = presentations
        self.warnings = warnings
    }
}

/// Một cảnh báo khi nhập: tệp vẫn nhập được nhưng có chỗ Hệ thống phải bỏ qua hoặc đoán.
public struct ImportWarning: Sendable, Hashable, CustomStringConvertible {
    public var filename: String
    /// Vị trí trong tệp: "dòng 12", "đoạn v2", "Giăng 3:16". `nil` khi cảnh báo áp cho cả tệp.
    public var location: String?
    public var message: String
    /// Loại cảnh báo để mã lọc (không lọc theo câu đã dịch, P35). `nil` với cảnh báo thường.
    public var kind: String?

    public init(filename: String, location: String? = nil, message: String, kind: String? = nil) {
        self.filename = filename
        self.location = location
        self.message = message
        self.kind = kind
    }

    /// "bai-hat.txt, dòng 12: Trang 2 của Câu 1 có 6 dòng, ...".
    public var description: String {
        if let location { return "\(filename), \(location): \(message)" }
        return "\(filename): \(message)"
    }
}

/// Lỗi nhập một tệp. Thông báo tiếng Việt luôn có tên tệp.
public enum ImportError: Error, Sendable, Hashable, LocalizedError, CustomStringConvertible {
    /// Không đọc được tệp từ đĩa.
    case unreadable(filename: String, reason: String)
    /// Không có bộ nhập nào nhận nội dung này.
    case unsupportedFormat(filename: String)
    /// Tệp rỗng hoặc không có nội dung dùng được.
    case empty(filename: String)
    /// XML hỏng.
    case invalidXML(filename: String, line: Int?, reason: String)
    /// Đúng định dạng nhưng nội dung sai quy cách.
    case invalidContent(filename: String, reason: String)

    public var filename: String {
        switch self {
        case .unreadable(let filename, _), .unsupportedFormat(let filename), .empty(let filename),
            .invalidXML(let filename, _, _), .invalidContent(let filename, _):
            return filename
        }
    }

    public var message: String {
        switch self {
        case .unreadable(let filename, let reason):
            return UIText.s("Hệ thống không đọc được tệp %@: %@", "\(filename)", "\(reason)")
        case .unsupportedFormat(let filename):
            return UIText.s("Hệ thống chưa nhận dạng được định dạng của tệp %@.", "\(filename)")
        case .empty(let filename):
            return UIText.s("Tệp %@ không có nội dung để nhập.", "\(filename)")
        case .invalidXML(let filename, let line, let reason):
            if let line { return UIText.s("Tệp %@ bị hỏng ở dòng %@: %@", "\(filename)", "\(line)", "\(reason)") }
            return UIText.s("Tệp %@ bị hỏng: %@", "\(filename)", "\(reason)")
        case .invalidContent(let filename, let reason):
            return UIText.s("Tệp %@ không đúng quy cách: %@", "\(filename)", "\(reason)")
        }
    }

    public var errorDescription: String? { message }
    public var description: String { message }
}

/// Danh sách bộ nhập tài liệu, chọn bộ nhập theo nội dung tệp.
public struct ImportRegistry: Sendable {
    /// Thứ tự là thứ tự ưu tiên: bộ nhập đứng trước được hỏi trước.
    public var importers: [any DocumentImporter]

    public init(importers: [any DocumentImporter]) {
        self.importers = importers
    }

    /// Bộ nhập mặc định: OpenLyrics và ProPresenter 6 trước (XML có dấu hiệu rõ, TN.3), ChordPro và tệp SongSelect
    /// (dò nội dung, TN.2), văn bản lời bài hát sau cùng.
    public static let standard = ImportRegistry(importers: [
        OpenLyricsImporter(), ProPresenter6Importer(), ChordProImporter(), SongSelectTextImporter(),
        PlainLyricsImporter(),
    ])

    /// Bộ nhập đầu tiên nhận nội dung này, `nil` khi không bộ nào nhận.
    public func importer(for data: Data, filename: String) -> (any DocumentImporter)? {
        importers.first { type(of: $0).canImport(data, filename: filename) }
    }

    /// Nhập một tệp đã đọc vào bộ nhớ.
    public func importDocuments(from data: Data, filename: String) throws -> ImportOutcome {
        guard !data.isEmpty else { throw ImportError.empty(filename: filename) }
        guard let importer = importer(for: data, filename: filename) else {
            throw ImportError.unsupportedFormat(filename: filename)
        }
        return try importer.importDocuments(from: data, filename: filename)
    }

    /// Tệp lớn nhất mà một bộ nhập nhận (ProPresenter 6, 64 MB). Tệp lớn hơn bị từ chối trước khi đọc, không nạp cả
    /// tệp vào bộ nhớ chỉ để rồi bị trần của bộ nhập từ chối (dò lỗi 25/12, T37).
    public static let maxFileBytes = max(ProPresenter6Importer.maxBytes, PlainLyricsImporter.maxBytes)

    /// Số tệp đọc và nhập cùng lúc: đủ nhanh, mà kéo thả cả chục tệp lớn không nạp hết vào bộ nhớ một lượt (T37).
    public static let maxConcurrentFiles = 4

    /// Nhập nhiều tệp song song (tối đa ``maxConcurrentFiles`` tệp một lúc), mỗi tệp một kết quả theo đúng thứ tự
    /// `urls`; tệp lỗi không chặn tệp khác.
    public func importFiles(at urls: [URL]) async -> ImportReport {
        let registry = self
        let results = await withTaskGroup(of: (Int, ImportFileResult).self) { group in
            var pending = urls.enumerated().makeIterator()
            func addNext() {
                guard let (index, url) = pending.next() else { return }
                group.addTask { (index, registry.importFile(at: url)) }
            }
            for _ in 0..<Self.maxConcurrentFiles { addNext() }
            var collected: [(Int, ImportFileResult)] = []
            for await item in group {
                collected.append(item)
                addNext()
            }
            return collected.sorted { $0.0 < $1.0 }.map(\.1)
        }
        return ImportReport(files: results)
    }

    func importFile(at url: URL) -> ImportFileResult {
        let filename = url.lastPathComponent
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > Self.maxFileBytes {
            let reason = UIText.s(
                "tệp nặng %@ MB, quá giới hạn %@ MB của nhập tài liệu", "\(size / 1_048_576)",
                "\(Self.maxFileBytes / 1_048_576)")
            return ImportFileResult(
                filename: filename, result: .failure(.invalidContent(filename: filename, reason: reason)))
        }
        let data: Data
        do {
            data = try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            let reason = (error as NSError).localizedDescription
            let failure = ImportError.unreadable(filename: filename, reason: reason)
            return ImportFileResult(filename: filename, result: .failure(failure))
        }
        do {
            let outcome = try importDocuments(from: data, filename: filename)
            return ImportFileResult(filename: filename, result: .success(outcome))
        } catch let error as ImportError {
            return ImportFileResult(filename: filename, result: .failure(error))
        } catch {
            let wrapped = ImportError.invalidContent(filename: filename, reason: "\(error)")
            return ImportFileResult(filename: filename, result: .failure(wrapped))
        }
    }
}

/// Kết quả nhập một tệp trong một lần nhập nhiều tệp.
public struct ImportFileResult: Sendable {
    public var filename: String
    public var result: Result<ImportOutcome, ImportError>

    public init(filename: String, result: Result<ImportOutcome, ImportError>) {
        self.filename = filename
        self.result = result
    }

    public var isSuccess: Bool {
        switch result {
        case .success:
            return true
        case .failure:
            return false
        }
    }
}

/// Báo cáo cuối của một lần nhập nhiều tệp.
public struct ImportReport: Sendable {
    /// Theo đúng thứ tự tệp đưa vào.
    public var files: [ImportFileResult]

    public init(files: [ImportFileResult]) {
        self.files = files
    }

    /// Mọi bộ trình chiếu nhập được, theo thứ tự tệp.
    public var presentations: [Presentation] {
        files.flatMap { file -> [Presentation] in
            if case .success(let outcome) = file.result { return outcome.presentations }
            return []
        }
    }

    /// Số tệp nhập thành công.
    public var successCount: Int {
        files.filter(\.isSuccess).count
    }

    /// Mọi cảnh báo của các tệp thành công.
    public var warnings: [ImportWarning] {
        files.flatMap { file -> [ImportWarning] in
            if case .success(let outcome) = file.result { return outcome.warnings }
            return []
        }
    }

    /// Lỗi theo tệp.
    public var failures: [ImportError] {
        files.compactMap { file -> ImportError? in
            if case .failure(let error) = file.result { return error }
            return nil
        }
    }

    /// Tóm tắt một dòng: "Đã nhập 8/10 tệp, 3 cảnh báo, 2 tệp lỗi."
    public var summary: String {
        var text = UIText.s("Đã nhập %@/%@ tệp", "\(successCount)", "\(files.count)")
        text += warnings.isEmpty ? UIText.t(", không có cảnh báo") : UIText.s(", %@ cảnh báo", "\(warnings.count)")
        text += failures.isEmpty ? "." : UIText.s(", %@ tệp lỗi.", "\(failures.count)")
        return text
    }
}

extension String {
    /// Tên tệp bỏ đuôi: "Chúa Là Đá.txt" → "Chúa Là Đá".
    var deletingFileExtension: String {
        guard let dot = lastIndex(of: "."), dot != startIndex else { return self }
        return String(self[..<dot])
    }

    /// Đuôi tệp chữ thường, không có dấu chấm.
    var lowercasedFileExtension: String {
        guard let dot = lastIndex(of: "."), dot != startIndex else { return "" }
        return String(self[index(after: dot)...]).lowercased()
    }
}
