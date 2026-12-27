import Foundation
import Testing

@testable import CoreModel

/// Thư viện cho test Cảnh đi kèm (T1.31): bài hát và bộ "Ngắn" gắn Cảnh, ba media (hai clip, một ảnh), Nguồn Zoom.
@MainActor struct AttachedLookWorld {
    let library = SampleLibrary()
    let sink = RecordingSink()
    let log = InMemoryServiceLog()
    let clock = FakeClock()
    let controller: ShowController
    let clip: MediaID = "b1b2b3b4b5b6"
    let clipTwo: MediaID = "c1c2c3c4c5c6"
    let plain: MediaID = "0123456789ab"
    static let base = fixedID(8001)
    static let songLook = fixedID(8002)
    static let clipLook = fixedID(8003)
    static let clipTwoLook = fixedID(8004)
    static let itemLook = fixedID(8005)
    static let zoomLook = fixedID(8006)
    static let shortLook = fixedID(8007)
    static let gone = fixedID(8099)

    init(resolver: any SceneResolving = SceneResolver(), clipEnd: EndAction = .clear) {
        let provider = library.provider
        let ids = [
            Self.base, Self.songLook, Self.clipLook, Self.clipTwoLook, Self.itemLook, Self.zoomLook, Self.shortLook,
        ]
        for id in ids {
            provider.looks[id] = OutputLook(
                id: id, name: "Cảnh \(id.uuidString.suffix(2))", canvasSize: .fullHD,
                regions: [LookRegion(component: .slide)])
        }
        let imported = Date(timeIntervalSince1970: 1_700_000_000)
        let media: [(MediaID, MediaKind, String, UUID?)] = [
            (clip, .video, "mp4", Self.clipLook), (clipTwo, .video, "mp4", Self.clipTwoLook),
            (plain, .image, "png", nil),
        ]
        for (id, kind, ext, look) in media {
            provider.mediaURLs[id] = URL(fileURLWithPath: "/tmp/\(id.rawValue).\(ext)")
            provider.mediaInfos[id] = MediaAssetInfo(
                id: id, kind: kind, originalName: id.rawValue, fileExtension: ext,
                duration: kind == .video ? 30 : nil, importedAt: imported,
                endAction: id == clip ? clipEnd : nil, lookID: look)
        }
        provider.presentations[library.song.id]?.lookID = Self.songLook
        provider.inputs[.zoomWindow] = InputRef(id: .zoomWindow, crop: UnitRect(x: 0, y: 0, width: 1, height: 1))
        controller = ShowController(provider: provider, sink: sink, resolver: resolver, log: log, clock: clock)
        controller.send(.setLook(.program, lookID: Self.base))
    }

    var state: ShowState { controller.state }
    var look: UUID? { state.looks[.program] }
    var shortSource: LiveSource { .presentation(id: library.short.id, arrangementID: nil) }

    func send(_ command: ShowCommand) { controller.send(command) }

    func song(_ index: Int = 0, runActions: Bool = true) {
        send(.goLive(library.songSource, slideIndex: index, runActions: runActions))
    }

    func short() { send(.goLive(shortSource, slideIndex: 0)) }

    func useZoomLook() {
        var settings = state.settings
        settings.zoomLookID = Self.zoomLook
        controller.updateSettings(settings)
    }

    /// Đặt lại mục 202 (bài hát) của chương trình mẫu.
    func setSongItem(_ item: PlanPresentationItem) {
        library.provider.plans[library.plan.id]?.items[1] = .presentation(item)
    }
}

@MainActor @Suite("T1.31: Cảnh đi kèm khi chiếu")
struct AttachedLookTests {
    typealias World = AttachedLookWorld

    // MARK: - Media

    @Test("Clip lên thì đổi Cảnh cùng một lần xuất; xoá lớp thì trả Cảnh trước", arguments: LayerKind.pinnable)
    func clipSetsAndRestores(layer: LayerKind) {
        let world = World()
        let outputs = world.sink.outputs.count
        world.send(.setLayerMedia(layer, world.clip))
        #expect(world.look == World.clipLook)
        #expect(world.sink.outputs.count == outputs + 1)
        world.send(.clearLayer(layer))
        #expect(world.look == World.base)
        #expect(world.state.attachedLooks.isEmpty)
    }

    @Test("Bỏ ghim và F1 cũng trả Cảnh")
    func unpinAndClearAll() {
        let world = World()
        world.send(.setLayerMedia(.clip, world.clip))
        world.send(.setLayerMedia(.clip, nil))
        #expect(world.look == World.base)
        world.song()
        world.send(.setLayerMedia(.clip, world.clip))
        world.send(.clearAll)
        #expect(world.look == World.base)
        #expect(world.state.attachedLooks.isEmpty)
    }

    @Test("Clip hết với Trả lớp: Cảnh trước về")
    func clipEnds() throws {
        let world = World()
        world.send(.setLayerMedia(.clip, world.clip))
        try end(world)
        #expect(world.state.clipMedia == nil)
        #expect(world.look == World.base)
    }

    @Test("Phát tiếp clip khác: sang Cảnh của clip sau, hết thì về Cảnh ban đầu")
    func cueChain() throws {
        let world = World(clipEnd: .cue("c1c2c3c4c5c6"))
        world.send(.setLayerMedia(.clip, world.clip))
        world.clock.advance(by: 5)
        try end(world)
        #expect(world.state.clipMedia == world.clipTwo)
        #expect(world.look == World.clipTwoLook)
        world.send(.clearLayer(.clip))
        #expect(world.look == World.base)
    }

    private func end(_ world: World) throws {
        guard case .media(let id, let since)? = world.state.layers[.clip] else {
            Issue.record("Không có clip ở lớp Clip")
            return
        }
        let playback = SceneResolver.pinnedPlaybackID(id, since: since, layer: .clip)
        #expect(world.controller.send(.mediaDidEnd(playbackID: playback, failed: false)) == .applied)
    }

    @Test("Media không có Cảnh thay clip: Cảnh trước về")
    func plainReplaces() {
        let world = World()
        world.send(.setLayerMedia(.clip, world.clip))
        world.send(.setLayerMedia(.clip, world.plain))
        #expect(world.look == World.base)
        #expect(world.state.attachedLooks.isEmpty)
    }

    @Test("Người trực đổi Cảnh giữa chừng: clip rời màn không trả")
    func manualWins() {
        let world = World()
        world.send(.setLayerMedia(.clip, world.clip))
        world.send(.setLook(.program, lookID: World.itemLook))
        world.send(.clearLayer(.clip))
        #expect(world.look == World.itemLook)
        #expect(world.state.attachedLooks.isEmpty)
    }

    @Test("Hai clip hai lớp: gỡ lớp dưới trước hay trên trước đều về đúng Cảnh ban đầu", arguments: [true, false])
    func twoLayers(lowerFirst: Bool) {
        let world = World()
        world.send(.setLayerMedia(.clip, world.clip))
        world.send(.setLayerMedia(.overlay, world.clipTwo))
        #expect(world.look == World.clipTwoLook)
        world.send(.clearLayer(lowerFirst ? .clip : .overlay))
        #expect(world.look == (lowerFirst ? World.clipTwoLook : World.clipLook))
        world.send(.clearLayer(lowerFirst ? .overlay : .clip))
        #expect(world.look == World.base)
    }

    @Test("Bấm lại clip đang chạy: không ghi đè Cảnh người trực vừa chọn, không ghi bản thứ hai")
    func repress() {
        let world = World()
        world.send(.setLayerMedia(.clip, world.clip))
        world.send(.setLayerMedia(.clip, world.clip))
        #expect(world.state.attachedLooks.count == 1)
        world.send(.setLook(.program, lookID: World.itemLook))
        world.send(.restartLayerMedia(.clip))
        #expect(world.look == World.itemLook)
    }

    @Test("Mục media có lớp chiếu: Cảnh của mục thắng Cảnh đi kèm; không có Cảnh mục thì dùng Cảnh đi kèm")
    func layeredItem() {
        let world = World()
        let planID = fixedID(8200)
        let items: [ServicePlanItem] = [
            .media(PlanMediaItem(id: fixedID(8201), mediaID: world.clip, lookID: World.itemLook, layer: .clip)),
            .media(PlanMediaItem(id: fixedID(8202), mediaID: world.clipTwo, layer: .overlay)),
        ]
        world.library.provider.plans[planID] = ServicePlan(
            id: planID, title: "Chúa Nhật", date: "2026-12-27", items: items)
        world.send(.goLive(.planItem(planID: planID, itemID: fixedID(8201)), slideIndex: 0))
        #expect(world.look == World.itemLook)
        #expect(world.state.attachedLooks.isEmpty)
        world.send(.goLive(.planItem(planID: planID, itemID: fixedID(8202)), slideIndex: 0))
        #expect(world.look == World.clipTwoLook)
    }

    @Test("Chiếu lần này, giữ Cảnh đang có: chỉ bỏ Cảnh đi kèm của đúng lệnh đó")
    func keepingLook() {
        let world = World()
        #expect(world.controller.sendKeepingLook(.setLayerMedia(.clip, world.clip)) == .applied)
        #expect(world.look == World.base)
        world.controller.sendKeepingLook(.goLive(world.library.songSource, slideIndex: 0))
        #expect(world.look == World.base)
        world.song(1)
        #expect(world.look == World.base)
        world.send(.clearLayer(.clip))
        world.send(.setLayerMedia(.clip, world.clip))
        #expect(world.look == World.clipLook)
    }

    @Test("Cảnh đi kèm đã xoá: giữ Cảnh đang chiếu; Cảnh trước đã xoá: về bố cục mặc định")
    func deletedLooks() {
        let world = World()
        world.library.provider.mediaInfos[world.clip]?.lookID = World.gone
        world.library.provider.presentations[world.library.song.id]?.lookID = World.gone
        world.send(.setLayerMedia(.clip, world.clip))
        world.song()
        #expect(world.look == World.base)
        #expect(world.state.failedActions.isEmpty)
        world.send(.setLayerMedia(.overlay, world.clipTwo))
        world.library.provider.looks[World.base] = nil
        world.send(.clearLayer(.overlay))
        #expect(world.look == nil)
    }

    @Test("Bố cục dựng sẵn gắn được như Cảnh tự tạo")
    func builtInLook() {
        let world = World()
        let builtIn = OutputLook.BuiltIn.allCases[1].id
        world.library.provider.mediaInfos[world.clip]?.lookID = builtIn
        world.send(.setLayerMedia(.clip, world.clip))
        #expect(world.look == builtIn)
    }

    // MARK: - Bài, bộ trình chiếu

    @Test("Bài từ Thư viện: đổi Cảnh khi vào bài, giữ trong bài, trả khi sang bài khác")
    func songFromLibrary() {
        let world = World()
        world.song()
        #expect(world.look == World.songLook)
        world.send(.setLook(.program, lookID: World.itemLook))
        world.song(1)
        #expect(world.look == World.itemLook)
        world.short()
        #expect(world.look == World.itemLook)

        world.send(.setLook(.program, lookID: World.base))
        world.song()
        world.song(2)
        #expect(world.look == World.songLook)
        world.short()
        #expect(world.look == World.base)
        #expect(world.state.attachedLooks.isEmpty)
    }

    @Test("Hai bài đều có Cảnh: bài sau rời đi vẫn về Cảnh ban đầu; nhật ký không ghi Cảnh trung gian")
    func songToSong() {
        let world = World()
        world.library.provider.presentations[world.library.short.id]?.lookID = World.shortLook
        world.song()
        world.short()
        #expect(world.look == World.shortLook)
        #expect(world.state.attachedLooks.map(\.previousLookID) == [World.base])
        let looks = world.log.events.filter { $0.type == .setLook }.map(\.lookID)
        #expect(looks == [World.base, World.songLook, World.shortLook])
        world.send(.goLive(.scripture(translation: "vi1925", reference: "Giăng 3:16"), slideIndex: 0))
        #expect(world.look == World.base)
    }

    @Test("Xoá chữ rồi lên lại đúng bài: không ghi đè Cảnh người trực đã chọn")
    func clearSlideKeepsRecord() {
        let world = World()
        world.song()
        world.send(.clearLayer(.slide))
        #expect(world.look == World.songLook)
        world.send(.setLook(.program, lookID: World.itemLook))
        world.song(1)
        #expect(world.look == World.itemLook)
    }

    @Test("Chiếu trần (⌥) bỏ qua Cảnh đi kèm của bài")
    func bare() {
        let world = World()
        world.song(runActions: false)
        #expect(world.look == World.base)
    }

    @Test("Hành động đổi Cảnh của trang thắng Cảnh đi kèm của bài và của clip cùng trang")
    func slideActionWins() throws {
        let world = World()
        var song = try #require(world.library.provider.presentations[world.library.song.id])
        song.groups[0].slides[0].setActions([
            .setLook(.program, lookID: World.itemLook), .setLayerMedia(.overlay, world.clip),
        ])
        world.library.provider.presentations[song.id] = song
        world.song()
        #expect(world.look == World.itemLook)
        #expect(world.state.pinnedMedia(.overlay) == world.clip)
    }

    @Test("Mục chương trình có Cảnh riêng (lookID, hành động, Thao tác nhanh): Cảnh đi kèm của bài bị bỏ qua")
    func planItemWins() {
        let macro = Macro(id: fixedID(8300), name: "Đổi", steps: [.setLook(.program, lookID: World.itemLook)])
        let songID = SampleLibrary().song.id
        let variants: [PlanPresentationItem] = [
            PlanPresentationItem(id: fixedID(202), presentationID: songID, lookID: World.itemLook),
            PlanPresentationItem(
                id: fixedID(202), presentationID: songID,
                entryActions: [.setLook(.program, lookID: World.itemLook)]),
            PlanPresentationItem(id: fixedID(202), presentationID: songID, entryActions: [.runMacro(macro.id)]),
        ]
        for item in variants {
            let world = World()
            world.library.provider.macros[macro.id] = macro
            world.setSongItem(item)
            world.send(.goLive(world.library.planItem(202), slideIndex: 0))
            #expect(world.look == World.itemLook)
            #expect(world.state.attachedLooks.isEmpty)
        }
    }

    @Test("Mục có hành động khác Cảnh: Cảnh đi kèm chạy, rời mục trả cả hai")
    func planItemWithOtherActions() {
        let world = World()
        world.setSongItem(
            PlanPresentationItem(
                id: fixedID(202), presentationID: world.library.song.id, entryActions: [.setStageMessage("Mời đứng")]))
        world.send(.goLive(world.library.planItem(202), slideIndex: 0))
        #expect(world.look == World.songLook)
        #expect(world.state.itemRestore?.changes.map(\.key) == [.stageMessage])
        world.send(.goLive(world.library.planItem(205), slideIndex: 0))
        #expect(world.look == World.base)
        #expect(world.state.stageMessage == nil)
    }

    @Test("Từ mục có Cảnh riêng sang bài có Cảnh đi kèm: rời bài về Cảnh trước mục")
    func itemThenSong() {
        let world = World()
        world.library.provider.presentations[world.library.short.id]?.lookID = World.shortLook
        world.setSongItem(
            PlanPresentationItem(
                id: fixedID(202), presentationID: world.library.song.id,
                entryActions: [.setLook(.program, lookID: World.itemLook)]))
        world.send(.goLive(world.library.planItem(202), slideIndex: 0))
        world.send(.goLive(world.library.planItem(205), slideIndex: 0))
        #expect(world.look == World.shortLook)
        #expect(world.state.itemRestore == nil)
        world.send(.goLive(world.library.planItem(206), slideIndex: 0))
        #expect(world.look == World.base)
    }

    @Test("Trở về trang chương trình đang dở: Cảnh đi kèm của bài về lại")
    func returnToPlan() {
        let world = World()
        world.send(.loadPlan(planID: world.library.plan.id))
        world.send(.goLive(world.library.planItem(202), slideIndex: 0))
        world.short()
        #expect(world.look == World.base)
        world.send(.next)
        #expect(world.state.live?.source == world.library.planItem(202))
        #expect(world.look == World.songLook)
    }

    // MARK: - Chồng nhau

    @Test("Clip lên trong bài, rời bài khi clip còn chạy: clip giữ Cảnh, hết clip về Cảnh ban đầu")
    func leaveSongUnderClip() {
        let world = World()
        world.song()
        world.send(.setLayerMedia(.clip, world.clip))
        world.short()
        #expect(world.look == World.clipLook)
        world.send(.clearLayer(.clip))
        #expect(world.look == World.base)
    }

    @Test("Bài lên khi clip đang chạy: bài thắng, hết clip Cảnh không đổi, rời bài về Cảnh ban đầu")
    func songOverClip() {
        let world = World()
        world.send(.setLayerMedia(.clip, world.clip))
        world.song()
        #expect(world.look == World.songLook)
        world.send(.clearLayer(.clip))
        #expect(world.look == World.songLook)
        world.short()
        #expect(world.look == World.base)
    }

    @Test("Bài và clip cùng một Cảnh: rời bài khi clip còn chạy thì Cảnh ở lại tới khi clip hết")
    func sameLookTwice() {
        let world = World()
        world.library.provider.mediaInfos[world.clip]?.lookID = World.songLook
        world.song()
        world.send(.setLayerMedia(.clip, world.clip))
        world.short()
        #expect(world.look == World.songLook)
        world.send(.clearLayer(.clip))
        #expect(world.look == World.base)
    }

    @Test("Rời mục có Cảnh riêng khi clip còn chạy: hết clip không quay về Cảnh của mục đã rời")
    func leaveItemUnderClip() {
        let world = World()
        world.setSongItem(
            PlanPresentationItem(
                id: fixedID(202), presentationID: world.library.song.id,
                entryActions: [.setLook(.program, lookID: World.itemLook)]))
        world.send(.goLive(world.library.planItem(202), slideIndex: 0))
        world.send(.setLayerMedia(.clip, world.clip))
        world.send(.goLive(world.library.planItem(205), slideIndex: 0))
        #expect(world.look == World.clipLook)
        world.send(.clearLayer(.clip))
        #expect(world.look == World.base)
    }

    @Test("Mục ghim media khác vào lớp đang có clip, rời mục: clip và Cảnh của clip cùng về")
    func itemReplacesClip() {
        let world = World()
        world.send(.setLayerMedia(.overlay, world.clip))
        world.setSongItem(
            PlanPresentationItem(
                id: fixedID(202), presentationID: fixedID(101),
                entryActions: [.setLayerMedia(.overlay, world.plain)]))
        world.send(.goLive(world.library.planItem(202), slideIndex: 0))
        #expect(world.look == World.base)
        world.send(.goLive(world.library.planItem(206), slideIndex: 0))
        #expect(world.state.pinnedMedia(.overlay) == world.clip)
        #expect(world.look == World.clipLook)
        world.send(.clearLayer(.overlay))
        #expect(world.look == World.base)
    }

    @Test("Zoom đang bật thắng Cảnh của bài; tắt Zoom về Cảnh của bài; rời bài về Cảnh ban đầu")
    func zoomOverSong() {
        let world = World()
        world.useZoomLook()
        world.send(.setInputLive(.zoomWindow, true))
        world.song()
        #expect(world.look == World.zoomLook)
        world.send(.setInputLive(.zoomWindow, false))
        #expect(world.look == World.songLook)
        world.short()
        #expect(world.look == World.base)

        world.send(.setInputLive(.zoomWindow, true))
        world.song()
        world.short()
        #expect(world.look == World.zoomLook)
        world.send(.setInputLive(.zoomWindow, false))
        #expect(world.look == World.base)
    }

    @Test("Clip lên trên Cảnh Zoom, tắt Zoom khi clip còn chạy: hết clip về Cảnh ban đầu")
    func zoomUnderClip() {
        let world = World()
        world.useZoomLook()
        world.send(.setInputLive(.zoomWindow, true))
        world.send(.setLayerMedia(.clip, world.clip))
        #expect(world.look == World.clipLook)
        world.send(.setInputLive(.zoomWindow, false))
        #expect(world.look == World.clipLook)
        world.send(.clearLayer(.clip))
        #expect(world.look == World.base)
    }

    @Test("Chuỗi ngẫu nhiên không ai tự đổi Cảnh: F1 luôn về Cảnh ban đầu, mỗi chủ một bản ghi", arguments: 0..<40)
    func randomSequencesReturnToBase(seed: Int) {
        var rng = FuzzRandom(seed: UInt64(seed))
        let world = World()
        world.useZoomLook()
        world.library.provider.presentations[world.library.short.id]?.lookID = World.shortLook
        world.send(.loadPlan(planID: world.library.plan.id))
        for _ in 0..<60 {
            let layer = rng.pick(LayerKind.pinnable)
            switch Int.random(in: 0..<8, using: &rng) {
            case 0: world.send(.setLayerMedia(layer, rng.pick([world.clip, world.clipTwo, world.plain])))
            case 1: world.send(.clearLayer(layer))
            case 2: world.song(Int.random(in: 0..<3, using: &rng))
            case 3: world.short()
            case 4: world.send(.setInputLive(.zoomWindow, rng.chance(50)))
            case 5: world.send(.goLive(world.library.planItem(rng.pick([202, 205, 206])), slideIndex: 0))
            case 6: world.send(.next)
            default: world.send(.clearLayer(.slide))
            }
            let owners = world.state.attachedLooks.map(\.owner)
            #expect(Set(owners).count == owners.count)
            for case .layer(let pinned) in owners {
                #expect(world.state.pinnedMedia(pinned) != nil)
            }
            #expect(owners.filter { if case .source = $0 { true } else { false } }.count <= 1)
        }
        world.send(.setInputLive(.zoomWindow, false))
        world.send(.setLayerMedia(.clip, world.clip))
        world.send(.clearAll)
        #expect(world.look == World.base)
        #expect(world.state.attachedLooks.isEmpty)
    }

    // MARK: - Khôi phục, Xem thử

    @Test("Mở lại sau crash: trả đúng Cảnh trước; clip không còn thì về Cảnh trước ngay; bản ghi hỏng bị bỏ")
    func snapshot() throws {
        let world = World()
        world.song()
        world.send(.setLayerMedia(.clip, world.clip))
        let data = try ShowSnapshot(state: world.state, savedAt: world.clock.now, appBuild: "1").encoded()
        let decoded = try #require(ShowSnapshot.decode(data))
        let provider = world.library.provider
        let (state, _) = decoded.restoredState(provider: provider, now: world.clock.now)
        #expect(state.attachedLooks == world.state.attachedLooks)
        let again = ShowController(
            provider: provider, sink: RecordingSink(), resolver: FakeResolver(), log: InMemoryServiceLog(),
            clock: FakeClock(), state: state)
        again.send(.clearLayer(.clip))
        #expect(again.state.looks[.program] == World.songLook)
        again.send(.goLive(world.shortSource, slideIndex: 0))
        #expect(again.state.looks[.program] == World.base)

        provider.mediaURLs[world.clip] = nil
        let (without, _) = decoded.restoredState(provider: provider, now: world.clock.now)
        #expect(without.looks[.program] == World.songLook)
        #expect(without.attachedLooks.count == 1)

        let text = String(decoding: data, as: UTF8.self)
        let broken = text.replacingOccurrences(of: "\"attachedLooks\":[", with: "\"attachedLooks\":[7,{\"owner\":1},")
        #expect(broken != text)
        #expect(ShowSnapshot.decode(Data(broken.utf8))?.attachedLooks == decoded.attachedLooks)
    }

    @Test("Xem thử media có Cảnh đi kèm bằng đúng cảnh sau khi bấm")
    func previewMatches() {
        let world = World()
        world.library.provider.looks[World.clipLook]?.regions = [LookRegion(component: .clip)]
        world.song()
        let before = world.state
        for media in [world.clip, world.clipTwo, world.plain] {
            let preview = SceneResolver().previewScene(
                .layerMedia(.clip, media), target: .program, state: world.state, provider: world.library.provider,
                now: world.clock.now)
            #expect(world.state.layers == before.layers || media != world.clip)
            world.send(.setLayerMedia(.clip, media))
            var real = SceneResolver.replacingVideos(in: world.sink.outputs[world.sink.outputs.count - 1].program).0
            real.revision = preview.scene.revision
            real.transition = preview.scene.transition
            #expect(preview.scene == real)
        }
    }

    // MARK: - Tệp

    @Test("Tệp cũ không có Cảnh đi kèm: đọc ghi y nguyên; có thì khứ hồi; giá trị hỏng đọc thành không có")
    func coding() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var song = SampleLibrary().song
        #expect(!String(decoding: try encoder.encode(song), as: UTF8.self).contains("lookID"))
        song.lookID = World.songLook
        let songData = try encoder.encode(song)
        #expect(try JSONDecoder().decode(Presentation.self, from: songData) == song)
        let songBroken = String(decoding: songData, as: UTF8.self).replacingOccurrences(
            of: "\"\(World.songLook.uuidString)\"", with: "7")
        #expect(try JSONDecoder().decode(Presentation.self, from: Data(songBroken.utf8)).lookID == nil)

        var info = MediaAssetInfo(
            id: "b1b2b3b4b5b6", kind: .video, originalName: "a.mp4", fileExtension: "mp4",
            importedAt: Date(timeIntervalSince1970: 0))
        #expect(!String(decoding: try encoder.encode(info), as: UTF8.self).contains("lookID"))
        info.lookID = World.clipLook
        let infoData = try encoder.encode(info)
        #expect(try JSONDecoder().decode(MediaAssetInfo.self, from: infoData) == info)
        let infoBroken = String(decoding: infoData, as: UTF8.self).replacingOccurrences(
            of: "\"\(World.clipLook.uuidString)\"", with: "{\"a\":1}")
        #expect(try JSONDecoder().decode(MediaAssetInfo.self, from: Data(infoBroken.utf8)).lookID == nil)
    }

    @Test("So hai bản của bài: Cảnh đi kèm là một mục, lấy được của máy khác")
    func diff() {
        let mine = SampleLibrary().song
        var theirs = mine
        theirs.lookID = World.songLook
        let comparison = PresentationDiff.compare(mine: mine, theirs: theirs)
        #expect(comparison.fields.map(\.id) == ["look"])
        let now = Date(timeIntervalSince1970: 0)
        for (side, expected) in [(PresentationComparison.Side.mine, nil), (.theirs, World.songLook)] {
            let merged = PresentationDiff.merge(
                mine: mine, theirs: theirs, choices: .all(side, for: comparison), now: now)
            #expect(merged.lookID == expected)
        }
    }

    // MARK: - Kiểm tra trước buổi nhóm

    @Test("Kiểm tra: Cảnh đi kèm đã xoá báo một dòng theo mục; mục có Cảnh riêng thì không")
    func preflight() async throws {
        let fixture = try PreflightFixture()
        fixture.provider.presentations[fixture.library.song.id]?.lookID = World.gone
        let plain = PlanPresentationItem(id: fixedID(8401), presentationID: fixture.library.song.id)
        let own = PlanPresentationItem(
            id: fixedID(8402), presentationID: fixture.library.song.id, lookID: OutputLook.fullScreenID)
        let found = await fixture.report([.presentation(plain), .presentation(own)]).findings
            .filter { $0.kind == .missingAttachedLook }
        #expect(found.map(\.planItemID) == [fixedID(302), plain.id])
        #expect(found.first?.subject == World.gone.uuidString)
        #expect(found.first?.severity == .shouldFix)
    }
}
