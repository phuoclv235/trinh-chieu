import AppKit
import CoreModel
import LibraryStore
import os

private let playlistLog = Logger(.media, "MediaPlaylist")

/// Lệnh của cột Danh sách phát trong khung Media (T1.21 PR 2, PR 3). Danh sách lưu trong thư viện
/// (`media-playlists/<mã>.json`, lõi ở `LibraryStore+MediaPlaylists.swift`).
extension AppEnvironment {
    /// Khoá UserDefaults của "nhóm rỗng" cũ (T1.17): nhóm đã tạo mà chưa có media nào.
    static let legacyEmptyMediaGroupsKey = "media.groups.empty"

    /// Danh sách phát theo tên.
    var mediaPlaylists: [MediaPlaylist] {
        library?.sortedMediaPlaylists ?? []
    }

    /// Chuyển nốt nhóm rỗng cũ trong cài đặt máy thành danh sách phát rỗng cùng tên (nhóm có media đã được lõi chuyển
    /// khi mở thư viện, #136), rồi bỏ khoá cũ. Chạy một lần; tên đã có danh sách thì bỏ qua.
    func convertLegacyEmptyMediaGroups(defaults: UserDefaults = .standard) {
        let key = Self.legacyEmptyMediaGroupsKey
        guard let library, let names = defaults.stringArray(forKey: key) else { return }
        let existing = Set(library.mediaPlaylists.values.map { $0.name.lowercased() })
        let fresh = MediaPlaylistRules.legacyGroupsToCreate(names, existing: existing)
        for name in fresh {
            library.createMediaPlaylist(name: name)
        }
        defaults.removeObject(forKey: key)
        if !fresh.isEmpty {
            playlistLog.info("Đã chuyển \(fresh.count) nhóm rỗng thành danh sách phát")
        }
    }

    /// Hỏi tên rồi tạo danh sách mới ở ngăn `layer` (kèm `items` nếu có). Trả mã danh sách; bấm Huỷ thì `nil`.
    @discardableResult func newMediaPlaylist(items: [MediaID] = [], layer: PlaylistLayer) -> UUID? {
        guard let library, let name = MediaPlaylistPrompt.ask(title: String(localized: "Danh sách phát mới"), value: "")
        else {
            return nil
        }
        return library.createMediaPlaylist(name: name, defaultLayer: layer, items: items).id
    }

    /// Ngăn danh sách của một media (âm thanh: Âm thanh; ảnh, video: ngăn đang có hiệu lực).
    func playlistLayer(of info: MediaAssetInfo) -> PlaylistLayer? {
        PlaylistLayer.of(info, hasAlpha: mediaThumbnails.hasAlpha(info.id))
    }

    /// Khoá cài đặt máy: thư viện này đã tách danh sách phát theo ngăn lần đầu (Phuoc 2026-12-29).
    static func mediaPlaylistsSplitKey(_ library: UUID) -> String {
        "media.playlists.splitByTab.\(library.uuidString)"
    }

    /// Lần đầu mở khung Media sau bản này: tách mọi danh sách phát cũ lẫn nhiều loại thành danh sách riêng từng ngăn
    /// (``MediaPlaylistSplit``), giữ bản `.json.bak` của danh sách cũ. Ảnh chưa xếp ngăn trong các danh sách được đọc
    /// kênh trong suốt trước (ở nền, có thời hạn) để vào đúng ngăn Lớp phủ. Lỗi thì thử lại lần mở sau; dữ liệu giữ nguyên.
    func splitMediaPlaylistsOnce(defaults: UserDefaults = .standard) async {
        guard let library else { return }
        let key = Self.mediaPlaylistsSplitKey(library.info.id)
        guard !defaults.bool(forKey: key) else { return }
        await probeAlphaForPlaylistImages()
        do {
            let count = try await library.splitMediaPlaylistsByLayer(backup: true) { [weak self] id in
                self?.mediaLayer(id)
            }
            defaults.set(true, forKey: key)
            if count > 0 {
                // giữ tiếng Việt: nhật ký, không lên giao diện
                playlistLog.info("Đã tách danh sách phát theo ngăn: \(count) danh sách")
            }
        } catch {
            playlistLog.error(
                // giữ tiếng Việt: nhật ký, không lên giao diện
                "Chưa tách được danh sách phát theo ngăn: \(String(describing: error), privacy: .public)")
        }
    }

    /// Tách lại các danh sách `only` (hoặc danh sách có chứa `containing`) sau khi media đổi ngăn hay vừa nhập: mục
    /// khác ngăn sang danh sách cùng tên ở ngăn của nó. Không giữ `.bak` (không mất mục nào, chỉ dời).
    func splitMediaPlaylists(only: Set<UUID>? = nil, containing media: [MediaID] = []) async {
        guard let library else { return }
        var targets = only ?? []
        if !media.isEmpty {
            let ids = Set(media)
            targets.formUnion(library.mediaPlaylists.values.filter { !ids.isDisjoint(with: $0.items) }.map(\.id))
        }
        guard !targets.isEmpty else { return }
        do {
            try await library.splitMediaPlaylistsByLayer(only: targets, backup: false) { [weak self] id in
                self?.mediaLayer(id)
            }
        } catch {
            playlistLog.error(
                // giữ tiếng Việt: nhật ký, không lên giao diện
                "Không dời được media sang danh sách của ngăn mới: \(String(describing: error), privacy: .public)")
        }
    }

    private func mediaLayer(_ id: MediaID) -> PlaylistLayer? {
        library?.media[id].flatMap { playlistLayer(of: $0) }
    }

    /// Ảnh chưa xếp ngăn (không phải JPEG) nằm trong danh sách phát: đọc kênh trong suốt rồi ghi ngăn Lớp phủ cho ảnh
    /// trong suốt, để lần tách đầu không xếp nhầm ảnh logo vào Nền. Mỗi ảnh có thời hạn (``MediaFileAccess``); ảnh
    /// không đọc được coi như không trong suốt.
    private func probeAlphaForPlaylistImages() async {
        guard let library, let content else { return }
        let listed = Set(library.mediaPlaylists.values.flatMap(\.items))
        let candidates: [(MediaID, URL)] = listed.compactMap { id in
            guard let info = library.media[id],
                MediaPanelRules.needsAlphaProbe(info, hasAlpha: mediaThumbnails.hasAlpha(id)),
                let url = content.mediaURL(id)
            else { return nil }
            return (id, url)
        }
        guard !candidates.isEmpty else { return }
        var change: [MediaID: MediaRole?] = [:]
        for (id, url) in candidates where await MediaThumbnails.imageHasAlpha(url) {
            change[id] = .some(.overlay)
        }
        guard !change.isEmpty else { return }
        do {
            try await library.setMediaRoles(change)
        } catch {
            playlistLog.error(
                // giữ tiếng Việt: nhật ký, không lên giao diện
                "Không ghi được ngăn Lớp phủ trước khi tách: \(String(describing: error), privacy: .public)")
        }
    }

    /// Hỏi tên mới rồi đổi tên.
    func renameMediaPlaylist(_ id: UUID) {
        guard let library, let playlist = library.mediaPlaylists[id],
            let name = MediaPlaylistPrompt.ask(title: String(localized: "Đổi tên danh sách phát"), value: playlist.name)
        else { return }
        library.renameMediaPlaylist(id, to: name)
    }

    /// Thêm hoặc bỏ media khỏi một danh sách. Thêm thì vào cuối; media đã có giữ chỗ cũ. Danh sách chưa có ngăn
    /// nhận ngăn của media đầu tiên.
    func setMedia(_ media: [MediaID], inPlaylist id: UUID, _ member: Bool) {
        guard let library else { return }
        if member {
            let layer = media.lazy.compactMap { library.media[$0] }.compactMap { self.playlistLayer(of: $0) }.first
            library.addMedia(media, toPlaylist: id, adopting: layer)
            // Thả media khác ngăn vào: dời sang danh sách cùng tên ở ngăn của nó, không để mục ẩn.
            Task { [weak self] in await self?.splitMediaPlaylists(only: [id]) }
        } else {
            library.removeMedia(media, fromPlaylist: id)
        }
    }

    /// Kéo thả trong lưới của danh sách: chuyển `dragged` tới chỗ của `target`. Kéo media từ danh sách khác (hay từ
    /// "Tất cả") thả vào thì thêm vào đúng chỗ đó.
    func dropMedia(_ dragged: [MediaID], onto target: MediaID, inPlaylist id: UUID) {
        guard let library, let playlist = library.mediaPlaylists[id] else { return }
        let present = Set(playlist.items)
        let adding = dragged.filter { !present.contains($0) }
        if adding.isEmpty {
            let index = MediaPlaylistRules.dropIndex(of: dragged, onto: target, in: playlist.items)
            library.moveMedia(dragged, inPlaylist: id, to: index)
        } else {
            // Media từ chỗ khác: chèn ngay trước mục được thả lên.
            library.addMedia(adding, toPlaylist: id, at: playlist.items.firstIndex(of: target))
        }
    }

    /// Xoá danh sách sau khi hỏi lại (nêu tên). Media trong thư viện giữ nguyên; `⌘Z` ở chế độ Trực tiếp khôi phục.
    @discardableResult func deleteMediaPlaylist(_ id: UUID) -> Bool {
        guard let library, let playlist = library.mediaPlaylists[id] else { return false }
        let alert = NSAlert()
        alert.messageText = UIText.s("Xoá danh sách phát “%@”?", "\(playlist.name)")
        alert.informativeText =
            UIText.s("%@ media trong danh sách vẫn còn trong thư viện. Bấm ⌘Z để hoàn tác.", "\(playlist.items.count)")
        alert.addButton(withTitle: String(localized: "Xoá danh sách"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        do {
            playlistUndo = try library.moveToTrash([id])
            presentationUndo = nil
            planUndo = nil
            mediaRoleUndo = nil
            return true
        } catch {
            playlistLog.error(
                "Không xoá được danh sách phát: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// `⌘Z` ngay sau khi xoá danh sách phát: lấy lại từ thùng rác. Không có gì để hoàn tác thì `false`.
    func undoPlaylistDelete() -> Bool {
        guard let library, let ticket = playlistUndo else { return false }
        playlistUndo = nil
        do {
            try library.restore(ticket)
            return true
        } catch {
            playlistLog.error(
                "Không khôi phục được danh sách phát: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Thêm mọi media phát được của danh sách vào cuối chương trình, theo thứ tự danh sách. Mục chiếu ở lớp của ngăn
    /// danh sách (Nền, Clip, Lớp phủ); danh sách chưa có ngăn thì như thêm từng media (Clip). Trả số mục đã thêm.
    @discardableResult func appendPlaylistToPlan(_ id: UUID) -> Int {
        guard let library, let playlist = library.mediaPlaylists[id] else { return 0 }
        let layer = MediaTarget(playlistLayer: playlist.defaultLayer)?.layer
        let items: [ServicePlanItem] = playlist.items.compactMap { mediaID in
            guard let info = library.media[mediaID], content?.mediaURL(mediaID) != nil,
                let item = planItem(for: LibraryRows.row(for: info))
            else { return nil }
            if let layer, case .media(var entry) = item, info.kind != .audio {
                entry.layer = layer
                return .media(entry)
            }
            return item
        }
        insertIntoPlan(items, at: activePlan?.items.count ?? 0)
        return items.count
    }

    /// Bấm một tệp âm thanh. Trong danh sách phát có Khi phát hết là "Phát tiếp mục kế" hay "Lặp cả danh sách": phát
    /// bản đó và đặt hàng chờ là các bản sau nó (lặp thì cả các bản trước), nên bản kế tự phát khi bản này hết.
    @discardableResult func playAudio(_ id: MediaID, inPlaylist playlistID: UUID?, enqueue: Bool) -> Bool {
        guard !enqueue, let playlistID, let playlist = library?.mediaPlaylists[playlistID] else {
            return playAudioMedia(id, enqueue: enqueue)
        }
        guard let plan = MediaPlaylistRules.audioQueue(playlist, start: id, isPlayable: isPlayableAudio) else {
            return playAudioMedia(id, enqueue: enqueue)
        }
        guard send(.playAudio(id, loop: plan.loop)) == .applied else { return false }
        send(.setAudioQueue(plan.queue))
        return true
    }

    private func isPlayableAudio(_ id: MediaID) -> Bool {
        library?.media[id]?.kind == .audio && content?.mediaURL(id) != nil
    }
}

/// Hộp hỏi tên danh sách phát.
enum MediaPlaylistPrompt {
    @MainActor static func ask(title: String, value: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: String(localized: "Lưu"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        let field = NSTextField(string: value)
        field.placeholderString = String(localized: "Ví dụ: Nền thờ phượng")
        field.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return MediaPlaylist.normalizedName(field.stringValue)
    }
}
