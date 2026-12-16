import Foundation
import Testing

@testable import CoreModel

/// T1.24: tua video ghim ở lớp Nền, Clip, Lớp phủ.
@MainActor @Suite("ShowController: tua video trên lớp")
struct LayerSeekTests {
    static let photo: MediaID = "222222222222"

    @MainActor struct World {
        let library = SampleLibrary()
        let sink = RecordingSink()
        let log = InMemoryServiceLog()
        let clock = FakeClock()
        let controller: ShowController

        init() {
            library.provider.mediaURLs[LayerSeekTests.photo] = URL(fileURLWithPath: "/tmp/222222222222.jpg")
            controller = ShowController(
                provider: library.provider, sink: sink, resolver: SceneResolver(), log: log, clock: clock)
        }

        var state: ShowState { controller.state }
        var video: MediaID { library.media }

        /// Video ghim ở `layer` trong cảnh đầu ra chính vừa xuất.
        func videoRef(_ layer: LayerKind) -> VideoRef? {
            guard let program = sink.outputs.last?.program else {
                return nil
            }
            for renderLayer in program.layers where renderLayer.kind == layer {
                for case .video(let video, _, _) in renderLayer.items {
                    return video
                }
            }
            return nil
        }

        func playbackID(_ layer: LayerKind) -> UUID? {
            guard case .media(let id, let since)? = state.layers[layer] else {
                return nil
            }
            return SceneResolver.pinnedPlaybackID(id, since: since, layer: layer)
        }
    }

    @Test("Tua khi đang chạy: vị trí nhảy tới đích rồi chạy tiếp; lần phát giữ nguyên; cảnh mang lần tua")
    func seekWhileRunning() throws {
        let world = World()
        #expect(world.controller.send(.setLayerMedia(.clip, world.video)) == .applied)
        let pinned = world.state.layers[.clip]
        let before = try #require(world.videoRef(.clip))
        #expect(before.seek == nil)
        world.clock.advance(by: 5)
        #expect(world.controller.send(.seekLayerMedia(.clip, to: 60)) == .applied)
        #expect(world.state.layers[.clip] == pinned)
        #expect(world.state.pinnedPosition(.clip, at: world.clock.now) == 60)
        #expect(!world.state.isLayerMediaPaused(.clip))
        let after = try #require(world.videoRef(.clip))
        #expect(after.playbackID == before.playbackID)
        let seek = try #require(after.seek)
        #expect(seek.id == world.state.transport(of: .clip)?.seekID)
        #expect(seek.offset == 60)
        #expect(after.pausedAt == nil)
        world.clock.advance(by: 3)
        #expect(world.state.pinnedPosition(.clip, at: world.clock.now) == 63)
        #expect(seek.position(at: world.clock.now, paused: false) == 63)

        let event = try #require(world.log.events.last { $0.type == .layerSeek })
        #expect(event.layer == .clip && event.mediaID == world.video)
        #expect(event.position == 60 && event.fromPosition == 5)
    }

    @Test("Mỗi lần tua một mã mới; tạm dừng, phát tiếp giữ mã")
    func seekIDChangesOnlyOnSeek() throws {
        let world = World()
        world.controller.send(.setLayerMedia(.background, world.video))
        world.controller.send(.seekLayerMedia(.background, to: 10))
        let first = try #require(world.state.transport(of: .background)?.seekID)
        world.clock.advance(by: 1)
        world.controller.send(.seekLayerMedia(.background, to: 10))
        let second = try #require(world.state.transport(of: .background)?.seekID)
        #expect(first != second)
        world.controller.send(.setLayerMediaPaused(.background, true))
        #expect(world.state.transport(of: .background)?.seekID == second)
        #expect(world.videoRef(.background)?.seek?.id == second)
        world.controller.send(.setLayerMediaPaused(.background, false))
        #expect(world.state.transport(of: .background)?.seekID == second)
    }

    @Test("Tua khi đang dừng: vẫn dừng, cảnh hiện khung ở điểm mới")
    func seekWhilePaused() throws {
        let world = World()
        world.controller.send(.setLayerMedia(.overlay, world.video))
        world.clock.advance(by: 4)
        world.controller.send(.setLayerMediaPaused(.overlay, true))
        #expect(world.controller.send(.seekLayerMedia(.overlay, to: 90)) == .applied)
        #expect(world.state.isLayerMediaPaused(.overlay))
        world.clock.advance(by: 20)
        #expect(world.state.pinnedPosition(.overlay, at: world.clock.now) == 90)
        let video = try #require(world.videoRef(.overlay))
        #expect(video.pausedAt == 90)
        #expect(video.seek?.offset == 90)
        #expect(world.controller.send(.setLayerMediaPaused(.overlay, false)) == .applied)
        world.clock.advance(by: 2)
        #expect(world.state.pinnedPosition(.overlay, at: world.clock.now) == 92)
    }

    @Test("Clip đã hết: tua vào thì sống lại ở trạng thái dừng tại điểm tua")
    func seekEndedPlaybackRevivesPaused() throws {
        let world = World()
        world.controller.send(.setLayerMedia(.clip, world.video))
        world.controller.send(.setLayerEndAction(.clip, .hold))
        let playbackID = try #require(world.playbackID(.clip))
        world.controller.send(.mediaDidEnd(playbackID: playbackID))
        try #require(world.state.endedPlaybacks.contains(playbackID))
        #expect(world.controller.send(.seekLayerMedia(.clip, to: 30)) == .applied)
        #expect(!world.state.endedPlaybacks.contains(playbackID))
        #expect(world.state.isLayerMediaPaused(.clip))
        #expect(world.state.pinnedPosition(.clip, at: world.clock.now) == 30)
        #expect(world.videoRef(.clip)?.pausedAt == 30)
        #expect(world.videoRef(.clip)?.playbackID == playbackID)
    }

    @Test("Lớp sai, lớp trống, ảnh, đích không hữu hạn: bỏ qua; đích âm thành 0")
    func rejectsBadTargets() {
        let world = World()
        #expect(world.controller.send(.seekLayerMedia(.slide, to: 3)) == .ignored(.notLiveable))
        #expect(world.controller.send(.seekLayerMedia(.clip, to: 3)) == .ignored(.nothingLive))
        world.controller.send(.setLayerMedia(.overlay, Self.photo))
        #expect(world.controller.send(.seekLayerMedia(.overlay, to: 3)) == .ignored(.nothingLive))
        world.controller.send(.setLayerMedia(.clip, world.video))
        for bad in [Double.nan, .infinity, -.infinity] {
            #expect(world.controller.send(.seekLayerMedia(.clip, to: bad)) == .ignored(.notLiveable))
        }
        #expect(world.state.layerTransport.isEmpty)
        #expect(world.log.events.filter { $0.type == .layerSeek }.isEmpty)
        world.clock.advance(by: 8)
        #expect(world.controller.send(.seekLayerMedia(.clip, to: -12)) == .applied)
        #expect(world.state.pinnedPosition(.clip, at: world.clock.now) == 0)
    }

    @Test("Phát lại, F1, đổi media sau khi tua: mốc tua bị xoá, cảnh không còn lần tua")
    func seekClearsWithPlayback() {
        let world = World()
        world.controller.send(.setLayerMedia(.clip, world.video))
        world.controller.send(.seekLayerMedia(.clip, to: 40))
        #expect(world.controller.send(.restartLayerMedia(.clip)) == .applied)
        #expect(world.state.layerTransport.isEmpty)
        #expect(world.videoRef(.clip)?.seek == nil)

        world.controller.send(.seekLayerMedia(.clip, to: 40))
        world.controller.send(.clearAll)
        #expect(world.state.layerTransport.isEmpty)
    }

    @Test("Tập dượt: tua được, không đổi trạng thái chạy hay dừng")
    func rehearsalAllowsSeek() {
        let world = World()
        world.controller.send(.setLayerMedia(.clip, world.video))
        world.controller.send(.setRehearsal(true))
        #expect(world.controller.send(.seekLayerMedia(.clip, to: 15)) == .applied)
        #expect(!world.state.isLayerMediaPaused(.clip))
    }

    @Test("VideoSeek: số hỏng coi là 0, thời gian lùi không trừ")
    func videoSeekPosition() {
        let at = Date(timeIntervalSince1970: 100)
        for offset in [Double.nan, .infinity, -3] {
            let seek = VideoSeek(id: UUID(), offset: offset, at: at)
            #expect(seek.position(at: at.addingTimeInterval(2), paused: false) == 2)
        }
        let seek = VideoSeek(id: UUID(), offset: 10, at: at)
        #expect(seek.position(at: at.addingTimeInterval(-5), paused: false) == 10)
        #expect(seek.position(at: at.addingTimeInterval(5), paused: true) == 10)
    }

    @Test("JSON: VideoRef, LayerTransport cũ thiếu khoá mới vẫn đọc được; có khoá thì đọc lại đúng")
    func codingCompat() throws {
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        let id = UUID()
        let old = VideoRef(
            media: MediaRef(id: "333333333333"), loop: false, muted: false, playbackID: id,
            startedAt: Date(timeIntervalSince1970: 0))
        let oldData = try encoder.encode(old)
        #expect(!String(decoding: oldData, as: UTF8.self).contains("seek"))
        #expect(try decoder.decode(VideoRef.self, from: oldData) == old)
        var seeked = old
        seeked.seek = VideoSeek(id: UUID(), offset: 12.5, at: Date(timeIntervalSince1970: 3))
        #expect(try decoder.decode(VideoRef.self, from: try encoder.encode(seeked)) == seeked)

        let transportJSON = Data(#"{"playbackID":"\#(id.uuidString)","startedAt":0,"offset":3,"isPaused":true}"#.utf8)
        let transport = try decoder.decode(LayerTransport.self, from: transportJSON)
        #expect(transport.seekID == nil && transport.offset == 3)
    }
}
