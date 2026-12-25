import Foundation
import Testing

@testable import CoreModel

/// N3b: Mốc trên video (ĐC10).
@Suite("Mốc trên video: lịch thuần và mã hoá")
struct MediaCueScheduleTests {
    static func cue(_ anchor: MediaCue.Anchor, everyLoop: Bool = false, enabled: Bool = true) -> MediaCue {
        MediaCue(anchor: anchor, label: "m", effect: .nextSlide, enabled: enabled, everyLoop: everyLoop)
    }

    @Test("Đúng ranh giới chạy một lần; bước lớn nhảy qua hai mốc chạy cả hai theo thứ tự; lùi không có mốc")
    func dueBoundaries() {
        let a = Self.cue(.fromStart(5))
        let b = Self.cue(.fromStart(7))
        let resolved = MediaCueSchedule.resolved([b, a], duration: 60)
        #expect(resolved.map(\.time) == [5, 7])
        #expect(MediaCueSchedule.due(resolved, from: 4, to: 5, loopLength: nil).map(\.cue) == [a])
        #expect(MediaCueSchedule.due(resolved, from: 5, to: 6, loopLength: nil).isEmpty)
        #expect(MediaCueSchedule.due(resolved, from: 0, to: 30, loopLength: nil).map(\.cue) == [a, b])
        #expect(MediaCueSchedule.due(resolved, from: 30, to: 0, loopLength: nil).isEmpty)
    }

    @Test("Tính từ cuối cần thời lượng; mốc âm, vượt thời lượng, tắt thì bỏ")
    func resolution() {
        let end = Self.cue(.fromEnd(10))
        #expect(MediaCueSchedule.resolved([end], duration: nil).isEmpty)
        #expect(MediaCueSchedule.resolved([end], duration: 60).map(\.time) == [50])
        #expect(MediaCueSchedule.resolved([Self.cue(.fromEnd(70))], duration: 60).isEmpty)
        #expect(MediaCueSchedule.resolved([Self.cue(.fromStart(-1))], duration: 60).isEmpty)
        #expect(MediaCueSchedule.resolved([Self.cue(.fromStart(61))], duration: 60).isEmpty)
        #expect(MediaCueSchedule.resolved([Self.cue(.fromStart(5), enabled: false)], duration: 60).isEmpty)
        #expect(MediaCueSchedule.resolved([Self.cue(.fromStart(.nan))], duration: 60).isEmpty)
    }

    @Test("Clip lặp: mốc mọi vòng chạy ở từng vòng, mốc thường chỉ vòng đầu")
    func loops() {
        let every = Self.cue(.fromStart(2), everyLoop: true)
        let once = Self.cue(.fromStart(3))
        let resolved = MediaCueSchedule.resolved([every, once], duration: 10)
        #expect(
            MediaCueSchedule.due(resolved, from: 0, to: 35, loopLength: 10).map(\.cue) == [
                every, once, every, every, every,
            ])
        #expect(MediaCueSchedule.due(resolved, from: 12.5, to: 22.5, loopLength: 10).map(\.cue) == [every])
        #expect(MediaCueSchedule.due(resolved, from: 12.5, to: 22.5, loopLength: nil).isEmpty)
    }

    @Test("Mã hoá: khứ hồi; tệp media cũ không có cues; mốc lạ bị bỏ riêng; quá 32 mốc thì cắt")
    func coding() throws {
        let cues = [
            MediaCue(anchor: .fromEnd(30), label: "Còn 30 giây", effect: .stageMessage("Ban hát chuẩn bị", hold: 10)),
            MediaCue(anchor: .fromStart(4), effect: .runMacro(UUID()), everyLoop: true),
            MediaCue(anchor: .fromStart(9), effect: .nextItem, enabled: false),
        ]
        let info = MediaAssetInfo(
            id: "abcdef012345", kind: .video, originalName: "clip.mp4", fileExtension: "mp4", duration: 60,
            importedAt: Date(timeIntervalSince1970: 0), cues: cues)
        let data = try DocumentCoding.encode(info)
        #expect(try DocumentCoding.decode(MediaAssetInfo.self, from: data).cues == cues)

        let plain = MediaAssetInfo(
            id: "abcdef012345", kind: .video, originalName: "clip.mp4", fileExtension: "mp4",
            importedAt: Date(timeIntervalSince1970: 0), cues: [])
        #expect(plain.cues == nil)
        #expect(!String(decoding: try DocumentCoding.encode(plain), as: UTF8.self).contains("cues"))

        var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        var list = object["cues"] as? [Any] ?? []
        list.insert(["at": 3, "effect": ["type": "phatNhac"]], at: 1)
        list.insert("rác", at: 0)
        object["cues"] = list
        let mixed = try JSONSerialization.data(withJSONObject: object)
        let decoded = try DocumentCoding.decode(MediaAssetInfo.self, from: mixed)
        #expect(decoded.cues == cues)

        let many = (0..<40).map { MediaCue(anchor: .fromStart(Double($0)), effect: .nextSlide) }
        #expect(
            MediaAssetInfo(
                id: "abcdef012345", kind: .video, originalName: "x", fileExtension: "mp4",
                importedAt: Date(timeIntervalSince1970: 0), cues: many
            ).cues?.count == 32)
        #expect(
            MediaCue(anchor: .fromStart(0), effect: .stageMessage(String(repeating: "a", count: 300), hold: 999))
                .effect == .stageMessage(String(repeating: "a", count: 200), hold: 120))
    }
}

/// N3b: mốc chạy trong `ShowController`.
@MainActor @Suite("Mốc trên video: chạy khi chiếu")
struct MediaCueRunTests {
    @MainActor struct World {
        let library = SampleLibrary()
        let sink = RecordingSink()
        let clock = FakeClock()
        static let macroID = UUID(uuidString: "00000000-0000-0000-0000-00000000C0DE") ?? UUID()
        var macroID: UUID { Self.macroID }
        var controller: ShowController

        init(cues: [MediaCue], duration: Double = 60, hasAudio: Bool = true, state: ShowState = ShowState()) {
            library.provider.mediaInfos[library.media] = MediaAssetInfo(
                id: library.media, kind: .video, originalName: "clip.mp4", fileExtension: "mp4", duration: duration,
                importedAt: Date(timeIntervalSince1970: 0), hasAudio: hasAudio, cues: cues)
            library.provider.macros[Self.macroID] = Macro(
                id: Self.macroID, name: "Đổi lời nhắn", steps: [.setStageMessage("Từ thao tác nhanh")])
            controller = ShowController(
                provider: library.provider, sink: sink, resolver: SceneResolver(), log: InMemoryServiceLog(),
                clock: clock, state: state)
        }

        /// Chạy `seconds` giây, mỗi giây một nhịp.
        func run(_ seconds: Int) {
            for _ in 0..<seconds {
                clock.advance(by: 1)
                controller.tick()
            }
        }

        var message: String? { controller.state.stageMessage }
    }

    static func message(at seconds: Double, _ text: String = "Ban hát chuẩn bị", hold: Double = 10) -> MediaCue {
        MediaCue(anchor: .fromStart(seconds), effect: .stageMessage(text, hold: hold))
    }

    @Test("Tới mốc: lời nhắn lên màn hình nhắc, tự xoá sau hold giây; mốc ở giây 0 vẫn chạy")
    func messageAndExpiry() {
        let world = World(cues: [Self.message(at: 0, "Bắt đầu", hold: 3), Self.message(at: 5)])
        world.controller.send(.setLayerMedia(.clip, world.library.media))
        world.run(1)
        #expect(world.message == "Bắt đầu")
        world.run(3)
        #expect(world.message == nil)
        world.run(1)
        #expect(world.message == "Ban hát chuẩn bị")
        world.run(9)
        #expect(world.message == "Ban hát chuẩn bị")
        world.run(1)
        #expect(world.message == nil)
    }

    @Test("Người trực gõ lời nhắn khác trước khi hết hạn: không bị xoá")
    func keepsOperatorMessage() {
        let world = World(cues: [Self.message(at: 2, hold: 3)])
        world.controller.send(.setLayerMedia(.clip, world.library.media))
        world.run(2)
        #expect(world.message == "Ban hát chuẩn bị")
        world.controller.send(.setStageMessage("Mục sư lên bục"))
        world.run(10)
        #expect(world.message == "Mục sư lên bục")
    }

    @Test("Tua nhảy qua mốc không chạy; tua lùi về trước mốc rồi phát thì chạy")
    func seeking() {
        let world = World(cues: [Self.message(at: 20)])
        world.controller.send(.setLayerMedia(.clip, world.library.media))
        world.run(2)
        world.controller.send(.seekLayerMedia(.clip, to: 30))
        world.run(3)
        #expect(world.message == nil)
        world.controller.send(.seekLayerMedia(.clip, to: 15))
        world.run(4)
        #expect(world.message == nil)
        world.run(2)
        #expect(world.message == "Ban hát chuẩn bị")
    }

    @Test("Tạm dừng không chạy mốc; Đóng băng và tắt Chạy hành động thì bỏ qua")
    func pauseFreezeAndSwitch() {
        let paused = World(cues: [Self.message(at: 3)])
        paused.controller.send(.setLayerMedia(.clip, paused.library.media))
        paused.run(2)
        paused.controller.send(.setLayerMediaPaused(.clip, true))
        paused.run(5)
        #expect(paused.message == nil)
        paused.controller.send(.setLayerMediaPaused(.clip, false))
        paused.run(2)
        #expect(paused.message == "Ban hát chuẩn bị")

        let frozen = World(cues: [Self.message(at: 3)])
        frozen.controller.send(.setLayerMedia(.clip, frozen.library.media))
        frozen.controller.send(.setFreeze(true))
        frozen.run(5)
        #expect(frozen.message == nil)

        let off = World(cues: [Self.message(at: 3)])
        var settings = off.controller.state.settings
        settings.runSlideActions = false
        off.controller.updateSettings(settings)
        off.controller.send(.setLayerMedia(.clip, off.library.media))
        off.run(5)
        #expect(off.message == nil)
    }

    @Test("Tính lùi từ cuối, Thao tác nhanh, Thao tác nhanh đã xoá ghi vào hành động lỗi")
    func fromEndAndMacro() {
        let missing = UUID()
        let world = World(cues: [
            MediaCue(anchor: .fromEnd(55), effect: .runMacro(World.macroID)),
            MediaCue(anchor: .fromStart(8), effect: .runMacro(missing)),
        ])
        world.controller.send(.setLayerMedia(.clip, world.library.media))
        world.run(5)
        #expect(world.message == "Từ thao tác nhanh")
        world.run(3)
        #expect(world.controller.state.failedActions == [.runMacro(missing)])
    }

    @Test("Mốc Sang mục kế: mục chiếu được sau mục đang chiếu lên màn; mục cuối thì không làm gì")
    func nextItem() {
        let world = World(cues: [MediaCue(anchor: .fromStart(3), effect: .nextItem)])
        world.controller.send(.goLive(world.library.planItem(202), slideIndex: 0))
        world.controller.send(.setLayerMedia(.clip, world.library.media))
        world.run(4)
        #expect(world.controller.state.live?.source == world.library.planItem(205))
    }

    @Test("L10: mục kế tắt hết trang thì Sang mục kế bỏ qua mục đó, không đưa trang đã tắt lên LED")
    func nextItemSkipsDisabled() {
        let world = World(cues: [MediaCue(anchor: .fromStart(3), effect: .nextItem)])
        var short = world.library.short
        short.groups[0].slides[0].enabled = false
        world.library.provider.presentations[short.id] = short
        world.controller.send(.goLive(world.library.planItem(202), slideIndex: 0))
        world.controller.send(.setLayerMedia(.clip, world.library.media))
        world.run(4)
        #expect(world.controller.state.live?.source == world.library.planItem(206))
    }

    @Test("Khôi phục giữa clip: mốc đã qua không chạy lại, mốc sau vẫn chạy")
    func restoreMidClip() {
        let clock = FakeClock()
        var state = ShowState()
        let media: MediaID = "abcdef012345"
        state.layers[.clip] = .media(media, startedAt: clock.now.addingTimeInterval(-30))
        let world = World(cues: [Self.message(at: 10, "Cũ"), Self.message(at: 40, "Mới")], state: state)
        world.clock.now = clock.now
        world.run(5)
        #expect(world.message == nil)
        world.run(6)
        #expect(world.message == "Mới")
    }

    @Test("Clip lặp: mốc mọi vòng chạy lại mỗi vòng")
    func everyLoop() {
        let world = World(
            cues: [MediaCue(anchor: .fromStart(2), effect: .stageMessage("Vòng", hold: 3), everyLoop: true)],
            duration: 10, hasAudio: false)
        world.controller.send(.setLayerMedia(.background, world.library.media))
        world.run(3)
        #expect(world.message == "Vòng")
        world.run(4)
        #expect(world.message == nil)
        world.run(5)
        #expect(world.message == "Vòng")
    }
}
