import Foundation

/// Những gì bộ điều phối giữ ngoài trạng thái phát: giờ, giàn, loại đèn, các cảnh. Lệnh sửa cảnh, sửa giàn đổi nó.
public struct LightingContext: Sendable {
    public var now: Double
    public var rig: LightRig
    public var profiles: RigValidator.ProfileLookup
    public var scenes: [UUID: LightScene]

    public init(now: Double, rig: LightRig, profiles: RigValidator.ProfileLookup, scenes: [UUID: LightScene]) {
        self.now = now
        self.rig = rig
        self.profiles = profiles
        self.scenes = scenes
    }
}

/// Bộ giảm của mảng đèn (TL.3 mục 5): hàm thuần trên trạng thái phát. Bộ thử ngẫu nhiên và mọi test phát chạy trên hàm
/// này, không cần luồng. `restoreLastSession` do bộ điều phối làm (cần sổ), ở đây là việc rỗng.
public enum LightingReducer {
    public static let defaultBlackoutFade = 1.0
    public static let previewFade = 0.3
    public static let editFade = 0.5

    public struct Result: Sendable {
        public var playback: LightingPlayback
        public var effects: [LightingEffect]
        public var notes: [LightingNote]
    }

    public static func reduce(
        _ playback: LightingPlayback, _ command: LightingCommand, context: inout LightingContext
    ) -> Result {
        var state = settle(playback, now: context.now)
        var effects: [LightingEffect] = []
        var notes: [LightingNote] = []
        let now = context.now
        switch command {
        case .runScene(let id, let fade):
            guard let scene = context.scenes[id] else {
                notes.append(.sceneMissing(id))
                break
            }
            run(scene, fade: fade, state: &state, context: context, notes: &notes)
        case .releaseScene(let id, let fade):
            release(id, fade: fade, state: &state, context: context, notes: &notes)
        case .releaseAllOverlays(let fade):
            for index in state.overlays.indices where !state.overlays[index].isReleasing {
                let run = state.overlays[index]
                let fallback = context.scenes[run.sceneID]?.effectiveFadeOut ?? run.fadeIn
                state.overlays[index].release(at: now, fade: clampFade(fade, fallback))
            }
        case .setGrandMaster(let value):
            if value.isFinite { state.grandMaster = unitClamp(value) }
        case .setBlackout(let on, let fade):
            setBlackout(on, fade: clampFade(fade, defaultBlackoutFade), state: &state, now: now)
        case .toggleBlackout:
            setBlackout(!state.isBlackout, fade: defaultBlackoutFade, state: &state, now: now)
        case .preview(let scene):
            preview(scene, state: &state, context: context)
        case .saveScene(let scene):
            save(scene, state: &state, context: &context, effects: &effects, notes: &notes)
        case .deleteScene(let id):
            if context.scenes.removeValue(forKey: id) != nil { effects.append(.deleteSceneFile(id)) }
        case .reorderScenes(let order):
            let reordered = SceneEditing.reorder(order, in: Array(context.scenes.values))
            for scene in reordered where context.scenes[scene.id]?.position != scene.position {
                context.scenes[scene.id] = scene
                effects.append(.persistScene(scene))
            }
        case .replaceRig(let rig):
            context.rig = rig
            effects.append(.persistRig(rig))
            reresolve(state: &state, context: context)
        case .restoreLastSession:
            break
        }
        return Result(playback: state, effects: effects, notes: notes)
    }

    /// Dọn (mục 5.2): bỏ cảnh nền cũ khi cảnh nền hiện tại đã mờ xong, bỏ lượt đã nhả xong. Không đổi byte nào của khung.
    public static func settle(_ playback: LightingPlayback, now: Double) -> LightingPlayback {
        var state = playback
        if let base = state.base, !state.outgoing.isEmpty, base.presence(at: now) >= 1 {
            state.outgoing = []
        }
        state.overlays.removeAll { $0.isFinished(at: now) }
        state.releasingPreviews.removeAll { $0.isFinished(at: now) }
        if let blackout = state.blackout, blackout.isFinished(at: now) { state.blackout = nil }
        return state
    }

    // MARK: Lệnh

    static func clampFade(_ fade: Double?, _ fallback: Double) -> Double {
        LightScene.clampFade(fade ?? fallback, default: LightScene.clampFade(fallback))
    }

    private static func resolve(_ scene: LightScene, _ context: LightingContext) -> [AttributeKey: LightValue] {
        SceneResolver.values(scene: scene, rig: context.rig, profiles: context.profiles)
    }

    private static func run(
        _ scene: LightScene, fade: Double?, state: inout LightingPlayback, context: LightingContext,
        notes: inout [LightingNote]
    ) {
        let now = context.now
        let own = resolve(scene, context)
        let fadeIn = clampFade(fade, scene.fadeIn)
        switch scene.stacking {
        case .base:
            if let base = state.base, base.sceneID == scene.id, state.outgoing.isEmpty, base.own == own {
                notes.append(.alreadyRunning(scene.name))
                return
            }
            replaceBase(sceneID: scene.id, name: scene.name, own: own, fadeIn: fadeIn, state: &state, now: now)
        case .overlay:
            if state.overlays.contains(where: { $0.sceneID == scene.id && !$0.isReleasing }) {
                notes.append(.alreadyRunning(scene.name))
                return
            }
            guard state.overlays.count < LightingPlayback.maxOverlays else {
                notes.append(.tooManyOverlays)
                return
            }
            state.overlays.append(
                RunningScene(sceneID: scene.id, name: scene.name, own: own, startedAt: now, fadeIn: fadeIn))
        }
    }

    private struct HeadKey: Hashable {
        var fixtureID: UUID
        var head: Int?
    }

    /// Cảnh nền mới thay cảnh nền cũ bằng mờ chéo; cảnh mới kế thừa mọi khoá cảnh cũ mà nó không đặt.
    static func replaceBase(
        sceneID: UUID, name: String, own: [AttributeKey: LightValue], fadeIn: Double, state: inout LightingPlayback,
        now: Double
    ) {
        var carried: [AttributeKey: LightValue] = [:]
        if let old = state.base {
            // D16: cảnh mới đặt màu cho một đầu đèn thì không kế thừa thuộc tính màu nào khác của đầu đó (sắc trắng
            // ấm lạnh, kênh màu riêng), để màu mới không bị sắc trắng cảnh cũ đè.
            let colored = Set(
                own.keys.filter { $0.attribute.family == .color }.map {
                    HeadKey(fixtureID: $0.fixtureID, head: $0.head)
                })
            carried = old.values.filter { entry in
                guard own[entry.key] == nil else { return false }
                if entry.key.attribute.family == .color,
                    colored.contains(HeadKey(fixtureID: entry.key.fixtureID, head: entry.key.head))
                {
                    return false
                }
                return true
            }
            state.outgoing.append(old)
            if state.outgoing.count > LightingPlayback.maxOutgoing {
                state.outgoing.removeFirst(state.outgoing.count - LightingPlayback.maxOutgoing)
            }
        }
        state.base = RunningScene(
            sceneID: sceneID, name: name, own: own, carried: carried, startedAt: now, fadeIn: fadeIn)
    }

    private static func release(
        _ id: UUID, fade: Double?, state: inout LightingPlayback, context: LightingContext,
        notes: inout [LightingNote]
    ) {
        let active = state.overlays.indices.filter {
            state.overlays[$0].sceneID == id && !state.overlays[$0].isReleasing
        }
        guard !active.isEmpty else {
            if let base = state.base, base.sceneID == id {
                notes.append(.cannotReleaseBase(base.name))
            } else if let scene = context.scenes[id] {
                notes.append(.notRunning(scene.name))
            } else {
                notes.append(.sceneMissing(id))
            }
            return
        }
        for index in active {
            let run = state.overlays[index]
            let fallback = context.scenes[id]?.effectiveFadeOut ?? run.fadeIn
            state.overlays[index].release(at: context.now, fade: clampFade(fade, fallback))
        }
    }

    private static func setBlackout(_ on: Bool, fade: Double, state: inout LightingPlayback, now: Double) {
        if on {
            if let blackout = state.blackout {
                guard blackout.releasingSince != nil else { return }
                // Đang nhả: bật lại liền mạch từ mức đang có.
                let presence = blackout.presence(at: now)
                state.blackout = BlackoutRun(startedAt: now - presence * fade, fadeIn: fade)
            } else {
                state.blackout = BlackoutRun(startedAt: now, fadeIn: fade)
            }
        } else {
            guard var blackout = state.blackout, blackout.releasingSince == nil else { return }
            blackout.releasingSince = now
            blackout.fadeOut = fade
            state.blackout = blackout
        }
    }

    private static func preview(_ scene: LightScene?, state: inout LightingPlayback, context: LightingContext) {
        let now = context.now
        if var old = state.preview {
            old.release(at: now, fade: previewFade)
            state.releasingPreviews.append(old)
            state.preview = nil
            if state.releasingPreviews.count > LightingPlayback.maxOverlays {
                state.releasingPreviews.removeFirst(state.releasingPreviews.count - LightingPlayback.maxOverlays)
            }
        }
        guard let scene else { return }
        state.preview = RunningScene(
            sceneID: scene.id, name: scene.name, own: resolve(scene, context), startedAt: now, fadeIn: previewFade)
    }

    private static func save(
        _ scene: LightScene, state: inout LightingPlayback, context: inout LightingContext,
        effects: inout [LightingEffect], notes: inout [LightingNote]
    ) {
        let blocking = SceneValidator.issues(scene: scene, rig: context.rig, profiles: context.profiles)
            .filter { $0.severity == .blocking }
        if let first = blocking.first {
            notes.append(.sceneRejected(first.message))
            return
        }
        context.scenes[scene.id] = scene
        effects.append(.persistScene(scene))
        let own = resolve(scene, context)
        let now = context.now
        // Sửa cảnh đang chạy: thấy ngay trên đèn, mờ 0,5 giây.
        if let base = state.base, base.sceneID == scene.id, base.own != own || base.name != scene.name {
            if base.own == own {
                state.base?.name = scene.name
            } else {
                replaceBase(
                    sceneID: scene.id, name: scene.name, own: own, fadeIn: editFade, state: &state, now: now)
            }
        }
        for index in state.overlays.indices
        where state.overlays[index].sceneID == scene.id && !state.overlays[index].isReleasing
            && state.overlays[index].own != own
        {
            state.overlays[index].release(at: now, fade: editFade)
            state.overlays.append(
                RunningScene(sceneID: scene.id, name: scene.name, own: own, startedAt: now, fadeIn: editFade))
        }
    }

    /// Giàn đổi: tính lại giá trị của mọi lượt còn cảnh gốc; khoá nay thuộc `own` bỏ khỏi `carried`.
    private static func reresolve(state: inout LightingPlayback, context: LightingContext) {
        func update(_ run: inout RunningScene) {
            guard let scene = context.scenes[run.sceneID] else { return }
            run.own = resolve(scene, context)
            run.carried = run.carried.filter { run.own[$0.key] == nil }
        }
        if var base = state.base {
            update(&base)
            state.base = base
        }
        for index in state.outgoing.indices { update(&state.outgoing[index]) }
        for index in state.overlays.indices { update(&state.overlays[index]) }
    }
}
