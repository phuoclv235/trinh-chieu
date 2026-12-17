import CoreModel
import Foundation

// Tệp nguy hiểm: tên trường JSON của Danh sách cần có (`GET /node/manifest`) là hợp đồng giữa máy chủ và máy con (hai
// máy có thể khác bản). Đổi tên hay đổi nghĩa thì tăng `NodeProtocolVersion.current` và sửa
// `docs/giao-thuc-may-con.md`. Thêm trường mới (bên nhận bỏ qua trường lạ) thì không cần.

/// Nhóm ưu tiên tải của một media. So sánh: `onAir` < `next` < `rest` (nhỏ hơn là tải trước).
public enum MediaSyncPriority: String, Sendable, Hashable, Codable, Comparable, CaseIterable {
    /// Đang lên màn.
    case onAir
    /// Mục kế tiếp trong chương trình buổi nhóm.
    case next
    /// Phần còn lại.
    case rest

    var rank: Int {
        switch self {
        case .onAir: 0
        case .next: 1
        case .rest: 2
        }
    }

    public static func < (lhs: MediaSyncPriority, rhs: MediaSyncPriority) -> Bool {
        lhs.rank < rhs.rank
    }

    /// Giá trị lạ (máy chủ bản mới hơn) coi là `rest`.
    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = MediaSyncPriority(rawValue: raw) ?? .rest
    }
}

/// Luật tên tệp trong bộ đệm media của máy con: tên chỉ dựng từ `MediaID` và phần mở rộng đã kiểm, để không bao giờ
/// ghi ra ngoài thư mục gốc.
public enum MediaFileName {
    public static let maxIDLength = 128
    public static let maxExtensionLength = 10
    /// Phần mở rộng dành riêng cho tệp dở và tệp tạm của bộ đệm.
    static let reservedExtensions: Set<String> = ["part", "tmp"]

    /// Chỉ chữ cái, chữ số ASCII, `-`, `_`; 1 đến `maxIDLength` ký tự.
    public static func isValidID(_ id: MediaID) -> Bool {
        isSafe(id.rawValue, maxLength: maxIDLength)
    }

    /// Như mã media, 1 đến `maxExtensionLength` ký tự, không phải phần mở rộng dành riêng (`part`, `tmp`).
    public static func isValidExtension(_ ext: String) -> Bool {
        isSafe(ext, maxLength: maxExtensionLength) && !reservedExtensions.contains(ext.lowercased())
    }

    /// Tên tệp đủ `<id>.<ext>`; `nil` khi tên không hợp lệ hay trùng tên chỉ mục (`index.json`).
    public static func completeName(_ id: MediaID, _ ext: String) -> String? {
        guard isValidID(id), isValidExtension(ext) else {
            return nil
        }
        let name = id.rawValue + "." + ext
        // Ổ của máy Mac không phân biệt hoa thường: so chữ thường.
        return name.lowercased() == NodeMediaStore.indexFileName ? nil : name
    }

    /// Tên tệp dở `<id>.part`.
    public static func partialName(_ id: MediaID) -> String? {
        isValidID(id) ? id.rawValue + ".part" : nil
    }

    static func isSafe(_ text: String, maxLength: Int) -> Bool {
        let scalars = text.unicodeScalars
        guard !scalars.isEmpty, scalars.count <= maxLength else {
            return false
        }
        return scalars.allSatisfy { scalar in
            switch scalar.value {
            case 48...57, 65...90, 97...122, 45, 95: true
            default: false
            }
        }
    }
}

/// Một media máy con cần có.
public struct MediaManifestItem: Sendable, Hashable, Codable {
    public var id: MediaID
    /// Phần mở rộng tệp, không có dấu chấm.
    public var fileExtension: String
    public var byteCount: Int
    /// Dấu phiên bản tệp (`MediaManifestBuilder.etag`): đổi khi tệp đổi.
    public var etag: String
    public var priority: MediaSyncPriority

    public init(id: MediaID, fileExtension: String, byteCount: Int, etag: String, priority: MediaSyncPriority) {
        self.id = id
        self.fileExtension = fileExtension
        self.byteCount = byteCount
        self.etag = etag
        self.priority = priority
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case fileExtension
        case byteCount
        case etag
        case priority
    }

    /// Mục hỏng (thiếu mã, mã hay phần mở rộng có ký tự lạ, số byte âm) ném lỗi để `MediaManifest` bỏ mục đó.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(MediaID.self, forKey: .id)
        let ext = try container.decode(String.self, forKey: .fileExtension)
        let byteCount = try container.decode(Int.self, forKey: .byteCount)
        guard MediaFileName.isValidID(id), MediaFileName.isValidExtension(ext), byteCount >= 0 else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "mục hỏng")
        }
        self.id = id
        self.fileExtension = ext
        self.byteCount = byteCount
        self.etag = (try? container.decodeIfPresent(String.self, forKey: .etag)) ?? ""
        self.priority = (try? container.decodeIfPresent(MediaSyncPriority.self, forKey: .priority)) ?? .rest
    }
}

/// Danh sách cần có (giai đoạn 2b, mục 5): media và phông máy con cần có, thân của `GET /node/manifest`.
///
/// Có trần `maxItems` mục và `maxFonts` phông, áp cả khi dựng lẫn khi giải mã (phần dư bị cắt, `truncated` bật).
/// Giải mã khoan dung: mục hỏng bị bỏ, không làm hỏng cả danh sách.
public struct MediaManifest: Sendable, Hashable, Codable {
    public static let maxItems = 20_000
    public static let maxFonts = 500

    /// Tăng mỗi lần nội dung đổi (`MediaManifestBuilder`).
    public var version: UInt64
    /// Theo thứ tự ưu tiên tải.
    public private(set) var items: [MediaManifestItem]
    /// Tên PostScript các phông đang dùng.
    public private(set) var fonts: [String]
    /// Máy chủ đang bật "Chép cả thư viện media" cho máy con này.
    public var wholeLibrary: Bool
    /// Có mục hay phông bị cắt vì vượt trần.
    public private(set) var truncated: Bool
    /// Số mục hỏng bị bỏ khi giải mã (không ghi ra JSON).
    public private(set) var droppedItems: Int = 0

    public init(
        version: UInt64,
        items: [MediaManifestItem],
        fonts: [String] = [],
        wholeLibrary: Bool = false,
        truncated: Bool = false
    ) {
        self.version = version
        self.wholeLibrary = wholeLibrary
        self.truncated = truncated || items.count > Self.maxItems || fonts.count > Self.maxFonts
        self.items = Array(items.prefix(Self.maxItems))
        self.fonts = Array(fonts.prefix(Self.maxFonts))
    }

    /// Cùng nội dung, không kể `version`.
    public func hasSameContent(as other: MediaManifest) -> Bool {
        items == other.items && fonts == other.fonts && wholeLibrary == other.wholeLibrary
            && truncated == other.truncated
    }

    public static func == (lhs: MediaManifest, rhs: MediaManifest) -> Bool {
        lhs.version == rhs.version && lhs.hasSameContent(as: rhs)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(version)
        hasher.combine(items)
        hasher.combine(fonts)
        hasher.combine(wholeLibrary)
        hasher.combine(truncated)
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case items
        case fonts
        case wholeLibrary
        case truncated
    }

    /// Bỏ qua một phần tử hỏng của mảng.
    private struct Skip: Decodable {
        init(from decoder: any Decoder) throws {}
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(UInt64.self, forKey: .version)
        wholeLibrary = (try? container.decodeIfPresent(Bool.self, forKey: .wholeLibrary)) ?? false
        var cut = (try? container.decodeIfPresent(Bool.self, forKey: .truncated)) ?? false
        var items: [MediaManifestItem] = []
        var dropped = 0
        if var list = try? container.nestedUnkeyedContainer(forKey: .items) {
            while !list.isAtEnd {
                guard items.count < Self.maxItems else {
                    cut = true
                    break
                }
                if let item = try? list.decode(MediaManifestItem.self) {
                    items.append(item)
                } else if (try? list.decodeNil()) == true || (try? list.decode(Skip.self)) != nil {
                    dropped += 1
                } else {
                    break
                }
            }
        }
        var fonts: [String] = []
        if var list = try? container.nestedUnkeyedContainer(forKey: .fonts) {
            while !list.isAtEnd {
                guard fonts.count < Self.maxFonts else {
                    cut = true
                    break
                }
                if let font = try? list.decode(String.self) {
                    fonts.append(font)
                } else if (try? list.decodeNil()) != true, (try? list.decode(Skip.self)) == nil {
                    break
                }
            }
        }
        self.items = items
        self.fonts = fonts
        self.truncated = cut
        self.droppedItems = dropped
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(items, forKey: .items)
        try container.encode(fonts, forKey: .fonts)
        try container.encode(wholeLibrary, forKey: .wholeLibrary)
        try container.encode(truncated, forKey: .truncated)
    }

    /// Mục theo mã (mục đầu khi trùng).
    public func item(_ id: MediaID) -> MediaManifestItem? {
        items.first { $0.id == id }
    }
}

/// Thông tin tệp media ở máy chủ, để dựng mục của Danh sách cần có.
public struct MediaFileFacts: Sendable, Hashable {
    public var fileExtension: String
    public var byteCount: Int
    public var modifiedAt: Date

    public init(fileExtension: String, byteCount: Int, modifiedAt: Date) {
        self.fileExtension = fileExtension
        self.byteCount = byteCount
        self.modifiedAt = modifiedAt
    }
}

/// Kết quả dựng Danh sách cần có.
public struct MediaManifestBuildResult: Sendable, Equatable {
    public var manifest: MediaManifest
    /// Số media không tra được (không có tệp, tên lạ, số byte âm): bị bỏ khỏi danh sách.
    public var unresolvedCount: Int
    /// Vài mã đầu không tra được (tối đa `MediaManifestBuilder.maxUnresolvedSamples`), để ghi nhật ký.
    public var unresolved: [MediaID]
}

/// Dựng Danh sách cần có ở máy chủ, thuần. Tầng ứng dụng (TM.5) gom ba nhóm mã media từ chương trình buổi nhóm,
/// Bảng bấm nhanh, danh sách phát và cảnh đang lên màn (`mediaIDs(in:)`).
public enum MediaManifestBuilder {
    public static let maxUnresolvedSamples = 50

    /// Ba nhóm có thể trùng nhau: trùng thì giữ nhóm ưu tiên cao nhất; trong nhóm giữ thứ tự gặp. `version` tăng
    /// một so với `previous` khi nội dung khác, giữ nguyên khi giống; không có `previous` thì 1.
    public static func build(
        onAir: [MediaID],
        next: [MediaID],
        rest: [MediaID],
        facts: (MediaID) -> MediaFileFacts?,
        fonts: [String] = [],
        wholeLibrary: Bool = false,
        previous: MediaManifest? = nil
    ) -> MediaManifestBuildResult {
        var seen = Set<MediaID>()
        var items: [MediaManifestItem] = []
        var unresolvedCount = 0
        var unresolved: [MediaID] = []
        var truncated = false
        let groups: [(MediaSyncPriority, [MediaID])] = [(.onAir, onAir), (.next, next), (.rest, rest)]
        outer: for (priority, ids) in groups {
            for id in ids where seen.insert(id).inserted {
                guard items.count < MediaManifest.maxItems else {
                    truncated = true
                    break outer
                }
                guard MediaFileName.isValidID(id), let fact = facts(id),
                    MediaFileName.isValidExtension(fact.fileExtension), fact.byteCount >= 0
                else {
                    unresolvedCount += 1
                    if unresolved.count < maxUnresolvedSamples {
                        unresolved.append(id)
                    }
                    continue
                }
                items.append(
                    MediaManifestItem(
                        id: id, fileExtension: fact.fileExtension, byteCount: fact.byteCount,
                        etag: etag(byteCount: fact.byteCount, modifiedAt: fact.modifiedAt), priority: priority))
            }
        }
        var fontSet = Set<String>()
        var fontList: [String] = []
        for font in fonts where !font.isEmpty && fontSet.insert(font).inserted {
            fontList.append(font)
        }
        var manifest = MediaManifest(
            version: 1, items: items, fonts: fontList, wholeLibrary: wholeLibrary, truncated: truncated)
        if let previous {
            if manifest.hasSameContent(as: previous) {
                manifest.version = previous.version
            } else {
                let bumped = previous.version &+ 1
                manifest.version = bumped == 0 ? 1 : bumped
            }
        }
        return MediaManifestBuildResult(manifest: manifest, unresolvedCount: unresolvedCount, unresolved: unresolved)
    }

    /// Dấu phiên bản tất định: `"<số byte>-<mili giây sửa đổi>"`. Ngày không hữu hạn hay quá xa thì mili giây là 0.
    public static func etag(byteCount: Int, modifiedAt: Date) -> String {
        let millis = (modifiedAt.timeIntervalSince1970 * 1000).rounded()
        let safe = millis.isFinite && abs(millis) < 9e15 ? Int64(millis) : 0
        return "\(byteCount)-\(safe)"
    }

    /// Media (ảnh, video) một cảnh dùng, không trùng, theo thứ tự lớp rồi thứ tự mục.
    public static func mediaIDs(in scene: RenderScene) -> [MediaID] {
        var seen = Set<MediaID>()
        var result: [MediaID] = []
        for layer in scene.layers {
            for id in NodeSceneGate.mediaIDs(in: layer) where seen.insert(id).inserted {
                result.append(id)
            }
        }
        return result
    }
}
