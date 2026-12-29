import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Cột Danh sách phát của khung Media và nhập tệp (T1.21)")
struct MediaPlaylistPanelTests {
    private func info(_ id: String, _ kind: MediaKind = .image, name: String? = nil) -> MediaAssetInfo {
        let ext = kind == .audio ? "m4a" : (kind == .video ? "mp4" : "jpg")
        return MediaAssetInfo(
            id: MediaID(id), kind: kind, originalName: (name ?? id) + "." + ext, fileExtension: ext,
            importedAt: Date(timeIntervalSince1970: 0))
    }

    @Test("Phần đang chọn: lưu và đọc lại; giá trị lạ là Tất cả")
    func selection() {
        let id = UUID()
        #expect(MediaListSelection(raw: "") == .all)
        #expect(MediaListSelection(raw: "quick") == .quick)
        #expect(MediaListSelection(raw: id.uuidString) == .playlist(id))
        #expect(MediaListSelection(raw: "không phải mã") == .all)
        for value in [MediaListSelection.all, .quick, .playlist(id)] {
            #expect(MediaListSelection(raw: value.raw) == value)
        }
        #expect(MediaListSelection.playlist(id).playlistID == id)
        #expect(MediaListSelection.quick.playlistID == nil)
    }

    @Test("Danh sách đang chọn nhớ riêng từng ngăn; ngăn chưa nhớ dùng giá trị chung cũ; chuỗi hỏng bị bỏ từng phần")
    func listMemoryPerTab() {
        let id = UUID().uuidString
        var stored = MediaListMemory.setting("", tab: .clip, to: id)
        stored = MediaListMemory.setting(stored, tab: .audio, to: "")
        #expect(MediaListMemory.value(stored, tab: .clip, legacy: "cũ") == id)
        #expect(MediaListMemory.value(stored, tab: .audio, legacy: "cũ") == "")
        #expect(MediaListMemory.value(stored, tab: .background, legacy: "cũ") == "cũ")
        #expect(MediaListMemory.entries("lạ=1;clip;overlay=\(id)") == ["overlay": id])
        #expect(MediaRoleTab.clip.playlistLayer == .clip)
        #expect(MediaRoleTab.audio.playlistLayer == .audio)
        #expect(MediaRoleTab.clip.title == "Clip")
    }

    @Test("Lớp mặc định của danh sách (trước T1.23) đổi ra lớp; Âm thanh và Theo công tắc thì không")
    func defaultLayer() {
        #expect(MediaTarget(playlistLayer: .background) == .background)
        #expect(MediaTarget(playlistLayer: .clip) == .clip)
        #expect(MediaTarget(playlistLayer: .overlay) == .overlay)
        #expect(MediaTarget(playlistLayer: .audio) == nil)
        #expect(MediaTarget(playlistLayer: nil) == nil)
    }

    @Test("Lọc trong danh sách theo ngăn, giữ thứ tự danh sách; media đã xoá hiện ở mọi ngăn khi không tìm")
    func filterKeepsOrder() {
        let media: [MediaID: MediaAssetInfo] = [
            "aaaaaaaaaaaa": info("aaaaaaaaaaaa", .image, name: "Zebra"),
            "bbbbbbbbbbbb": info("bbbbbbbbbbbb", .video, name: "Áo"),
            "cccccccccccc": info("cccccccccccc", .audio, name: "Nhạc nền"),
        ]
        let items: [MediaID] = ["aaaaaaaaaaaa", "dddddddddddd", "bbbbbbbbbbbb", "cccccccccccc"]
        let none: (MediaID) -> Bool? = { _ in nil }
        let pictures = MediaPlaylistRules.filter(items, media: media, tab: .background, hasAlpha: none, query: "")
        #expect(pictures.map(\.id.rawValue) == ["aaaaaaaaaaaa", "dddddddddddd", "bbbbbbbbbbbb"])
        #expect(pictures[1] == .removed("dddddddddddd"))
        #expect(pictures.compactMap(\.info).count == 2)
        let overlays = MediaPlaylistRules.filter(items, media: media, tab: .overlay, hasAlpha: none, query: "")
        #expect(overlays.map(\.id.rawValue) == ["dddddddddddd"])
        let audio = MediaPlaylistRules.filter(items, media: media, tab: .audio, hasAlpha: none, query: "")
        #expect(audio.map(\.id.rawValue) == ["dddddddddddd", "cccccccccccc"])
        // Tìm không dấu; mục đã xoá không hiện khi đang tìm.
        let found = MediaPlaylistRules.filter(items, media: media, tab: .background, hasAlpha: none, query: "ao")
        #expect(found.map(\.id.rawValue) == ["bbbbbbbbbbbb"])
    }

    @Test("Hàng chờ âm thanh theo danh sách: phát tiếp, lặp cả danh sách, bỏ bản hỏng")
    func audioQueue() {
        let ids: [MediaID] = ["a00000000000", "b00000000000", "c00000000000", "d00000000000"]
        var playlist = MediaPlaylist(name: "Nhạc trước giờ nhóm", defaultLayer: .audio, items: ids)
        #expect(playlist.endBehavior == .playNext)
        let broken: MediaID = "c00000000000"
        let playable: (MediaID) -> Bool = { $0 != broken }

        let next = MediaPlaylistRules.audioQueue(playlist, start: "b00000000000", isPlayable: playable)
        #expect(next?.loop == false)
        #expect(next?.queue == ["d00000000000"])

        playlist.endBehavior = .loopAll
        let loop = MediaPlaylistRules.audioQueue(playlist, start: "b00000000000", isPlayable: playable)
        #expect(loop?.loop == true)
        #expect(loop?.queue == ["d00000000000", "a00000000000"])

        // Bản cuối, phát tiếp: hàng chờ rỗng (hết danh sách thì dừng).
        playlist.endBehavior = .playNext
        #expect(MediaPlaylistRules.audioQueue(playlist, start: "d00000000000", isPlayable: playable)?.queue == [])

        // Theo từng media, hoặc bản không thuộc danh sách: không đụng hàng chờ.
        playlist.endBehavior = .perMedia
        #expect(MediaPlaylistRules.audioQueue(playlist, start: "a00000000000", isPlayable: playable) == nil)
        playlist.endBehavior = .playNext
        #expect(MediaPlaylistRules.audioQueue(playlist, start: "zzzzzzzzzzzz", isPlayable: playable) == nil)
    }

    @Test("Thả để đổi thứ tự: kéo xuống thì sau mục được thả, kéo lên thì trước")
    func dropIndex() {
        let items: [MediaID] = ["a00000000000", "b00000000000", "c00000000000", "d00000000000"]
        // Kéo a xuống thả lên c: a đứng sau c.
        let down = MediaPlaylistRules.dropIndex(of: ["a00000000000"], onto: "c00000000000", in: items)
        var playlist = MediaPlaylist(name: "Thử", items: items)
        playlist.move(["a00000000000"], to: down)
        #expect(playlist.items == ["b00000000000", "c00000000000", "a00000000000", "d00000000000"])
        // Kéo d lên thả lên b: d đứng trước b.
        let up = MediaPlaylistRules.dropIndex(of: ["d00000000000"], onto: "b00000000000", in: playlist.items)
        playlist.move(["d00000000000"], to: up)
        #expect(playlist.items == ["d00000000000", "b00000000000", "c00000000000", "a00000000000"])
        // Media từ chỗ khác (không có trong danh sách): trước mục được thả.
        #expect(MediaPlaylistRules.dropIndex(of: ["eeeeeeeeeeee"], onto: "c00000000000", in: items) == 2)
        #expect(MediaPlaylistRules.dropIndex(of: ["a00000000000"], onto: "zzzzzzzzzzzz", in: items) == 4)
    }

    @Test("Nhóm rỗng cũ thành danh sách: tên gọn, bỏ trùng và tên đã có")
    func legacyGroups() {
        let names = ["  Nền   thờ phượng ", "Thông báo", "thông báo", "   ", "Đếm ngược"]
        let fresh = MediaPlaylistRules.legacyGroupsToCreate(names, existing: ["đếm ngược"])
        #expect(fresh == ["Nền thờ phượng", "Thông báo"])
    }

    @Test("Nhãn lớp và bề rộng cột")
    func labelsAndWidth() {
        #expect(MediaPlaylistRules.layerLabel(.overlay) == "Lớp phủ")
        #expect(MediaPlaylistRules.layerLabel(nil) == nil)
        #expect(MediaPlaylistRules.columnWidth(panelWidth: 800, folded: false) == 150)
        #expect(MediaPlaylistRules.columnWidth(panelWidth: 420, folded: false) == 124)
        #expect(MediaPlaylistRules.columnWidth(panelWidth: 800, folded: true) == 30)
    }

    @Test("Thư mục: lấy tệp media cả trong thư mục con, bỏ tệp ẩn và tệp lạ")
    func folderFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sub = root.appendingPathComponent("con")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["a.jpg", "con/b.mp4", "con/c.m4a", "ghi-chu.txt", ".an.png"] {
            try Data([0]).write(to: root.appendingPathComponent(name))
        }
        let names = MediaFiles.mediaFiles(in: [root]).map(\.lastPathComponent).sorted()
        #expect(names == ["a.jpg", "b.mp4", "c.m4a"])
        #expect(MediaFiles.mediaFiles(in: [root.appendingPathComponent("khong-co")]).isEmpty)
        #expect(MediaFiles.mediaFiles(in: [root], limit: 2).count == 2)
    }
}
