import CoreModel
import Foundation

/// Kết quả quét media dùng ở đâu (TS.3 mục 3.2).
public struct MediaUsageReport: Sendable {
    public struct Candidate: Sendable, Hashable, Identifiable {
        public var id: MediaID
        public var name: String
        public var kind: MediaKind
        /// Tệp gốc, tệp `.json` và bộ đệm.
        public var byteCount: Int64
        public var importedAt: Date?
        /// Khác `nil` thì hiện mờ, không chọn được: "Mới nhập 3 ngày trước".
        public var protectedReason: String?
    }

    /// Media không nơi nào dùng, lớn nhất trước. Gồm cả dòng được bảo vệ (`protectedReason`).
    public var unused: [Candidate]
    public var used: [MediaID: [MediaReference]]
    /// Tệp trong `media/` không có `.json` đi kèm, và `.json` của media chép mà tệp gốc đã mất.
    public var orphanFiles: [String]
    /// Tệp không đọc được (hỏng, quá lớn, không phải JSON), hoặc quét bị huỷ. Không rỗng thì không cho dọn.
    public var blockedBy: [String]
    public var totalUnusedBytes: Int64

    public init(
        unused: [Candidate] = [], used: [MediaID: [MediaReference]] = [:], orphanFiles: [String] = [],
        blockedBy: [String] = [], totalUnusedBytes: Int64 = 0
    ) {
        self.unused = unused
        self.used = used
        self.orphanFiles = orphanFiles
        self.blockedBy = blockedBy
        self.totalUnusedBytes = totalUnusedBytes
    }

    /// Dọn được: không có tệp chặn.
    public var canClean: Bool { blockedBy.isEmpty }
}

extension LibraryStore {
    /// Trần mỗi tệp khi quét tham chiếu media.
    nonisolated static let mediaScanMaxBytes = 16 * 1_024 * 1_024
    /// Lời báo khi quét bị huỷ giữa chừng (đưa vào `blockedBy`).
    public nonisolated static let mediaScanCancelled = UIText.t("Đã huỷ quét")

    /// Quét media dùng ở đâu, ở nền (TS.3). `graceDays`: media nhập gần hơn số ngày này được bảo vệ. Ghi hết thay đổi
    /// chưa ghi trước khi quét, rồi đọc mọi tài liệu trên đĩa: thư mục tài liệu (kể cả tệp xung đột), tệp ở gốc thư
    /// viện, thùng rác, bản nháp, `media/*.json` ("Phát tiếp"). Media đang trên màn (`liveState`) tính là đang dùng.
    /// Lý do giữ media mới nhập, đếm theo ngày lịch: nhập 20:57 hôm kia thì 15:30 hôm nay là "2 ngày trước", không phải
    /// "hôm qua" như khi chia số giây cho 86 400 (thử tay 27/12 trên Mac Studio).
    nonisolated static func importedReason(importedAt: Date, now: Date, calendar: Calendar) -> String {
        let days = max(
            0,
            calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: importedAt), to: calendar.startOfDay(for: now)
            )
            .day ?? 0)
        switch days {
        case 0: return UIText.t("Mới nhập hôm nay")
        case 1: return UIText.t("Mới nhập hôm qua")
        default: return UIText.s("Mới nhập %@ ngày trước", "\(days)")
        }
    }

    public func scanMediaUsage(graceDays: Int = 14, liveState: ShowState? = nil) async -> MediaUsageReport {
        await flush()
        let known = media
        let titles = documentTitles()
        var extra: [(MediaReference, Set<MediaID>)] = []
        // Tài liệu ghi chưa được (đĩa đầy): bản trong bộ nhớ khác bản đĩa, quét thêm bản trong bộ nhớ.
        for key in dirty {
            guard let data = try? encodeDocument(key) else { continue }
            let reference = MediaReference(
                owner: Self.owner(of: key.kind), documentID: key.id,
                title: titles[key.id] ?? UIText.t("Tài liệu chưa ghi"))
            extra.append((reference, MediaReferences.scan(data)))
        }
        if let liveState {
            extra.append(
                (
                    MediaReference(owner: .liveState, title: UIText.t("Đang trên màn")),
                    MediaReferences.ids(in: liveState)
                ))
        }
        var blocked = loadProblems.filter { $0.kind == .unreadable || $0.kind == .newerSchema }.map(\.relativePath)
        let root = layout.root
        let now = configuration.now()
        let grace = TimeInterval(max(0, graceDays)) * 86_400
        let maxBytes = Self.mediaScanMaxBytes
        var report = await Task.detached(priority: .utility) {
            Self.scanMediaReferences(root: root, known: known, titles: titles, extra: extra, maxBytes: maxBytes)
        }.value
        blocked.append(contentsOf: report.blockedBy)
        report.blockedBy = Array(Set(blocked)).sorted()
        report.unused = report.unused.map { candidate in
            var candidate = candidate
            if let importedAt = candidate.importedAt, now.timeIntervalSince(importedAt) < grace {
                candidate.protectedReason = Self.importedReason(importedAt: importedAt, now: now, calendar: .current)
            }
            return candidate
        }
        return report
    }

    /// Tên tài liệu trong bộ nhớ theo mã.
    func documentTitles() -> [UUID: String] {
        var titles: [UUID: String] = [:]
        for (id, value) in presentations { titles[id] = value.title }
        for (id, value) in themes { titles[id] = value.name }
        for (id, value) in plans { titles[id] = value.title }
        for (id, value) in looks { titles[id] = value.name }
        for (id, value) in planTemplates { titles[id] = value.name }
        for (id, value) in macros { titles[id] = value.name }
        for (id, value) in mediaPlaylists { titles[id] = value.name }
        for (id, value) in pageTimings {
            titles[id] =
                value.name ?? presentations[value.presentationID].map { UIText.s("Nhịp trang: %@", "\($0.title)") }
                ?? UIText.t("Nhịp trang")
        }
        return titles
    }

    nonisolated static func owner(of kind: LibraryDocumentKind) -> MediaReference.Owner {
        switch kind {
        case .presentation: return .presentation
        case .theme: return .theme
        case .plan: return .plan
        case .look: return .look
        case .planTemplate: return .planTemplate
        case .macro: return .macro
        case .mediaPlaylist: return .mediaPlaylist
        case .pageTiming: return .pageTiming
        }
    }

    /// Một tệp cần quét: đường dẫn tương đối và nơi dùng nếu tệp có mã media.
    private struct ScanTarget {
        var path: String
        var reference: MediaReference
        /// Mã media của chính tệp (`media/<mã>.json`): không tính tự trỏ.
        var selfID: MediaID?
    }

    nonisolated static func scanMediaReferences(
        root: URL, known: [MediaID: MediaAssetInfo], titles: [UUID: String],
        extra: [(MediaReference, Set<MediaID>)], maxBytes: Int
    ) -> MediaUsageReport {
        var report = MediaUsageReport()
        var used: [MediaID: [MediaReference]] = [:]
        func record(_ ids: Set<MediaID>, _ reference: MediaReference, skipping selfID: MediaID? = nil) {
            for id in ids where id != selfID && known[id] != nil {
                if !(used[id]?.contains(reference) ?? false) {
                    used[id, default: []].append(reference)
                }
            }
        }
        for (reference, ids) in extra {
            record(ids, reference)
        }

        let reader = BoundedFileReader(maxBytes: maxBytes)
        var cancelled = false
        for target in scanTargets(root: root, known: known, titles: titles) {
            if Task.isCancelled {
                cancelled = true
                break
            }
            switch reader.readNow(root.appendingPathComponent(target.path)) {
            case .success(let data):
                guard MediaReferences.looksLikeJSON(data) else {
                    if !data.isEmpty { report.blockedBy.append(target.path) }
                    continue
                }
                record(MediaReferences.scan(data), target.reference, skipping: target.selfID)
            case .failure:
                // Tệp vừa bị xoá hay đổi tên giữa lúc liệt kê và lúc đọc: không còn gì để dùng media.
                let url = root.appendingPathComponent(target.path)
                if FileManager.default.fileExists(atPath: url.path) {
                    report.blockedBy.append(target.path)
                }
            }
        }
        if cancelled {
            report.blockedBy.append(mediaScanCancelled)
        }

        let sizes = mediaFileSizes(root: root)
        var unused: [MediaUsageReport.Candidate] = []
        for (id, info) in known where used[id] == nil {
            unused.append(
                MediaUsageReport.Candidate(
                    id: id, name: info.originalName, kind: info.kind, byteCount: sizes.bytes[id] ?? 0,
                    importedAt: info.importedAt))
        }
        unused.sort { $0.byteCount == $1.byteCount ? $0.id < $1.id : $0.byteCount > $1.byteCount }
        report.unused = unused
        report.totalUnusedBytes = unused.reduce(0) { $0 + $1.byteCount }
        report.used = used
        var orphans = sizes.filesWithoutInfo
        for (id, info) in known where info.origin.kind == .copied {
            let path = LibraryLayout.mediaFilePath(id, fileExtension: info.fileExtension)
            if !FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path) {
                orphans.append(LibraryLayout.mediaInfoPath(id))
            }
        }
        report.orphanFiles = orphans.sorted()
        return report
    }

    private nonisolated static func scanTargets(
        root: URL, known: [MediaID: MediaAssetInfo], titles: [UUID: String]
    ) -> [ScanTarget] {
        var targets: [ScanTarget] = []
        func names(_ relative: String) -> [String] {
            let url = relative.isEmpty ? root : root.appendingPathComponent(relative)
            let list = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
            return list.filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }.sorted()
        }
        for kind in LibraryDocumentKind.allCases {
            for name in names(kind.directoryName) {
                let path = "\(kind.directoryName)/\(name)"
                if name.contains(".conflict-") {
                    targets.append(ScanTarget(path: path, reference: MediaReference(owner: .conflictFile, title: name)))
                    continue
                }
                let id = LibraryLayout.documentID(fileName: name)
                let title = id.flatMap { titles[$0] } ?? name
                targets.append(
                    ScanTarget(
                        path: path, reference: MediaReference(owner: owner(of: kind), documentID: id, title: title)))
            }
        }
        for name in names("") {
            let owner: MediaReference.Owner
            if name.contains(".conflict-") {
                owner = .conflictFile
            } else if name == LibraryLayout.quickBoardFileName {
                owner = .quickBoard
            } else if name == LibraryLayout.stagePresetsFileName {
                owner = .stagePreset
            } else {
                owner = .settings
            }
            targets.append(ScanTarget(path: name, reference: MediaReference(owner: owner, title: name)))
        }
        for name in names(LibraryLayout.trashDirectory) where !name.hasPrefix("log-") {
            let reference = MediaReference(
                owner: .trashedDocument, title: UIText.t("Một tài liệu trong thùng rác còn dùng"))
            targets.append(ScanTarget(path: "\(LibraryLayout.trashDirectory)/\(name)", reference: reference))
        }
        for name in names(DraftStore.directoryPath) {
            let reference = MediaReference(owner: .draft, title: UIText.t("Bản nháp chưa lưu"))
            targets.append(ScanTarget(path: "\(DraftStore.directoryPath)/\(name)", reference: reference))
        }
        for name in names(LibraryLayout.mediaDirectory) {
            guard let id = LibraryLayout.mediaID(infoFileName: name) else { continue }
            let title = known[id]?.originalName ?? name
            targets.append(
                ScanTarget(
                    path: "\(LibraryLayout.mediaDirectory)/\(name)",
                    reference: MediaReference(owner: .media, title: title),
                    selfID: id))
        }
        return targets
    }

    /// Dung lượng theo mã media (mọi tệp `media/<mã>.*` và `.cache/media/<mã>.*`) và tệp trong `media/` không có
    /// `.json` đi kèm.
    nonisolated static func mediaFileSizes(root: URL) -> (bytes: [MediaID: Int64], filesWithoutInfo: [String]) {
        var bytes: [MediaID: Int64] = [:]
        var infos: Set<MediaID> = []
        var contentFiles: [(MediaID, String)] = []
        for directory in [LibraryLayout.mediaDirectory, LibraryLayout.cachedMediaDirectory] {
            let url = root.appendingPathComponent(directory)
            let list = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
            for name in list where !name.hasPrefix(".") {
                guard let id = mediaID(fileName: name) else { continue }
                let attributes = try? FileManager.default.attributesOfItem(
                    atPath: url.appendingPathComponent(name).path)
                let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
                bytes[id, default: 0] += size
                if directory == LibraryLayout.mediaDirectory {
                    if name.hasSuffix(".json") {
                        infos.insert(id)
                    } else {
                        contentFiles.append((id, "\(directory)/\(name)"))
                    }
                }
            }
        }
        let orphans = contentFiles.filter { !infos.contains($0.0) }.map(\.1)
        return (bytes, orphans)
    }

    /// Mã media từ tên tệp `<mã>.<đuôi>`.
    nonisolated static func mediaID(fileName: String) -> MediaID? {
        guard let dot = fileName.firstIndex(of: ".") else { return nil }
        let raw = String(fileName[..<dot])
        return LibraryLayout.isValidMediaID(raw) ? MediaID(raw) : nil
    }
}
