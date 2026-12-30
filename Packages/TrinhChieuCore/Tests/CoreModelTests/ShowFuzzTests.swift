import Foundation
import Testing

@testable import CoreModel

// TR.1 mục 1: bộ thử lệnh ngẫu nhiên cho `ShowController` với bộ dựng cảnh thật. Cùng hạt giống thì cùng chuỗi lệnh
// trên mọi máy. Chạy dài: TRINHCHIEU_FUZZ_SEEDS (số hạt giống ngẫu nhiên), TRINHCHIEU_FUZZ_STEPS (số lệnh mỗi hạt).
// Tái hiện một lỗi: `ShowFuzz.replay(seed:steps:)` với hạt giống in trong log.

/// SplitMix64: bộ sinh số có hạt giống, giống nhau trên mọi máy.
struct FuzzRandom: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func chance(_ percent: Int) -> Bool {
        Int.random(in: 0..<100, using: &self) < percent
    }

    mutating func pick<T>(_ values: [T]) -> T {
        values[Int.random(in: 0..<values.count, using: &self)]
    }
}

/// Nơi nhận cảnh chỉ giữ lần giao cuối, để chạy hàng nghìn lệnh không tốn bộ nhớ.
@MainActor final class FuzzSink: SceneSink {
    var lastOutput: ScenePublication?
    var outputCount = 0

    func publishToOutputs(_ publication: ScenePublication) {
        lastOutput = publication
        outputCount += 1
    }

    func publishToPreview(_ publication: ScenePublication) {}
}

/// Thư viện mẫu, bộ dựng cảnh thật, đồng hồ giả, thêm một tệp âm thanh, một ảnh và Nguồn Zoom.
@MainActor final class FuzzWorld {
    let library = SampleLibrary()
    let sink = FuzzSink()
    let clock = FakeClock()
    let controller: ShowController
    let audio: MediaID = "fedcba987654"
    let image: MediaID = "0123456789ab"
    let missing: MediaID = "999999999999"
    /// Video thứ hai: chuỗi "Phát tiếp…" A, B, A với video mẫu (T1.19).
    let clip: MediaID = "b1b2b3b4b5b6"
    /// Video "Phát tiếp…" tới media đã mất.
    let brokenCue: MediaID = "c1c2c3c4c5c6"
    /// Bộ ba trang mang hành động và hẹn giờ 1 giây (TD.4): trang cuối về trang đầu, nên tự chạy vòng mãi.
    let loop: Presentation
    let macro: Macro
    let missingMacro = UUID(hashing: "fuzz:macro:missing")
    /// Chương trình có ba mục vòng (chờ, dừng, sang mục kế khi tới giờ) và giờ bắt đầu 60 giây sau lúc chạy (TD.6).
    let loopPlan: ServicePlan
    /// Bảng bấm nhanh có đủ loại ô, cả ô mất đích (TD.7).
    let board: QuickBoard
    /// Bài hát và media đang bị xoá khỏi thư viện (giả lập người dùng xoá giữa buổi).
    var removed = false

    init() {
        library.provider.mediaURLs[audio] = URL(fileURLWithPath: "/tmp/fedcba987654.mp3")
        library.provider.mediaURLs[image] = URL(fileURLWithPath: "/tmp/0123456789ab.png")
        library.provider.mediaURLs[clip] = URL(fileURLWithPath: "/tmp/b1b2b3b4b5b6.mp4")
        library.provider.mediaURLs[brokenCue] = URL(fileURLWithPath: "/tmp/c1c2c3c4c5c6.mov")
        let imported = Date(timeIntervalSince1970: 1_700_000_000)
        let chain: [(MediaID, EndAction)] = [
            (library.media, .cue(clip)), (clip, .cue(library.media)), (brokenCue, .cue(missing)),
        ]
        for (id, action) in chain {
            library.provider.mediaInfos[id] = MediaAssetInfo(
                id: id, kind: .video, originalName: id.rawValue, fileExtension: "mp4", duration: 30,
                importedAt: imported, endAction: action, hasAudio: true)
        }
        // T1.31: bài hát, một clip và một ảnh có Cảnh đi kèm; một clip có Cảnh đã xoá.
        let attachedIDs = OutputLook.BuiltIn.allCases.map(\.id)
        library.provider.presentations[library.song.id]?.lookID = attachedIDs[1]
        library.provider.mediaInfos[library.media]?.lookID = attachedIDs[2]
        library.provider.mediaInfos[clip]?.lookID = UUID(hashing: "fuzz:look:missing")
        library.provider.mediaInfos[image] = MediaAssetInfo(
            id: image, kind: .image, originalName: "anh", fileExtension: "png", importedAt: imported,
            lookID: attachedIDs[3])
        let crop = UnitRect(x: 0, y: 0.1, width: 1, height: 0.8)
        library.provider.inputs[.zoomWindow] = InputRef(id: .zoomWindow, crop: crop)
        let look = OutputLook.BuiltIn.allCases.map(\.id).first ?? UUID()
        macro = Macro(
            id: UUID(hashing: "fuzz:macro"), name: "Mở đầu",
            steps: [.setTimer(1, .countUp), .startTimer(1), .playAudio(missing, loop: false), .clearLayer(.overlay)])
        library.provider.macros[macro.id] = macro
        let first = Slide(
            id: UUID(hashing: "fuzz:loop:1"),
            actions: [
                .playAudio(audio, loop: true), .setLook(.program, lookID: look), .autoAdvance(after: 1, then: .next),
            ])
        let second = Slide(
            id: UUID(hashing: "fuzz:loop:2"),
            actions: [
                .runMacro(macro.id), .runMacro(missingMacro), .setLayerMedia(.background, missing),
                .autoAdvance(after: 1, then: .next),
            ])
        let third = Slide(
            id: UUID(hashing: "fuzz:loop:3"),
            actions: [.setLayerMedia(.overlay, image), .autoAdvance(after: 1, then: .firstSlideOfItem)])
        let group = SlideGroup(
            id: UUID(hashing: "fuzz:loop:group"), label: GroupLabel(kind: .custom, custom: "Thông báo"),
            slides: [first, second, third])
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        loop = Presentation(
            id: UUID(hashing: "fuzz:loop"), kind: .generic, title: "Thông báo", createdAt: created,
            modifiedAt: created, groups: [group])
        library.provider.presentations[loop.id] = loop
        // TA.6: nhịp trang của bộ thông báo theo đúng bản nhạc mà trang đầu phát, và một nhịp trỏ trang đã xoá.
        library.provider.pageTimingTracks = [
            PageTimingTrack(
                id: UUID(hashing: "fuzz:timing"), presentationID: loop.id, mediaID: audio, mediaDuration: 4,
                cues: [
                    .init(at: 0, slideID: first.id), .init(at: 1.5, slideID: second.id),
                    .init(at: 3, slideID: third.id),
                ], recordedAt: created),
            PageTimingTrack(
                id: UUID(hashing: "fuzz:timing:stale"), presentationID: loop.id, mediaID: audio,
                cues: [.init(at: 0, slideID: UUID(hashing: "fuzz:gone"))], recordedAt: created),
        ]
        let behaviors: [PlannedStartBehavior] = [.wait, .stop, .goNext]
        // Biến cục bộ: closure chưa được bắt `self` khi lớp chưa khởi tạo xong.
        let loopID = loop.id
        let music = PlanItemAudio(mediaID: audio, autoPlay: true, loop: true)
        var planItems: [ServicePlanItem] = behaviors.map { behavior in
            .presentation(
                PlanPresentationItem(
                    id: UUID(hashing: "fuzz:plan:\(behavior.rawValue)"), presentationID: loopID, audio: music,
                    atPlannedStart: behavior))
        }
        let songItem = PlanPresentationItem(
            id: UUID(hashing: "fuzz:plan:song"), presentationID: library.song.id, plannedDuration: 240,
            lookID: look,
            // TD.9: hành động khi vào mục đủ loại, cả đích đã mất; rời mục thì trả lại.
            entryActions: [
                .setLook(.broadcast, lookID: look), .setLayerMedia(.background, clip), .setInputLive(.zoomWindow, true),
                .setCaptionsVisible(.program, true), .setStageMessage("Mời đứng"), .setMediaMuted(true),
                .startItemCountdown(2), .playAudio(audio, loop: true), .setLayerMedia(.overlay, missing),
                .runMacro(macro.id), .setLedCountdown(slot: 2, style: nil),
            ])
        planItems.append(.presentation(songItem))
        // Mục thứ hai đặt lại một phần cùng thứ (nền, thông báo), không trả lại.
        let noticeItem = PlanPresentationItem(
            id: UUID(hashing: "fuzz:plan:notice"), presentationID: loopID,
            entryActions: [
                .setLayerMedia(.background, image), .setStageMessage(nil), .setInputLive(.zoomWindow, false),
            ],
            restoreOnLeave: false)
        planItems.append(.presentation(noticeItem))
        // Đồng hồ giả bắt đầu lúc 2027-01-15 08:00:00 UTC.
        loopPlan = ServicePlan(
            id: UUID(hashing: "fuzz:plan"), title: "Chúa Nhật", date: "2027-01-15", plannedStart: "08:01",
            items: planItems)
        library.provider.plans[loopPlan.id] = loopPlan
        let missingDocument = UUID(hashing: "fuzz:missing")
        let targets: [QuickTarget] = [
            .media(image, layer: .overlay), .media(audio, layer: .audio), .media(image, layer: .background),
            .media(missing, layer: .overlay), .media(audio, layer: .overlay),
            .slide(document: loopID, slideID: second.id), .slide(document: missingDocument, slideID: second.id),
            .document(library.song.id), .document(missingDocument), .macro(macro.id), .macro(missingMacro),
        ]
        let quickItems = targets.enumerated().map { index, target in
            QuickItem(id: UUID(hashing: "fuzz:quick:\(index)"), target: target)
        }
        board = QuickBoard(pinned: quickItems)
        controller = ShowController(
            provider: library.provider, sink: sink, resolver: SceneResolver(), log: InMemoryServiceLog(),
            clock: clock)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? utc.timeZone
        controller.calendar = utc
    }

    /// Xoá hoặc trả lại bài hát và video mẫu, rồi báo bộ điều khiển.
    func toggleLibrary() {
        removed.toggle()
        if removed {
            library.provider.presentations[library.song.id] = nil
            library.provider.mediaURLs[library.media] = nil
        } else {
            library.provider.presentations[library.song.id] = library.song
            library.provider.mediaURLs[library.media] = URL(fileURLWithPath: "/tmp/abcdef012345.mp4")
        }
        controller.send(.contentDidChange(ids: [library.song.id, library.media.contentUUID]))
    }
}

/// Bộ sinh lệnh: mọi case của `ShowCommand`, tham số trộn hợp lệ, không tồn tại và biên.
@MainActor enum FuzzCommands {
    /// Số loại lệnh. Thêm case vào `ShowCommand` mà quên ở đây thì `kind(of:)` không biên dịch.
    static let kindCount = 48

    /// Chỉ số loại của lệnh. `switch` vét cạn: trình biên dịch báo khi có case mới.
    static func kind(of command: ShowCommand) -> Int {
        switch command {
        case .loadPlan: return 0
        case .selectItem: return 1
        case .goLive: return 2
        case .next: return 3
        case .previous: return 4
        case .clearLayer: return 5
        case .clearAll: return 6
        case .setFreeze: return 7
        case .setRehearsal: return 8
        case .contentDidChange: return 9
        case .setLook: return 10
        case .setCaptionsRunning: return 11
        case .setCaptionsPaused: return 12
        case .setCaptionsVisible: return 13
        case .setCaptionLanguage: return 14
        case .setCaptionStyle: return 15
        case .updateCaptions: return 16
        case .clearCaptions: return 17
        case .setInputLive: return 18
        case .setMediaMuted: return 19
        case .setLocked: return 20
        case .playAudio: return 21
        case .setAudioPaused: return 22
        case .stopAudio: return 23
        case .seekAudio: return 24
        case .setAudioQueue: return 25
        case .advanceAudio: return 26
        case .setLayerMedia: return 27
        case .setTimer: return 28
        case .startTimer: return 29
        case .pauseTimer: return 30
        case .resetTimer: return 31
        case .runMacro: return 32
        case .setAutoAdvancePaused: return 33
        case .cancelAutoAdvance: return 34
        case .mediaDidEnd: return 35
        case .setLayerEndAction: return 36
        case .setStageMessage: return 37
        case .setStageInput: return 38
        case .restartLayerMedia: return 39
        case .setLayerMediaPaused: return 40
        case .seekLayerMedia: return 41
        case .setPageTiming: return 42
        case .resumePageTiming: return 43
        case .setLedCountdown: return 44
        case .setZoomRibbon: return 45
        case .setLayerInput: return 46
        case .flashStageMessage: return 47
        }
    }

    static let doubles: [Double] = [0, 0.3, 0.5, 1, 2.5, 3, 100, -1, -0.0, .nan, .infinity, -.infinity, 1e300]
    static let timerSlots: [Int] = [0, 1, 2, 4, 5, -1, Int.max]
    static let indexes: [Int] = [-1, 0, 1, 2, 3, 4, 5, 10_000, Int.min, Int.max]

    static func command(_ kind: Int, rng: inout FuzzRandom, world: FuzzWorld) -> ShowCommand {
        let library = world.library
        let bool = rng.chance(50)
        switch kind {
        case 0:
            return .loadPlan(planID: rng.pick([library.plan.id, UUID(hashing: "fuzz:\(rng.next())"), nil]))
        case 1:
            return .selectItem(source(&rng, world))
        case 2:
            return .goLive(source(&rng, world), slideIndex: rng.pick(indexes), runActions: rng.chance(80))
        case 3:
            return .next
        case 4:
            return .previous
        case 5:
            return .clearLayer(rng.pick(LayerKind.allCases), fade: rng.pick([nil] + doubles.map { $0 }))
        case 6:
            return .clearAll
        case 7:
            return .setFreeze(bool)
        case 8:
            return .setRehearsal(bool)
        case 9:
            let many = Set((0..<200).map { UUID(hashing: "fuzz:id:\($0)") })
            let ids: Set<UUID> = rng.pick([[], [library.song.id], [library.short.id, library.theme.id], many])
            return .contentDidChange(ids: ids)
        case 10:
            let looks = OutputLook.BuiltIn.allCases.map(\.id) + [UUID(hashing: "fuzz:look")]
            return .setLook(rng.pick(OutputTarget.allCases), lookID: rng.pick(looks))
        case 11:
            return .setCaptionsRunning(bool)
        case 12:
            return .setCaptionsPaused(bool)
        case 13:
            return .setCaptionsVisible(rng.pick(OutputTarget.allCases), bool)
        case 14:
            let language = rng.pick(["vi", "en", "", String(repeating: "x", count: 1_000)])
            return .setCaptionLanguage(rng.pick(OutputTarget.allCases), language)
        case 15:
            return .setCaptionStyle(rng.pick(OutputTarget.allCases), rng.pick(CaptionStyle.allCases))
        case 16:
            let long = Array(repeating: "Ha-lê-lu-gia", count: 1_000)
            let lines: [String: [String]] = rng.pick([
                [:], ["vi": ["A-men"]], ["vi": ["Dòng một", "Dòng hai"], "en": ["Amen"]], ["vi": [""]],
                ["vi": long],
            ])
            return .updateCaptions(CaptionFrameSnapshot(lines: lines))
        case 17:
            return .clearCaptions
        case 18:
            return .setInputLive(rng.pick([.zoomWindow, InputSourceID(rawValue: "camera-khong-co")]), bool)
        case 19:
            return .setMediaMuted(bool)
        case 20:
            return .setLocked(bool)
        case 21:
            return .playAudio(media(&rng, world), loop: bool)
        case 22:
            return .setAudioPaused(bool)
        case 23:
            return .stopAudio(fade: rng.pick(doubles))
        case 24:
            return .seekAudio(to: rng.pick(doubles))
        case 25:
            let queue: [MediaID] = rng.pick([
                [], [world.audio], Array(repeating: world.audio, count: 1_000),
                [world.audio, world.missing, library.media, world.image],
            ])
            return .setAudioQueue(queue)
        case 26:
            let current = world.controller.state.audio?.playbackID
            return .advanceAudio(playbackID: rng.chance(70) ? current ?? UUID() : UUID(hashing: "fuzz:play"))
        case 27:
            let layer = rng.pick([LayerKind.background, .overlay, .slide, .message])
            let id: MediaID? = rng.chance(20) ? nil : media(&rng, world)
            return .setLayerMedia(layer, id)
        case 28:
            let setup = rng.pick([
                TimerSetup.countUp, .countdown(duration: rng.pick(doubles)),
                .countdownTo(hour: rng.pick([0, 9, 23, 24, -1]), minute: rng.pick([0, 30, 59, 60])),
            ])
            return .setTimer(rng.pick(timerSlots), setup)
        case 29:
            return .startTimer(rng.pick(timerSlots))
        case 30:
            return .pauseTimer(rng.pick(timerSlots))
        case 31:
            return .resetTimer(rng.pick(timerSlots))
        case 32:
            return .runMacro(rng.pick([world.macro.id, world.missingMacro]))
        case 33:
            return .setAutoAdvancePaused(bool)
        case 34:
            return .cancelAutoAdvance
        case 35:
            // Lần phát đang sống (70%) hoặc tín hiệu cũ; hỏng hẳn 20%.
            let scenes = [world.sink.lastOutput?.program, world.sink.lastOutput?.broadcast].compactMap { $0 }
            let live = SceneResolver.livePlaybacks(
                state: world.controller.state, provider: library.provider, scenes: scenes)
            let stale = UUID(hashing: "fuzz:ended:\(rng.next() % 4)")
            let id = rng.chance(70) ? (live.isEmpty ? stale : rng.pick(live).playbackID) : stale
            return .mediaDidEnd(playbackID: id, failed: rng.chance(20))
        case 39:
            return .restartLayerMedia(rng.pick(LayerKind.allCases))
        case 40:
            // Phần lớn vào lớp ghim được (T1.22), đôi khi lớp sai.
            let layer = rng.chance(85) ? rng.pick(LayerKind.pinnable) : rng.pick(LayerKind.allCases)
            return .setLayerMediaPaused(layer, bool)
        case 41:
            // T1.24: phần lớn vào lớp ghim được, đích trộn hợp lệ, âm, rất lớn, không hữu hạn.
            let layer = rng.chance(85) ? rng.pick(LayerKind.pinnable) : rng.pick(LayerKind.allCases)
            return .seekLayerMedia(layer, to: rng.pick(doubles))
        case 42:
            let ids: [UUID?] = [nil, UUID(hashing: "fuzz:timing"), UUID(hashing: "fuzz:timing:stale"), UUID()]
            return .setPageTiming(trackID: rng.pick(ids))
        case 43:
            return .resumePageTiming
        case 44:
            // TB.5: khe đúng, sai, gỡ; kiểu dựng sẵn, lạ, không chọn.
            let styles: [UUID?] = [nil, CountdownStyle.center.id, CountdownStyle.band.id, UUID(hashing: "fuzz:style")]
            return .setLedCountdown(slot: rng.pick([nil] + timerSlots.map { Optional($0) }), style: rng.pick(styles))
        case 45:
            // TB.6: Dải Zoom bật tắt, có khi chưa vào phòng.
            return .setZoomRibbon(rng.pick([true, false]))
        case 46:
            // T1.27: nguồn vào lên Zoom, Nền, Lớp phủ, cả lớp không nhận nguồn; nguồn có, lạ, gỡ.
            let inputs: [InputSourceID?] = [nil, .zoomWindow, InputSourceID("fuzz-missing")]
            return .setLayerInput(rng.pick(LayerKind.allCases), rng.pick(inputs))
        case 47:
            // Lời nhắn nhấp nháy (30/12): bật, tắt, có khi chưa có lời nhắn.
            return .flashStageMessage(rng.pick([true, false]))
        case 38:
            return .setStageInput(rng.pick(StageInputMode.allCases))
        case 37:
            return .setStageMessage(rng.pick([nil, "", "  ", "Còn 5 phút", String(repeating: "Dài ", count: 100)]))
        default:
            let layer = rng.pick([LayerKind.background, .overlay, .slide])
            let action = rng.pick([nil, EndAction.loop, .hold, .clear, .cue(world.clip), .cue(world.missing)])
            return .setLayerEndAction(layer, action)
        }
    }

    static func media(_ rng: inout FuzzRandom, _ world: FuzzWorld) -> MediaID {
        rng.pick([world.audio, world.image, world.library.media, world.missing, "", world.clip, world.brokenCue])
    }

    static func source(_ rng: inout FuzzRandom, _ world: FuzzWorld) -> LiveSource {
        let library = world.library
        let items = (201...207).map { library.planItem($0) }
        let others: [LiveSource] = [
            library.songSource, .presentation(id: library.short.id, arrangementID: nil),
            .presentation(id: library.song.id, arrangementID: UUID(hashing: "fuzz:arrangement")),
            .presentation(id: UUID(hashing: "fuzz:missing"), arrangementID: nil),
            .planItem(planID: UUID(hashing: "fuzz:plan"), itemID: fixedID(202)),
            .scripture(translation: "vi1925", reference: "Giăng 3:16"), .scripture(translation: "", reference: ""),
            .media(library.media), .media(world.image), .media(world.audio), .media(world.missing),
            .presentation(id: world.loop.id, arrangementID: nil), .presentation(id: world.loop.id, arrangementID: nil),
        ]
        let loopItems = world.loopPlan.items.map { LiveSource.planItem(planID: world.loopPlan.id, itemID: $0.id) }
        return rng.pick(items + others + loopItems)
    }
}

/// Lỗi bất biến tìm được: đủ để dán vào một test tái hiện.
struct FuzzFailure: CustomStringConvertible {
    var seed: UInt64
    var step: Int
    var message: String
    var recent: [ShowCommand]

    var description: String {
        let encoder = ShowCommand.makeEncoder()
        let lines = recent.map { command in
            (try? encoder.encode(command)).map { String(decoding: $0, as: UTF8.self) } ?? "\(command)"
        }
        return "Hạt giống \(seed), lệnh thứ \(step): \(message)\n20 lệnh cuối:\n" + lines.joined(separator: "\n")
    }
}

@MainActor enum ShowFuzz {
    /// Chạy `steps` lệnh với hạt giống `seed`; `nil` khi mọi bất biến đúng. Nhường luồng chính mỗi 100 lệnh để các
    /// test khác chạy song song trên luồng chính (đồng hồ thật, nhịp mỗi giây) không bị bỏ đói.
    static func replay(seed: UInt64, steps: Int) async -> FuzzFailure? {
        var rng = FuzzRandom(seed: seed)
        let world = FuzzWorld()
        var recent: [ShowCommand] = []
        for step in 0..<steps {
            if step.isMultiple(of: 100) {
                await Task.yield()
            }
            if rng.chance(10) {
                world.clock.advance(by: Double(Int.random(in: 0...50, using: &rng)) / 10)
            }
            if rng.chance(10) {
                // Nhịp nhanh của nhịp trang (TA.6), như giao diện gọi 10 lần mỗi giây.
                let before = snapshot(world)
                world.controller.tickPageTiming()
                if let problem = checkOutputs(world, before: before, command: nil) {
                    return FuzzFailure(seed: seed, step: step, message: "sau nhịp trang: " + problem, recent: recent)
                }
            }
            if rng.chance(10) {
                let before = snapshot(world)
                world.controller.tick()
                if let problem = checkOutputs(world, before: before, command: nil) {
                    return FuzzFailure(seed: seed, step: step, message: "sau tick: " + problem, recent: recent)
                }
            }
            if rng.chance(2) {
                world.toggleLibrary()
            }
            if rng.chance(5), let problem = tapQuickBoard(world, rng: &rng, recent: &recent) {
                return FuzzFailure(seed: seed, step: step, message: "ô bấm nhanh: " + problem, recent: recent)
            }
            let kind = Int.random(in: 0..<FuzzCommands.kindCount, using: &rng)
            let command = FuzzCommands.command(kind, rng: &rng, world: world)
            recent.append(command)
            if recent.count > 20 {
                recent.removeFirst()
            }
            let before = snapshot(world)
            let result = world.controller.send(command)
            let deep = step % 10 == 0 || step == steps - 1
            if let problem = check(world, before: before, command: command, result: result, deep: deep) {
                return FuzzFailure(seed: seed, step: step, message: problem, recent: recent)
            }
            if step % 100 == 99, !world.removed, let problem = checkSnapshot(world) {
                return FuzzFailure(seed: seed, step: step, message: "ảnh chụp: " + problem, recent: recent)
            }
        }
        return nil
    }

    /// Bấm một ô ngẫu nhiên của Bảng bấm nhanh (TD.7): lệnh đi qua đúng bộ bất biến của lệnh bấm tay.
    static func tapQuickBoard(_ world: FuzzWorld, rng: inout FuzzRandom, recent: inout [ShowCommand]) -> String? {
        let provider = world.library.provider
        let slots = QuickBoardResolver.slots(
            board: world.board, plan: world.loopPlan, provider: provider, state: world.controller.state,
            limit: QuickBoard.maxPinned)
        guard !slots.isEmpty else {
            return nil
        }
        let slot = rng.pick(slots)
        for command in QuickBoardResolver.commands(for: slot, state: world.controller.state, provider: provider) {
            recent.append(command)
            if recent.count > 20 {
                recent.removeFirst()
            }
            let before = snapshot(world)
            let result = world.controller.send(command)
            if let problem = check(world, before: before, command: command, result: result, deep: false) {
                return problem
            }
        }
        return nil
    }

    struct Snapshot {
        var state: ShowState
        var output: ScenePublication?
        var outputCount: Int
    }

    static func snapshot(_ world: FuzzWorld) -> Snapshot {
        Snapshot(state: world.controller.state, output: world.sink.lastOutput, outputCount: world.sink.outputCount)
    }

    /// Các bất biến của TR.1 mục 1. Trả mô tả lỗi đầu tiên, hoặc `nil`.
    static func check(
        _ world: FuzzWorld, before: Snapshot, command: ShowCommand, result: CommandResult, deep: Bool
    ) -> String? {
        let state = world.controller.state
        if let problem = checkState(state) {
            return problem
        }
        if deep, let problem = checkCoding(command) {
            return problem
        }
        if case .ignored = result {
            // Ngoại lệ có chủ đích: bấm xoá lần hai khi đang mờ thì bỏ mốc mờ (TD.3).
            var expected = before.state
            var actual = state
            expected.lastClear = nil
            actual.lastClear = nil
            if expected != actual {
                return "lệnh bị bỏ qua (\(result)) nhưng trạng thái đổi"
            }
        }
        if let problem = checkOutputs(world, before: before, command: command) {
            return problem
        }
        if let problem = checkPause(world, before: before) {
            return problem
        }
        if deep, let output = world.sink.lastOutput {
            do {
                _ = try JSONEncoder().encode(output)
            } catch {
                return "cảnh không mã hoá JSON được: \(error)"
            }
        }
        return nil
    }

    /// T1.22 bất biến (a), (b): mốc tạm dừng chỉ có ở lớp đang ghim đúng lần phát, lần phát chưa hết; vị trí hữu hạn.
    static func checkTransport(_ state: ShowState) -> String? {
        for (layer, transport) in state.layerTransport {
            guard LayerKind.pinnable.contains(layer), state.transport(of: layer) == transport else {
                return "mốc tạm dừng ở lớp \(layer) không thuộc lần phát đang ghim"
            }
            if state.endedPlaybacks.contains(transport.playbackID) {
                return "lần phát \(transport.playbackID) vừa đã hết vừa có mốc tạm dừng"
            }
            if !transport.offset.isFinite || transport.offset < 0 {
                return "vị trí tạm dừng \(transport.offset)"
            }
        }
        return nil
    }

    /// T1.22 bất biến (c), (d): cảnh vừa xuất đánh dấu dừng đúng các video đang dừng; vị trí video ghim không lùi
    /// khi lần phát giữ nguyên.
    static func checkPause(_ world: FuzzWorld, before: Snapshot) -> String? {
        let state = world.controller.state
        let now = world.clock.now
        for layer in LayerKind.pinnable {
            guard case .media(let id, let since)? = state.layers[layer],
                before.state.layers[layer] == .media(id, startedAt: since),
                let old = before.state.pinnedPosition(layer, at: now),
                let new = state.pinnedPosition(layer, at: now),
                // Tua (T1.24) được lùi: chỉ xét khi mã tua không đổi.
                before.state.layerTransport[layer]?.seekID == state.layerTransport[layer]?.seekID
            else {
                continue
            }
            if new + 1e-6 < old {
                return "vị trí video lớp \(layer) lùi từ \(old) về \(new)"
            }
        }
        guard world.sink.outputCount > before.outputCount, !state.isFrozen, !state.isRehearsal,
            let output = world.sink.lastOutput
        else {
            return nil
        }
        let paused = SceneResolver.pausedVideos(state: state)
        let seeks = SceneResolver.seekedVideos(state: state)
        for layer in output.program.layers {
            for case .video(let video, _, _) in layer.items {
                // T1.24 bất biến (f): cảnh mang đúng lần tua còn hiệu lực của lần phát.
                if video.seek?.id != seeks[video.playbackID]?.id {
                    return "video \(video.playbackID) có lần tua \(String(describing: video.seek?.id)) khác mốc"
                }
                if let position = paused[video.playbackID], video.pausedAt != position {
                    let shown = String(describing: video.pausedAt)
                    return "video \(video.playbackID) đang dừng mà cảnh có pausedAt \(shown)"
                }
                if paused[video.playbackID] == nil, video.pausedAt != nil {
                    return "video \(video.playbackID) đang chạy mà cảnh đánh dấu dừng"
                }
            }
        }
        return nil
    }

    /// Bất biến 2: lệnh mã hoá JSON rồi giải mã ra đúng lệnh đó. Lệnh mang số không hữu hạn (`nan`, vô cực) không
    /// mã hoá được JSON (bộ mã hoá ném lỗi), nên cũng không thể tới từ remote hay tệp: bỏ qua.
    static func checkCoding(_ command: ShowCommand) -> String? {
        guard let data = try? ShowCommand.makeEncoder().encode(command) else {
            let text = "\(command)"
            return text.contains("nan") || text.contains("inf") ? nil : "lệnh không mã hoá JSON được: \(text)"
        }
        guard let decoded = try? JSONDecoder().decode(ShowCommand.self, from: data) else {
            return "lệnh không giải mã lại được: " + String(decoding: data, as: UTF8.self)
        }
        return decoded == command ? nil : "lệnh giải mã lại khác: " + String(decoding: data, as: UTF8.self)
    }

    /// TR.2: ảnh chụp mã hoá, giải mã, mở lại ra đúng trạng thái gốc đã áp quy tắc "không khôi phục". Chỉ chạy khi thư
    /// viện còn đủ (không có gì để bỏ).
    static func checkSnapshot(_ world: FuzzWorld) -> String? {
        let state = world.controller.state
        let savedAt = world.clock.now
        let snapshot = ShowSnapshot(state: state, savedAt: savedAt, appBuild: "fuzz")
        guard let data = try? snapshot.encoded() else {
            return "không mã hoá được"
        }
        guard let decoded = ShowSnapshot.decode(data), decoded == snapshot else {
            return "giải mã lại khác: " + String(decoding: data, as: UTF8.self)
        }
        let now = savedAt.addingTimeInterval(30)
        let (restored, dropped) = decoded.restoredState(provider: world.library.provider, now: now)
        guard dropped.isEmpty else {
            return "thư viện còn đủ mà vẫn bỏ \(dropped)"
        }
        let expected = SnapshotExpectation.restored(from: state, savedAt: savedAt, now: now)
        guard restored == expected else {
            return "mở lại khác trạng thái gốc:\n  gốc: \(expected)\n  mở lại: \(restored)"
        }
        return checkState(restored)
    }

    static func checkState(_ state: ShowState) -> String? {
        if let problem = checkTransport(state) {
            return problem
        }
        if let run = state.pageTiming, state.audio?.playbackID != run.playbackID {
            // TA.6: nhịp trang chỉ sống cùng lần phát của nó.
            return "nhịp trang theo lần phát \(run.playbackID) mà lớp Âm thanh là \(String(describing: state.audio))"
        }
        // T1.31: mỗi thứ mang Cảnh đi kèm một bản ghi; lớp có bản ghi thì còn media ghim; tối đa một nguồn chiếu.
        let owners = state.attachedLooks.map(\.owner)
        if Set(owners).count != owners.count {
            return "Cảnh đi kèm ghi hai lần cho một thứ: \(state.attachedLooks)"
        }
        var sources = 0
        for owner in owners {
            switch owner {
            case .source: sources += 1
            case .layer(let layer):
                if state.pinnedMedia(layer) == nil {
                    return "lớp \(layer) không còn media mà chưa trả Cảnh: \(state.attachedLooks)"
                }
            }
        }
        if sources > 1 {
            return "hai nguồn chiếu cùng giữ Cảnh đi kèm: \(state.attachedLooks)"
        }
        if let restore = state.itemRestore {
            // TD.9: bản trả lại chỉ có khi mục thật sự đổi gì đó, mỗi khoá một lần, giá trị trước khác giá trị mục đặt.
            let keys = restore.changes.map(\.key)
            if keys.isEmpty || Set(keys).count != keys.count
                || restore.changes.contains(where: { $0.before == $0.after })
            {
                return "bản trả lại khi rời mục không hợp lệ: \(restore)"
            }
        }
        if let live = state.live {
            guard case .slide(let slideID)? = state.layers[.slide], slideID == live.slideID else {
                let layer = String(describing: state.layers[.slide])
                return "đang chiếu trang \(live.slideID) nhưng lớp trang chiếu là \(layer)"
            }
        } else if state.layers[.slide] != nil {
            return "không có trang đang chiếu nhưng lớp trang chiếu không trống"
        }
        // T1.27: nguồn vào chỉ ở lớp Zoom, Nền, Lớp phủ; một nguồn một lớp. Lớp Zoom chỉ mang đúng nguồn đang ghim.
        var inputLayers: [InputSourceID: LayerKind] = [:]
        for (kind, layer) in state.layers {
            guard case .input(let ref) = layer else { continue }
            if ![.zoom, .background, .overlay].contains(kind) {
                return "nguồn vào \(ref.id) nằm ở lớp \(kind)"
            }
            if let other = inputLayers.updateValue(kind, forKey: ref.id) {
                return "nguồn vào \(ref.id) ở hai lớp \(other) và \(kind)"
            }
        }
        if case .input? = state.layers[.background] {
            switch state.backgroundUnderInput {
            case .media?, .input?: return "nền dưới nguồn vào không phải nền trang"
            default: break
            }
        }
        switch state.layers[.zoom] {
        case .input(let ref)?:
            if state.pinnedInput != ref {
                return "lớp Zoom \(ref.id) khác nguồn đang ghim \(String(describing: state.pinnedInput?.id))"
            }
        case nil:
            if state.pinnedInput != nil {
                return "đang ghim nguồn mà lớp Zoom trống"
            }
        case let other?:
            return "lớp Zoom mang \(other)"
        }
        if state.audioQueue.count > ShowState.maxAudioQueue {
            return "hàng chờ âm thanh \(state.audioQueue.count) bản"
        }
        if let audio = state.audio {
            if !audio.offset.isFinite || audio.offset < 0 {
                return "vị trí âm thanh \(audio.offset)"
            }
            if !audio.startedAt.timeIntervalSinceReferenceDate.isFinite {
                return "mốc phát âm thanh không hữu hạn"
            }
            if let until = audio.fadeOutUntil, !until.timeIntervalSinceReferenceDate.isFinite {
                return "mốc mờ dần âm thanh không hữu hạn"
            }
        }
        if let auto = state.autoAdvance {
            let range = 0...SlideAction.autoAdvanceRange.upperBound
            guard auto.remaining.isFinite, range.contains(auto.remaining) else {
                return "hẹn giờ tự sang trang còn \(auto.remaining) giây"
            }
            if auto.isPausedByUser, !auto.isPaused {
                return "hẹn giờ bị người trực tạm dừng mà vẫn chạy"
            }
            if state.isFrozen, !auto.isPaused {
                return "đang Đóng băng mà hẹn giờ vẫn chạy"
            }
        }
        if state.failedActions.count > ShowController.maxActionCommands + SlideAction.maxPerSlide {
            return "\(state.failedActions.count) cảnh báo hành động"
        }
        if let clear = state.lastClear, !clear.duration.isFinite || clear.duration < 0 {
            return "thời lượng mờ khi xoá \(clear.duration)"
        }
        for (slot, timer) in state.timers {
            guard TimerState.slots.contains(slot), timer.accumulated.isFinite, timer.accumulated >= 0 else {
                return "đồng hồ \(slot) sai: \(timer)"
            }
            if case .countdown(let duration) = timer.setup, !TimerSetup.durationRange.contains(duration) {
                return "đồng hồ \(slot) thời lượng \(duration)"
            }
        }
        return nil
    }

    static func checkOutputs(_ world: FuzzWorld, before: Snapshot, command: ShowCommand?) -> String? {
        let state = world.controller.state
        guard let output = world.sink.lastOutput else {
            return nil
        }
        if world.sink.outputCount != before.outputCount {
            for scene in [output.program, output.broadcast, output.stage] {
                if let problem = checkScene(scene) {
                    return problem
                }
            }
        }
        let unfreezes: Bool
        if case .setFreeze(false)? = command {
            unfreezes = true
        } else if case .setRehearsal(false)? = command {
            unfreezes = true
        } else {
            unfreezes = false
        }
        let held = (before.state.isFrozen && state.isFrozen) || (before.state.isRehearsal && state.isRehearsal)
        if held, !unfreezes, let previous = before.output?.program, previous != output.program {
            return "đang Đóng băng hoặc Tập dượt mà đầu ra chính đổi"
        }
        return nil
    }

    static func checkScene(_ scene: RenderScene) -> String? {
        if scene.layers.count > LookEditing.maximumRegions {
            return "cảnh có \(scene.layers.count) lớp"
        }
        if !scene.transition.duration.isFinite || scene.transition.duration < 0 {
            return "chuyển cảnh \(scene.transition.duration) giây"
        }
        for layer in scene.layers {
            for item in layer.items {
                let frame = item.frame
                let values = [frame.x, frame.y, frame.width, frame.height]
                if !values.allSatisfy(\.isFinite) || frame.width < 0 || frame.height < 0 {
                    return "khung không hợp lệ \(values) ở lớp \(layer.kind)"
                }
            }
            if let effects = layer.effects {
                let values = [effects.opacity, effects.blurRadius, effects.cornerRadius]
                if !values.allSatisfy(\.isFinite) {
                    return "bộ lọc không hữu hạn \(values)"
                }
            }
        }
        return nil
    }

    /// Hạt giống cho một lần chạy: 20 hạt cố định (TRINHCHIEU_FUZZ_LIMIT giữ N hạt đầu, dùng khi chạy dưới TSan);
    /// TRINHCHIEU_FUZZ_SEEDS thì từng ấy hạt ngẫu nhiên.
    static func seeds() -> [UInt64] {
        let environment = ProcessInfo.processInfo.environment
        guard let text = environment["TRINHCHIEU_FUZZ_SEEDS"], let count = Int(text), count > 0 else {
            let fixed = (1...20).map { UInt64($0) * 7_919 }
            let limit = environment["TRINHCHIEU_FUZZ_LIMIT"].flatMap { Int($0) } ?? fixed.count
            return Array(fixed.prefix(max(limit, 1)))
        }
        var generator = SystemRandomNumberGenerator()
        return (0..<count).map { _ in generator.next() }
    }

    static func steps() -> Int {
        let text = ProcessInfo.processInfo.environment["TRINHCHIEU_FUZZ_STEPS"] ?? ""
        return Int(text).flatMap { $0 > 0 ? $0 : nil } ?? 5_000
    }
}

@MainActor @Suite("TR.1: bộ thử lệnh ngẫu nhiên cho ShowController")
struct ShowFuzzTests {
    @Test("Bộ sinh lệnh sinh được mọi loại lệnh của ShowCommand")
    func generatorCoversEveryCommand() {
        var rng = FuzzRandom(seed: 42)
        let world = FuzzWorld()
        for kind in 0..<FuzzCommands.kindCount {
            let command = FuzzCommands.command(kind, rng: &rng, world: world)
            #expect(FuzzCommands.kind(of: command) == kind)
        }
    }

    @Test("Cùng hạt giống thì cùng chuỗi lệnh")
    func deterministic() {
        var first = FuzzRandom(seed: 7)
        var second = FuzzRandom(seed: 7)
        let world = FuzzWorld()
        for _ in 0..<200 {
            let kind = Int.random(in: 0..<FuzzCommands.kindCount, using: &first)
            #expect(kind == Int.random(in: 0..<FuzzCommands.kindCount, using: &second))
            let a = FuzzCommands.command(kind, rng: &first, world: world)
            let b = FuzzCommands.command(kind, rng: &second, world: world)
            #expect(FuzzCommands.kind(of: a) == FuzzCommands.kind(of: b))
        }
    }

    @Test("Mọi hạt giống chạy hết mà không phạm bất biến")
    func fuzz() async {
        let steps = ShowFuzz.steps()
        for seed in ShowFuzz.seeds() {
            FileHandle.standardError.write(Data("THỬ LỆNH NGẪU NHIÊN: hạt giống \(seed), \(steps) lệnh\n".utf8))
            if let failure = await ShowFuzz.replay(seed: seed, steps: steps) {
                Issue.record("\(failure)")
            }
        }
    }
}
