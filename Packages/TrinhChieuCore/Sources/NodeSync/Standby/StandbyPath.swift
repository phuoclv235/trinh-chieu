import Foundation

// Tệp nguy hiểm: tên đường là hợp đồng giữa Máy chính và Máy dự phòng (TM.11).

/// Các đường `/node/standby/…`.
public enum StandbyPath {
    public static let library = "/node/standby/library"
    public static let file = "/node/standby/file/"
    public static let settings = "/node/standby/settings"
    public static let registry = "/node/standby/registry"
    public static let ack = "/node/standby/ack"
    /// Xin máy đang điều khiển giao quyền (``StandbyHandoverRequest``).
    public static let requestHandover = "/node/standby/request-handover"

    public static func file(_ path: String) -> String {
        file + LibraryPath.encoded(path)
    }
}

/// Yêu cầu `GET /node/standby/file/<đường dẫn>` bảng đường đã soát: mục của danh sách và các tiêu đề thô liên quan.
public struct StandbyFileRequest: Sendable, Hashable {
    public var item: LibraryManifestItem
    public var range: String?
    public var ifRange: String?
    public var ifNoneMatch: String?

    public init(item: LibraryManifestItem, range: String? = nil, ifRange: String? = nil, ifNoneMatch: String? = nil) {
        self.item = item
        self.range = range
        self.ifRange = ifRange
        self.ifNoneMatch = ifNoneMatch
    }
}

/// Tệp thư viện của máy chính cho `GET /node/standby/file/…`: đổi đường dẫn tương đối (đã soát) thành URL trong thư mục
/// thư viện, và báo khi tệp không còn khớp danh sách.
public struct StandbyLibraryFiles: Sendable {
    public var url: @Sendable (String) -> URL?
    public var onStale: (@Sendable (String) -> Void)?

    public init(url: @escaping @Sendable (String) -> URL?, onStale: (@Sendable (String) -> Void)? = nil) {
        self.url = url
        self.onStale = onStale
    }

    /// Theo thư mục gốc của thư viện. Liên kết mềm trỏ ra ngoài thư mục gốc thì không trả.
    public init(root: URL, onStale: (@Sendable (String) -> Void)? = nil) {
        self.init(
            url: { path in
                guard LibraryPath.isSafe(path) else {
                    return nil
                }
                let base = root.resolvingSymlinksInPath().path
                let url = root.appendingPathComponent(path).resolvingSymlinksInPath()
                return url.path.hasPrefix(base.hasSuffix("/") ? base : base + "/") ? url : nil
            }, onStale: onStale)
    }
}

/// Danh sách tệp thư viện kèm thân JSON mã hoá sẵn. Danh sách lớn mã hoá mất thời gian: dựng ở nền rồi mới đưa vào
/// ``NodeHub/setStandbyLibrary(_:)``.
public struct StandbyLibraryBundle: Sendable {
    public let manifest: LibraryManifest
    let body: Data

    /// `nil` khi không mã hoá được.
    public init?(_ manifest: LibraryManifest) {
        guard let line = NodeCoding.encodeLine(manifest) else {
            return nil
        }
        self.manifest = manifest
        body = Data(line.utf8)
    }
}
