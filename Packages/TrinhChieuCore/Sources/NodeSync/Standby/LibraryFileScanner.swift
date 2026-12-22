import Foundation

/// Kết quả quét một thư mục thư viện.
public struct LibraryFileScan: Sendable, Equatable {
    /// Tệp thuộc diện chép (đã bỏ theo ``LibraryPath/isExcluded(_:)``), đầu vào của ``LibraryManifestBuilder``.
    public var files: [LibraryFileFacts] = []
    /// Số liên kết mềm bị bỏ qua: không bao giờ đi theo ra ngoài thư mục gốc.
    public var skippedLinks = 0
    /// Quá trần, hay có thư mục con không đọc được: danh sách không đủ, tệp vắng mặt không được coi là đã xoá.
    public var truncated = false
    /// Thư mục gốc không có hay không đọc được (ổ vừa rớt): không được coi là "thư viện rỗng".
    public var rootMissing = false
    /// Tệp `.part` gặp trên đường (đường dẫn của tệp đích).
    var partials: [String] = []
    /// Mốc sửa thô (nano giây), cùng thứ tự với `files`.
    var modifiedNanos: [Int64] = []
}

/// Liệt kê thư mục thư viện ở nền, dùng ở cả hai đầu: máy chính để dựng ``LibraryManifest``, máy dự phòng để biết mình
/// đang có gì. Không theo liên kết mềm, không vào `.trash/` và `.cache/` (trừ `.cache/media/`), không ném lỗi.
public enum LibraryFileScanner {
    /// Trần số tệp một lần quét: gấp đôi danh sách để máy dự phòng còn thấy tệp thừa.
    public static let maxFiles = LibraryManifest.maxItems * 2

    public static func scan(root: URL, limit: Int = maxFiles) -> LibraryFileScan {
        scan(rootPath: root.resolvingSymlinksInPath().path, limit: limit)
    }

    static func scan(rootPath: String, limit: Int = maxFiles) -> LibraryFileScan {
        var result = LibraryFileScan()
        guard StandbyDisk.facts(rootPath).kind == .directory, StandbyDisk.names(in: rootPath) != nil else {
            result.rootMissing = true
            return result
        }
        let base = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        var pending = [""]
        while let directory = pending.popLast() {
            guard let names = StandbyDisk.names(in: base + directory) else {
                result.truncated = true
                continue
            }
            for name in names {
                let path = directory.isEmpty ? name : directory + "/" + name
                let facts = StandbyDisk.facts(base + path)
                switch facts.kind {
                case .directory:
                    if visits(path) {
                        pending.append(path)
                    }
                case .link:
                    result.skippedLinks += 1
                case .file:
                    if name.hasSuffix(partialSuffix) {
                        if result.partials.count < limit {
                            result.partials.append(String(path.dropLast(partialSuffix.count)))
                        }
                        continue
                    }
                    guard !LibraryPath.isExcluded(path) else {
                        continue
                    }
                    guard result.files.count < limit else {
                        result.truncated = true
                        return result
                    }
                    result.files.append(
                        LibraryFileFacts(path: path, byteCount: facts.byteCount, modifiedAt: facts.modifiedAt))
                    result.modifiedNanos.append(facts.modifiedNanos)
                case .missing, .other:
                    continue
                }
            }
        }
        return result
    }

    static let partialSuffix = ".part"

    /// Có vào thư mục này không.
    static func visits(_ path: String) -> Bool {
        let lowered = path.lowercased()
        guard lowered.hasPrefix(".") else {
            return true
        }
        return lowered == ".cache" || (lowered != ".trash" && !LibraryPath.isExcluded(path + "/x"))
    }
}

extension LibraryManifestBuilder {
    /// Dựng danh sách từ một lần quét. `nil` khi thư mục gốc không đọc được: giữ danh sách cũ, đừng gửi danh sách rỗng.
    public static func build(scan: LibraryFileScan, previous: LibraryManifest? = nil) -> LibraryManifestBuildResult? {
        scan.rootMissing ? nil : build(files: scan.files, previous: previous, truncated: scan.truncated)
    }
}
