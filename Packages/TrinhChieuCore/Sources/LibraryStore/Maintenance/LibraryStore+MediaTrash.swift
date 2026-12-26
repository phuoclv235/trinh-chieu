import CoreModel
import Foundation

/// Phiếu một lần dọn media (TS.3): đủ để ``LibraryStore/restoreMedia(_:)`` hoàn tác.
public struct MediaTrashTicket: Sendable, Hashable, Codable {
    /// Tên thư mục trong `.trash/media/`, bắt đầu bằng mốc giờ.
    public var folder: String
    public var ids: [MediaID]
    public var deletedAt: Date

    public init(folder: String, ids: [MediaID], deletedAt: Date) {
        self.folder = folder
        self.ids = ids
        self.deletedAt = deletedAt
    }
}

/// Lỗi khi dọn media.
public enum MediaCleanupError: Error, Sendable, Equatable, CustomStringConvertible {
    /// Có tệp không đọc được nên chưa biết media nào còn dùng.
    case blocked([String])
    /// Lần dọn không còn trong thùng rác.
    case ticketMissing(String)
    /// Chưa chuyển hay khôi phục được một tệp.
    case moveFailed(path: String, reason: String)
    /// Media đang trên màn (lớp nào cũng vậy): phải gỡ khỏi màn rồi mới xoá được.
    case onScreen([MediaID])

    public var message: String {
        switch self {
        case .blocked(let paths):
            return UIText.s("Hệ thống chưa đọc được %@ tệp nên chưa thể dọn media.", "\(paths.count)")
        case .ticketMissing:
            return UIText.t("Lần dọn này không còn trong thùng rác.")
        case .moveFailed(let path, _):
            return UIText.s("Hệ thống chưa chuyển được tệp %@.", "\(path)")
        case .onScreen:
            return UIText.t("Media đang trên màn. Bạn gỡ khỏi màn rồi xoá.")
        }
    }

    public var description: String { message }
}

extension LibraryStore {
    /// Thư mục thùng rác media.
    nonisolated static let mediaTrashDirectory = "\(LibraryLayout.trashDirectory)/media"
    nonisolated static let mediaTrashTicketName = "ticket.json"

    /// Chuyển tệp gốc, tệp `.json` và bộ đệm của từng media vào `.trash/media/<mốc giờ>/` (TS.3 mục 3.3).
    ///
    /// Quét lại ngay trước khi chuyển: có tệp chặn thì ném ``MediaCleanupError/blocked(_:)``; media đã thành đang
    /// dùng, đang trên màn, được bảo vệ (`graceDays`) hoặc không còn trong thư viện thì bỏ qua. Lỗi giữa chừng: hoàn
    /// lại các media đã chuyển rồi ném lỗi. Không có gì để chuyển: phiếu rỗng.
    public func moveMediaToTrash(
        _ ids: [MediaID], liveState: ShowState?, graceDays: Int = 14
    ) async throws -> MediaTrashTicket {
        let report = await scanMediaUsage(graceDays: graceDays, liveState: liveState)
        guard report.blockedBy.isEmpty else { throw MediaCleanupError.blocked(report.blockedBy) }
        let allowed = Set(report.unused.filter { $0.protectedReason == nil }.map(\.id))
        var chosen: [MediaID] = []
        for id in ids where allowed.contains(id) && !chosen.contains(id) {
            chosen.append(id)
        }
        return try trashMediaFiles(chosen)
    }

    /// Xoá media khỏi thư viện theo ý người dùng (khung Media, chuột phải "Xoá khỏi thư viện…"): chuyển vào thùng rác
    /// media như Dọn media (giữ 30 ngày, ``restoreMedia(_:)`` lấy lại), nhưng xoá được cả media đang được tài liệu
    /// dùng hay mới nhập; chỗ dùng sẽ hiện "Tệp đã mất" cho tới khi khôi phục.
    ///
    /// Không quét thư viện nên nhanh. Media đang trên màn (`liveState`, mọi lớp, kể cả ảnh thu nhỏ của mục đang chạy)
    /// thì ném ``MediaCleanupError/onScreen(_:)`` và không chuyển gì. Mã không có trong thư viện thì bỏ qua.
    public func deleteMedia(_ ids: [MediaID], liveState: ShowState?) async throws -> MediaTrashTicket {
        await flush()
        if let liveState {
            let onScreen = MediaReferences.ids(in: liveState)
            let blocked = ids.filter { onScreen.contains($0) }
            guard blocked.isEmpty else { throw MediaCleanupError.onScreen(blocked) }
        }
        var chosen: [MediaID] = []
        for id in ids where media[id] != nil && !chosen.contains(id) {
            chosen.append(id)
        }
        return try trashMediaFiles(chosen)
    }

    /// Các nơi đang dùng một media (quét cả thư viện ở nền như Dọn media), để hộp xác nhận xoá báo trước.
    public func mediaReferences(of id: MediaID) async -> [MediaReference] {
        let report = await scanMediaUsage(graceDays: 0)
        return report.used[id] ?? []
    }

    /// Chuyển tệp của các media đã chọn vào `.trash/media/<mốc giờ>/` kèm phiếu. Lỗi giữa chừng: hoàn lại hết.
    private func trashMediaFiles(_ chosen: [MediaID]) throws -> MediaTrashTicket {
        let deletedAt = configuration.now()
        guard !chosen.isEmpty else { return MediaTrashTicket(folder: "", ids: [], deletedAt: deletedAt) }

        let trashRoot = layout.url(Self.mediaTrashDirectory)
        let stamp = FileTimestamp.string(from: deletedAt)
        var folder = stamp
        var attempt = 0
        while FileManager.default.fileExists(atPath: trashRoot.appendingPathComponent(folder).path) {
            attempt += 1
            folder = "\(stamp)-\(attempt)"
        }
        let folderURL = trashRoot.appendingPathComponent(folder)
        let ticket = MediaTrashTicket(folder: folder, ids: chosen, deletedAt: deletedAt)
        do {
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
            try DocumentCoding.encode(ticket).write(to: folderURL.appendingPathComponent(Self.mediaTrashTicketName))
        } catch {
            try? FileManager.default.removeItem(at: folderURL)
            throw MediaCleanupError.moveFailed(path: "\(Self.mediaTrashDirectory)/\(folder)", reason: "\(error)")
        }

        var moved: [(from: URL, to: URL)] = []
        var removedInfos: [MediaAssetInfo] = []
        // Liệt kê hai thư mục media một lần cho cả lượt: trước đây liệt kê lại cho từng media (xoá 300 trong 1.500 media
        // đứng 4,3 giây, dò lỗi 25/12, T30).
        let filesByID = Self.mediaFileIndex(root: layout.root)
        do {
            for id in chosen {
                guard let info = media[id] else { continue }
                if let fault = mediaTrashFault, fault(id) {
                    throw MediaCleanupError.moveFailed(
                        path: LibraryLayout.mediaInfoPath(id), reason: UIText.t("lỗi giả lập"))
                }
                // Bỏ khỏi bộ nhớ trước: sự kiện "tệp mất" từ bộ theo dõi thấy media không còn nên không báo "bị xoá
                // từ ngoài".
                media[id] = nil
                removedInfos.append(info)
                let infoPath = LibraryLayout.mediaInfoPath(id)
                fingerprints[infoPath] = nil
                for (relative, subfolder) in filesByID[id] ?? [] {
                    let source = layout.url(relative)
                    let destination = folderURL.appendingPathComponent(subfolder)
                        .appendingPathComponent(source.lastPathComponent)
                    try FileManager.default.createDirectory(
                        at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if relative == infoPath {
                        try gate.invalidate(infoPath) {
                            try FileManager.default.moveItem(at: source, to: destination)
                        }
                    } else {
                        try FileManager.default.moveItem(at: source, to: destination)
                    }
                    moved.append((source, destination))
                }
            }
        } catch {
            for item in moved.reversed() {
                try? FileManager.default.moveItem(at: item.to, to: item.from)
            }
            for info in removedInfos {
                media[info.id] = info
                if let data = try? Data(contentsOf: layout.url(LibraryLayout.mediaInfoPath(info.id))) {
                    fingerprints[LibraryLayout.mediaInfoPath(info.id)] = FileFingerprint(data)
                }
            }
            try? FileManager.default.removeItem(at: folderURL)
            if let cleanup = error as? MediaCleanupError { throw cleanup }
            throw MediaCleanupError.moveFailed(path: Self.mediaTrashDirectory, reason: "\(error)")
        }
        indexRemove(removedInfos.map(\.id.rawValue))
        emit(LibraryChange(reason: .removed, mediaIDs: Set(removedInfos.map(\.id))))
        return MediaTrashTicket(folder: folder, ids: removedInfos.map(\.id), deletedAt: deletedAt)
    }

    /// Hoàn tác một lần dọn: đưa tệp về `media/` và `.cache/media/`, nạp lại vào bộ nhớ và chỉ mục. Tệp đã có ở chỗ
    /// cũ (nhập lại cùng nội dung) thì giữ tệp đang có. Xong thì xoá thư mục của lần dọn.
    public func restoreMedia(_ ticket: MediaTrashTicket) async throws {
        guard !ticket.folder.isEmpty else { return }
        let folderURL = layout.url(Self.mediaTrashDirectory).appendingPathComponent(ticket.folder)
        guard FileManager.default.fileExists(atPath: folderURL.path) else {
            throw MediaCleanupError.ticketMissing(ticket.folder)
        }
        var firstError: MediaCleanupError?
        for (subfolder, directory) in [
            ("media", LibraryLayout.mediaDirectory), ("cache", LibraryLayout.cachedMediaDirectory),
        ] {
            let source = folderURL.appendingPathComponent(subfolder)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: source.path)) ?? []
            let target = layout.url(directory)
            try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            for name in names.sorted() {
                let destination = target.appendingPathComponent(name)
                guard !FileManager.default.fileExists(atPath: destination.path) else { continue }
                do {
                    try FileManager.default.moveItem(at: source.appendingPathComponent(name), to: destination)
                } catch {
                    firstError = firstError ?? .moveFailed(path: "\(directory)/\(name)", reason: "\(error)")
                }
            }
        }
        var restored: [MediaAssetInfo] = []
        for id in ticket.ids {
            let path = LibraryLayout.mediaInfoPath(id)
            guard let data = try? Data(contentsOf: layout.url(path)),
                let info = try? DocumentDecoding.decode(
                    MediaAssetInfo.self, from: data, kind: .media, migrate: configuration.migrate
                ).value, info.id == id
            else { continue }
            fingerprints[path] = FileFingerprint(data)
            media[id] = info
            // Nền chuyển động khôi phục sau Dọn media: nạp lại thông số (T12).
            await reloadGeneratedBackground(id)
            restored.append(info)
        }
        if let firstError { throw firstError }
        try? FileManager.default.removeItem(at: folderURL)
        indexUpsert(restored.map { IndexEntries.entry(for: $0) })
        emit(LibraryChange(reason: .restored, mediaIDs: Set(restored.map(\.id))))
    }

    /// Các lần dọn còn trong thùng rác, mới nhất trước. Đọc ở nền.
    public func trashedMedia() async -> [MediaTrashTicket] {
        let trashRoot = layout.url(Self.mediaTrashDirectory)
        let ticketName = Self.mediaTrashTicketName
        return await Task.detached(priority: .utility) { () -> [MediaTrashTicket] in
            let names = (try? FileManager.default.contentsOfDirectory(atPath: trashRoot.path)) ?? []
            let reader = BoundedFileReader(maxBytes: 4 * 1_024 * 1_024)
            var tickets: [MediaTrashTicket] = []
            for name in names where !name.hasPrefix(".") {
                let url = trashRoot.appendingPathComponent(name).appendingPathComponent(ticketName)
                guard case .success(let data) = reader.readNow(url),
                    var ticket = try? DocumentCoding.decode(MediaTrashTicket.self, from: data)
                else { continue }
                ticket.folder = name
                tickets.append(ticket)
            }
            return tickets.sorted { $0.deletedAt == $1.deletedAt ? $0.folder > $1.folder : $0.deletedAt > $1.deletedAt }
        }.value
    }

    /// Tệp của một media: `media/<mã>.*` (thư mục con `media` trong thùng rác) và `.cache/media/<mã>.*` (`cache`).
    nonisolated static func mediaFiles(of id: MediaID, root: URL) -> [(relative: String, subfolder: String)] {
        mediaFileIndex(root: root)[id] ?? []
    }

    /// Tệp của mọi media trong `media/` và `.cache/media/`, theo mã, thứ tự tên.
    nonisolated static func mediaFileIndex(root: URL) -> [MediaID: [(relative: String, subfolder: String)]] {
        var result: [MediaID: [(relative: String, subfolder: String)]] = [:]
        for (directory, subfolder) in [
            (LibraryLayout.mediaDirectory, "media"), (LibraryLayout.cachedMediaDirectory, "cache"),
        ] {
            let names =
                (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(directory).path))
                ?? []
            for name in names.sorted() {
                guard let id = mediaID(fileName: name) else { continue }
                result[id, default: []].append(("\(directory)/\(name)", subfolder))
            }
        }
        return result
    }

    /// Xoá các lần dọn media cũ hơn `retention` (mốc giờ lấy từ tên thư mục; tên lạ thì theo ngày sửa).
    nonisolated static func purgeMediaTrash(root: URL, now: Date, retention: TimeInterval) {
        let directory = root.appendingPathComponent(mediaTrashDirectory)
        let cutoff = now.addingTimeInterval(-retention)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where !name.hasPrefix(".") {
            let url = directory.appendingPathComponent(name)
            let deletedAt =
                FileTimestamp.date(from: String(name.prefix(16)))
                ?? ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date)
            if let deletedAt, deletedAt < cutoff {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}
