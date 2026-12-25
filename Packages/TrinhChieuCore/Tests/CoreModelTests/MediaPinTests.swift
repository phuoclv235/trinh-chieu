import Foundation
import Testing

@testable import CoreModel

/// Ghim media vào lớp nền và lớp phủ từ khung Media (T1.17 PR 2), với bộ dựng cảnh giả.
@MainActor @Suite("ShowController: ghim media vào lớp")
struct MediaPinControllerTests {
    static let photo: MediaID = "111111111111"
    static let logo: MediaID = "222222222222"
    static let hymn: MediaID = "333333333333"
    static let zoom = InputRef(id: .zoomWindow)

    func makeHarness() -> ControllerHarness {
        let harness = ControllerHarness()
        let provider = harness.library.provider
        provider.mediaURLs[Self.photo] = URL(fileURLWithPath: "/tmp/111111111111.jpg")
        provider.mediaURLs[Self.logo] = URL(fileURLWithPath: "/tmp/222222222222.png")
        provider.mediaURLs[Self.hymn] = URL(fileURLWithPath: "/tmp/333333333333.mp3")
        provider.inputs[.zoomWindow] = Self.zoom
        return harness
    }

    func themeBackground(_ harness: ControllerHarness) -> LayerState {
        .background(harness.library.theme.background, origin: harness.library.theme.id)
    }

    @Test("Ghim nền: lớp nền là media, nền theo trang nằm dưới và vẫn đổi theo trang; bỏ ghim trả đúng nền trang")
    func pinBackgroundFollowsPages() {
        let harness = makeHarness()
        let video = harness.library.media
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let pinnedAt = harness.clock.now
        #expect(harness.controller.send(.setLayerMedia(.background, video)) == .applied)
        #expect(harness.state.backgroundOverride == video && harness.state.isBackgroundPinned)
        #expect(harness.state.layers[.background] == .media(video, startedAt: pinnedAt))
        #expect(harness.state.backgroundUnderInput == themeBackground(harness))
        #expect(harness.state.layers[.slide] == .slide(slideID: fixedID(1)))

        harness.clock.advance(by: 5)
        harness.controller.send(.next)
        // Trang B3 (chỉ số 4) có nền đỏ riêng, cùng nguồn: nền ghim giữ, nền đỏ nằm dưới.
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 4))
        #expect(harness.state.layers[.background] == .media(video, startedAt: pinnedAt))
        let red = LayerState.background(.color(SampleLibrary.red), origin: fixedID(5))
        #expect(harness.state.backgroundUnderInput == red)

        #expect(harness.controller.send(.setLayerMedia(.background, nil)) == .applied)
        #expect(harness.state.layers[.background] == red)
        #expect(harness.state.backgroundUnderInput == nil && harness.state.backgroundOverride == nil)
        let events = harness.log.events.filter { $0.type == .layerMedia }
        #expect(events.count == 2)
        #expect(events.first?.mediaID == video && events.first?.layer == .background)
        #expect(events.last?.mediaID == nil)
    }

    @Test("Ghim lại đúng media đang ghim: giữ lần phát; ghim media khác: lần phát mới")
    func repinKeepsPlayback() {
        let harness = makeHarness()
        let video = harness.library.media
        harness.controller.send(.setLayerMedia(.background, video))
        let first = harness.state.layers[.background]
        harness.clock.advance(by: 3)
        #expect(harness.controller.send(.setLayerMedia(.background, video)) == .applied)
        #expect(harness.state.layers[.background] == first)
        harness.controller.send(.setLayerMedia(.background, Self.photo))
        #expect(harness.state.layers[.background] == .media(Self.photo, startedAt: harness.clock.now))
        // Thay media ghim không làm mất nền trang bên dưới (lúc đầu trống).
        #expect(harness.state.backgroundUnderInput == nil)
    }

    @Test("Lớp phủ: ghim, giữ qua các trang, xoá bằng F6 hoặc bỏ ghim")
    func overlayPins() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let background = harness.state.layers[.background]
        #expect(harness.controller.send(.setLayerMedia(.overlay, Self.logo)) == .applied)
        #expect(harness.state.overlayMedia == Self.logo)
        #expect(harness.state.layers[.background] == background)
        harness.controller.send(.next)
        #expect(harness.state.overlayMedia == Self.logo)
        #expect(harness.controller.send(.clearLayer(.overlay)) == .applied)
        #expect(harness.state.overlayMedia == nil && harness.state.layers[.overlay] == nil)
        #expect(harness.controller.send(.setLayerMedia(.overlay, nil)) == .ignored(.nothingLive))
        harness.controller.send(.setLayerMedia(.overlay, Self.logo))
        #expect(harness.controller.send(.setLayerMedia(.overlay, nil)) == .applied)
        #expect(harness.state.layers[.overlay] == nil)
        #expect(harness.state.layers[.slide] != nil)
    }

    @Test("Lớp Clip: nằm trên chữ, dưới lớp phủ; giữ qua các trang; F7 xoá")
    func clipSitsBetweenTextAndOverlay() throws {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.controller.send(.setLayerMedia(.clip, Self.photo)) == .applied)
        #expect(harness.controller.send(.setLayerMedia(.overlay, Self.logo)) == .applied)
        #expect(harness.state.clipMedia == Self.photo)
        let kinds = try #require(harness.sink.outputs.last).program.layers.map(\.kind)
        let slide = try #require(kinds.firstIndex(of: .slide))
        let clip = try #require(kinds.firstIndex(of: .clip))
        let overlay = try #require(kinds.firstIndex(of: .overlay))
        #expect(slide < clip && clip < overlay)
        harness.controller.send(.next)
        #expect(harness.state.clipMedia == Self.photo)
        #expect(harness.controller.send(.clearLayer(.clip)) == .applied)
        #expect(harness.state.layers[.clip] == nil)
        #expect(harness.state.overlayMedia == Self.logo)
        #expect(harness.controller.send(.setLayerMedia(.clip, Self.hymn)) == .ignored(.notLiveable))
    }

    @Test("Phát lại từ đầu: cùng media, mốc bắt đầu mới; lớp trống hoặc lớp chữ bỏ qua")
    func restartFromBeginning() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let empty = harness.controller.send(.restartLayerMedia(.clip))
        #expect(empty == .ignored(.nothingLive))
        let slide = harness.controller.send(.restartLayerMedia(.slide))
        #expect(slide == .ignored(.notLiveable))
        #expect(harness.controller.send(.setLayerMedia(.clip, Self.photo)) == .applied)
        harness.clock.advance(by: 4)
        let restarted = harness.controller.send(.restartLayerMedia(.clip))
        #expect(restarted == .applied)
        #expect(harness.state.layers[.clip] == .media(Self.photo, startedAt: harness.clock.now))
        let again = harness.controller.send(.restartLayerMedia(.clip))
        #expect(again == .applied)
        #expect(harness.state.clipMedia == Self.photo)
        #expect(harness.state.layers[.clip] != .media(Self.photo, startedAt: harness.clock.now))
    }

    @Test("Mục media có lớp chiếu: ghim vào lớp Clip, chữ giữ nguyên, đổi cảnh; sang mục lần hai thì bỏ qua")
    func planMediaItemOnLayer() {
        let harness = makeHarness()
        let library = harness.library
        var plan = library.plan
        plan.items[6] = .media(
            PlanMediaItem(
                id: fixedID(207), mediaID: library.media, lookID: OutputLook.fullScreenID, layer: .clip))
        library.provider.plans[plan.id] = plan
        harness.controller.send(.goLive(library.planItem(206), slideIndex: 1))
        let scripture = harness.state.live
        let first = harness.controller.send(.next)
        #expect(first == .applied)
        #expect(harness.state.clipMedia == library.media)
        #expect(harness.state.live == scripture)
        #expect(harness.state.looks[.program] == OutputLook.fullScreenID)
        let second = harness.controller.send(.next)
        #expect(second == .ignored(.atEnd))
        harness.clock.advance(by: 3)
        let again = harness.controller.send(.goLive(library.planItem(207), slideIndex: 0))
        #expect(again == .applied)
        #expect(harness.state.layers[.clip] == .media(library.media, startedAt: harness.clock.now))
        #expect(harness.state.live == scripture)
    }

    /// Chương trình: Kinh Thánh (206), hai clip có lớp chiếu liền nhau (207, 208), tiêu đề (209), rồi bài hát (210).
    func adjacentClips() -> ControllerHarness {
        let harness = makeHarness()
        let library = harness.library
        var plan = library.plan
        plan.items[6] = .media(PlanMediaItem(id: fixedID(207), mediaID: library.media, layer: .clip))
        plan.items += [
            .media(PlanMediaItem(id: fixedID(208), mediaID: Self.photo, layer: .clip)),
            .header(PlanHeaderItem(id: fixedID(209), title: "Đáp ứng")),
            .presentation(PlanPresentationItem(id: fixedID(210), presentationID: library.song.id)),
        ]
        library.provider.plans[plan.id] = plan
        harness.controller.send(.goLive(library.planItem(206), slideIndex: 1))
        return harness
    }

    @Test("Hai mục clip liền nhau: Next đi clip một, clip hai, rồi sang mục sau; không quay lại clip một (N2)")
    func nextWalksThroughAdjacentClips() {
        let harness = adjacentClips()
        let library = harness.library
        #expect(harness.controller.send(.next) == .applied)
        #expect(harness.state.clipMedia == library.media)
        #expect(harness.controller.send(.next) == .applied)
        #expect(harness.state.clipMedia == Self.photo)
        #expect(harness.controller.send(.next) == .applied)
        #expect(harness.state.live?.source == library.planItem(210))
    }

    @Test("Đang ở giữa hai clip mà lên lại trang: Next tính lại từ trang đang chiếu")
    func goLiveRestartsTheWalk() {
        let harness = adjacentClips()
        let library = harness.library
        harness.controller.send(.next)
        harness.controller.send(.next)
        #expect(harness.state.clipMedia == Self.photo)
        harness.controller.send(.goLive(library.planItem(206), slideIndex: 1))
        #expect(harness.controller.send(.next) == .applied)
        #expect(harness.state.clipMedia == library.media)
    }

    @Test("Bấm thẳng clip hai rồi Next: đi tiếp mục sau, không quay lại clip một")
    func nextAfterPickingSecondClip() {
        let harness = adjacentClips()
        let library = harness.library
        #expect(harness.controller.send(.goLive(library.planItem(208), slideIndex: 0)) == .applied)
        #expect(harness.controller.send(.next) == .applied)
        #expect(harness.state.live?.source == library.planItem(210))
    }

    @Test("Mục âm thanh lỡ có lớp chiếu: đi đường cũ, không bị bỏ qua")
    func planAudioItemIgnoresLayer() {
        let harness = makeHarness()
        let library = harness.library
        var plan = library.plan
        plan.items[6] = .media(PlanMediaItem(id: fixedID(207), mediaID: Self.hymn, layer: .clip))
        library.provider.plans[plan.id] = plan
        let result = harness.controller.send(.goLive(library.planItem(207), slideIndex: 0))
        #expect(result != .ignored(.notLiveable))
        #expect(harness.state.layers[.clip] == nil)
    }

    @Test("Lớp chiếu của mục media: tệp cũ không có khoá vẫn đọc; ghi rồi đọc lại giữ nguyên")
    func planMediaLayerCoding() throws {
        let plain = PlanMediaItem(id: fixedID(1), mediaID: "aaaaaaaaaaaa")
        let json = String(decoding: try JSONEncoder().encode(plain), as: UTF8.self)
        #expect(!json.contains("layer"))
        let layered = PlanMediaItem(id: fixedID(1), mediaID: "aaaaaaaaaaaa", layer: .clip)
        let decoded = try JSONDecoder().decode(PlanMediaItem.self, from: try JSONEncoder().encode(layered))
        #expect(decoded == layered)
    }

    @Test("Lớp không nhận media, media không có, tệp âm thanh, bỏ ghim khi chưa ghim: bỏ qua, không xuất cảnh")
    func rejectsInvalid() {
        let harness = makeHarness()
        #expect(harness.controller.send(.setLayerMedia(.slide, Self.photo)) == .ignored(.notLiveable))
        #expect(harness.controller.send(.setLayerMedia(.message, nil)) == .ignored(.notLiveable))
        #expect(harness.controller.send(.setLayerMedia(.background, "ffffffffffff")) == .ignored(.notFound))
        #expect(harness.controller.send(.setLayerMedia(.overlay, Self.hymn)) == .ignored(.notLiveable))
        #expect(harness.controller.send(.setLayerMedia(.background, nil)) == .ignored(.nothingLive))
        #expect(harness.sink.callCount == 0)
        #expect(harness.state.layers.isEmpty)
    }

    @Test("Media ghim ở nền và nguồn vào là hai lớp riêng (T1.25): bật, tắt cái này không đụng cái kia")
    func independentOfInput() {
        let harness = makeHarness()
        let video = harness.library.media
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let page = themeBackground(harness)

        harness.controller.send(.setLayerMedia(.background, video))
        #expect(harness.controller.send(.setInputLive(.zoomWindow, true)) == .applied)
        #expect(harness.state.layers[.zoom] == .input(Self.zoom))
        #expect(harness.state.backgroundUnderInput == page && harness.state.backgroundOverride == video)
        harness.controller.send(.setInputLive(.zoomWindow, false))
        #expect(harness.state.backgroundOverride == video && harness.state.layers[.zoom] == nil)

        harness.controller.send(.setInputLive(.zoomWindow, true))
        harness.controller.send(.setLayerMedia(.background, nil))
        #expect(harness.state.layers[.background] == page)
        #expect(harness.state.pinnedInput == Self.zoom && harness.state.layers[.zoom] == .input(Self.zoom))
    }

    @Test("Sân khấu Zoom trên ảnh nền đang ghim: ảnh ở lại dưới Zoom, đổi trang không thay, gỡ Zoom thì ảnh trở lại")
    func zoomStageKeepsPinnedMediaUnder() {
        let harness = makeHarness()
        let stage = InputRef(id: .zoomFeed(.stage))
        harness.library.provider.inputs[.zoomFeed(.stage)] = stage
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setLayerMedia(.background, Self.photo))
        let pinned = harness.state.layers[.background]

        #expect(harness.controller.send(.setInputLive(.zoomFeed(.stage), true)) == .applied)
        #expect(harness.state.layers[.zoom] == .input(stage))
        #expect(harness.state.layers[.background] == pinned)
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 4))
        #expect(harness.state.layers[.background] == pinned)

        #expect(harness.controller.send(.setInputLive(.zoomFeed(.stage), false)) == .applied)
        #expect(harness.state.layers[.background] == pinned)
        #expect(harness.state.pinnedInput == nil)
    }

    @Test("Đang Đóng băng: trạng thái đổi, đầu ra giữ cảnh cũ, xem trước đổi")
    func pinWhileFrozen() throws {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let held = try #require(harness.sink.outputs.last).program
        harness.controller.send(.setFreeze(true))
        #expect(harness.controller.send(.setLayerMedia(.overlay, Self.logo)) == .applied)
        #expect(harness.state.overlayMedia == Self.logo)
        #expect(harness.sink.outputs.last?.program.layers == held.layers)
        let preview = try #require(harness.sink.previews.last).program
        #expect(preview.layers.contains { $0.kind == .overlay })
    }

    @Test("Xoá nền, xoá tất cả: bỏ ghim; xoá tất cả xoá cả lớp phủ")
    func clearingUnpins() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setLayerMedia(.background, Self.photo))
        harness.controller.send(.setLayerMedia(.overlay, Self.logo))
        harness.controller.send(.clearLayer(.background))
        #expect(harness.state.layers[.background] == nil && harness.state.backgroundUnderInput == nil)
        #expect(harness.state.overlayMedia == Self.logo)
        harness.controller.send(.next)
        // Không còn ghim: nền trở lại theo trang.
        #expect(harness.state.layers[.background] == themeBackground(harness))
        harness.controller.send(.setLayerMedia(.background, Self.photo))
        #expect(harness.controller.send(.clearAll) == .applied)
        #expect(harness.state.layers.isEmpty && harness.state.backgroundUnderInput == nil)
    }

    @Test("Sang mục có nền riêng: nền ghim tự nhả, mời ghim lại; cùng mục hoặc mục không có nền riêng: giữ")
    func autoReleaseOnItemWithOwnBackground() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.planItem(202), slideIndex: 0))
        harness.controller.send(.setLayerMedia(.background, Self.photo))
        // Mục 205 không có nền riêng: giữ ghim.
        harness.controller.send(.goLive(harness.library.planItem(205), slideIndex: 0))
        #expect(harness.state.backgroundOverride == Self.photo && harness.state.releasedBackgroundOverride == nil)
        // Mục 207 là media: trang có nền riêng, nền ghim nhả.
        #expect(harness.controller.send(.goLive(harness.library.planItem(207), slideIndex: 0)) == .applied)
        #expect(harness.state.backgroundOverride == nil)
        #expect(harness.state.releasedBackgroundOverride == Self.photo)
        guard case .background(let page, _)? = harness.state.layers[.background] else {
            Issue.record("Lớp nền phải là nền của trang media")
            return
        }
        #expect(page.mediaID == harness.library.media)
        let release = harness.log.events.last(where: { $0.type == .layerMedia })
        #expect(release != nil && release?.mediaID == nil)

        // "Ghim lại".
        harness.controller.send(.setLayerMedia(.background, Self.photo))
        #expect(harness.state.backgroundOverride == Self.photo && harness.state.releasedBackgroundOverride == nil)
    }

    @Test("Lời mời ghim lại mất khi sang mục khác")
    func releasedClearsOnNextItem() {
        let harness = makeHarness()
        harness.controller.send(.goLive(harness.library.planItem(202), slideIndex: 0))
        harness.controller.send(.setLayerMedia(.background, Self.photo))
        harness.controller.send(.goLive(harness.library.planItem(207), slideIndex: 0))
        #expect(harness.state.releasedBackgroundOverride == Self.photo)
        harness.controller.send(.goLive(harness.library.planItem(205), slideIndex: 0))
        #expect(harness.state.releasedBackgroundOverride == nil)
    }

    @Test("Video nền ghim: đổi trang không làm bật lại tiếng đã tắt; video lớp phủ mới thì bật lại")
    func muteSurvivesPinnedPages() {
        let harness = makeHarness()
        let video = harness.library.media
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setLayerMedia(.background, video))
        #expect(harness.controller.send(.setMediaMuted(true)) == .applied)
        harness.controller.send(.next)
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 4))
        #expect(harness.state.mediaMuted)
        harness.controller.send(.setLayerMedia(.overlay, video))
        #expect(!harness.state.mediaMuted)
    }
}

@MainActor @Suite("SceneResolver: media ghim và lớp phủ")
struct MediaPinResolverTests {
    @Test("Nền ghim là video: phủ vùng nền, chạy từ lúc ghim, đổi trang không phát lại")
    func pinnedVideoBackground() throws {
        let harness = ResolverHarness()
        let clip = harness.library.clip
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.clock.advance(by: 7)
        let pinnedAt = harness.clock.now
        harness.controller.send(.setLayerMedia(.background, clip))
        let layer = try #require(harness.layer(.background))
        guard case .video(let video, let frame, let fit)? = layer.items.first else {
            Issue.record("Lớp nền phải là video")
            return
        }
        #expect(video.media.id == clip && video.startedAt == pinnedAt && video.loop)
        #expect(frame == PixelRect(size: harness.program.canvasSize) && fit == .fill)

        harness.clock.advance(by: 4)
        harness.controller.send(.next)
        guard case .video(let after, _, _)? = harness.layer(.background)?.items.first else {
            Issue.record("Lớp nền phải còn video")
            return
        }
        #expect(after.playbackID == video.playbackID && after.startedAt == pinnedAt)
        #expect(harness.layer(.background)?.contentID == layer.contentID)
    }

    @Test("Lớp phủ: nằm trên chữ, vừa khung trên toàn khung vẽ; lớp nền và chữ không đổi")
    func overlayAboveSlide() throws {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let before = harness.program
        harness.controller.send(.setLayerMedia(.overlay, harness.library.photo))
        let program = harness.program
        let kinds = program.layers.map { $0.kind }
        #expect(kinds == [.background, .slide, .overlay])
        #expect(Array(program.layers.prefix(2)) == before.layers)
        let overlay = try #require(harness.layer(.overlay))
        let full = PixelRect(size: program.canvasSize)
        #expect(overlay.items == [.image(MediaRef(id: harness.library.photo), frame: full, fit: .fit)])
    }

    @Test("Media của lớp phủ mất khỏi thư viện: bỏ lớp phủ, ghi log, các lớp khác giữ nguyên")
    func missingOverlayIsIsolated() {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setLayerMedia(.overlay, harness.library.photo))
        harness.library.provider.mediaURLs[harness.library.photo] = nil
        harness.controller.send(.next)
        let kinds = harness.program.layers.map { $0.kind }
        #expect(kinds == [.background, .slide])
        #expect(harness.logSink.entries.contains { $0.message.contains(harness.library.photo.rawValue) })
    }
}

@MainActor @Suite("Hàng Hay dùng")
struct QuickMediaTests {
    @Test("Media của chương trình trước, rồi gắn sao; bỏ trùng, bỏ media mất và tệp âm thanh; tối đa 9")
    func items() {
        let library = SampleLibrary()
        let provider = library.provider
        var starred: [MediaID] = []
        for index in 1...12 {
            let id = MediaID(String(repeating: String(index % 10), count: 12))
            provider.mediaURLs[id] = URL(fileURLWithPath: "/tmp/\(index).png")
            starred.append(id)
        }
        provider.mediaURLs["aaaaaaaaaaaa"] = URL(fileURLWithPath: "/tmp/a.mp3")
        let list = QuickMedia.items(
            plan: library.plan, provider: provider, starred: [library.media, "aaaaaaaaaaaa", "ffffffffffff"] + starred)
        #expect(list.count == QuickMedia.maxItems)
        #expect(list.first == library.media)
        #expect(!list.contains("aaaaaaaaaaaa") && !list.contains("ffffffffffff"))
        #expect(Set(list).count == list.count)
        #expect(QuickMedia.items(plan: nil, provider: provider, starred: [], limit: 9).isEmpty)
        #expect(QuickMedia.items(plan: library.plan, provider: provider, starred: starred, limit: 0).isEmpty)
    }
}
