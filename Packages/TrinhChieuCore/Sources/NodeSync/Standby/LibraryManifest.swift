import Foundation

// Tệp nguy hiểm: tên trường JSON của `LibraryManifest`, `LibraryManifestItem` là hợp đồng giữa Máy chính và Máy dự
// phòng (TM.11, `GET /node/standby/library`).

/// Đường dẫn tương đối trong thư mục thư viện: luật an toàn và luật loại trừ (mục 4.1). Dùng ở cả hai đầu: máy chính
/// khi lập danh sách và trả tệp, máy dự phòng khi đọc danh sách (không bao giờ ghi ra ngoài thư mục gốc).
public enum LibraryPath {
    /// Số ký tự (điểm mã Unicode) tối đa.
    public static let maxLength = 512
    /// Độ dài tối đa sau khi mã hoá phần trăm: dòng yêu cầu HTTP có trần 2048 byte.
    public static let maxEncodedLength = 1_900
    static let mediaCache = "media"

    /// Tương đối, không `..`, không rỗng giữa hai dấu `/`, không ký tự điều khiển, không quá dài.
    public static func isSafe(_ path: String) -> Bool {
        var count = 0
        var encoded = 0
        // Độ dài phần đang đọc và phần đó có toàn dấu chấm không.
        var partLength = 0
        var onlyDots = true
        for scalar in path.unicodeScalars {
            let value = scalar.value
            count += 1
            guard count <= maxLength, value >= 0x20, !(0x7F...0x9F).contains(value) else {
                return false
            }
            encoded += isUnreserved(value) ? 1 : (value < 0x80 ? 3 : value < 0x800 ? 6 : value < 0x10000 ? 9 : 12)
            if value == 0x2F {
                guard partLength > 0, !(onlyDots && partLength <= 2) else {
                    return false
                }
                partLength = 0
                onlyDots = true
            } else {
                partLength += 1
                if value != 0x2E {
                    onlyDots = false
                }
            }
        }
        return partLength > 0 && !(onlyDots && partLength <= 2) && encoded <= maxEncodedLength
    }

    /// Không chép sang máy dự phòng: `.cache/` (trừ `.cache/media/`), `.trash/`, tệp tạm, bản sao cũ, bản xung đột, tệp
    /// đang tải dở, `.DS_Store`. So không phân biệt hoa thường như ổ của máy Mac.
    public static func isExcluded(_ path: String) -> Bool {
        // Đường nhanh cho đa số tệp: xét phần đầu và tên tệp trên byte.
        let first = path.utf8.first
        if first == UInt8(ascii: ".") {
            let parts = path.split(separator: "/", omittingEmptySubsequences: false).prefix(3)
            let head = parts.first.map { $0.lowercased() }
            if head == ".trash" {
                return true
            }
            if head == ".cache", parts.count < 3 || parts.dropFirst().first?.lowercased() != mediaCache {
                return true
            }
        }
        let name = (path.utf8.lastIndex(of: UInt8(ascii: "/")).map { path[path.utf8.index(after: $0)...] } ?? path[...])
            .lowercased()
        return name.hasSuffix(".tmp") || name.hasSuffix(".bak") || name.hasSuffix(".part") || name == ".ds_store"
            || name.contains(".conflict-")
    }

    /// Tệp tài liệu (JSON nhỏ), chép trước media.
    public static func isDocument(_ path: String) -> Bool {
        path.hasSuffix(".json")
    }

    /// Mã hoá phần trăm cho `GET /node/standby/file/<đường dẫn>`, giữ dấu `/`.
    public static func encoded(_ path: String) -> String {
        path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path
    }

    private static let allowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/")

    private static func isUnreserved(_ value: UInt32) -> Bool {
        switch value {
        case 48...57, 65...90, 97...122, 0x2D, 0x2E, 0x2F, 0x5F, 0x7E: true
        default: false
        }
    }
}

/// Một tệp của thư viện máy chính.
public struct LibraryManifestItem: Sendable, Hashable, Codable {
    /// Đường dẫn tương đối trong thư mục thư viện.
    public var path: String
    public var byteCount: Int
    /// Mốc sửa (mili giây từ 1970); máy dự phòng đặt lại mốc này cho bản của nó.
    public var modifiedAt: Int64
    /// `MediaManifestBuilder.etag`: đổi khi tệp đổi.
    public var etag: String

    public init(path: String, byteCount: Int, modifiedAt: Int64, etag: String) {
        self.path = path
        self.byteCount = byteCount
        self.modifiedAt = modifiedAt
        self.etag = etag
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case byteCount
        case modifiedAt
        case etag
    }

    /// Mục hỏng (đường dẫn không an toàn hay thuộc loại không chép, số byte âm, thiếu `etag`) ném lỗi để
    /// ``LibraryManifest`` bỏ mục đó.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        path = try container.decode(String.self, forKey: .path)
        byteCount = try container.decode(Int.self, forKey: .byteCount)
        etag = try container.decode(String.self, forKey: .etag)
        modifiedAt = (try? container.decodeIfPresent(Int64.self, forKey: .modifiedAt)) ?? 0
        guard LibraryPath.isSafe(path), !LibraryPath.isExcluded(path), byteCount >= 0, !etag.isEmpty, etag.count <= 128
        else {
            throw DecodingError.dataCorruptedError(forKey: .path, in: container, debugDescription: "mục hỏng")
        }
    }
}

/// Danh sách tệp thư viện của máy chính (mục 4.1), thân `GET /node/standby/library`. Xếp theo đường dẫn, không trùng.
/// Trần ``maxItems`` tệp cả khi dựng lẫn khi giải mã; mục hỏng bị bỏ, không làm hỏng cả danh sách.
public struct LibraryManifest: Sendable, Hashable, Codable {
    public static let maxItems = 100_000
    /// Trần thân máy dự phòng chịu nhận (tầng ứng dụng kiểm khi tải).
    public static let maxBodyBytes = 64 * 1024 * 1024

    /// Tăng mỗi lần nội dung đổi (``LibraryManifestBuilder``).
    public var version: UInt64
    public private(set) var items: [LibraryManifestItem]
    /// Có tệp bị cắt vì vượt trần: danh sách không đủ, không được coi tệp vắng mặt là đã xoá.
    public private(set) var truncated: Bool
    /// Số mục hỏng bị bỏ khi giải mã (không ghi ra JSON).
    public private(set) var droppedItems = 0

    public init(version: UInt64, items: [LibraryManifestItem], truncated: Bool = false) {
        self.version = version
        let ordered = Self.ordered(items)
        self.truncated = truncated || ordered.count > Self.maxItems
        self.items = ordered.count > Self.maxItems ? Array(ordered.prefix(Self.maxItems)) : ordered
    }

    /// Danh sách đủ: tệp không có trong đây là tệp máy chính đã xoá.
    public var isComplete: Bool { !truncated && droppedItems == 0 }

    public func hasSameContent(as other: LibraryManifest) -> Bool {
        truncated == other.truncated && items == other.items
    }

    public static func == (lhs: LibraryManifest, rhs: LibraryManifest) -> Bool {
        lhs.version == rhs.version && lhs.hasSameContent(as: rhs)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(version)
        hasher.combine(items)
        hasher.combine(truncated)
    }

    /// Mục theo đường dẫn (tìm nhị phân).
    public func item(_ path: String) -> LibraryManifestItem? {
        var low = 0
        var high = items.count
        while low < high {
            let middle = (low + high) / 2
            if items[middle].path < path {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low < items.count && items[low].path == path ? items[low] : nil
    }

    /// Xếp theo đường dẫn, trùng thì giữ mục đầu. Đã xếp sẵn thì không xếp lại.
    static func ordered(_ items: [LibraryManifestItem]) -> [LibraryManifestItem] {
        var sorted = true
        var index = 1
        while sorted, index < items.count {
            sorted = items[index - 1].path < items[index].path
            index += 1
        }
        if sorted {
            return items
        }
        var result: [LibraryManifestItem] = []
        result.reserveCapacity(items.count)
        let order = items.indices.sorted { lhs, rhs in
            let left = items[lhs].path
            let right = items[rhs].path
            return left == right ? lhs < rhs : left < right
        }
        for index in order where result.last?.path != items[index].path {
            result.append(items[index])
        }
        return result
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case items
        case truncated
    }

    private struct Lenient: Decodable {
        var item: LibraryManifestItem?

        init(from decoder: any Decoder) throws {
            item = try? LibraryManifestItem(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decode(UInt64.self, forKey: .version)
        var cut = ((try? container.decodeIfPresent(Bool.self, forKey: .truncated)) ?? nil) ?? false
        var items: [LibraryManifestItem] = []
        var dropped = 0
        // Thiếu hay sai `items` là hỏng cả tin: danh sách rỗng giả sẽ bị hiểu là "máy chính không còn tệp nào".
        var list = try container.nestedUnkeyedContainer(forKey: .items)
        while !list.isAtEnd {
            guard items.count < Self.maxItems else {
                cut = true
                break
            }
            if let item = try list.decode(Lenient.self).item {
                items.append(item)
            } else {
                dropped += 1
            }
        }
        self.init(version: version, items: items, truncated: cut)
        droppedItems = dropped
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(items, forKey: .items)
        try container.encode(truncated, forKey: .truncated)
    }
}

/// Dữ kiện một tệp do tầng trên liệt kê ở nền (đường dẫn tương đối, dấu `/`).
public struct LibraryFileFacts: Sendable, Hashable {
    public var path: String
    public var byteCount: Int
    public var modifiedAt: Date

    public init(path: String, byteCount: Int, modifiedAt: Date) {
        self.path = path
        self.byteCount = byteCount
        self.modifiedAt = modifiedAt
    }
}

public struct LibraryManifestBuildResult: Sendable, Equatable {
    public var manifest: LibraryManifest
    /// Số tệp bỏ theo luật loại trừ (bình thường).
    public var excludedCount: Int
    /// Số tệp không chép được (đường dẫn không an toàn hay quá dài, số byte âm).
    public var rejectedCount: Int
    /// Vài đường dẫn đầu không chép được, để ghi nhật ký.
    public var rejected: [String]
}

/// Dựng ``LibraryManifest`` từ danh sách tệp, thuần, tất định (không phụ thuộc thứ tự liệt kê).
public enum LibraryManifestBuilder {
    public static let maxRejectedSamples = 20

    /// `version` tăng một so với `previous` khi nội dung khác, giữ nguyên khi giống; không có `previous` thì 1.
    /// `truncated`: bên liệt kê biết danh sách chưa đủ.
    public static func build(
        files: [LibraryFileFacts], previous: LibraryManifest? = nil, truncated: Bool = false
    ) -> LibraryManifestBuildResult {
        var items: [LibraryManifestItem] = []
        items.reserveCapacity(files.count)
        var excluded = 0
        var rejected: [String] = []
        var rejectedCount = 0
        for file in files {
            guard !LibraryPath.isExcluded(file.path) else {
                excluded += 1
                continue
            }
            guard LibraryPath.isSafe(file.path), file.byteCount >= 0 else {
                rejectedCount += 1
                if rejected.count < maxRejectedSamples {
                    rejected.append(file.path)
                }
                continue
            }
            let millis = (file.modifiedAt.timeIntervalSince1970 * 1000).rounded()
            items.append(
                LibraryManifestItem(
                    path: file.path, byteCount: file.byteCount,
                    modifiedAt: millis.isFinite && abs(millis) < 9e15 ? Int64(millis) : 0,
                    etag: MediaManifestBuilder.etag(byteCount: file.byteCount, modifiedAt: file.modifiedAt)))
        }
        var manifest = LibraryManifest(version: 1, items: items, truncated: truncated)
        if let previous {
            if manifest.hasSameContent(as: previous) {
                manifest.version = previous.version
            } else {
                let bumped = previous.version &+ 1
                manifest.version = bumped == 0 ? 1 : bumped
            }
        }
        return LibraryManifestBuildResult(
            manifest: manifest, excludedCount: excluded, rejectedCount: rejectedCount, rejected: rejected)
    }
}
