import Foundation
import Testing

@testable import CoreModel

/// Thư viện cho test Khi phát hết (T1.19): thư viện mẫu với video A (`library.media`), thêm video B, một ảnh, một tệp
/// nhạc, và một bộ "Thông báo" có trang do test đặt. Bộ dựng cảnh thật, để `playbackID` đúng như bộ phát nhận.
@MainActor struct EndWorld {
    let library = SampleLibrary()
    let sink = RecordingSink()
    let log = InMemoryServiceLog()
    let clock = FakeClock()
    let controller: ShowController
    let clipB: MediaID = "b1b2b3b4b5b6"
    let image: MediaID = "0123456789ab"
    let audio: MediaID = "fedcba987654"
    let missing: MediaID = "999999999999"
    let boardID = fixedID(740)

    var clipA: MediaID { library.media }

    init(slides: [Slide] = [], endActions: [MediaID: EndAction] = [:]) {
        let provider = library.provider
        provider.mediaURLs[clipB] = URL(fileURLWithPath: "/tmp/b1b2b3b4b5b6.mp4")
        provider.mediaURLs[image] = URL(fileURLWithPath: "/tmp/0123456789ab.png")
        provider.mediaURLs[audio] = URL(fileURLWithPath: "/tmp/fedcba987654.mp3")
        let imported = Date(timeIntervalSince1970: 1_700_000_000)
        for (id, action) in endActions {
            provider.mediaInfos[id] = MediaAssetInfo(
                id: id, kind: .video, originalName: id.rawValue, fileExtension: "mp4", duration: 30,
                importedAt: imported, endAction: action, hasAudio: true)
        }
        if !slides.isEmpty {
            let group = SlideGroup(
                id: fixedID(741), label: GroupLabel(kind: .custom, custom: "Thông báo"), slides: slides)
            let board = Presentation(
                id: boardID, kind: .generic, title: "Thông báo", createdAt: imported, modifiedAt: imported,
                groups: [group])
            provider.presentations[board.id] = board
        }
        controller = ShowController(
            provider: provider, sink: sink, resolver: SceneResolver(), log: log, clock: clock)
    }

    var state: ShowState { controller.state }
    var source: LiveSource { .presentation(id: boardID, arrangementID: nil) }

    @discardableResult
    func show(_ index: Int) -> CommandResult {
        controller.send(.goLive(source, slideIndex: index))
    }

    func wait(_ seconds: TimeInterval) {
        clock.advance(by: seconds)
        controller.tick()
    }

    /// Video đang trên màn, theo cảnh vừa giao cho đầu ra.
    var playbacks: [LivePlayback] {
        let scenes = [controller.lastProgramPublished].compactMap { $0 }
        return SceneResolver.livePlaybacks(state: state, provider: library.provider, scenes: scenes)
    }

    func playbackID(pinned layer: LayerKind) -> UUID? {
        playbacks.first { $0.place == .pinned(layer) }?.playbackID
    }

    var pageBackgroundID: UUID? {
        playbacks.first { playback in
            if case .pageBackground = playback.place {
                return true
            }
            return false
        }?.playbackID
    }

    /// Các video trong cảnh đầu ra chính vừa giao, theo lớp.
    func videos(in kind: LayerKind) -> [VideoRef] {
        guard let scene = sink.outputs.last?.program else {
            return []
        }
        var result: [VideoRef] = []
        for layer in scene.layers where layer.kind == kind {
            for case .video(let video, _, _) in layer.items {
                result.append(video)
            }
        }
        return result
    }

    @discardableResult
    func end(_ id: UUID?, failed: Bool = false) -> CommandResult {
        controller.send(.mediaDidEnd(playbackID: id ?? UUID(), failed: failed))
    }
}

/// Trang có video nền không lặp, tự sang trang khi video hết (trần 60 giây), rồi một trang chữ trơn.
func pageVideoSlides(media: MediaID) -> [Slide] {
    [
        Slide(
            id: fixedID(751), background: .media(media, loop: false),
            actions: [.autoAdvance(after: 60, then: .next, onMediaEnd: true)]),
        Slide(id: fixedID(752)),
    ]
}

@MainActor @Suite("T1.19: Khi phát hết ở lớp ghim")
struct PinnedEndActionTests {
    @Test("Chưa đặt gì: clip ghim vẫn lặp như trước; tín hiệu hết của clip lặp bị bỏ qua")
    func defaultStillLoops() {
        let world = EndWorld()
        world.controller.send(.setLayerMedia(.background, world.clipA))
        #expect(world.videos(in: .background).map(\.loop) == [true])
        let id = world.playbackID(pinned: .background)
        #expect(id == SceneResolver.pinnedPlaybackID(world.clipA, since: world.clock.now, layer: .background))
        #expect(world.videos(in: .background).first?.playbackID == id)
        #expect(world.end(id) == .ignored(.nothingLive))
        #expect(world.state.endedPlaybacks.isEmpty)
    }

    @Test("Dừng ở khung cuối: lớp giữ nguyên, ghi đã hết, đúng một lần xuất cảnh; báo lần hai hay tín hiệu cũ bị bỏ")
    func holdKeepsLastFrame() {
        let world = EndWorld(endActions: [world0A: .hold])
        let pinnedAt = world.clock.now
        world.controller.send(.setLayerMedia(.background, world.clipA))
        #expect(world.videos(in: .background).map(\.loop) == [false])
        let id = world.playbackID(pinned: .background)
        let outputs = world.sink.outputs.count
        #expect(world.end(id) == .applied)
        #expect(world.sink.outputs.count == outputs + 1)
        #expect(world.state.layers[.background] == .media(world.clipA, startedAt: pinnedAt))
        #expect(world.state.endedPlaybacks == Set([id].compactMap { $0 }))
        #expect(world.end(id) == .ignored(.nothingLive))
        #expect(world.end(UUID(hashing: "cu")) == .ignored(.nothingLive))
        #expect(world.sink.outputs.count == outputs + 1)
        let event = world.log.events.last
        #expect(event?.type == .mediaEnd && event?.endAction == .hold && event?.layer == .background)
        #expect(event?.mediaID == world.clipA && event?.failed == nil)
    }

    @Test("Trả lớp: lớp phủ trống, nền về theo trang, mờ dần theo thiết lập")
    func clearReleasesLayer() {
        let world = EndWorld(endActions: [world0A: .clear, world0B: .clear])
        world.controller.send(.goLive(world.library.songSource, slideIndex: 0))
        let pageBackground = world.state.layers[.background]
        world.controller.send(.setLayerMedia(.overlay, world.clipB))
        world.controller.send(.setLayerMedia(.background, world.clipA))
        #expect(world.end(world.playbackID(pinned: .overlay)) == .applied)
        #expect(world.state.layers[.overlay] == nil)
        #expect(world.state.lastClear?.layer == .overlay)
        let fade = TransitionSpec(kind: .dissolve, duration: ShowSettings.defaultClearFade)
        #expect(world.sink.outputs.last?.program.transition == fade)
        #expect(world.end(world.playbackID(pinned: .background)) == .applied)
        #expect(world.state.layers[.background] == pageBackground)
        #expect(world.state.backgroundUnderInput == nil)
    }

    @Test("Phát tiếp: sau 1 giây thì đích lên cùng lớp; chuỗi A, B, A; mỗi tín hiệu một bước")
    func cueChain() {
        let world = EndWorld(endActions: [world0A: .cue(world0B), world0B: .cue(world0A)])
        world.controller.send(.setLayerMedia(.background, world.clipA))
        world.clock.advance(by: 5)
        #expect(world.end(world.playbackID(pinned: .background)) == .applied)
        #expect(world.state.layers[.background] == .media(world.clipB, startedAt: world.clock.now))
        #expect(world.state.endedPlaybacks.isEmpty)
        world.clock.advance(by: 5)
        #expect(world.end(world.playbackID(pinned: .background)) == .applied)
        #expect(world.state.layers[.background] == .media(world.clipA, startedAt: world.clock.now))
        #expect(world.state.failedEndCue.isEmpty)
    }

    @Test("Phát tiếp quá nhanh (dưới 1 giây): giữ khung cuối, có cảnh báo; bấm lại thì cảnh báo mất")
    func cueTooFast() {
        let world = EndWorld(endActions: [world0A: .cue(world0B)])
        world.controller.send(.setLayerMedia(.overlay, world.clipA))
        world.clock.advance(by: 0.5)
        #expect(world.end(world.playbackID(pinned: .overlay)) == .applied)
        #expect(world.state.overlayMedia == world.clipA)
        #expect(world.state.failedEndCue == [.overlay: world.clipB])
        #expect(world.log.events.last?.endAction == .hold)
        world.clock.advance(by: 2)
        world.controller.send(.setLayerMedia(.overlay, world.clipA))
        #expect(world.state.failedEndCue.isEmpty)
        #expect(world.state.endedPlaybacks.isEmpty)
    }

    @Test("Phát tiếp tới media đã mất hoặc tệp âm thanh: giữ khung cuối, có cảnh báo; tới ảnh: ảnh lên lớp")
    func cueTargets() {
        let targets: [(MediaID, Bool)] = [("999999999999", false), ("fedcba987654", false), ("0123456789ab", true)]
        for (target, ok) in targets {
            let world = EndWorld(endActions: [world0A: .cue(target)])
            world.controller.send(.setLayerMedia(.background, world.clipA))
            world.clock.advance(by: 3)
            #expect(world.end(world.playbackID(pinned: .background)) == .applied)
            if ok {
                #expect(world.state.layers[.background] == .media(target, startedAt: world.clock.now))
            } else {
                #expect(world.state.backgroundOverride == world.clipA)
                #expect(world.state.failedEndCue == [.background: target])
                #expect(world.state.endedPlaybacks.count == 1)
            }
        }
    }

    @Test("Hỏng hẳn: lớp không đổi, không phát tiếp hay trả lớp; ghi nhật ký có cờ hỏng")
    func failedDoesNothing() {
        let world = EndWorld(endActions: [world0A: .cue(world0B)])
        let pinnedAt = world.clock.now
        world.controller.send(.setLayerMedia(.background, world.clipA))
        world.clock.advance(by: 10)
        #expect(world.end(world.playbackID(pinned: .background), failed: true) == .applied)
        #expect(world.state.layers[.background] == .media(world.clipA, startedAt: pinnedAt))
        #expect(world.state.failedEndCue.isEmpty)
        #expect(world.log.events.last?.failed == true)
        #expect(world.log.events.last?.endAction == nil)
    }

    @Test("Bấm lại clip đã hết thì phát lại (lần phát mới); clip còn chạy thì giữ")
    func repressReplays() {
        let world = EndWorld(endActions: [world0A: .hold])
        let pinnedAt = world.clock.now
        world.controller.send(.setLayerMedia(.background, world.clipA))
        world.clock.advance(by: 3)
        world.controller.send(.setLayerMedia(.background, world.clipA))
        #expect(world.state.layers[.background] == .media(world.clipA, startedAt: pinnedAt))
        let first = world.playbackID(pinned: .background)
        world.end(first)
        world.clock.advance(by: 3)
        #expect(world.controller.send(.setLayerMedia(.background, world.clipA)) == .applied)
        #expect(world.state.layers[.background] == .media(world.clipA, startedAt: world.clock.now))
        #expect(world.playbackID(pinned: .background) != first)
        #expect(world.state.endedPlaybacks.isEmpty)
    }

    @Test("Đổi ý tại chỗ: Lặp sang Dừng giữ lần phát; mất khi lớp đổi nội dung; lớp trống hay lớp chữ bị bỏ qua")
    func layerOverride() {
        let world = EndWorld()
        world.controller.send(.setLayerMedia(.background, world.clipA))
        let layer = world.state.layers[.background]
        let id = world.playbackID(pinned: .background)
        #expect(world.controller.send(.setLayerEndAction(.background, .hold)) == .applied)
        #expect(world.state.layers[.background] == layer)
        #expect(world.videos(in: .background).map(\.loop) == [false])
        #expect(world.videos(in: .background).first?.playbackID == id)
        #expect(world.controller.send(.setLayerEndAction(.background, .hold)) == .ignored(.nothingLive))
        #expect(world.end(id) == .applied)
        #expect(world.state.endedPlaybacks.count == 1)
        world.controller.send(.setLayerMedia(.background, world.clipB))
        #expect(world.state.layerEndOverride.isEmpty)
        #expect(world.controller.send(.setLayerEndAction(.overlay, .loop)) == .ignored(.nothingLive))
        #expect(world.controller.send(.setLayerEndAction(.slide, .loop)) == .ignored(.notLiveable))
        world.controller.send(.setLayerMedia(.overlay, world.image))
        #expect(world.controller.send(.setLayerEndAction(.overlay, .hold)) == .ignored(.nothingLive))
        // Phát tiếp về chính nó là Lặp.
        #expect(world.controller.send(.setLayerEndAction(.background, .cue(world.clipB))) == .applied)
        #expect(world.state.layerEndOverride[.background] == .loop)
    }

    @Test("Sổ trạng thái: clip đã hết không phát lại khi mở lại; đổi ý tại chỗ được giữ")
    func snapshotRestore() throws {
        let world = EndWorld(endActions: [world0B: .hold])
        world.controller.send(.goLive(world.library.songSource, slideIndex: 0))
        let pageBackground = world.state.layers[.background]
        world.controller.send(.setLayerMedia(.overlay, world.clipB))
        world.controller.send(.setLayerMedia(.background, world.clipA))
        world.controller.send(.setLayerEndAction(.background, .hold))
        world.end(world.playbackID(pinned: .overlay))
        let snapshot = ShowSnapshot(state: world.state, savedAt: world.clock.now, appBuild: "test")
        #expect(snapshot.endedLayers == [.overlay])
        let decoded = try #require(ShowSnapshot.decode(try snapshot.encoded()))
        #expect(decoded == snapshot)
        let now = world.clock.now.addingTimeInterval(30)
        let (restored, dropped) = decoded.restoredState(provider: world.library.provider, now: now)
        #expect(dropped.isEmpty)
        #expect(restored.layers[.overlay] == nil)
        #expect(restored.layers[.background] == .media(world.clipA, startedAt: now))
        #expect(restored.backgroundUnderInput == pageBackground)
        #expect(restored.layerEndOverride == [.background: .hold])
        #expect(restored.endedPlaybacks.isEmpty)

        world.end(world.playbackID(pinned: .background))
        let later = ShowSnapshot(state: world.state, savedAt: world.clock.now, appBuild: "test")
        let (again, _) = later.restoredState(provider: world.library.provider, now: now)
        #expect(again.layers[.background] == pageBackground)
        #expect(again.backgroundUnderInput == nil)
        #expect(again.layerEndOverride.isEmpty)
    }
}

@MainActor @Suite("T1.19: tự sang trang khi video của trang phát hết")
struct PageVideoAdvanceTests {
    @Test("Tín hiệu tới trước trần: sang trang ngay, một lần")
    func signalAdvances() {
        let world = EndWorld(slides: pageVideoSlides(media: SampleLibrary().media))
        world.show(0)
        #expect(world.state.autoAdvance?.onMediaEnd == true)
        let id = world.pageBackgroundID
        #expect(id != nil)
        world.clock.advance(by: 20)
        #expect(world.end(id) == .applied)
        #expect(world.state.live?.slideID == fixedID(752))
        #expect(world.state.autoAdvance == nil)
    }

    @Test("Không có tín hiệu: sang ở trần")
    func ceiling() {
        let world = EndWorld(slides: pageVideoSlides(media: SampleLibrary().media))
        world.show(0)
        world.wait(59)
        #expect(world.state.live?.slideID == fixedID(751))
        world.wait(2)
        #expect(world.state.live?.slideID == fixedID(752))
    }

    @Test("Bấm tay sang trang khác thì tín hiệu tới sau không đổi trang")
    func manualCancels() {
        let world = EndWorld(slides: pageVideoSlides(media: SampleLibrary().media) + [Slide(id: fixedID(753))])
        world.show(0)
        let id = world.pageBackgroundID
        world.show(1)
        world.end(id)
        #expect(world.state.live?.slideID == fixedID(752))
    }

    @Test("Đóng băng lúc tín hiệu tới: không sang; bỏ Đóng băng thì sang đúng một lần")
    func frozenDefers() {
        let world = EndWorld(slides: pageVideoSlides(media: SampleLibrary().media) + [Slide(id: fixedID(753))])
        world.show(0)
        let id = world.pageBackgroundID
        world.controller.send(.setFreeze(true))
        #expect(world.end(id) == .applied)
        #expect(world.state.live?.slideID == fixedID(751))
        #expect(world.state.autoAdvance?.mediaEnded == true)
        world.wait(1)
        #expect(world.state.live?.slideID == fixedID(751))
        world.controller.send(.setFreeze(false))
        world.wait(1)
        #expect(world.state.live?.slideID == fixedID(752))
        world.wait(1)
        #expect(world.state.live?.slideID == fixedID(752))
    }

    @Test("Người trực tạm dừng hẹn giờ: tín hiệu chỉ ghi lại, chạy tiếp thì sang")
    func pausedByUser() {
        let world = EndWorld(slides: pageVideoSlides(media: SampleLibrary().media))
        world.show(0)
        world.controller.send(.setAutoAdvancePaused(true))
        world.end(world.pageBackgroundID)
        world.wait(1)
        #expect(world.state.live?.slideID == fixedID(751))
        world.controller.send(.setAutoAdvancePaused(false))
        world.wait(1)
        #expect(world.state.live?.slideID == fixedID(752))
    }

    @Test("Video của trang hỏng hẳn: trang sang sau tối đa 8 giây")
    func failedPageVideo() {
        let world = EndWorld(slides: pageVideoSlides(media: SampleLibrary().media))
        world.show(0)
        #expect(world.end(world.pageBackgroundID, failed: true) == .applied)
        #expect(world.state.live?.slideID == fixedID(751))
        world.wait(7)
        #expect(world.state.live?.slideID == fixedID(751))
        world.wait(1.5)
        #expect(world.state.live?.slideID == fixedID(752))
    }

    @Test("Công tắc tổng tắt: không có hẹn giờ, tín hiệu chỉ giữ khung cuối")
    func masterSwitchOff() {
        let world = EndWorld(slides: pageVideoSlides(media: SampleLibrary().media))
        var settings = world.state.settings
        settings.runSlideActions = false
        world.controller.updateSettings(settings)
        world.show(0)
        #expect(world.state.autoAdvance == nil)
        #expect(world.end(world.pageBackgroundID) == .applied)
        #expect(world.state.live?.slideID == fixedID(751))
        #expect(world.state.endedPlaybacks.count == 1)
    }

    @Test("Nền ghim che video của trang: không có tín hiệu, sang ở trần")
    func pinnedCoversPageVideo() {
        let world = EndWorld(slides: pageVideoSlides(media: SampleLibrary().media))
        world.show(0)
        world.controller.send(.setLayerMedia(.background, world.clipB))
        #expect(world.pageBackgroundID == nil)
        world.wait(61)
        #expect(world.state.live?.slideID == fixedID(752))
    }

    @Test("Phần tử video không lặp trong trang là video của trang")
    func elementVideo() {
        let element = VideoElement(
            id: fixedID(760), frame: PixelRect(x: 0, y: 0, width: 640, height: 360), mediaID: SampleLibrary().media)
        let slides = [
            Slide(
                id: fixedID(751), elements: [.video(element)],
                actions: [.autoAdvance(after: 60, then: .next, onMediaEnd: true)]),
            Slide(id: fixedID(752)),
        ]
        let world = EndWorld(slides: slides)
        world.show(0)
        let id = world.playbacks.first { $0.place == .slideElement(fixedID(760)) }?.playbackID
        #expect(id != nil)
        #expect(world.end(id) == .applied)
        #expect(world.state.live?.slideID == fixedID(752))
    }

    @Test("Vòng trước giờ nhóm: ba vòng đúng thứ tự theo tín hiệu; một video hỏng giữa vòng không làm vòng đứng")
    func preServiceLoopRuns() {
        let world = EndWorld()
        let entries = [
            PreServiceLoop.Entry(mediaID: world.clipA, kind: .video, duration: 20),
            PreServiceLoop.Entry(mediaID: world.image, kind: .image),
            PreServiceLoop.Entry(mediaID: world.clipB, kind: .video, duration: 30),
        ]
        let built = PreServiceLoop.build(
            title: "Vòng", entries: entries, options: PreServiceLoop.Options(secondsPerImage: 5, countdown: false),
            canvas: .fullHD, id: fixedID(770), at: world.clock.now)
        world.library.provider.presentations[built.presentation.id] = built.presentation
        let slides = built.presentation.groups.flatMap(\.slides).map(\.id)
        world.controller.send(.goLive(.presentation(id: fixedID(770), arrangementID: nil), slideIndex: 0))
        var visited: [UUID] = []
        for round in 0..<3 {
            for index in 0..<3 {
                visited.append(world.state.live?.slideID ?? UUID())
                if index == 1 {
                    world.wait(5.5)
                } else if round == 1, index == 2 {
                    // Video B hỏng ở vòng hai: trang qua sau tối đa 8 giây.
                    world.end(world.pageBackgroundID, failed: true)
                    world.wait(8.5)
                } else {
                    world.clock.advance(by: 3)
                    world.end(world.pageBackgroundID)
                }
            }
        }
        #expect(visited == slides + slides + slides)
        #expect(world.state.live?.slideID == slides.first)
    }
}

/// Mã media dùng khi dựng `EndWorld` (trước khi có thể đọc thuộc tính của nó).
let world0A: MediaID = "abcdef012345"
let world0B: MediaID = "b1b2b3b4b5b6"
