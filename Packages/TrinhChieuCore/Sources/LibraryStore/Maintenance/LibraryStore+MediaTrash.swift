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

/// Một media trong thùng rác (ngăn Thùng rác ở khung Media).
public struct TrashedMediaItem: Sendable, Hashable, Identifiable {
    public var info: MediaAssetInfo
    /// Thư mục của lần xoá trong `.trash/media/`.
    public var folder: String
    public var deletedAt: Date
    /// Lúc tự xoá hẳn (lúc xoá cộng thời gian giữ).
    public var expiresAt: Date
    /// Tệp gốc trong thùng rác (để dựng ảnh thu nhỏ khi chưa có ảnh đệm). `nil` với media liên kết.
    public var fileURL: URL?

    public var id: MediaID { info.id }

    public init(info: MediaAssetInfo, folder: String, deletedAt: Date, expiresAt: Date, fileURL: URL?) {
        self.info = info
        self.folder = folder
        self.deletedAt = deletedAt
        self.expiresAt = expiresAt
        self.fileURL = fileURL
    }

    /// Số ngày còn giữ, làm tròn lên, không âm.
    public func daysLeft(now: Date) -> Int {
        max(0, Int(saturating: (expiresAt.timeIntervalSince(now) / 86_400).rounded(.up)))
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

    /// Chỗ đang dùng của nhiều media trong một lần quét (hộp xác nhận xoá nhiều thẻ, Phuoc 2026-12-30). Media không
    /// nơi nào dùng thì không có trong kết quả.
    public func mediaReferences(of ids: [MediaID]) async -> [MediaID: [MediaReference]] {
        guard !ids.isEmpty else { return [:] }
        let report = await scanMediaUsage(graceDays: 0)
        var result: [MediaID: [MediaReference]] = [:]
        for id in ids {
            if let used = report.used[id], !used.isEmpty { result[id] = used }
        }
        return result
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
        try await restoreMedia(ticket.ids, from: ticket.folder)
    }

    /// Khôi phục một số media của một lần xoá (ngăn Thùng rác ở khung Media, Phuoc chọn A 2026-12-29): chỉ chuyển tệp
    /// của các mã đã chọn, ghi lại phiếu với các mã còn lại; hết mã thì xoá thư mục. Mã không có trong lần xoá thì bỏ
    /// qua. Trả các media đã nạp lại.
    @discardableResult
    public func restoreMedia(_ ids: [MediaID], from folder: String) async throws -> [MediaID] {
        let folderURL = layout.url(Self.mediaTrashDirectory).appendingPathComponent(folder)
        guard !folder.isEmpty, !folder.contains("/"), FileManager.default.fileExists(atPath: folderURL.path) else {
            throw MediaCleanupError.ticketMissing(folder)
        }
        let wanted = Set(ids)
        var firstError: MediaCleanupError?
        for (subfolder, directory) in [
            ("media", LibraryLayout.mediaDirectory), ("cache", LibraryLayout.cachedMediaDirectory),
        ] {
            let source = folderURL.appendingPathComponent(subfolder)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: source.path)) ?? []
            let target = layout.url(directory)
            try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            for name in names.sorted() {
                guard let id = Self.mediaID(fileName: name), wanted.contains(id) else { continue }
                let destination = target.appendingPathComponent(name)
                guard !FileManager.default.fileExists(atPath: destination.path) else {
                    // Đã có ở chỗ cũ: giữ tệp đang có, bỏ bản trong thùng rác để thư mục không còn sót.
                    // do-ben: cho phép, dọn phần thừa trong thùng rác; hỏng thì lần dọn 30 ngày xử lý
                    try? FileManager.default.removeItem(at: source.appendingPathComponent(name))
                    continue
                }
                do {
                    try FileManager.default.moveItem(at: source.appendingPathComponent(name), to: destination)
                } catch {
                    firstError = firstError ?? .moveFailed(path: "\(directory)/\(name)", reason: "\(error)")
                }
            }
        }
        var restored: [MediaAssetInfo] = []
        for id in ids {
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
        Self.rewriteTicket(folderURL, dropping: wanted)
        indexUpsert(restored.map { IndexEntries.entry(for: $0) })
        emit(LibraryChange(reason: .restored, mediaIDs: Set(restored.map(\.id))))
        return restored.map(\.id)
    }

    /// Xoá hẳn một số media của một lần xoá (không khôi phục được nữa), kèm ảnh đại diện còn để lại. Hết mã thì xoá
    /// thư mục của lần xoá.
    public func purgeTrashedMedia(_ ids: [MediaID], from folder: String) throws {
        let folderURL = layout.url(Self.mediaTrashDirectory).appendingPathComponent(folder)
        guard !folder.isEmpty, !folder.contains("/"), FileManager.default.fileExists(atPath: folderURL.path) else {
            throw MediaCleanupError.ticketMissing(folder)
        }
        let wanted = Set(ids)
        for subfolder in ["media", "cache"] {
            let source = folderURL.appendingPathComponent(subfolder)
            for name in (try? FileManager.default.contentsOfDirectory(atPath: source.path)) ?? [] {
                guard let id = Self.mediaID(fileName: name), wanted.contains(id) else { continue }
                do {
                    try FileManager.default.removeItem(at: source.appendingPathComponent(name))
                } catch {
                    throw MediaCleanupError.moveFailed(
                        path: "\(Self.mediaTrashDirectory)/\(folder)/\(name)", reason: "\(error)")
                }
            }
        }
        Self.removeThumbnails(of: wanted.filter { media[$0] == nil }, root: layout.root)
        Self.rewriteTicket(folderURL, dropping: wanted)
    }

    /// Xoá hẳn cả thùng rác media.
    public func purgeAllTrashedMedia() async {
        for ticket in await trashedMedia() {
            // do-ben: cho phép, dọn phần thừa trong thùng rác; hỏng thì lần dọn 30 ngày xử lý
            try? purgeTrashedMedia(ticket.ids, from: ticket.folder)
            try? FileManager.default.removeItem(
                at: layout.url(Self.mediaTrashDirectory).appendingPathComponent(ticket.folder))
        }
    }

    /// Ghi lại phiếu bỏ các mã đã khôi phục hay xoá hẳn; không còn mã nào thì xoá cả thư mục.
    nonisolated static func rewriteTicket(_ folderURL: URL, dropping ids: Set<MediaID>) {
        let ticketURL = folderURL.appendingPathComponent(mediaTrashTicketName)
        guard let data = try? Data(contentsOf: ticketURL),
            var ticket = try? DocumentCoding.decode(MediaTrashTicket.self, from: data)
        else {
            // do-ben: cho phép, dọn phần thừa trong thùng rác; hỏng thì lần dọn 30 ngày xử lý
            try? FileManager.default.removeItem(at: folderURL)
            return
        }
        ticket.ids.removeAll { ids.contains($0) }
        if ticket.ids.isEmpty {
            // do-ben: cho phép, dọn phần thừa trong thùng rác; hỏng thì lần dọn 30 ngày xử lý
            try? FileManager.default.removeItem(at: folderURL)
        } else if let encoded = try? DocumentCoding.encode(ticket) {
            // do-ben: cho phép, dọn phần thừa trong thùng rác; hỏng thì lần dọn 30 ngày xử lý
            try? encoded.write(to: ticketURL, options: .atomic)
        }
    }

    /// Ảnh đại diện của media đã xoá hẳn (`.cache/thumbs/<mã>.3s.jpg`, `media-thumbs/<mã>.jpg`).
    nonisolated static func removeThumbnails(of ids: Set<MediaID>, root: URL) {
        for id in ids {
            // do-ben: cho phép, dọn phần thừa trong thùng rác; hỏng thì lần dọn 30 ngày xử lý
            try? FileManager.default.removeItem(at: thumbnailURL(id, root: root))
            // do-ben: cho phép, dọn phần thừa trong thùng rác; hỏng thì lần dọn 30 ngày xử lý
            try? FileManager.default.removeItem(at: customThumbnailURL(id, root: root))
        }
    }

    /// Ảnh đệm của media (cùng chỗ với `MediaProbe.thumbnailURL`).
    public nonisolated static func thumbnailURL(_ id: MediaID, root: URL) -> URL {
        root.appendingPathComponent(".cache/thumbs/\(id.rawValue).3s.jpg")
    }

    /// Ảnh đại diện người dùng chọn (cùng chỗ với `MediaProbe.customThumbnailURL`).
    public nonisolated static func customThumbnailURL(_ id: MediaID, root: URL) -> URL {
        root.appendingPathComponent("media-thumbs/\(id.rawValue).jpg")
    }

    /// Từng media trong thùng rác, đọc thông tin ngay trong thư mục của lần xoá (tên, loại, ngăn, thời lượng), mới xoá
    /// nhất trước. Đọc ở nền. Tệp thông tin hỏng thì bỏ qua mã đó.
    public func trashedMediaItems() async -> [TrashedMediaItem] {
        let tickets = await trashedMedia()
        let trashRoot = layout.url(Self.mediaTrashDirectory)
        let retention = configuration.trashRetention
        let migrate = configuration.migrate
        return await Task.detached(priority: .utility) { () -> [TrashedMediaItem] in
            let reader = BoundedFileReader(maxBytes: 4 * 1_024 * 1_024)
            var items: [TrashedMediaItem] = []
            for ticket in tickets {
                let folderURL = trashRoot.appendingPathComponent(ticket.folder)
                let mediaFolder = folderURL.appendingPathComponent("media")
                let names = (try? FileManager.default.contentsOfDirectory(atPath: mediaFolder.path)) ?? []
                for id in ticket.ids {
                    let jsonURL = mediaFolder.appendingPathComponent("\(id.rawValue).json")
                    guard case .success(let data) = reader.readNow(jsonURL),
                        let info = try? DocumentDecoding.decode(
                            MediaAssetInfo.self, from: data, kind: .media, migrate: migrate
                        ).value, info.id == id
                    else { continue }
                    let fileName = names.first { $0.hasPrefix("\(id.rawValue).") && !$0.hasSuffix(".json") }
                    items.append(
                        TrashedMediaItem(
                            info: info, folder: ticket.folder, deletedAt: ticket.deletedAt,
                            expiresAt: ticket.deletedAt.addingTimeInterval(retention),
                            fileURL: fileName.map { mediaFolder.appendingPathComponent($0) }))
                }
            }
            return items
        }.value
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
                // Ảnh đại diện của media xoá hẳn cũng bỏ, trừ media đã nhập lại (còn `media/<mã>.json`).
                if let data = try? Data(contentsOf: url.appendingPathComponent(mediaTrashTicketName)),
                    let ticket = try? DocumentCoding.decode(MediaTrashTicket.self, from: data)
                {
                    let gone = ticket.ids.filter {
                        !FileManager.default.fileExists(
                            atPath: root.appendingPathComponent(LibraryLayout.mediaInfoPath($0)).path)
                    }
                    removeThumbnails(of: Set(gone), root: root)
                }
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}
