import CoreModel
import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// Kết quả ghi nối một khối vào tệp dở.
public enum MediaAppendResult: Sendable, Hashable {
    /// Đã ghi; số byte của tệp dở sau khi ghi.
    case written(bytesOnDisk: Int)
    /// Vượt số byte mong đợi: tệp dở đã bị huỷ, phải tải lại từ 0.
    case overflow
    /// Lỗi đĩa (đầy ổ, mất quyền): tệp dở giữ nguyên, thử lại sau.
    case ioFailure
    /// Không có lượt tải nào đang mở cho mã này (chưa `beginDownload`, hay đã bị huỷ).
    case notStarted
}

/// Kết quả chốt một lượt tải.
public enum MediaFinishResult: Sendable, Hashable {
    /// Tệp đủ đã thay bản cũ; từ giờ `url(for:)` trả tệp này.
    case finished
    /// Chưa đủ byte: tệp dở giữ lại để nối tiếp.
    case incomplete(bytesOnDisk: Int)
    /// Tệp dở dài hơn số byte mong đợi: đã huỷ, tải lại từ 0.
    case overflow
    case ioFailure
    case notStarted
}

/// Bộ đệm media trên đĩa của máy con (giai đoạn 2b, mục 5). Actor; đọc ghi đĩa ngay trong actor, nên tầng ứng dụng
/// (TM.6) dùng nó ở nền, không bao giờ từ luồng chính hay vòng dựng hình.
///
/// Bố cục: `<gốc>/<id>.<ext>` tệp đủ, `<gốc>/<id>.part` tệp dở, `<gốc>/index.json` chỉ mục. Tên tệp chỉ dựng từ mã
/// và phần mở rộng đã kiểm (`MediaFileName`), tên lạ bị từ chối, không bao giờ ghi ra ngoài thư mục gốc. Tệp dở không
/// bao giờ lộ qua `url(for:)`: đủ đúng số byte mới đổi tên (`rename` đè lên bản cũ cùng tên, nên bản cũ vẫn phát được
/// tới lúc đó).
///
/// Chỉ mục ghi nguyên tử (tệp tạm rồi thay). Lúc mở luôn quét thư mục rồi đối chiếu chỉ mục: chỉ mục thiếu, hỏng, cụt,
/// phiên bản lạ thì dựng lại từ thư mục (tệp đủ lấy kích thước thật, `etag` rỗng: planner chấp nhận khi cùng số byte
/// và `reconcile(with:)` điền `etag`, khác số byte thì tải lại); mục trỏ tệp đã mất thì bỏ; tệp lạ thì kệ, không xoá.
/// Không ném lỗi.
public actor NodeMediaStore {
    public static let indexFileName = "index.json"
    public static let indexVersion = 1
    /// Tổng số mục (tệp đủ và tệp dở) tối đa.
    public static let maxEntries = 50_000
    /// Số mã nhớ lần tải lại vì giải mã hỏng tối đa.
    public static let maxRetries = 1_000
    /// Chỉ mục lớn hơn chừng này coi là hỏng.
    static let maxIndexBytes = 64 * 1_024 * 1_024

    struct PartialRecord: Sendable, Hashable, Codable {
        var id: MediaID
        var fileExtension: String
        var etag: String
        var expectedBytes: Int
    }

    struct RetryRecord: Sendable, Hashable, Codable {
        var id: MediaID
        var etag: String
        /// Đã hỏng lần hai cùng `etag`: không tự tải lại nữa.
        var bad: Bool
    }

    struct Index: Sendable, Codable {
        var version: Int
        var entries: [MediaCacheEntry]
        var partials: [PartialRecord]
        var retries: [RetryRecord]
    }

    public let root: URL
    private var entries: [MediaID: MediaCacheEntry] = [:]
    private var partials: [MediaID: PartialRecord] = [:]
    private var retries: [MediaID: RetryRecord] = [:]
    private var dirty = false
    /// Lần mở này phải dựng lại chỉ mục (thiếu, hỏng, phiên bản lạ).
    public private(set) var rebuiltIndex = false
    /// Số mục chỉ mục bị bỏ lúc mở (tên lạ, trỏ tệp đã mất, vượt trần).
    public private(set) var droppedIndexEntries = 0
    /// Số lần lỗi đĩa từ lúc mở.
    public private(set) var ioFailures = 0

    /// `now`: giờ gán làm `lastUsed` cho tệp tìm thấy khi quét mà chỉ mục không có.
    public init(root: URL, now: Date) {
        self.root = root.standardizedFileURL
        try? FileManager.default.createDirectory(at: self.root, withIntermediateDirectories: true)
        let loaded = Self.load(root: self.root, now: now)
        entries = loaded.entries
        partials = loaded.partials
        retries = loaded.retries
        rebuiltIndex = loaded.rebuilt
        droppedIndexEntries = loaded.dropped
        if loaded.changed {
            dirty = true
        }
    }

    // MARK: - Đọc

    public func snapshot() -> MediaCacheSnapshot {
        let complete = entries.values.sorted { $0.id < $1.id }
        let partial = partials.values.sorted { $0.id < $1.id }.map { record in
            MediaPartialEntry(
                id: record.id, etag: record.etag,
                bytesOnDisk: partialURL(record.id).flatMap { Self.regularFileSize($0) } ?? 0)
        }
        return MediaCacheSnapshot(complete: complete, partial: partial)
    }

    /// Đường dẫn tệp ĐỦ của một media; `nil` khi chưa có. Không bao giờ trả tệp dở.
    public func url(for id: MediaID) -> URL? {
        guard let entry = entries[id], let name = MediaFileName.completeName(id, entry.fileExtension) else {
            return nil
        }
        return root.appendingPathComponent(name, isDirectory: false)
    }

    public func has(_ id: MediaID) -> Bool {
        entries[id] != nil
    }

    /// Mã có tệp đủ, để `NodeSceneGate` hỏi `hasMedia` mà không gọi vào actor từng lần.
    public var availableIDs: Set<MediaID> {
        Set(entries.keys)
    }

    /// Mã trong danh sách đã hỏng hai lần cùng `etag` (`quarantine`): planner bỏ qua chúng.
    public func blocked(in manifest: MediaManifest) -> Set<MediaID> {
        let bad = retries.values.filter(\.bad)
        guard !bad.isEmpty else {
            return []
        }
        var etags: [MediaID: String] = [:]
        for item in manifest.items where etags[item.id] == nil {
            etags[item.id] = item.etag
        }
        return Set(bad.filter { etags[$0.id] == $0.etag }.map(\.id))
    }

    // MARK: - Tải

    /// Mở một lượt tải. Trả vị trí thật để nối tiếp: theo kích thước `.part` trên đĩa (lệch với chỉ mục hay với
    /// `download.resumeOffset` thì theo đĩa); `.part` khác `etag`, khác số byte mong đợi hay dài hơn thì xoá, trả 0.
    /// `nil` khi tên không hợp lệ, số byte âm hay bộ đệm đã đủ `maxEntries` mục.
    public func beginDownload(_ download: MediaDownload) -> Int? {
        guard download.expectedBytes >= 0, MediaFileName.completeName(download.id, download.fileExtension) != nil,
            let part = partialURL(download.id)
        else {
            return nil
        }
        if partials[download.id] == nil, entries[download.id] == nil,
            entries.count + partials.count >= Self.maxEntries
        {
            return nil
        }
        var offset = 0
        if let previous = partials[download.id], !previous.etag.isEmpty, previous.etag == download.etag,
            previous.expectedBytes == download.expectedBytes, let size = Self.regularFileSize(part),
            size <= download.expectedBytes
        {
            offset = size
        } else {
            removeFile(part)
            guard FileManager.default.createFile(atPath: part.path, contents: Data()) else {
                ioFailures += 1
                partials[download.id] = nil
                dirty = true
                saveIndex()
                return nil
            }
        }
        partials[download.id] = PartialRecord(
            id: download.id, fileExtension: download.fileExtension, etag: download.etag,
            expectedBytes: download.expectedBytes)
        dirty = true
        saveIndex()
        return offset
    }

    /// Ghi nối một khối vào tệp dở. Vượt số byte mong đợi thì huỷ tệp dở (`overflow`); lỗi đĩa trả `ioFailure`.
    public func append(_ chunk: Data, to id: MediaID) -> MediaAppendResult {
        guard let record = partials[id], let part = partialURL(id) else {
            return .notStarted
        }
        guard let size = Self.regularFileSize(part) else {
            // Tệp dở biến mất (ai đó xoá): bắt đầu lại.
            dropPartial(id)
            return .notStarted
        }
        guard size + chunk.count <= record.expectedBytes else {
            dropPartial(id)
            return .overflow
        }
        guard !chunk.isEmpty else {
            return .written(bytesOnDisk: size)
        }
        do {
            let handle = try FileHandle(forWritingTo: part)
            defer { try? handle.close() }
            let end = try handle.seekToEnd()
            try handle.write(contentsOf: chunk)
            return .written(bytesOnDisk: Int(end) + chunk.count)
        } catch {
            ioFailures += 1
            return .ioFailure
        }
    }

    /// Chốt một lượt tải: đủ đúng số byte thì đổi tên `.part` thành tệp đủ (đè bản cũ cùng tên; bản cũ khác phần mở
    /// rộng thì xoá sau khi đổi tên), cập nhật chỉ mục. Thiếu byte thì giữ `.part`.
    public func finish(_ id: MediaID, now: Date) -> MediaFinishResult {
        guard let record = partials[id], let part = partialURL(id),
            let name = MediaFileName.completeName(id, record.fileExtension)
        else {
            return .notStarted
        }
        guard let size = Self.regularFileSize(part) else {
            dropPartial(id)
            return .notStarted
        }
        if size < record.expectedBytes {
            return .incomplete(bytesOnDisk: size)
        }
        if size > record.expectedBytes {
            dropPartial(id)
            return .overflow
        }
        let target = root.appendingPathComponent(name, isDirectory: false)
        guard rename(part.path, target.path) == 0 else {
            ioFailures += 1
            return .ioFailure
        }
        if let old = entries[id], old.fileExtension != record.fileExtension,
            let oldName = MediaFileName.completeName(id, old.fileExtension)
        {
            removeFile(root.appendingPathComponent(oldName, isDirectory: false))
        }
        partials[id] = nil
        entries[id] = MediaCacheEntry(
            id: id, fileExtension: record.fileExtension, byteCount: size, etag: record.etag, lastUsed: now)
        dirty = true
        saveIndex()
        return .finished
    }

    // MARK: - Dọn

    /// Đánh dấu vừa dùng (đem vẽ). Không ghi chỉ mục ngay; `flush()` ghi.
    public func markUsed(_ ids: [MediaID], now: Date) {
        for id in ids where entries[id] != nil {
            entries[id]?.lastUsed = now
            dirty = true
        }
    }

    /// Xoá tệp đủ (kế hoạch dọn).
    public func remove(_ ids: [MediaID]) {
        var changed = false
        for id in ids {
            guard let entry = entries.removeValue(forKey: id) else {
                continue
            }
            if let name = MediaFileName.completeName(id, entry.fileExtension) {
                removeFile(root.appendingPathComponent(name, isDirectory: false))
            }
            changed = true
        }
        if changed {
            dirty = true
            saveIndex()
        }
    }

    /// Bỏ tệp dở.
    public func discardPartials(_ ids: [MediaID]) {
        var changed = false
        for id in ids where partials[id] != nil {
            if let part = partialURL(id) {
                removeFile(part)
            }
            partials[id] = nil
            changed = true
        }
        if changed {
            dirty = true
            saveIndex()
        }
    }

    /// Tệp giải mã hỏng: xoá khỏi bộ đệm. Trả `true` khi nên tải lại (lần đầu với `etag` này); lần hai cùng `etag` thì
    /// đánh dấu hỏng, trả `false`, và `blocked(in:)` có mã này tới khi máy chủ có phiên bản tệp khác.
    @discardableResult
    public func quarantine(_ id: MediaID) -> Bool {
        guard let entry = entries.removeValue(forKey: id) else {
            return false
        }
        if let name = MediaFileName.completeName(id, entry.fileExtension) {
            removeFile(root.appendingPathComponent(name, isDirectory: false))
        }
        let retry: Bool
        if let previous = retries[id], previous.etag == entry.etag {
            retries[id] = RetryRecord(id: id, etag: entry.etag, bad: true)
            retry = false
        } else {
            if retries[id] == nil, retries.count >= Self.maxRetries, let oldest = retries.keys.min() {
                retries[oldest] = nil
            }
            retries[id] = RetryRecord(id: id, etag: entry.etag, bad: false)
            retry = true
        }
        dirty = true
        saveIndex()
        return retry
    }

    /// Điền `etag` cho tệp đủ có `etag` rỗng (chỉ mục vừa dựng lại) khi cùng phần mở rộng và số byte với mục của danh
    /// sách. Trả số mục đã điền.
    @discardableResult
    public func reconcile(with manifest: MediaManifest) -> Int {
        var filled = 0
        for item in manifest.items {
            guard let entry = entries[item.id], entry.etag.isEmpty, entry.byteCount == item.byteCount,
                entry.fileExtension == item.fileExtension
            else {
                continue
            }
            entries[item.id]?.etag = item.etag
            filled += 1
        }
        if filled > 0 {
            dirty = true
            saveIndex()
        }
        return filled
    }

    /// Ghi chỉ mục nếu có thay đổi chưa ghi (`markUsed`).
    public func flush() {
        saveIndex()
    }

    // MARK: - Bên trong

    private func partialURL(_ id: MediaID) -> URL? {
        MediaFileName.partialName(id).map { root.appendingPathComponent($0, isDirectory: false) }
    }

    private func dropPartial(_ id: MediaID) {
        if let part = partialURL(id) {
            removeFile(part)
        }
        partials[id] = nil
        dirty = true
        saveIndex()
    }

    private func removeFile(_ url: URL) {
        // Chỉ xoá tệp nằm ngay trong thư mục gốc.
        guard url.deletingLastPathComponent().standardizedFileURL.path == root.path else {
            return
        }
        try? FileManager.default.removeItem(at: url)
    }

    private func saveIndex() {
        guard dirty else {
            return
        }
        let index = Index(
            version: Self.indexVersion,
            entries: entries.values.sorted { $0.id < $1.id },
            partials: partials.values.sorted { $0.id < $1.id },
            retries: retries.values.sorted { $0.id < $1.id }
        )
        guard let data = try? NodeCoding.makeEncoder().encode(index) else {
            ioFailures += 1
            return
        }
        do {
            try data.write(to: root.appendingPathComponent(Self.indexFileName, isDirectory: false), options: .atomic)
            dirty = false
        } catch {
            ioFailures += 1
        }
    }

    /// Kích thước tệp thường (không theo liên kết); `nil` khi không có hay không phải tệp thường.
    static func regularFileSize(_ url: URL) -> Int? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
            (attributes[.type] as? FileAttributeType) == .typeRegular
        else {
            return nil
        }
        if let number = attributes[.size] as? NSNumber {
            return number.intValue
        }
        return attributes[.size] as? Int
    }

    struct Loaded {
        var entries: [MediaID: MediaCacheEntry] = [:]
        var partials: [MediaID: PartialRecord] = [:]
        var retries: [MediaID: RetryRecord] = [:]
        var rebuilt = false
        var dropped = 0
        var changed = false
    }

    /// Quét thư mục rồi đối chiếu chỉ mục.
    static func load(root: URL, now: Date) -> Loaded {
        var result = Loaded()
        // Tệp trên đĩa: tệp đủ theo mã (có thể nhiều phần mở rộng), tệp dở.
        var files: [MediaID: [String: Int]] = [:]
        var parts: [MediaID: Int] = [:]
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        for name in names.sorted() {
            guard let dot = name.lastIndex(of: ".") else {
                continue
            }
            let id = MediaID(String(name[..<dot]))
            let ext = String(name[name.index(after: dot)...])
            guard MediaFileName.isValidID(id),
                let size = regularFileSize(root.appendingPathComponent(name, isDirectory: false))
            else {
                continue
            }
            if ext == "part" {
                parts[id] = size
            } else if MediaFileName.completeName(id, ext) != nil {
                files[id, default: [:]][ext] = size
            }
        }

        let index = readIndex(root: root)
        if index == nil {
            result.rebuilt = true
            result.changed = true
        }
        var count = 0
        for entry in index?.entries ?? [] {
            guard count < maxEntries, result.entries[entry.id] == nil,
                MediaFileName.completeName(entry.id, entry.fileExtension) != nil,
                let size = files[entry.id]?[entry.fileExtension]
            else {
                result.dropped += 1
                result.changed = true
                continue
            }
            var kept = entry
            if size != entry.byteCount {
                // Kích thước thật lệch chỉ mục: theo đĩa, quên phiên bản để planner xét lại.
                kept.byteCount = size
                kept.etag = ""
                result.changed = true
            }
            result.entries[entry.id] = kept
            count += 1
        }
        for record in index?.partials ?? [] {
            guard count < maxEntries, result.partials[record.id] == nil, parts[record.id] != nil,
                MediaFileName.completeName(record.id, record.fileExtension) != nil, record.expectedBytes >= 0
            else {
                result.dropped += 1
                result.changed = true
                continue
            }
            result.partials[record.id] = record
            count += 1
        }
        for record in index?.retries ?? [] where result.retries.count < maxRetries {
            result.retries[record.id] = record
        }
        // Tệp đủ chỉ mục không có: thêm với `etag` rỗng (phần mở rộng nhỏ nhất khi một mã có nhiều tệp).
        for id in files.keys.sorted() where result.entries[id] == nil && count < maxEntries {
            guard let ext = files[id]?.keys.min(), let size = files[id]?[ext] else {
                continue
            }
            result.entries[id] = MediaCacheEntry(id: id, fileExtension: ext, byteCount: size, etag: "", lastUsed: now)
            result.changed = true
            count += 1
        }
        // Tệp dở chỉ mục không có: không biết phiên bản, planner sẽ bỏ.
        for id in parts.keys.sorted() where result.partials[id] == nil && count < maxEntries {
            result.partials[id] = PartialRecord(id: id, fileExtension: "", etag: "", expectedBytes: 0)
            result.changed = true
            count += 1
        }
        return result
    }

    static func readIndex(root: URL) -> Index? {
        let url = root.appendingPathComponent(indexFileName, isDirectory: false)
        guard let size = regularFileSize(url), size <= maxIndexBytes, let data = try? Data(contentsOf: url),
            let index = try? NodeCoding.makeDecoder().decode(Index.self, from: data), index.version == indexVersion
        else {
            return nil
        }
        return index
    }
}
