import Foundation
import Observation

/// Tóm tắt một Cảnh đèn cho giao diện.
public struct SceneSummary: Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var stacking: LightScene.Stacking
    public var swatches: [GroupSwatch]
    /// Số vấn đề mức Chặn và Nên sửa.
    public var issueCount: Int

    public init(id: UUID, name: String, stacking: LightScene.Stacking, swatches: [GroupSwatch], issueCount: Int) {
        self.id = id
        self.name = name
        self.stacking = stacking
        self.swatches = swatches
        self.issueCount = issueCount
    }
}

/// Một lượt đang chạy, cho giao diện tự tính tiến độ theo ``LightingClock``.
public struct RunSummary: Sendable, Hashable, Identifiable {
    public var id: UUID
    public var sceneID: UUID
    public var name: String
    public var startedAt: Double
    public var fadeIn: Double
    public var releasingSince: Double?
    public var fadeOut: Double
    /// Cảnh gốc đã bị xoá.
    public var sceneDeleted: Bool
}

/// Trạng thái chỉ đọc của mảng đèn cho giao diện (TL.3 mục 6). Giá trị đang ra từng đèn đọc ở `LightingMeter`.
public struct LightingState: Sendable, Hashable {
    public var scenes: [SceneSummary] = []
    public var base: RunSummary?
    public var overlays: [RunSummary] = []
    public var grandMaster: Double = 1
    public var isBlackout = false
    public var isPreviewing = false
    public var rigIssues: [RigIssue] = []
    /// Lời mời "Cảnh đèn lần trước: …" khi sổ đã cũ (mục 7.3).
    public var recoveryOffer: String?
    /// Lúc ghi sổ của lời mời (ô Đèn: "Đóng lúc 21:40 hôm qua").
    public var recoverySavedAt: Date?
    /// Ghi chú gần nhất, mới sau; tối đa 20.
    public var notes: [LightingNote] = []

    public init() {}
}

/// Cách thoát Hệ thống với đèn.
public enum LightingExitMode: Sendable, Hashable {
    /// Giữ nguyên đèn (dây USB-DMX giữ khung cuối).
    case hold
    /// Chạy một cảnh (thường là "Cảnh nghỉ") rồi mới thoát.
    case fadeTo(UUID)
}

/// Bộ điều phối của mảng đèn (TL.3 mục 6): nhận lệnh, chạy ``LightingReducer``, giao ảnh chụp cho vòng gửi, ghi tệp và
/// sổ ở nền. Không đọc ghi đĩa trên luồng gọi ``send(_:)``; lỗi thành ``LightingNote``, không ném.
@MainActor @Observable
public final class LightingController {
    public static let maxNotes = 20
    /// Ghi lại sổ định kỳ khi đang có nguồn, để buổi nhóm dài không làm sổ "cũ".
    public static let journalRefreshInterval: Double = 15 * 60

    public private(set) var state = LightingState()

    @ObservationIgnored private let clock: any LightingClock
    @ObservationIgnored private let sink: any LightingSnapshotSink
    @ObservationIgnored private let store: (any LightingStoring)?
    @ObservationIgnored private let journal: (any LightingJournaling)?
    @ObservationIgnored private var playback = LightingPlayback()
    @ObservationIgnored private var context: LightingContext
    @ObservationIgnored private var revision: UInt64 = 0
    /// Đã giao ảnh chụp đầu tiên (quy tắc an toàn 2).
    @ObservationIgnored private var armed = false
    @ObservationIgnored private var lastSources: [ActiveSource] = []
    @ObservationIgnored private var lastJournal: LightingJournalEntry?
    @ObservationIgnored private var lastJournalAt = -Double.infinity
    @ObservationIgnored private var recoveryEntry: LightingJournalEntry?
    /// Tóm tắt cảnh và vấn đề giàn chỉ tính lại khi cảnh, giàn hay loại đèn đổi (giữ mỗi lệnh dưới 1 ms).
    @ObservationIgnored private var catalogDirty = true

    public init(
        clock: any LightingClock, sink: any LightingSnapshotSink, store: (any LightingStoring)?,
        journal: (any LightingJournaling)?
    ) {
        self.clock = clock
        self.sink = sink
        self.store = store
        self.journal = journal
        context = LightingContext(
            now: clock.now(), rig: LightRig(name: ""), profiles: BuiltInProfiles.byID, scenes: [:])
    }

    /// Trạng thái phát hiện tại (cho test và chẩn đoán).
    public var currentPlayback: LightingPlayback { playback }

    /// Giàn đèn đang dùng.
    public var rig: LightRig { context.rig }

    /// Loại đèn đang dùng (dựng sẵn và của thư viện).
    public var profiles: RigValidator.ProfileLookup { context.profiles }

    /// Các cảnh đã nạp, theo mã.
    public var scenes: [UUID: LightScene] { context.scenes }

    /// Đọc giàn, loại đèn, cảnh, sổ; quyết khôi phục (mục 7.3). Sổ đọc ở nền, không đọc đĩa trên luồng chính.
    /// - Parameter recovery: `.offerOnly` khi bạn tự tắt công tắc rồi bật lại (TL.5 mục 3.2): chỉ mời, không tự gửi.
    public func load(now: Date, recovery: LightingRecovery.Policy = .automatic) async {
        if let store {
            let library = await store.load()
            context.rig = library.rig ?? LightRig(name: LightingUIText.t("Giàn đèn"))
            context.profiles = library.allProfiles
            context.scenes = Dictionary(library.scenes.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            appendNotes(library.notes.map { .storage($0) })
            catalogDirty = true
        }
        var entry: LightingJournalEntry?
        if let journal { entry = await Task.detached(priority: .userInitiated) { journal.read() }.value }
        switch LightingRecovery.decide(entry: entry, now: now, clock: clock.now(), policy: recovery) {
        case .restore(let restored):
            playback = restored
            if let name = restored.base?.name { appendNotes([.restored(name)]) }
        case .offer(let name):
            recoveryEntry = entry
            state.recoveryOffer = name
            state.recoverySavedAt = entry?.savedAt
        case .nothing:
            break
        }
        revision &+= 1
        publish()
    }

    /// Chạy một lệnh. Trả các ghi chú của lệnh.
    @discardableResult
    public func send(_ command: LightingCommand) -> [LightingNote] {
        context.now = clock.now()
        var notes: [LightingNote] = []
        var effects: [LightingEffect] = []
        switch command {
        case .restoreLastSession:
            playback = LightingReducer.settle(playback, now: context.now)
            if let entry = recoveryEntry {
                restore(entry)
                recoveryEntry = nil
                state.recoveryOffer = nil
                state.recoverySavedAt = nil
                notes.append(.restored(entry.base?.name ?? ""))
            } else {
                notes.append(.nothingToRestore)
            }
        default:
            let rigBefore = context.rig
            let profilesBefore = context.profiles.count
            let result = LightingReducer.reduce(playback, command, context: &context)
            playback = result.playback
            notes = result.notes
            effects = result.effects
            if case .runScene = command, notes.isEmpty {
                recoveryEntry = nil
                state.recoveryOffer = nil
                state.recoverySavedAt = nil
            }
            if context.rig != rigBefore || context.profiles.count != profilesBefore {
                revision &+= 1
                catalogDirty = true
            }
            switch command {
            case .saveScene, .deleteScene, .reorderScenes, .replaceRig: catalogDirty = true
            default: break
            }
        }
        perform(effects)
        appendNotes(notes)
        publish()
        return notes
    }

    /// Dọn cảnh nền cũ và lượt đã nhả (TL.5 gọi 4 lần mỗi giây). Không đổi đèn.
    public func settle() {
        context.now = clock.now()
        let settled = LightingReducer.settle(playback, now: context.now)
        if settled != playback {
            playback = settled
            publish()
        } else if playback.hasSources, context.now - lastJournalAt >= Self.journalRefreshInterval {
            writeJournal(force: true)
        }
    }

    /// Chuẩn bị thoát. Trả số giây cần chờ trước khi dừng vòng gửi.
    public func prepareForExit(_ mode: LightingExitMode) -> Double {
        var wait = 0.0
        if case .fadeTo(let id) = mode, let scene = context.scenes[id] {
            send(.runScene(id, fade: nil))
            wait = LightScene.clampFade(scene.fadeIn)
        }
        writeJournal(force: true)
        journal?.flush()
        return wait
    }

    // MARK: Phụ

    private func restore(_ entry: LightingJournalEntry) {
        let fade = 2.0
        let restored = LightingRecovery.playback(entry, at: context.now, fade: fade)
        if let base = restored.base {
            LightingReducer.replaceBase(
                sceneID: base.sceneID, name: base.name, own: base.own, fadeIn: fade, state: &playback,
                now: context.now)
        }
        for overlay in restored.overlays where playback.overlays.count < LightingPlayback.maxOverlays {
            playback.overlays.append(overlay)
        }
        if entry.blackout, !playback.isBlackout {
            playback = LightingReducer.reduce(playback, .setBlackout(true, fade: fade), context: &context).playback
        }
        playback.grandMaster = restored.grandMaster
    }

    private func perform(_ effects: [LightingEffect]) {
        guard let store, !effects.isEmpty else { return }
        Task { [weak self] in
            for effect in effects {
                let note: LightingStoreNote?
                switch effect {
                case .persistScene(let scene): note = await store.save(scene: scene)
                case .deleteSceneFile(let id): note = await store.deleteScene(id: id)
                case .persistRig(let rig): note = await store.save(rig: rig)
                }
                if let note { self?.appendNotes([.storage(note)]) }
            }
        }
    }

    private func appendNotes(_ notes: [LightingNote]) {
        guard !notes.isEmpty else { return }
        state.notes.append(contentsOf: notes)
        if state.notes.count > Self.maxNotes { state.notes.removeFirst(state.notes.count - Self.maxNotes) }
    }

    /// Giao ảnh chụp khi tập nguồn hay cần tổng đổi (quy tắc an toàn 2: chưa từng có nguồn thì không giao), cập nhật
    /// `state`, ghi sổ khi trạng thái cần nhớ đổi.
    private func publish() {
        let sources = LightingSnapshotBuilder.sources(playback: playback, rig: context.rig)
        if sources != lastSources {
            revision &+= 1
            lastSources = sources
        }
        if playback.hasSources { armed = true }
        if armed {
            sink.submit(
                LightingSnapshotBuilder.snapshot(
                    playback: playback, rig: context.rig, profiles: context.profiles, revision: revision))
        }
        updateState()
        writeJournal(force: false)
    }

    private func writeJournal(force: Bool) {
        guard let journal, armed else { return }
        let entry = LightingJournalEntry(playback: playback, rigID: context.rig.id, savedAt: Date())
        guard force || entry.content != lastJournal?.content else { return }
        lastJournal = entry
        lastJournalAt = context.now
        journal.record(entry)
    }

    private func updateState() {
        var next = state
        if catalogDirty {
            catalogDirty = false
            let scenes = SceneEditing.sortedForDisplay(Array(context.scenes.values))
            next.scenes = scenes.map { scene in
                SceneSummary(
                    id: scene.id, name: scene.name, stacking: scene.stacking,
                    swatches: ScenePreview.swatches(scene: scene, rig: context.rig, profiles: context.profiles),
                    issueCount: SceneValidator.issues(
                        scene: scene, rig: context.rig, profiles: context.profiles, allScenes: scenes
                    ).filter { $0.severity != .hint }.count)
            }
            next.rigIssues = RigValidator.issues(rig: context.rig, profiles: context.profiles)
        }
        func summary(_ run: RunningScene) -> RunSummary {
            RunSummary(
                id: run.id, sceneID: run.sceneID, name: run.name, startedAt: run.startedAt, fadeIn: run.fadeIn,
                releasingSince: run.releasingSince, fadeOut: run.fadeOut,
                sceneDeleted: context.scenes[run.sceneID] == nil)
        }
        next.base = playback.base.map(summary)
        next.overlays = playback.overlays.map(summary)
        next.grandMaster = playback.grandMaster
        next.isBlackout = playback.isBlackout
        next.isPreviewing = playback.preview != nil
        if next != state { state = next }
    }
}
