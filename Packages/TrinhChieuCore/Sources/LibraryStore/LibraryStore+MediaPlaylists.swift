import CoreModel
import Foundation

/// Một mục của danh sách phát như khung Media hiện (T1.21).
public struct MediaPlaylistEntry: Sendable, Hashable, Identifiable {
    public enum Status: Sendable, Hashable {
        /// Phát được.
        case ready
        /// Có trong thư viện nhưng tệp không còn trên đĩa (media liên kết chưa tải về cũng vậy): nhãn "Thiếu tệp".
        case missingFile
        /// Media đã bị xoá khỏi thư viện; mục giữ chỗ để khôi phục media thì hiện lại.
        case notInLibrary
    }

    public var id: MediaID
    /// `nil` khi media không còn trong thư viện.
    public var info: MediaAssetInfo?
    public var status: Status

    public var isPlayable: Bool { status == .ready }
}

extension LibraryStore {
    /// Danh sách phát theo tên (so như Finder: "Nền 2" trước "Nền 10"), trùng tên thì theo mã.
    public var sortedMediaPlaylists: [MediaPlaylist] {
        mediaPlaylists.values.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id.uuidString < rhs.id.uuidString : order == .orderedAscending
        }
    }

    /// Lưu danh sách phát: cập nhật bộ nhớ ngay, ghi đĩa sau 1 giây. Không vào chỉ mục tìm kiếm. Xoá bằng
    /// ``moveToTrash(_:)`` (Hoàn tác bằng ``restore(_:)``); media trong danh sách không bị đụng tới.
    public func save(_ playlist: MediaPlaylist) {
        guard mediaPlaylists[playlist.id] != playlist else { return }
        mediaPlaylists[playlist.id] = playlist
        scheduleWrite(DocumentKey(.mediaPlaylist, playlist.id))
        emit(LibraryChange(reason: .saved, documentIDs: [playlist.id]))
    }

    /// Tạo danh sách mới. Tên rỗng thành "Danh sách mới"; trùng tên danh sách khác thì thêm số ("Nền 2").
    @discardableResult
    public func createMediaPlaylist(
        name: String, defaultLayer: PlaylistLayer? = nil, items: [MediaID] = []
    ) -> MediaPlaylist {
        let base = MediaPlaylist.normalizedName(name) ?? UIText.t("Danh sách mới")
        let playlist = MediaPlaylist(name: uniquePlaylistName(base), defaultLayer: defaultLayer, items: items)
        save(playlist)
        return playlist
    }

    /// Đổi tên. Tên rỗng hay danh sách không còn thì không làm gì và trả `false`. Trùng tên danh sách khác thì
    /// thêm số.
    @discardableResult
    public func renameMediaPlaylist(_ id: UUID, to name: String) -> Bool {
        guard var playlist = mediaPlaylists[id], let base = MediaPlaylist.normalizedName(name) else { return false }
        playlist.name = uniquePlaylistName(base, excluding: id)
        save(playlist)
        return true
    }

    /// Nhân bản: cùng mục, lớp mặc định, Khi phát hết; tên thêm "(bản sao)".
    @discardableResult
    public func duplicateMediaPlaylist(_ id: UUID) -> MediaPlaylist? {
        guard let source = mediaPlaylists[id] else { return nil }
        let base = String(source.name.prefix(MediaPlaylist.maxNameLength - 10)) + UIText.t(" (bản sao)")
        let copy = MediaPlaylist(
            name: uniquePlaylistName(base), defaultLayer: source.defaultLayer, endBehavior: source.endBehavior,
            items: source.items)
        save(copy)
        return copy
    }

    /// Thêm media vào danh sách tại `index` (`nil`: cuối). Media đã có giữ chỗ cũ. Trả số mục thêm được.
    @discardableResult
    public func addMedia(_ media: [MediaID], toPlaylist id: UUID, at index: Int? = nil) -> Int {
        updatePlaylist(id) { $0.insert(media, at: index) } ?? 0
    }

    /// Bỏ media khỏi danh sách; media trong thư viện giữ nguyên. Trả số mục đã bỏ.
    @discardableResult
    public func removeMedia(_ media: [MediaID], fromPlaylist id: UUID) -> Int {
        updatePlaylist(id) { $0.remove(media) } ?? 0
    }

    /// Kéo các mục tới trước vị trí `index` (xem ``MediaPlaylist/move(_:to:)``).
    public func moveMedia(_ media: [MediaID], inPlaylist id: UUID, to index: Int) {
        _ = updatePlaylist(id) { $0.move(media, to: index) }
    }

    /// Đặt lớp mặc định (`nil`: theo công tắc).
    public func setDefaultLayer(_ layer: PlaylistLayer?, ofPlaylist id: UUID) {
        _ = updatePlaylist(id) { $0.defaultLayer = layer }
    }

    /// Đặt Khi phát hết theo danh sách.
    public func setEndBehavior(_ behavior: PlaylistEndBehavior, ofPlaylist id: UUID) {
        _ = updatePlaylist(id) { $0.endBehavior = behavior }
    }

    /// Các danh sách có chứa media này, theo tên.
    public func mediaPlaylists(containing media: MediaID) -> [MediaPlaylist] {
        sortedMediaPlaylists.filter { $0.items.contains(media) }
    }

    /// Các mục của danh sách kèm tình trạng tệp. Kiểm tệp trên đĩa chạy ngoài luồng chính (thư mục trên ổ mạng có
    /// thể chậm); danh sách không còn thì rỗng.
    public func mediaPlaylistEntries(_ id: UUID) async -> [MediaPlaylistEntry] {
        guard let playlist = mediaPlaylists[id] else { return [] }
        let candidates = playlist.items.map { mediaID in (mediaID, media[mediaID]) }
        let checks = candidates.compactMap { _, info in info.map { ($0.id, layout.url(Self.storedPath(of: $0))) } }
        let present = await Task.detached { () -> Set<MediaID> in
            Set(checks.filter { FileManager.default.fileExists(atPath: $0.1.path) }.map(\.0))
        }
        .value
        return candidates.map { mediaID, info in
            guard let info else { return MediaPlaylistEntry(id: mediaID, info: nil, status: .notInLibrary) }
            let status: MediaPlaylistEntry.Status = present.contains(mediaID) ? .ready : .missingFile
            return MediaPlaylistEntry(id: mediaID, info: info, status: status)
        }
    }

    /// Media phát tiếp sau `current` theo Khi phát hết của danh sách (``MediaPlaylist/nextItem(after:isPlayable:)``),
    /// bỏ qua mục thiếu tệp hay đã xoá. `nil`: không phát tiếp (danh sách không còn, theo từng media, hết danh sách).
    public func nextMedia(inPlaylist id: UUID, after current: MediaID) async -> MediaID? {
        guard let playlist = mediaPlaylists[id], playlist.endBehavior != .perMedia else { return nil }
        let playable = Set(await mediaPlaylistEntries(id).filter(\.isPlayable).map(\.id))
        return playlist.nextItem(after: current) { playable.contains($0) }
    }

    // MARK: - Riêng

    /// Sửa danh sách tại chỗ rồi lưu nếu khác. Danh sách không còn: `nil`.
    private func updatePlaylist<Result>(_ id: UUID, _ body: (inout MediaPlaylist) -> Result) -> Result? {
        guard var playlist = mediaPlaylists[id] else { return nil }
        let result = body(&playlist)
        save(playlist)
        return result
    }

    /// `base`, hoặc `base 2`, `base 3`… nếu đã có danh sách khác cùng tên (không phân biệt hoa thường).
    func uniquePlaylistName(_ base: String, excluding id: UUID? = nil) -> String {
        let taken = Set(mediaPlaylists.values.filter { $0.id != id }.map { $0.name.lowercased() })
        guard taken.contains(base.lowercased()) else { return base }
        var number = 2
        while true {
            let suffix = " \(number)"
            let candidate = String(base.prefix(MediaPlaylist.maxNameLength - suffix.count)) + suffix
            if !taken.contains(candidate.lowercased()) {
                return candidate
            }
            number += 1
        }
    }
}
