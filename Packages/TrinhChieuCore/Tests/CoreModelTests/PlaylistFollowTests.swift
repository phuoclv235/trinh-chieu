import Foundation
import Testing

@testable import CoreModel

/// T1.21 phần video: lớp theo danh sách phát bằng đổi ý tại chỗ "Phát tiếp…".
@MainActor @Suite("T1.21: Phát tiếp mục kế cho video")
struct PlaylistFollowTests {
    let a: MediaID = "aaaaaaaaaaaa"
    let b: MediaID = "bbbbbbbbbbbb"
    let c: MediaID = "cccccccccccc"

    func playlist(_ behavior: PlaylistEndBehavior, id: UUID = fixedID(790)) -> MediaPlaylist {
        MediaPlaylist(
            id: id, name: "Nền thờ phượng", defaultLayer: .background, endBehavior: behavior, items: [a, b, c])
    }

    @Test("Phát tiếp mục kế: A rồi B rồi C, hết danh sách thì thôi theo")
    func playNext() {
        let list = playlist(.playNext)
        var follow = PlaylistFollow(playlistID: list.id, layer: .background, current: a)
        #expect(follow.step(liveMedia: a, playlist: list) { _ in true } == .override(.cue(b)))
        #expect(follow.step(liveMedia: b, playlist: list) { _ in true } == .override(.cue(c)))
        #expect(follow.current == b)
        #expect(follow.step(liveMedia: c, playlist: list) { _ in true } == .stop)
    }

    @Test("Lặp cả danh sách: C quay về A; mục không phát được bị bỏ qua; chỉ còn một mục thì lặp chính nó")
    func loopAll() {
        let list = playlist(.loopAll)
        var follow = PlaylistFollow(playlistID: list.id, layer: .clip, current: c)
        #expect(follow.step(liveMedia: c, playlist: list) { _ in true } == .override(.cue(a)))
        var skip = PlaylistFollow(playlistID: list.id, layer: .clip, current: a)
        #expect(skip.step(liveMedia: a, playlist: list) { $0 != b } == .override(.cue(c)))
        var alone = PlaylistFollow(playlistID: list.id, layer: .clip, current: a)
        #expect(alone.step(liveMedia: a, playlist: list) { $0 == a } == .override(.loop))
    }

    @Test("Thôi theo: lớp đổi sang media ngoài chuỗi, lớp trống, danh sách xoá hay về Theo từng media")
    func stops() {
        let list = playlist(.playNext)
        var other = PlaylistFollow(playlistID: list.id, layer: .background, current: a)
        _ = other.step(liveMedia: a, playlist: list) { _ in true }
        #expect(other.step(liveMedia: c, playlist: list) { _ in true } == .stop)
        var empty = PlaylistFollow(playlistID: list.id, layer: .background, current: a)
        #expect(empty.step(liveMedia: nil, playlist: list) { _ in true } == .stop)
        var gone = PlaylistFollow(playlistID: list.id, layer: .background, current: a)
        #expect(gone.step(liveMedia: a, playlist: nil) { _ in true } == .stop)
        var perMedia = PlaylistFollow(playlistID: list.id, layer: .background, current: a)
        #expect(perMedia.step(liveMedia: a, playlist: playlist(.perMedia)) { _ in true } == .stop)
    }

    @Test("Với lõi thật: đổi ý tại chỗ là Phát tiếp tới mục kế; hết clip thì mục kế lên cùng lớp")
    func withController() {
        let world = EndWorld(endActions: [world0A: .loop, world0B: .loop])
        let list = MediaPlaylist(
            id: fixedID(791), name: "Clip", defaultLayer: .clip, endBehavior: .playNext,
            items: [world.clipA, world.clipB])
        world.controller.send(.setLayerMedia(.clip, world.clipA))
        var follow = PlaylistFollow(playlistID: list.id, layer: .clip, current: world.clipA)
        guard
            case .override(let action) = follow.step(
                liveMedia: world.state.clipMedia, playlist: list, isPlayable: { _ in true })
        else {
            Issue.record("Phải đặt đổi ý tại chỗ")
            return
        }
        #expect(world.controller.send(.setLayerEndAction(.clip, action)) == .applied)
        world.clock.advance(by: 30)
        #expect(world.end(world.playbackID(pinned: .clip)) == .applied)
        #expect(world.state.clipMedia == world.clipB)
        // Media mới: đổi ý tại chỗ cũ đã mất; bước kế là hết danh sách.
        #expect(world.state.layerEndOverride[.clip] == nil)
        #expect(follow.step(liveMedia: world.state.clipMedia, playlist: list) { _ in true } == .stop)
    }
}
