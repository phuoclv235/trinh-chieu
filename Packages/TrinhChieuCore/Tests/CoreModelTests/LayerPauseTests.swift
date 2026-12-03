import Foundation
import Testing

@testable import CoreModel

/// T1.22: tạm dừng, phát tiếp video ghim ở lớp Nền, Clip, Lớp phủ.
@MainActor @Suite("ShowController: tạm dừng video trên lớp")
struct LayerPauseTests {
    static let photo: MediaID = "111111111111"

    @MainActor struct World {
        let library = SampleLibrary()
        let sink = RecordingSink()
        let log = InMemoryServiceLog()
        let clock = FakeClock()
        let controller: ShowController

        init() {
            library.provider.mediaURLs[LayerPauseTests.photo] = URL(fileURLWithPath: "/tmp/111111111111.jpg")
            controller = ShowController(
                provider: library.provider, sink: sink, resolver: SceneResolver(), log: log, clock: clock)
        }

        var state: ShowState { controller.state }
        var video: MediaID { library.media }

        /// `pausedAt` của video ghim trong cảnh đầu ra chính vừa xuất.
        func pausedAt(_ layer: LayerKind) -> Double?? {
            guard let program = sink.outputs.last?.program else {
                return nil
            }
            for renderLayer in program.layers where renderLayer.kind == layer {
                for case .video(let video, _, _) in renderLayer.items {
                    return .some(video.pausedAt)
                }
            }
            return nil
        }
    }

    @Test("Dừng rồi phát tiếp: vị trí đứng yên khi dừng, cộng tiếp khi chạy; lần phát giữ nguyên; cảnh có pausedAt")
    func pauseAndResume() throws {
        let world = World()
        #expect(world.controller.send(.setLayerMedia(.clip, world.video)) == .applied)
        let pinned = world.state.layers[.clip]
        world.clock.advance(by: 4)
        #expect(world.controller.send(.setLayerMediaPaused(.clip, true)) == .applied)
        #expect(world.state.isLayerMediaPaused(.clip))
        #expect(world.state.layers[.clip] == pinned)
        #expect(world.pausedAt(.clip) == .some(4))
        world.clock.advance(by: 10)
        #expect(world.state.pinnedPosition(.clip, at: world.clock.now) == 4)
        #expect(world.controller.send(.setLayerMediaPaused(.clip, false)) == .applied)
        #expect(world.pausedAt(.clip) == .some(nil))
        world.clock.advance(by: 3)
        #expect(world.state.pinnedPosition(.clip, at: world.clock.now) == 7)
        #expect(world.state.layers[.clip] == pinned)
        let events = world.log.events.filter { $0.type == .layerPause }
        #expect(events.map(\.enabled) == [true, false])
        #expect(events.map(\.position) == [4, 4])
        #expect(events.first?.mediaID == world.video && events.first?.layer == .clip)
    }

    @Test("Lớp sai, lớp trống, ảnh: bỏ qua; đã đúng trạng thái: applied không ghi nhật ký")
    func rejectsWrongTargets() {
        let world = World()
        #expect(world.controller.send(.setLayerMediaPaused(.slide, true)) == .ignored(.notLiveable))
        #expect(world.controller.send(.setLayerMediaPaused(.overlay, true)) == .ignored(.nothingLive))
        world.controller.send(.setLayerMedia(.overlay, Self.photo))
        #expect(world.controller.send(.setLayerMediaPaused(.overlay, true)) == .ignored(.nothingLive))
        world.controller.send(.setLayerMedia(.background, world.video))
        #expect(world.controller.send(.setLayerMediaPaused(.background, false)) == .applied)
        #expect(world.state.layerTransport.isEmpty)
        #expect(world.log.events.filter { $0.type == .layerPause }.isEmpty)
    }

    @Test("Tập dượt: dừng được, phát tiếp bị giữ lại")
    func rehearsalHoldsResume() {
        let world = World()
        world.controller.send(.setLayerMedia(.overlay, world.video))
        world.controller.send(.setRehearsal(true))
        #expect(world.controller.send(.setLayerMediaPaused(.overlay, true)) == .applied)
        #expect(world.controller.send(.setLayerMediaPaused(.overlay, false)) == .ignored(.rehearsal))
        #expect(world.state.isLayerMediaPaused(.overlay))
    }

    @Test("Phát lại, F1, đổi media: mốc dừng bị xoá; bấm lại media đang dừng: phát tiếp")
    func transportClearsWithPlayback() {
        let world = World()
        world.controller.send(.setLayerMedia(.clip, world.video))
        world.clock.advance(by: 2)
        world.controller.send(.setLayerMediaPaused(.clip, true))
        world.clock.advance(by: 2)
        #expect(world.controller.send(.setLayerMedia(.clip, world.video)) == .applied)
        #expect(!world.state.isLayerMediaPaused(.clip))
        #expect(world.state.pinnedPosition(.clip, at: world.clock.now) == 2)

        world.controller.send(.setLayerMediaPaused(.clip, true))
        world.clock.advance(by: 1)
        #expect(world.controller.send(.restartLayerMedia(.clip)) == .applied)
        #expect(world.state.layerTransport.isEmpty)
        #expect(world.state.pinnedPosition(.clip, at: world.clock.now) == 0)

        world.controller.send(.setLayerMediaPaused(.clip, true))
        #expect(world.controller.send(.clearAll) == .applied)
        #expect(world.state.layerTransport.isEmpty)

        world.controller.send(.setLayerMedia(.clip, world.video))
        world.controller.send(.setLayerMediaPaused(.clip, true))
        world.controller.send(.setLayerMedia(.clip, Self.photo))
        #expect(world.state.layerTransport.isEmpty)
    }

    @Test("Clip đã hết: không dừng được, mốc bị xoá")
    func endedPlaybackIgnored() throws {
        let world = World()
        world.controller.send(.setLayerMedia(.clip, world.video))
        world.controller.send(.setLayerMediaPaused(.clip, true))
        guard case .media(let id, let since)? = world.state.layers[.clip] else {
            Issue.record("lớp Clip không ghim media")
            return
        }
        let playbackID = SceneResolver.pinnedPlaybackID(id, since: since, layer: .clip)
        world.controller.send(.setLayerEndAction(.clip, .hold))
        world.controller.send(.mediaDidEnd(playbackID: playbackID))
        if world.state.endedPlaybacks.contains(playbackID) {
            #expect(world.state.layerTransport.isEmpty)
            #expect(world.controller.send(.setLayerMediaPaused(.clip, false)) == .ignored(.nothingLive))
        }
    }

    @Test("Vị trí hỏng (NaN, vô cực, âm) coi là 0")
    func damagedOffset() {
        let start = Date(timeIntervalSince1970: 0)
        for offset in [Double.nan, .infinity, -.infinity, -5] {
            let transport = LayerTransport(playbackID: UUID(), startedAt: start, offset: offset, isPaused: true)
            #expect(transport.position(at: start.addingTimeInterval(9)) == 0)
        }
    }

    @Test("JSON: VideoRef và ảnh chụp cũ thiếu trường mới vẫn đọc được; ảnh chụp giữ video đang dừng khi mở lại")
    func codingAndSnapshot() throws {
        let paused = VideoRef(
            media: MediaRef(id: "abcdef012345"), loop: true, muted: false, playbackID: fixedID(1),
            startedAt: Date(timeIntervalSince1970: 0), pausedAt: 3)
        let encoded = try JSONEncoder().encode(paused)
        #expect(try JSONDecoder().decode(VideoRef.self, from: encoded) == paused)
        var object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object["pausedAt"] = nil
        let older = try JSONSerialization.data(withJSONObject: object)
        #expect(try JSONDecoder().decode(VideoRef.self, from: older).pausedAt == nil)

        let world = World()
        world.controller.send(.setLayerMedia(.overlay, world.video))
        world.clock.advance(by: 6)
        world.controller.send(.setLayerMediaPaused(.overlay, true))
        let snapshot = ShowSnapshot(state: world.state, savedAt: world.clock.now, appBuild: "test")
        let data = try snapshot.encoded()
        let reread = try #require(ShowSnapshot.decode(data))
        #expect(reread.layerTransport[.overlay]?.offset == 6)
        let now = world.clock.now.addingTimeInterval(60)
        let (restored, _) = reread.restoredState(provider: world.library.provider, now: now)
        #expect(restored.isLayerMediaPaused(.overlay))
        #expect(restored.pinnedPosition(.overlay, at: now.addingTimeInterval(5)) == 6)

        var raw = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        raw["layerTransport"] = nil
        let withoutKey = try JSONSerialization.data(withJSONObject: raw)
        #expect(ShowSnapshot.decode(withoutKey)?.layerTransport.isEmpty == true)
    }
}
