import Foundation
import Testing

@testable import CoreModel

/// T1.21 PR 1: mô hình danh sách phát của khung Media.
@Suite("T1.21: danh sách phát")
struct MediaPlaylistTests {
    let a: MediaID = "aaaaaaaaaaaa"
    let b: MediaID = "bbbbbbbbbbbb"
    let c: MediaID = "cccccccccccc"
    let d: MediaID = "dddddddddddd"

    @Test("Mục: bỏ trùng, bỏ mã rỗng, cắt còn 500")
    func normalizesItems() {
        let playlist = MediaPlaylist(name: "Nền", items: [a, b, a, MediaID(""), c])
        #expect(playlist.items == [a, b, c])
        let many = (0..<600).map { number in
            let hex = String(number, radix: 16)
            return MediaID(String(repeating: "0", count: 12 - hex.count) + hex)
        }
        var big = MediaPlaylist(name: "Lớn")
        #expect(big.setItems(many) == 100)
        #expect(big.items.count == MediaPlaylist.maxItems)
        #expect(big.insert([a]) == 0)
    }

    @Test("Tên: gọn khoảng trắng, tối đa 60 ký tự, rỗng thì có tên mặc định")
    func normalizesName() {
        #expect(MediaPlaylist(name: "  Nền   thờ  phượng ").name == "Nền thờ phượng")
        #expect(MediaPlaylist(name: "   ").name == "Danh sách phát")
        #expect(MediaPlaylist(name: String(repeating: "ă", count: 80)).name.count == MediaPlaylist.maxNameLength)
        #expect(MediaPlaylist.normalizedName("\n\t") == nil)
    }

    @Test("Thêm: giữ chỗ media đã có, chèn đúng vị trí, vị trí lạ bị kẹp")
    func insert() {
        var playlist = MediaPlaylist(name: "Clip", items: [a, b])
        #expect(playlist.insert([c, a, c], at: 1) == 1)
        #expect(playlist.items == [a, c, b])
        #expect(playlist.insert([d], at: 99) == 1)
        #expect(playlist.items == [a, c, b, d])
        playlist.remove([a, d])
        #expect(playlist.items == [c, b])
        #expect(playlist.insert([a], at: -5) == 1)
        #expect(playlist.items == [a, c, b])
    }

    @Test("Kéo đổi thứ tự như lưới: chỉ số theo danh sách trước khi kéo")
    func move() {
        var playlist = MediaPlaylist(name: "Nhạc", items: [a, b, c, d])
        playlist.move([a], to: 3)
        #expect(playlist.items == [b, c, a, d])
        playlist.move([d], to: 0)
        #expect(playlist.items == [d, b, c, a])
        playlist.move([b, a], to: 4)
        #expect(playlist.items == [d, c, b, a])
        playlist.move([MediaID("ffffffffffff")], to: 0)
        #expect(playlist.items == [d, c, b, a])
    }

    @Test("Khi phát hết mặc định: danh sách Âm thanh phát tiếp, còn lại theo từng media")
    func suggestedEndBehavior() {
        #expect(MediaPlaylist(name: "Nhạc", defaultLayer: .audio).endBehavior == .playNext)
        #expect(MediaPlaylist(name: "Nền", defaultLayer: .background).endBehavior == .perMedia)
        #expect(MediaPlaylist(name: "Chung").endBehavior == .perMedia)
        #expect(MediaPlaylist(name: "Clip", defaultLayer: .clip, endBehavior: .loopAll).endBehavior == .loopAll)
    }

    @Test("Phát tiếp: bỏ qua mục thiếu tệp, hết danh sách thì dừng, lặp thì quay vòng")
    func nextItem() {
        var playlist = MediaPlaylist(name: "Nhạc", defaultLayer: .audio, items: [a, b, c, d])
        let missing: Set<MediaID> = [b]
        let playable = { (id: MediaID) in !missing.contains(id) }
        #expect(playlist.nextItem(after: a, isPlayable: playable) == c)
        #expect(playlist.nextItem(after: d, isPlayable: playable) == nil)
        #expect(playlist.nextItem(after: "eeeeeeeeeeee", isPlayable: playable) == nil)

        playlist.endBehavior = .loopAll
        #expect(playlist.nextItem(after: d, isPlayable: playable) == a)
        #expect(playlist.nextItem(after: a) { $0 == a } == a)
        #expect(playlist.nextItem(after: a) { _ in false } == nil)

        playlist.endBehavior = .perMedia
        #expect(playlist.nextItem(after: a, isPlayable: playable) == nil)
        #expect(MediaPlaylist(name: "Trống", endBehavior: .loopAll).nextItem(after: a) { _ in true } == nil)
    }

    @Test("Mã hoá: lặp lại y nguyên; lớp vắng thì không ghi")
    func roundTrip() throws {
        let playlist = MediaPlaylist(name: "Nền thờ phượng", defaultLayer: .background, items: [a, b])
        let decoded = try DocumentCoding.makeDecoder().decode(
            MediaPlaylist.self, from: try DocumentCoding.encode(playlist))
        #expect(decoded == playlist)
        let loose = MediaPlaylist(name: "Chung", items: [c])
        let json = String(decoding: try DocumentCoding.encode(loose), as: UTF8.self)
        #expect(!json.contains("defaultLayer"))
    }

    @Test("Giải mã khoan dung: lớp, Khi phát hết lạ thành mặc định; mục hỏng, trùng bị bỏ từng mục")
    func lenientDecoding() throws {
        let id = UUID()
        let json = """
            { "schemaVersion": 1, "id": "\(id.uuidString)", "name": "Lạ",
              "defaultLayer": "hologram", "endBehavior": "shuffle",
              "items": ["aaaaaaaaaaaa", 42, null, {"x": 1}, "aaaaaaaaaaaa", "bbbbbbbbbbbb"] }
            """
        let data = Data(json.utf8)
        let playlist = try DocumentCoding.makeDecoder().decode(MediaPlaylist.self, from: data)
        #expect(playlist.id == id)
        #expect(playlist.defaultLayer == nil)
        #expect(playlist.endBehavior == .perMedia)
        #expect(playlist.items == [a, b])
        #expect(MediaPlaylist.storedItemCount(in: data) == 6)

        let noItems = #"{ "schemaVersion": 1, "id": "\#(id.uuidString)", "name": "Rỗng", "items": "sai" }"#
        #expect(try DocumentCoding.makeDecoder().decode(MediaPlaylist.self, from: Data(noItems.utf8)).items.isEmpty)
        let noName = #"{ "schemaVersion": 1, "id": "\#(id.uuidString)" }"#
        #expect(throws: (any Error).self) {
            try DocumentCoding.makeDecoder().decode(MediaPlaylist.self, from: Data(noName.utf8))
        }
    }

    @Test("Chuyển Nhóm cũ: mỗi thẻ một danh sách, thứ tự theo tên tệp, mã tất định, nhóm chỉ âm thanh lên lớp Âm thanh")
    func migratingGroups() {
        let date = Date(timeIntervalSince1970: 1_790_000_000)
        func info(_ id: MediaID, _ name: String, _ kind: MediaKind, _ tags: [String]) -> MediaAssetInfo {
            MediaAssetInfo(
                id: id, kind: kind, originalName: name, fileExtension: "x", tags: tags, importedAt: date)
        }
        let media = [
            info(a, "Nen 10.mp4", .video, ["Nền thờ phượng", " Nền  thờ phượng"]),
            info(b, "Nen 2.mp4", .video, ["Nền thờ phượng", "Thông báo"]),
            info(c, "Bai 1.mp3", .audio, ["Nhạc dạo"]),
            info(d, "Bai 2.mp3", .audio, ["Nhạc dạo", "  "]),
        ]
        let library = UUID()
        let playlists = MediaPlaylist.migratingGroups(media, libraryID: library)
        #expect(playlists.map(\.name) == ["Nhạc dạo", "Nền thờ phượng", "Thông báo"].sorted())
        let worship = playlists.first { $0.name == "Nền thờ phượng" }
        #expect(worship?.items == [b, a])
        #expect(worship?.defaultLayer == nil)
        let music = playlists.first { $0.name == "Nhạc dạo" }
        #expect(music?.items == [c, d])
        #expect(music?.defaultLayer == .audio)
        #expect(music?.endBehavior == .playNext)
        #expect(MediaPlaylist.migratingGroups(media.reversed(), libraryID: library) == playlists)
        #expect(MediaPlaylist.migratingGroups(media, libraryID: UUID()).map(\.id) != playlists.map(\.id))
        #expect(MediaPlaylist.migratingGroups([info(a, "x", .image, [])], libraryID: library).isEmpty)
    }
}
