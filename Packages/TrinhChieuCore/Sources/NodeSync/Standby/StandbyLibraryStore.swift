import Foundation

/// Kết quả mở một lượt tải tệp thư viện.
public enum StandbyDownloadStart: Sendable, Hashable {
    /// Tải (tiếp) từ vị trí này; 0 là từ đầu.
    case resume(at: Int)
    /// Tệp dở đã đủ byte từ lần trước (hay tệp rỗng): gọi ``StandbyLibraryStore/finish(_:trashedAt:)`` luôn, không phải tải.
    case complete
    /// Đường dẫn không an toàn, hay có thư mục, liên kết mềm chắn chỗ: không bao giờ ghi vào đó.
    case refused
    case ioFailure
}

/// Thư mục thư viện bản sao của máy dự phòng (TM.11 mục 4.1). Actor; đọc ghi đĩa ngay trong actor nên tầng ứng dụng gọi ở
/// nền. Chỉ dùng khi máy này còn là máy dự phòng: nhận quyền xong, `LibraryStore` mở thư mục này thì phải thôi chép trước.
///
/// - Tệp đang tải là `<tệp>.part` cạnh chỗ của nó, đủ đúng số byte mới đổi tên nguyên tử vào chỗ: trong thư viện không bao
///   giờ có tệp dở. Mốc sửa đặt theo máy chính, để hai máy tính ra cùng `etag` cả khi đổi vai.
/// - Bản cũ bị thay, tệp máy chính đã xoá: chuyển vào `.trash/standby/<thời điểm>/<đường dẫn>` (trùng thì `<thời điểm>-<n>`),
///   không xoá thẳng; ``purgeTrash(now:)`` dọn sau ``trashRetention``. Dọn thùng rác lúc mở thư viện (`LibraryLoader`) chỉ
///   xoá cả `.trash/standby/` khi 30 ngày không có gì mới vào đó, nên không xoá sớm.
/// - Không bao giờ chạm ra ngoài thư mục gốc: mọi đường dẫn qua ``LibraryPath`` và mọi thư mục cha phải là thư mục thật,
///   không phải liên kết mềm. Thư mục gốc vắng mặt (ổ rớt) thì không tự tạo lại, mọi lệnh trả lỗi đĩa.
/// - Sổ riêng ở `.cache/standby/`: `partials.json` (tệp dở thuộc phiên bản nào), `files.json` (`etag` của tệp trên ổ không
///   giữ được mốc sửa tới mili giây). Mất hay hỏng sổ chỉ tốn công tải lại.
public actor StandbyLibraryStore {
    public static let trashRetention: TimeInterval = 30 * 86_400
    /// Trần số tệp dở nhớ được.
    public static let maxPartials = 1_000
    /// Trần số thư mục cùng một thời điểm trong thùng rác.
    static let maxTrashAttempts = 1_000
    static let maxIndexBytes = 64 * 1_024 * 1_024
    /// Ghi `files.json` sau mỗi chừng này tệp (và ở ``flush()``): ghi mỗi tệp thì thư viện lớn chép rất chậm.
    static let filesPerIndexWrite = 500

    static let trashComponents = [".trash", "standby"]
    static let indexComponents = [".cache", "standby"]
    static let partialsFile = "partials.json"
    static let filesFile = "files.json"

    struct PartialRecord: Sendable, Hashable, Codable {
        var path: String
        var etag: String
        var byteCount: Int
    }

    struct FileRecord: Sendable, Hashable, Codable {
        var path: String
        var etag: String
        var byteCount: Int
        /// Mốc sửa đọc lại từ đĩa sau khi đặt (nano giây).
        var modified: Int64
    }

    public nonisolated let root: URL
    private nonisolated let base: String
    private var partials: [String: PartialRecord] = [:]
    private var files: [String: FileRecord] = [:]
    private var unsavedFiles = 0
    /// Số lần lỗi đĩa từ lúc mở.
    public private(set) var ioFailures = 0

    /// Thư mục gốc phải có sẵn (tầng ứng dụng tạo lúc người dùng bật vai); liên kết mềm ở chính thư mục gốc thì theo.
    public init(root: URL) {
        self.root = root.resolvingSymlinksInPath()
        base = self.root.path
        for record in Self.readIndex([PartialRecord].self, base: base, name: Self.partialsFile) ?? []
        where partials.count < Self.maxPartials && LibraryPath.isSafe(record.path) && record.byteCount >= 0 {
            partials[record.path] = record
        }
        for record in Self.readIndex([FileRecord].self, base: base, name: Self.filesFile) ?? []
        where files.count < LibraryManifest.maxItems {
            files[record.path] = record
        }
    }

    // MARK: - Đọc

    /// Đầu vào của ``LibrarySyncPlanner``; `nil` khi thư mục gốc không đọc được (không được hiểu là "chưa có tệp nào").
    ///
    /// `etag` của một tệp: theo sổ khi mốc sửa còn đúng như lúc chép xong, không thì tính từ số byte và mốc sửa như máy
    /// chính. Media lạ với sổ (thư mục có sẵn) để rỗng: tên media là mã băm nội dung nên cùng số byte là đủ, khỏi chép lại
    /// hàng chục GB chỉ vì mốc sửa khác.
    public func snapshot() -> LibraryReplicaSnapshot? {
        let scan = LibraryFileScanner.scan(rootPath: base)
        guard !scan.rootMissing else {
            return nil
        }
        var result = LibraryReplicaSnapshot()
        result.files.reserveCapacity(scan.files.count)
        for (file, modified) in zip(scan.files, scan.modifiedNanos) {
            let etag: String
            if let record = files[file.path], record.byteCount == file.byteCount, record.modified == modified {
                etag = record.etag
            } else if files[file.path] == nil, Self.isContentNamed(file.path) {
                etag = ""
            } else {
                etag = MediaManifestBuilder.etag(byteCount: file.byteCount, modifiedAt: file.modifiedAt)
            }
            result.files.append(LibraryReplicaFile(path: file.path, byteCount: file.byteCount, etag: etag))
        }
        for path in scan.partials.sorted() {
            let size = locate(path, suffix: LibraryFileScanner.partialSuffix).map { StandbyDisk.facts($0).byteCount }
            result.partials.append(
                LibraryPartialFile(path: path, etag: partials[path]?.etag ?? "", bytesOnDisk: size ?? 0))
        }
        return result
    }

    /// Media chép vào thư viện: tên tệp là mã băm nội dung (`docs/dinh-dang-tep.md` mục 1). Media liên kết
    /// (`.cache/media/`) đặt tên theo địa chỉ nên không tính.
    static func isContentNamed(_ path: String) -> Bool {
        !LibraryPath.isDocument(path) && path.hasPrefix("media/")
    }

    // MARK: - Tải

    /// Mở một lượt tải. Vị trí nối tiếp theo kích thước thật của tệp dở; tệp dở khác `etag`, dài hơn thì bỏ, tải từ 0.
    public func begin(_ item: LibraryManifestItem) -> StandbyDownloadStart {
        guard item.byteCount >= 0, LibraryPath.isSafe(item.path), !LibraryPath.isExcluded(item.path) else {
            return .refused
        }
        guard StandbyDisk.facts(base).kind == .directory else {
            return failed(.ioFailure)
        }
        guard let target = locate(item.path, create: true) else {
            return .refused
        }
        guard StandbyDisk.facts(target).kind != .directory else {
            return .refused
        }
        let part = target + LibraryFileScanner.partialSuffix
        let facts = StandbyDisk.facts(part)
        let record = PartialRecord(path: item.path, etag: item.etag, byteCount: item.byteCount)
        if partials[item.path] == record, facts.kind == .file, facts.byteCount <= item.byteCount {
            return facts.byteCount == item.byteCount ? .complete : .resume(at: facts.byteCount)
        }
        guard facts.kind != .directory else {
            return .refused
        }
        if partials[item.path] == nil, partials.count >= Self.maxPartials, let oldest = partials.keys.min() {
            partials[oldest] = nil
        }
        // Ghi sổ trước khi có byte nào: tệp dở không có trong sổ thì lần sau bị bỏ, không bao giờ nối nhầm phiên bản.
        partials[item.path] = record
        remove(part)
        guard savePartials(), FileManager.default.createFile(atPath: part, contents: Data()) else {
            partials[item.path] = nil
            return failed(.ioFailure)
        }
        return item.byteCount == 0 ? .complete : .resume(at: 0)
    }

    /// Ghi nối một khối. Vượt số byte mong đợi thì huỷ tệp dở.
    public func append(_ chunk: Data, to path: String) -> MediaAppendResult {
        guard let record = partials[path], let part = locate(path, suffix: LibraryFileScanner.partialSuffix) else {
            return .notStarted
        }
        let facts = StandbyDisk.facts(part)
        guard facts.kind == .file else {
            forgetPartial(path)
            return .notStarted
        }
        guard chunk.count <= record.byteCount - facts.byteCount else {
            remove(part)
            forgetPartial(path)
            return .overflow
        }
        guard !chunk.isEmpty else {
            return .written(bytesOnDisk: facts.byteCount)
        }
        do {
            let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: part))
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: chunk)
            return .written(bytesOnDisk: facts.byteCount + chunk.count)
        } catch {
            return failed(.ioFailure)
        }
    }

    /// Chốt một lượt tải: đủ byte thì đặt mốc sửa, chuyển bản cũ vào thùng rác, đổi tên vào chỗ. Mất điện giữa hai bước
    /// cuối thì tệp dở đã đủ byte còn đó, lần sau ``begin(_:)`` trả `complete`.
    public func finish(_ item: LibraryManifestItem, trashedAt: Date) -> MediaFinishResult {
        guard let record = partials[item.path], record.etag == item.etag, let target = locate(item.path) else {
            return .notStarted
        }
        let part = target + LibraryFileScanner.partialSuffix
        let facts = StandbyDisk.facts(part)
        guard facts.kind == .file else {
            forgetPartial(item.path)
            return .notStarted
        }
        if facts.byteCount < record.byteCount {
            return .incomplete(bytesOnDisk: facts.byteCount)
        }
        if facts.byteCount > record.byteCount {
            remove(part)
            forgetPartial(item.path)
            return .overflow
        }
        StandbyDisk.setModified(part, millis: item.modifiedAt)
        guard StandbyDisk.sync(part) else {
            return failed(.ioFailure)
        }
        if StandbyDisk.facts(target).kind != .missing {
            guard moveToTrash(item.path, at: trashedAt) else {
                return failed(.ioFailure)
            }
        }
        guard StandbyDisk.move(part, to: target) else {
            return failed(.ioFailure)
        }
        forgetPartial(item.path)
        if files[item.path] != nil || files.count < LibraryManifest.maxItems {
            files[item.path] = FileRecord(
                path: item.path, etag: item.etag, byteCount: item.byteCount,
                modified: StandbyDisk.facts(target).modifiedNanos)
            unsavedFiles += 1
            if unsavedFiles >= Self.filesPerIndexWrite {
                flush()
            }
        }
        return .finished
    }

    /// Bỏ tệp dở (kế hoạch, hay máy chính trả phiên bản khác).
    public func discardPartials(_ paths: [String]) {
        var changed = false
        for path in paths {
            if let part = locate(path, suffix: LibraryFileScanner.partialSuffix) {
                remove(part)
            }
            changed = partials.removeValue(forKey: path) != nil || changed
        }
        if changed {
            _ = savePartials()
        }
    }

    // MARK: - Thùng rác

    /// Chuyển tệp máy chính không còn vào thùng rác. Trả số tệp đã chuyển; tệp không chuyển được thì để nguyên.
    @discardableResult
    public func moveToTrash(_ paths: [String], at date: Date) -> Int {
        var moved = 0
        for path in paths {
            if moveToTrash(path, at: date) {
                moved += 1
            } else {
                ioFailures += 1
            }
        }
        return moved
    }

    private func moveToTrash(_ path: String, at date: Date) -> Bool {
        guard let source = locate(path) else {
            return false
        }
        // Liên kết mềm thì chuyển chính liên kết, không đụng thứ nó trỏ tới.
        let kind = StandbyDisk.facts(source).kind
        guard kind == .file || kind == .link else {
            return false
        }
        let stamp = StandbyTimestamp.string(from: date)
        let components = path.split(separator: "/").map(String.init)
        guard let name = components.last else {
            return false
        }
        for attempt in 0..<Self.maxTrashAttempts {
            let folder = attempt == 0 ? stamp : "\(stamp)-\(attempt)"
            guard let parent = directory(Self.trashComponents + [folder] + components.dropLast(), create: true) else {
                return false
            }
            let destination = parent + "/" + name
            guard StandbyDisk.facts(destination).kind == .missing else {
                continue
            }
            guard StandbyDisk.move(source, to: destination) else {
                return false
            }
            files[path] = nil
            return true
        }
        return false
    }

    /// Xoá hẳn phần `.trash/standby/` quá ``trashRetention``. Tên lạ thì để nguyên. Trả số thư mục đã xoá.
    @discardableResult
    public func purgeTrash(now: Date) -> Int {
        guard let trash = directory(Self.trashComponents, create: false) else {
            return 0
        }
        let cutoff = now.addingTimeInterval(-Self.trashRetention)
        var removed = 0
        for name in StandbyDisk.names(in: trash) ?? [] {
            guard let date = StandbyTimestamp.date(fromName: name), date < cutoff else {
                continue
            }
            if (try? FileManager.default.removeItem(atPath: trash + "/" + name)) != nil {
                removed += 1
            }
        }
        return removed
    }

    /// Ghi sổ `files.json` nếu có gì mới. Gọi khi hết một lượt chép và khi thoát.
    public func flush() {
        guard unsavedFiles > 0 else {
            return
        }
        if writeIndex(files.values.sorted { $0.path < $1.path }, name: Self.filesFile) {
            unsavedFiles = 0
        } else {
            // Mất sổ này chỉ tốn công: chờ thêm một đợt rồi thử lại, không ghi lại ở từng tệp.
            unsavedFiles = 1
        }
    }

    // MARK: - Đường dẫn

    /// Đường dẫn tuyệt đối của một tệp thư viện; `nil` khi không an toàn, thuộc loại không chép, hay có thư mục cha không
    /// phải thư mục thật. `create`: tạo thư mục cha còn thiếu.
    private func locate(_ path: String, suffix: String = "", create: Bool = false) -> String? {
        guard LibraryPath.isSafe(path), !LibraryPath.isExcluded(path) else {
            return nil
        }
        let components = path.split(separator: "/").map(String.init)
        guard let name = components.last, let parent = directory(Array(components.dropLast()), create: create) else {
            return nil
        }
        return parent + "/" + name + suffix
    }

    /// Đi từng bậc từ thư mục gốc; gặp liên kết mềm hay tệp thì dừng.
    private func directory(_ components: [String], create: Bool) -> String? {
        guard StandbyDisk.facts(base).kind == .directory else {
            return nil
        }
        var current = base
        for component in components {
            current += "/" + component
            switch StandbyDisk.facts(current).kind {
            case .directory:
                continue
            case .missing where create:
                guard
                    (try? FileManager.default.createDirectory(atPath: current, withIntermediateDirectories: false))
                        != nil
                else {
                    return nil
                }
            case .missing, .file, .link, .other:
                return nil
            }
        }
        return current
    }

    private func remove(_ path: String) {
        if StandbyDisk.facts(path).kind != .missing, StandbyDisk.facts(path).kind != .directory {
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    private func failed<Result>(_ result: Result) -> Result {
        ioFailures += 1
        return result
    }

    // MARK: - Sổ

    private func forgetPartial(_ path: String) {
        if partials.removeValue(forKey: path) != nil {
            _ = savePartials()
        }
    }

    private func savePartials() -> Bool {
        writeIndex(partials.values.sorted { $0.path < $1.path }, name: Self.partialsFile)
    }

    private func writeIndex(_ value: some Encodable, name: String) -> Bool {
        guard let folder = directory(Self.indexComponents, create: true),
            let data = try? NodeCoding.makeEncoder().encode(value),
            StandbyDisk.write(data, to: folder + "/" + name, durable: false)
        else {
            return failed(false)
        }
        return true
    }

    private static func readIndex<Value: Decodable>(_ type: Value.Type, base: String, name: String) -> Value? {
        let path = ([base] + indexComponents + [name]).joined(separator: "/")
        guard let data = StandbyDisk.read(path, limit: maxIndexBytes) else {
            return nil
        }
        return try? NodeCoding.makeDecoder().decode(type, from: data)
    }
}
