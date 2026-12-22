import Foundation

/// Một tệp đang có trong thư viện bản sao của máy dự phòng.
public struct LibraryReplicaFile: Sendable, Hashable {
    public var path: String
    public var byteCount: Int
    /// Rỗng khi chưa biết tệp thuộc phiên bản nào (thư mục có sẵn, mốc sửa lạ).
    public var etag: String

    public init(path: String, byteCount: Int, etag: String) {
        self.path = path
        self.byteCount = byteCount
        self.etag = etag
    }
}

/// Một tệp đang tải dở (`.part`), `path` là đường dẫn của tệp đích.
public struct LibraryPartialFile: Sendable, Hashable {
    public var path: String
    public var etag: String
    public var bytesOnDisk: Int

    public init(path: String, etag: String, bytesOnDisk: Int) {
        self.path = path
        self.etag = etag
        self.bytesOnDisk = bytesOnDisk
    }
}

/// Ảnh chụp thư mục thư viện bản sao. Tệp thuộc luật loại trừ (`.trash/`, `.part`…) có lẫn vào cũng không sao: bị bỏ qua.
public struct LibraryReplicaSnapshot: Sendable, Hashable {
    public var files: [LibraryReplicaFile]
    public var partials: [LibraryPartialFile]

    public init(files: [LibraryReplicaFile] = [], partials: [LibraryPartialFile] = []) {
        self.files = files
        self.partials = partials
    }
}

/// Một lượt tải `GET /node/standby/file/<đường dẫn>`, nối tiếp từ `resumeOffset` bằng `Range` và `If-Range`.
public struct LibraryDownload: Sendable, Hashable {
    public var item: LibraryManifestItem
    public var resumeOffset: Int
    /// Đang có bản cũ ở đường dẫn này: tải xong thì chuyển bản cũ vào thùng rác rồi mới đổi tên bản mới vào.
    public var replaces: Bool

    public init(item: LibraryManifestItem, resumeOffset: Int = 0, replaces: Bool = false) {
        self.item = item
        self.resumeOffset = resumeOffset
        self.replaces = replaces
    }
}

/// Kế hoạch đồng bộ thư viện bản sao.
public struct LibrarySyncPlan: Sendable, Hashable {
    /// Theo thứ tự tải.
    public var downloads: [LibraryDownload] = []
    /// Tệp máy chính không còn: chuyển vào `.trash/standby/<thời điểm>/`, không xoá thẳng. Theo thứ tự đường dẫn.
    public var trash: [String] = []
    /// Số tệp thừa được giữ lại vì danh sách không đủ tin (rỗng, bị cắt, có mục hỏng).
    public var heldTrash = 0
    /// Tệp dở cần bỏ (khác `etag`, dài hơn, không còn cần).
    public var discardPartials: [String] = []
    /// Số tệp đã đúng phiên bản.
    public var have = 0
    /// Tổng số tệp của danh sách.
    public var need = 0
    public var bytesLeft = 0

    public init() {}

    /// Phần `library` của ``StandbyAck``.
    public var progress: StandbyAck.Library {
        StandbyAck.Library(have: have, need: need, bytesLeft: bytesLeft)
    }
}

/// So danh sách của máy chính với thư mục bản sao (mục 4.1), thuần, tất định.
///
/// - Cùng số byte và cùng `etag` là đủ. `etag` rỗng: media cùng số byte thì nhận, tài liệu thì tải lại (hai bản JSON có
///   thể trùng độ dài).
/// - Tệp dở cùng `etag`, không dài hơn, thì nối tiếp.
/// - Thứ tự: tài liệu `.json`, media `urgent` (đang lên màn, theo thứ tự cho), rồi phần còn lại theo đường dẫn.
/// - Tệp thừa vào thùng rác, trừ khi danh sách rỗng, bị cắt hay có mục hỏng (ổ thư viện của máy chính vừa rớt không được
///   làm rỗng bản sao), và trừ khi chỉ khác hoa thường với một tệp có trong danh sách (cùng một tệp trên ổ của máy Mac).
public enum LibrarySyncPlanner {
    public static func plan(
        manifest: LibraryManifest, replica: LibraryReplicaSnapshot, urgent: [String] = []
    ) -> LibrarySyncPlan {
        var plan = LibrarySyncPlan()
        let items = manifest.items
        plan.need = items.count
        var partials: [String: LibraryPartialFile] = [:]
        for partial in replica.partials where partials[partial.path] == nil {
            partials[partial.path] = partial
        }
        var discard: [String] = []

        // Tra bằng bảng băm: thứ tự liệt kê của ổ đĩa không xếp sẵn, mà xếp 100 000 chuỗi chậm hơn nhiều.
        let files = replica.files
        var positions = [String: Int](minimumCapacity: files.count)
        for index in files.indices {
            positions[files[index].path] = index
        }
        var known = [Bool](repeating: false, count: files.count)
        var surplus: [String] = []
        var documents: [LibraryDownload] = []
        var media: [LibraryDownload] = []
        for item in items {
            var replaces = false
            if let position = positions[item.path] {
                known[position] = true
                if isSatisfied(files[position], by: item) {
                    plan.have += 1
                    continue
                }
                replaces = true
            }
            var offset = 0
            if !partials.isEmpty, let partial = partials.removeValue(forKey: item.path) {
                if partial.etag == item.etag, (0...item.byteCount).contains(partial.bytesOnDisk) {
                    offset = partial.bytesOnDisk
                } else {
                    discard.append(item.path)
                }
            }
            plan.bytesLeft = MediaSyncPlanner.saturatingAdd(plan.bytesLeft, item.byteCount - offset)
            let download = LibraryDownload(item: item, resumeOffset: offset, replaces: replaces)
            if LibraryPath.isDocument(item.path) {
                documents.append(download)
            } else {
                media.append(download)
            }
        }
        for index in files.indices where !known[index] && positions[files[index].path] == index {
            surplus.append(files[index].path)
        }
        surplus.sort()
        discard.append(contentsOf: partials.keys)
        plan.discardPartials = discard.sorted()
        plan.downloads = documents + sorted(media, urgent: urgent)

        surplus.removeAll { LibraryPath.isExcluded($0) || !LibraryPath.isSafe($0) }
        if manifest.isComplete, !items.isEmpty {
            if !surplus.isEmpty, !plan.downloads.isEmpty {
                let incoming = Set(plan.downloads.filter { !$0.replaces }.map { $0.item.path.lowercased() })
                surplus.removeAll { incoming.contains($0.lowercased()) }
            }
            plan.trash = surplus
        } else {
            plan.heldTrash = surplus.count
        }
        return plan
    }

    public static func isSatisfied(_ file: LibraryReplicaFile, by item: LibraryManifestItem) -> Bool {
        guard file.byteCount == item.byteCount else {
            return false
        }
        return file.etag == item.etag || (file.etag.isEmpty && !LibraryPath.isDocument(item.path))
    }

    /// Xếp lại phần còn phải tải khi media đang lên màn đổi, không phải quét lại thư mục.
    static func prioritized(_ downloads: some Sequence<LibraryDownload>, urgent: [String]) -> [LibraryDownload] {
        var documents: [LibraryDownload] = []
        var media: [LibraryDownload] = []
        for download in downloads {
            if LibraryPath.isDocument(download.item.path) {
                documents.append(download)
            } else {
                media.append(download)
            }
        }
        return documents + sorted(media, urgent: urgent)
    }

    private static func sorted(_ media: [LibraryDownload], urgent: [String]) -> [LibraryDownload] {
        guard !urgent.isEmpty, !media.isEmpty else {
            return media
        }
        var rank: [String: Int] = [:]
        for (index, path) in urgent.enumerated() where rank[path] == nil {
            rank[path] = index
        }
        var first: [(rank: Int, download: LibraryDownload)] = []
        var rest: [LibraryDownload] = []
        for download in media {
            if let position = rank[download.item.path] {
                first.append((position, download))
            } else {
                rest.append(download)
            }
        }
        return first.sorted { $0.rank < $1.rank }.map(\.download) + rest
    }
}
