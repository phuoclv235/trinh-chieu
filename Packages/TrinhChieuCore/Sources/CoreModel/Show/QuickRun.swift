import Foundation

/// Ô Bảng bấm nhanh đang chạy (Phuoc 2027-01-02 chọn "Mỗi lúc chỉ một ô"): mã ô và từng thứ ô đã đưa lên, kèm dấu của
/// nó lúc đó. Bấm ô khác thì ô mới lên trước, rồi gỡ những thứ của ô cũ còn đúng dấu; thứ đã bị thay từ nơi khác (bấm
/// Media, sang trang, ô khác cùng lớp) hay đã tự gỡ thì ở yên. Chỉ sống trong phiên, không lưu tệp.
public struct QuickRun: Sendable, Equatable {
    /// Một thứ ô đã đưa lên và dấu của nó.
    public enum Mark: Sendable, Equatable {
        /// Trang đang chiếu (dấu gồm lúc lên màn, nên lên lại cùng trang cũng là lần khác).
        case slide(LivePosition)
        /// Lớp hình có media hay nguồn vào ghim (Nền, Zoom, Clip, Lớp phủ).
        case layer(LayerKind, LayerState)
        /// Bản nhạc ở lớp Âm thanh, theo tệp: bản lặp phát lại mỗi vòng với `playbackID` mới (``ShowCommand/advanceAudio(playbackID:)``),
        /// nên không theo lần phát (lỗi A của PR 728: nhạc lặp không tắt khi ô khác lên).
        case audio(MediaID)
        case ledCountdown(LedCountdown)
        case zoomRibbon

        /// Chỗ của dấu: mỗi chỗ một dấu.
        var place: String {
            switch self {
            case .slide: return "slide"
            case .layer(let kind, _): return "layer." + kind.rawValue
            case .audio: return "audio"
            case .ledCountdown: return "ledCountdown"
            case .zoomRibbon: return "zoomRibbon"
            }
        }

        /// Thứ này còn đúng như lúc ô đưa lên.
        func matches(_ state: ShowState) -> Bool {
            switch self {
            case .slide(let position): return state.live == position
            case .layer(let kind, let layer): return state.layers[kind] == layer
            case .audio(let id): return state.audio?.mediaID == id && state.audio?.fadeOutUntil == nil
            case .ledCountdown(let countdown): return state.ledCountdown == countdown
            case .zoomRibbon: return state.zoomRibbon
            }
        }

        /// Lệnh gỡ thứ này.
        func release(_ state: ShowState) -> ShowCommand {
            switch self {
            case .slide: return .clearLayer(.slide)
            case .layer(let kind, let layer): return QuickBoardResolver.removal(kind, layer)
            case .audio: return .stopAudio(fade: state.settings.audioFadeDuration)
            case .ledCountdown: return .setLedCountdown(slot: nil, style: nil)
            case .zoomRibbon: return .setZoomRibbon(false)
            }
        }
    }

    public var itemID: UUID
    public var marks: [Mark]

    public init(itemID: UUID, marks: [Mark]) {
        self.itemID = itemID
        self.marks = marks
    }

    /// Những gì đổi từ `before` sang `after` và còn trên màn: nền theo trang, lớp đã trống, nhạc đang mờ không tính.
    public static func marks(before: ShowState, after: ShowState) -> [Mark] {
        var result: [Mark] = []
        if let live = after.live, live != before.live {
            result.append(.slide(live))
        }
        for kind in [LayerKind.background, .zoom, .clip, .overlay] {
            guard let layer = after.layers[kind], layer != before.layers[kind] else { continue }
            switch layer {
            case .media, .input: result.append(.layer(kind, layer))
            case .background, .slide: break
            }
        }
        if let audio = after.audio, audio.fadeOutUntil == nil, audio.playbackID != before.audio?.playbackID {
            result.append(.audio(audio.mediaID))
        }
        if let countdown = after.ledCountdown, countdown != before.ledCountdown {
            result.append(.ledCountdown(countdown))
        }
        if after.zoomRibbon, !before.zoomRibbon {
            result.append(.zoomRibbon)
        }
        return result
    }

    /// Lệnh gỡ những thứ của ô còn đúng dấu, theo thứ tự ô đưa lên.
    public func releaseCommands(state: ShowState) -> [ShowCommand] {
        marks.filter { $0.matches(state) }.map { $0.release(state) }
    }

    /// Chỗ của những dấu còn đúng trên màn. Rỗng: ô trong sổ không còn gì trên màn.
    public func livePlaces(state: ShowState) -> Set<String> {
        Set(marks.filter { $0.matches(state) }.map(\.place))
    }

    /// Dấu cho thứ đích `target` đang giữ trên màn (ô nhận lấy thứ đã lên sẵn, như bấm ô nhạc khi bản đó đang phát).
    /// Thao tác nhanh: `nil` (lớp tính theo lệnh đã chạy).
    @MainActor static func mark(
        holding target: QuickTarget, state: ShowState, provider: any ShowContentProvider
    ) -> Mark? {
        guard QuickBoardResolver.isActive(target, state: state, provider: provider) else { return nil }
        switch target {
        case .media(let id, .audio):
            return .audio(id)
        case .media(let id, let stored):
            let kind = QuickBoardResolver.visualLayer(id, stored: stored, provider: provider)
            return state.layers[kind].map { .layer(kind, $0) }
        case .slide, .document:
            return state.live.map { .slide($0) }
        case .input(_, let layer):
            return state.layers[layer.layer].map { .layer(layer.layer, $0) }
        case .ledCountdown:
            return state.ledCountdown.map { .ledCountdown($0) }
        case .zoomRibbon:
            return .zoomRibbon
        case .macro:
            return nil
        }
    }
}

extension QuickBoardResolver {
    /// Bấm một ô theo luật mỗi lúc chỉ một ô: gửi lệnh của ô, rồi gỡ những gì ô đang chạy trước (`run`, ô khác) đã đưa
    /// lên mà còn đúng dấu. Trả lần bấm có làm gì không và ô đang chạy mới. Bấm lại chính ô đang chạy thì theo "Bấm lần
    /// nữa", sổ giữ những thứ còn đúng dấu (Tắt lớp thì sổ rỗng). Ô không khả dụng: không làm gì, sổ giữ nguyên.
    @MainActor public static func press(
        _ slot: Slot, run: QuickRun?, provider: any ShowContentProvider, state: () -> ShowState,
        send: (ShowCommand) -> Void
    ) -> (didRun: Bool, run: QuickRun?) {
        guard isAvailable(slot.item.target, provider: provider) else {
            return (false, run)
        }
        let before = state()
        // Ô đang giữ chỗ của ô khác trong sổ (cùng bản nhạc) không tính là đang lên: bấm là lên lại và nhận lấy.
        let lit = isLit(
            slot.item, run: run, live: run?.livePlaces(state: before) ?? [], state: before, provider: provider)
        let commands = commands(for: slot, state: before, provider: provider, active: lit)
        for command in commands {
            send(command)
        }
        let after = state()
        var fresh = QuickRun.marks(before: before, after: after)
        // Thứ của ô đã lên sẵn (cùng bản nhạc, cùng ảnh): ô vẫn nhận lấy, để ô sau gỡ được và chỉ ô này sáng.
        if let own = QuickRun.mark(holding: slot.item.target, state: after, provider: provider),
            !fresh.contains(where: { $0.place == own.place })
        {
            fresh.append(own)
        }
        var carried: [QuickRun.Mark] = []
        var released = false
        if let run, run.itemID == slot.item.id {
            carried = run.marks
        } else if let run {
            // Ô mới đã lên; giờ mới gỡ ô cũ để màn không trống giữa chừng. Chỗ ô mới vừa nhận (cùng bản nhạc ô cũ đang
            // phát) là của ô mới, không gỡ.
            let taken = Set(fresh.map(\.place))
            let old = QuickRun(itemID: run.itemID, marks: run.marks.filter { !taken.contains($0.place) })
            for command in old.releaseCommands(state: after) {
                send(command)
                released = true
            }
        }
        let final = state()
        var marks: [QuickRun.Mark] = []
        for mark in carried + fresh where mark.matches(final) {
            marks.removeAll { $0.place == mark.place }
            marks.append(mark)
        }
        let didRun = !commands.isEmpty || released
        guard !marks.isEmpty else {
            return (didRun, nil)
        }
        return (didRun, QuickRun(itemID: slot.item.id, marks: marks))
    }

    /// Lệnh dọn của ô Gói: gỡ các lớp hình đang có mà ô không dùng (Trang chiếu, Nền ghim về theo trang, Clip, Lớp
    /// phủ); ô không có nhạc thì dừng nhạc đang phát, mờ theo "Mờ khi dừng nhạc". Zoom, Dải Zoom, phụ đề, Màn chắn, đếm
    /// ngược, lời nhắn, Cảnh không đụng tới.
    @MainActor static func packageCleanup(
        for target: QuickTarget, state: ShowState, provider: any ShowContentProvider
    ) -> [ShowCommand] {
        let uses = packageUses(target, provider: provider)
        var result: [ShowCommand] = []
        if !uses.layers.contains(.slide), state.live != nil || state.layers[.slide] != nil {
            result.append(.clearLayer(.slide))
        }
        for kind in [LayerKind.background, .clip, .overlay] where !uses.layers.contains(kind) {
            guard let layer = state.layers[kind] else { continue }
            if kind == .background, case .background = layer {
                // Nền theo trang đi cùng trang, không phải thứ ghim.
                continue
            }
            result.append(removal(kind, layer))
        }
        if !uses.audio, let audio = state.audio, audio.fadeOutUntil == nil {
            result.append(.stopAudio(fade: state.settings.audioFadeDuration))
        }
        return result
    }

    /// Lớp hình và nhạc mà đích của ô dùng. Thao tác nhanh: theo các bước (một tầng lồng).
    @MainActor public static func packageUses(
        _ target: QuickTarget, provider: any ShowContentProvider
    ) -> (layers: Set<LayerKind>, audio: Bool) {
        switch target {
        case .media(_, .audio):
            return ([], true)
        case .media(let id, let stored):
            return ([visualLayer(id, stored: stored, provider: provider)], false)
        case .slide, .document:
            return ([.slide], false)
        case .input(_, let layer):
            return ([layer.layer], false)
        case .ledCountdown, .zoomRibbon:
            return ([], false)
        case .macro(let id):
            var layers: Set<LayerKind> = []
            var audio = false
            func visit(_ steps: [SlideAction], depth: Int) {
                for step in steps {
                    switch step {
                    case .setLayerMedia(let layer, _), .clearLayer(let layer):
                        layers.insert(layer)
                    case .showSlide:
                        layers.insert(.slide)
                    case .playAudio, .stopAudio:
                        audio = true
                    case .runMacro(let nested) where depth == 0:
                        visit(provider.macro(nested)?.steps ?? [], depth: 1)
                    default:
                        break
                    }
                }
            }
            visit(provider.macro(id)?.steps ?? [], depth: 0)
            return (layers, audio)
        }
    }

    /// Lệnh gỡ một lớp hình đang có media hay nguồn vào ghim: Nền gỡ ghim (về theo trang), lớp khác để trống.
    static func removal(_ kind: LayerKind, _ layer: LayerState) -> ShowCommand {
        switch layer {
        case .input: return .setLayerInput(kind, nil)
        case .media: return .setLayerMedia(kind, nil)
        case .background, .slide: return .clearLayer(kind)
        }
    }
}
