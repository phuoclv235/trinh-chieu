import Foundation

/// Giải Bảng bấm nhanh (TD.7) thành các ô hiện trên màn điều khiển và thành lệnh khi bấm. Thuần, không I/O: chỉ trả
/// lệnh đã có của `ShowCommand`, bấm ô đi qua đúng đường lệnh bấm tay (Tập dượt, Đóng băng, Khoá như nhau).
public enum QuickBoardResolver {
    /// Số ô của một hàng, một trang (`⌃1` đến `⌃9`).
    public static let rowSize = QuickBoard.pageSize

    /// Một ô trên hàng.
    public struct Slot: Sendable, Hashable {
        /// Vị trí trên bảng: 0 là `⌃1` trang 1, 9 là `⌃1` trang 2.
        public var index: Int
        public var item: QuickItem
        /// `false`: ô tự lấp từ media của chương trình.
        public var isPinned: Bool
        /// Đích còn tồn tại và dùng được. `false`: ô mờ kèm dấu cảnh báo, bấm không làm gì.
        public var isAvailable: Bool
        /// Đích đang lên (theo `ShowState`).
        public var isActive: Bool

        public init(index: Int, item: QuickItem, isPinned: Bool, isAvailable: Bool, isActive: Bool) {
            self.index = index
            self.item = item
            self.isPinned = isPinned
            self.isAvailable = isAvailable
            self.isActive = isActive
        }
    }

    /// Các ô ở vị trí `0..<limit` (kẹp `0...QuickBoard.slotCount`): ô ghim ở đúng vị trí của nó (kể cả ô mất đích,
    /// để người dùng thấy và sửa), rồi media của chương trình lấp các vị trí trống của trang 1 khi bảng bật
    /// ``QuickBoard/autoFill``. Media đã có ô ghim hay đã bị ẩn (``QuickBoard/hiddenMedia``) không lấp. Vị trí trống
    /// không có ô: ``Slot/index`` là vị trí, nên giữa các ô có thể có khoảng trống. Xếp theo vị trí.
    @MainActor public static func slots(
        board: QuickBoard, plan: ServicePlan?, provider: any ShowContentProvider, state: ShowState,
        limit: Int = rowSize, run: QuickRun? = nil
    ) -> [Slot] {
        slots(
            board: board, plan: plan, provider: provider, state: state,
            positions: 0..<min(max(limit, 0), QuickBoard.slotCount), run: run)
    }

    /// Chín vị trí của trang `page` (0 là trang 1; ngoài `0..<QuickBoard.pageCount` thì rỗng).
    @MainActor public static func slots(
        board: QuickBoard, plan: ServicePlan?, provider: any ShowContentProvider, state: ShowState, page: Int,
        run: QuickRun? = nil
    ) -> [Slot] {
        guard let first = QuickBoard.position(page: page, column: 0) else { return [] }
        return slots(
            board: board, plan: plan, provider: provider, state: state,
            positions: first..<first + QuickBoard.pageSize, run: run)
    }

    @MainActor static func slots(
        board: QuickBoard, plan: ServicePlan?, provider: any ShowContentProvider, state: ShowState,
        positions: Range<Int>, run: QuickRun? = nil
    ) -> [Slot] {
        var entries: [Int: (QuickItem, Bool)] = [:]
        for item in board.pinned {
            if let position = item.position, positions.contains(position) {
                entries[position] = (item, true)
            }
        }
        let fillable = positions.clamped(to: 0..<QuickBoard.pageSize).filter { entries[$0] == nil }
        if board.autoFill, !fillable.isEmpty {
            var skip = Set(board.hiddenMedia)
            for item in board.pinned {
                if case .media(let id, _) = item.target {
                    skip.insert(id)
                }
            }
            var free = fillable.makeIterator()
            for media in planMedia(plan: plan, provider: provider) where !skip.contains(media) {
                guard let position = free.next() else { break }
                entries[position] = (QuickItem(id: media.contentUUID, target: .media(media, layer: .background)), false)
            }
        }
        let live = run?.livePlaces(state: state) ?? []
        return entries.keys.sorted().compactMap { position in
            guard let (item, isPinned) = entries[position] else { return nil }
            return Slot(
                index: position, item: item, isPinned: isPinned,
                isAvailable: isAvailable(item.target, provider: provider),
                isActive: isLit(item, run: run, live: live, state: state, provider: provider))
        }
    }

    /// Ô sáng (lỗi B của PR 728: Gói có nhạc làm sáng nhầm ô Lối tắt cùng tệp). Ô trong sổ ``QuickRun`` còn thứ trên
    /// màn thì sáng; ô khác chỉ suy từ màn ở những chỗ ô trong sổ không giữ (thứ đưa lên từ Media, từ nơi khác).
    @MainActor static func isLit(
        _ item: QuickItem, run: QuickRun?, live: Set<String>, state: ShowState, provider: any ShowContentProvider
    ) -> Bool {
        if run?.itemID == item.id, !live.isEmpty {
            return true
        }
        guard isActive(item.target, state: state, provider: provider) else {
            return false
        }
        guard let place = place(of: item.target, provider: provider) else {
            return true
        }
        return !live.contains(place)
    }

    /// Chỗ trên màn của đích (cùng cách gọi với ``QuickRun/Mark``). Thao tác nhanh: `nil`.
    @MainActor static func place(of target: QuickTarget, provider: any ShowContentProvider) -> String? {
        switch target {
        case .media(_, .audio): return "audio"
        case .media(let id, let stored): return "layer." + visualLayer(id, stored: stored, provider: provider).rawValue
        case .slide, .document: return "slide"
        case .input(_, let layer): return "layer." + layer.layer.rawValue
        case .ledCountdown: return "ledCountdown"
        case .zoomRibbon: return "zoomRibbon"
        case .macro: return nil
        }
    }

    /// Lệnh khi bấm ô. Ô không khả dụng: rỗng. Ô media lớp phủ hoặc lớp Âm thanh đang lên: tắt (bật tắt). Ô nền, ô
    /// trang chiếu, ô bài đang lên: rỗng. Trạng thái đang lên tính lại theo `state`, không theo `slot`.
    /// Ô Gói (2027-01-02): lần lên (và mỗi lần chạy Thao tác nhanh) kèm lệnh dọn lớp ô không dùng sau lệnh lên
    /// (``packageCleanup(for:state:provider:)``); bấm lại khi đang lên theo `repress`, mặc định Giữ.
    /// `active`: ô đang sáng theo sổ ô đang chạy (``isLit(_:run:live:state:provider:)``); `nil` thì suy từ màn.
    @MainActor public static func commands(
        for slot: Slot, state: ShowState, provider: any ShowContentProvider, active: Bool? = nil
    ) -> [ShowCommand] {
        let isUp = active ?? isActive(slot.item.target, state: state, provider: provider)
        let main = targetCommands(for: slot, state: state, provider: provider, active: isUp)
        guard slot.item.isPackage, !main.isEmpty else {
            return main
        }
        if isUp {
            // Bấm lại gói đang lên (Tắt lớp, Phát lại): chỉ đụng lớp của ô. Thao tác nhanh không bao giờ "đang lên".
            return main
        }
        return main + packageCleanup(for: slot.item.target, state: state, provider: provider)
    }

    @MainActor static func targetCommands(
        for slot: Slot, state: ShowState, provider: any ShowContentProvider, active: Bool
    ) -> [ShowCommand] {
        let target = slot.item.target
        let isPackage = slot.item.isPackage
        guard isAvailable(target, provider: provider) else {
            return []
        }
        switch target {
        case .media(let id, .audio):
            guard active else { return [.playAudio(id, loop: true)] }
            switch slot.item.repress ?? (isPackage ? .nothing : .off) {
            case .nothing: return []
            case .off: return [.stopAudio(fade: state.settings.audioFadeDuration)]
            case .restart: return [.seekAudio(to: 0)]
            }
        case .media(let id, let stored):
            // Lớp theo ngăn của media (T1.23). Bấm lại khi đang lên: theo `repress` của ô, mặc định Lớp phủ tắt,
            // Nền và Clip không làm gì.
            let layer = visualLayer(id, stored: stored, provider: provider)
            guard active else {
                // Khi phát hết riêng của ô áp cho lần phát này (lệnh "đổi ý tại chỗ" của lớp), không đổi media.
                let end: [ShowCommand] = slot.item.endAction.map { [.setLayerEndAction(layer, $0)] } ?? []
                return [.setLayerMedia(layer, id)] + end
            }
            switch slot.item.repress ?? (layer == .overlay && !isPackage ? .off : .nothing) {
            case .nothing: return []
            case .off: return [.setLayerMedia(layer, nil)]
            case .restart: return [.restartLayerMedia(layer)]
            }
        case .slide(let document, let slideID):
            let source = LiveSource.presentation(id: document, arrangementID: nil)
            let slides = provider.sequence(for: source)?.slides ?? []
            guard !active, let index = slides.firstIndex(where: { $0.slide.id == slideID }) else {
                return []
            }
            return [.goLive(source, slideIndex: index)]
        case .document(let document):
            let source = LiveSource.presentation(id: document, arrangementID: nil)
            guard !active, let index = firstEnabled(provider.sequence(for: source)) else {
                return []
            }
            return [.goLive(source, slideIndex: index)]
        case .macro(let id):
            return [.runMacro(id)]
        case .ledCountdown(let timerSlot):
            // Bật tắt: khối đang hiện khe này thì gỡ, không thì lên (đổi khe nếu khối đang hiện khe khác).
            return [.setLedCountdown(slot: active ? nil : timerSlot, style: nil)]
        case .zoomRibbon:
            // Bật tắt Dải Zoom; chưa vào phòng bằng Cầu nối thì lõi bỏ qua lệnh.
            return [.setZoomRibbon(!active)]
        case .input(let id, let layer):
            // Bật tắt (T1.27): nguồn đang ở đúng lớp thì gỡ, không thì lên lớp đó (rời lớp khác nếu đang ở đó).
            return [.setLayerInput(layer.layer, active ? nil : id)]
        }
    }

    /// Media của các mục media trong chương trình theo thứ tự xuất hiện: bỏ trùng, bỏ media không còn trong thư viện
    /// và tệp âm thanh (lớp Âm thanh có chỗ riêng).
    @MainActor static func planMedia(plan: ServicePlan?, provider: any ShowContentProvider) -> [MediaID] {
        var result: [MediaID] = []
        var seen: Set<MediaID> = []
        for item in plan?.items ?? [] {
            if case .media(let media) = item, isVisualMedia(media.mediaID, provider: provider),
                seen.insert(media.mediaID).inserted
            {
                result.append(media.mediaID)
            }
        }
        return result
    }

    @MainActor static func isAvailable(_ target: QuickTarget, provider: any ShowContentProvider) -> Bool {
        switch target {
        case .media(let id, let layer):
            guard let kind = mediaKind(id, provider: provider) else {
                return false
            }
            return layer == .audio ? kind == .audio : kind != .audio
        case .slide(let document, let slideID):
            let sequence = provider.sequence(for: .presentation(id: document, arrangementID: nil))
            return sequence?.slides.contains { $0.slide.id == slideID } == true
        case .document(let document):
            return firstEnabled(provider.sequence(for: .presentation(id: document, arrangementID: nil))) != nil
        case .macro(let id):
            return provider.macro(id) != nil
        case .ledCountdown(let slot):
            return TimerState.slots.contains(slot)
        case .zoomRibbon:
            return true
        case .input(let id, _):
            return provider.inputRef(for: id) != nil
        }
    }

    @MainActor static func isActive(_ target: QuickTarget, state: ShowState, provider: any ShowContentProvider) -> Bool
    {
        switch target {
        case .media(let id, .audio):
            guard let audio = state.audio else {
                return false
            }
            return audio.mediaID == id && audio.fadeOutUntil == nil
        case .media(let id, let stored):
            switch visualLayer(id, stored: stored, provider: provider) {
            case .overlay: return state.overlayMedia == id
            case .clip: return state.clipMedia == id
            default: return state.backgroundOverride == id
            }
        case .slide(let document, let slideID):
            return state.live?.slideID == slideID && liveDocument(state: state, provider: provider) == document
        case .document(let document):
            return liveDocument(state: state, provider: provider) == document
        case .macro:
            return false
        case .ledCountdown(let slot):
            return state.ledCountdown?.slot == slot
        case .zoomRibbon:
            return state.zoomRibbon
        case .input(let id, let layer):
            return state.layer(holdingInput: id) == layer.layer && !(layer == .zoom && state.zoomRibbon)
        }
    }

    /// Lớp hình của một ô media (T1.23): ngăn xếp tay của media thắng lớp lưu trong ô (ô lưu được Nền, Lớp phủ; chưa
    /// có Clip). Media chưa xếp tay: ô Lớp phủ giữ Lớp phủ, ô Nền theo ngăn gợi ý (video có tiếng hoặc dài thành Clip).
    /// Không tra được thông tin media thì giữ lớp lưu trong ô.
    @MainActor static func visualLayer(
        _ id: MediaID, stored: QuickMediaLayer, provider: any ShowContentProvider
    ) -> LayerKind {
        let fallback: LayerKind = stored == .overlay ? .overlay : .background
        guard let info = provider.mediaInfo(id), info.kind != .audio else {
            return fallback
        }
        if let role = info.role {
            return role.layer
        }
        if stored == .overlay {
            return .overlay
        }
        return info.effectiveRole(hasAlpha: nil)?.layer ?? fallback
    }

    /// Bộ trình chiếu hoặc bài hát đang lên (trực tiếp hoặc qua mục chương trình). Nguồn khác: `nil`.
    @MainActor static func liveDocument(state: ShowState, provider: any ShowContentProvider) -> UUID? {
        switch state.live?.source {
        case .presentation(let id, _)?:
            return id
        case .planItem(let planID, let itemID)?:
            let item = provider.plan(planID)?.items.first { $0.id == itemID }
            if case .presentation(let entry)? = item {
                return entry.presentationID
            }
            return nil
        default:
            return nil
        }
    }

    /// Media còn trong thư viện và lên được lớp hình (ảnh, video).
    @MainActor static func isVisualMedia(_ id: MediaID, provider: any ShowContentProvider) -> Bool {
        guard let kind = mediaKind(id, provider: provider) else {
            return false
        }
        return kind != .audio
    }

    @MainActor private static func mediaKind(_ id: MediaID, provider: any ShowContentProvider) -> MediaKind? {
        provider.mediaURL(id).flatMap { MediaKind(fileExtension: $0.pathExtension) }
    }

    private static func firstEnabled(_ sequence: SlideSequence?) -> Int? {
        sequence?.slides.firstIndex { $0.slide.enabled }
    }
}
