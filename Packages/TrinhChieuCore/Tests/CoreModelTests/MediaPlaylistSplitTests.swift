import Foundation
import Testing

@testable import CoreModel

/// Tách danh sách phát theo ngăn (Phuoc 2026-12-29: "nền sẽ có playlist khác, clip có playlist khác, lớp phủ khác, âm
/// thanh khác"): không mất mục, không xoá danh sách, tất định giữa hai máy.
@Suite("Danh sách phát: tách theo ngăn")
struct MediaPlaylistSplitTests {
    let bg1: MediaID = "b00000000001"
    let bg2: MediaID = "b00000000002"
    let clip1: MediaID = "c00000000001"
    let clip2: MediaID = "c00000000002"
    let clip3: MediaID = "c00000000003"
    let over1: MediaID = "o00000000001"
    let audio1: MediaID = "a00000000001"
    let gone: MediaID = "x00000000001"

    func layer(_ id: MediaID) -> PlaylistLayer? {
        switch id.rawValue.first {
        case "b": .background
        case "c": .clip
        case "o": .overlay
        case "a": .audio
        default: nil
        }
    }

    @Test("Danh sách lẫn bốn loại: ở lại ngăn đông nhất, mỗi loại khác sang danh sách cùng tên, giữ thứ tự")
    func splitsMixedPlaylist() throws {
        let source = MediaPlaylist(
            name: "Christmas", endBehavior: .loopAll,
            items: [bg1, clip1, audio1, clip2, gone, over1, bg2, clip3])
        let result = MediaPlaylistSplit.split([source], layerOf: layer)
        #expect(result.count == 4)
        let home = try #require(result.first { $0.id == source.id })
        #expect(home.defaultLayer == .clip)
        #expect(home.name == "Christmas")
        #expect(home.endBehavior == .loopAll)
        // Mục không rõ ngăn (media đã xoá) ở lại danh sách nhà, đúng chỗ.
        #expect(home.items == [clip1, clip2, gone, clip3])
        let byLayer = Dictionary(uniqueKeysWithValues: result.compactMap { p in p.defaultLayer.map { ($0, p) } })
        #expect(byLayer[.background]?.items == [bg1, bg2])
        #expect(byLayer[.overlay]?.items == [over1])
        #expect(byLayer[.audio]?.items == [audio1])
        #expect(byLayer[.background]?.name == "Christmas")
        #expect(byLayer[.audio]?.endBehavior == .loopAll)
        // Không mất mục nào.
        #expect(Set(result.flatMap(\.items)) == Set(source.items))
        #expect(result.flatMap(\.items).count == source.items.count)
    }

    @Test("Mã danh sách mới tất định: hai máy tách cùng danh sách ra cùng mã")
    func deterministicIDs() {
        let source = MediaPlaylist(name: "2912", items: [bg1, audio1])
        let first = MediaPlaylistSplit.split([source], layerOf: layer)
        let second = MediaPlaylistSplit.split([source], layerOf: layer)
        #expect(first == second)
        let audio = first.first { $0.defaultLayer == .audio }
        #expect(audio?.id == UUID(hashing: "media-playlist-split:\(source.id.uuidString):audio"))
    }

    @Test("Bằng số mục thì ngăn có media đứng trước là nhà; ngăn đã đặt còn media thì giữ ngăn đó")
    func homeLayerRules() throws {
        let tie = MediaPlaylist(name: "Cầu nguyện", items: [audio1, bg1])
        let tieResult = MediaPlaylistSplit.split([tie], layerOf: layer)
        #expect(tieResult.first { $0.id == tie.id }?.defaultLayer == .audio)

        let kept = MediaPlaylist(name: "Nền", defaultLayer: .background, items: [clip1, clip2, bg1])
        let keptResult = MediaPlaylistSplit.split([kept], layerOf: layer)
        let home = try #require(keptResult.first { $0.id == kept.id })
        #expect(home.defaultLayer == .background)
        #expect(home.items == [bg1])

        // Lớp đã đặt nhưng không còn media của lớp đó: về ngăn đông nhất.
        let stale = MediaPlaylist(name: "Nhạc", defaultLayer: .audio, items: [clip1])
        let staleResult = MediaPlaylistSplit.split([stale], layerOf: layer)
        #expect(
            staleResult == [
                MediaPlaylist(
                    schemaVersion: stale.schemaVersion, id: stale.id, name: "Nhạc", defaultLayer: .clip,
                    endBehavior: stale.endBehavior, items: [clip1])
            ])
    }

    @Test("Đã đúng một ngăn, danh sách rỗng, chỉ có mục đã xoá: không đổi gì")
    func leavesCleanPlaylists() {
        let clean = MediaPlaylist(name: "Clip", defaultLayer: .clip, items: [clip1, gone])
        let empty = MediaPlaylist(name: "Trống")
        let ghosts = MediaPlaylist(name: "Ma", items: [gone])
        #expect(MediaPlaylistSplit.split([clean, empty, ghosts], layerOf: layer).isEmpty)
    }

    @Test("Ngăn đích đã có danh sách cùng tên (không phân biệt hoa thường): nối vào cuối, không tạo bản thứ hai")
    func appendsToSameNamedPlaylist() throws {
        let audioList = MediaPlaylist(name: "christmas", defaultLayer: .audio, items: [MediaID("a00000000009")])
        let source = MediaPlaylist(name: "Christmas", defaultLayer: .background, items: [bg1, audio1])
        let result = MediaPlaylistSplit.split([audioList, source], layerOf: layer)
        #expect(result.count == 2)
        let target = try #require(result.first { $0.id == audioList.id })
        #expect(target.items == [MediaID("a00000000009"), audio1])
        #expect(result.first { $0.id == source.id }?.items == [bg1])
    }

    @Test("Danh sách đích đầy: mục không chuyển được ở lại danh sách cũ, không mất")
    func fullDestinationKeepsItems() {
        let filler = (0..<MediaPlaylist.maxItems).map { MediaID(String(format: "a%011d", $0 + 100)) }
        let full = MediaPlaylist(name: "Lễ", defaultLayer: .audio, items: filler)
        let source = MediaPlaylist(name: "Lễ", defaultLayer: .background, items: [bg1, audio1])
        // Không chuyển được gì: không danh sách nào đổi, audio1 vẫn ở danh sách Nền.
        #expect(MediaPlaylistSplit.split([full, source], layerOf: layer).isEmpty)
    }

    @Test("Chạy lại sau khi đã tách: không đổi gì nữa; media đổi ngăn thì theo sang danh sách cùng tên")
    func idempotentAndFollowsRoleChange() throws {
        let source = MediaPlaylist(name: "2912", items: [bg1, clip1, clip2])
        let once = MediaPlaylistSplit.split([source], layerOf: layer)
        #expect(MediaPlaylistSplit.split(once, layerOf: layer).isEmpty)

        // clip2 chuyển sang ngăn Nền: dời vào danh sách "2912" của ngăn Nền đã có.
        let moved: (MediaID) -> PlaylistLayer? = { $0 == clip2 ? .background : layer($0) }
        let after = MediaPlaylistSplit.split(once, only: [source.id], layerOf: moved)
        let backgroundList = try #require(after.first { $0.defaultLayer == .background })
        #expect(backgroundList.items == [bg1, clip2])
        #expect(after.first { $0.id == source.id }?.items == [clip1])
    }

    @Test("Trùng tên chỉ tính trong cùng ngăn; danh sách chưa có ngăn hiện ở mọi ngăn")
    func belongsAndCollides() {
        #expect(MediaPlaylistSplit.namesCollide(.audio, .audio))
        #expect(!MediaPlaylistSplit.namesCollide(.audio, .background))
        #expect(MediaPlaylistSplit.namesCollide(nil, .clip))
        #expect(MediaPlaylistSplit.belongs(MediaPlaylist(name: "Trống"), to: .overlay))
        #expect(!MediaPlaylistSplit.belongs(MediaPlaylist(name: "N", defaultLayer: .background), to: .clip))
    }

    @Test("Ngăn danh sách của media: âm thanh ở Âm thanh, ảnh trong suốt ở Lớp phủ, ngăn xếp tay thắng")
    func layerOfMedia() {
        func info(_ kind: MediaKind, role: MediaRole? = nil) -> MediaAssetInfo {
            var value = MediaAssetInfo(
                id: "m00000000001", kind: kind, originalName: "x", fileExtension: "png", byteCount: 1,
                importedAt: Date(timeIntervalSince1970: 0))
            value.role = role
            return value
        }
        #expect(PlaylistLayer.of(info(.audio), hasAlpha: nil) == .audio)
        #expect(PlaylistLayer.of(info(.image), hasAlpha: true) == .overlay)
        #expect(PlaylistLayer.of(info(.image), hasAlpha: nil) == .background)
        #expect(PlaylistLayer.of(info(.image, role: .clip), hasAlpha: true) == .clip)
    }
}
