import AppKit
import CoreModel
import Foundation
import LibraryStore
import Observation
import os

private let placementLog = Logger(.output, "LivePlacement")

/// Chế độ Chỉnh vị trí (TB.8, mẫu `design/layer-placement.html`): kéo, đổi cỡ khối Zoom (hay Dải Zoom khi lớp Zoom ở
/// kiểu Dải, mẫu `design/zoom-ribbon-move.html`) và khối phụ đề ngay trên khung xem trước LED. Vị trí nhớ theo từng Cảnh trong ``AppSettings/livePlacements`` (đi theo `.tccfg`), không sửa
/// tệp Cảnh; "Lưu vào Cảnh…" mới ghi vào Cảnh.
@MainActor @Observable final class LivePlacementEditor {
    /// Đang ở chế độ Chỉnh vị trí.
    var isEditing = false {
        didSet { Self.capturesKeys = isEditing }
    }
    /// Bộ nghe phím Trực tiếp đưa các phím ``capturedKeyCodes`` cho ``keyHandler`` khi đang Chỉnh vị trí.
    static var capturesKeys = false
    /// Xử lý phím của chế độ Chỉnh vị trí (mã phím, phím bổ trợ); `true` là đã dùng phím. Gắn khi vào chế độ.
    static var keyHandler: ((UInt16, NSEvent.ModifierFlags) -> Bool)?
    /// Mũi tên (123–126), Esc (53), Z (6).
    static let capturedKeyCodes: Set<UInt16> = [123, 124, 125, 126, 53, 6]
    /// Số lớp kéo thả đang hiện trên khung xem trước (G12): về 0 khi khung bị gập thì thoát chế độ.
    @ObservationIgnored var visibleOverlays = 0
    /// Khối đang chọn.
    var layer: PlacedLayer = .zoom
    /// Vị trí đang kéo dở: chưa ghi vào cài đặt (ghi khi thả chuột), chỉ đưa vào thiết lập của lõi.
    private(set) var draft: (look: UUID, layer: PlacedLayer, placement: LivePlacement)?
    /// Đường dóng đang hút (toạ độ đơn vị theo vùng xem chính) để vẽ vạch khi kéo.
    var guides: (vertical: [Double], horizontal: [Double]) = ([], [])
    /// Các bước trước để Hoàn tác (tối đa ``undoLimit``).
    @ObservationIgnored private(set) var history: [LivePlacements] = []
    static let undoLimit = 50

    var canUndo: Bool { !history.isEmpty }

    func setDraft(_ placement: LivePlacement, look: UUID, layer: PlacedLayer) {
        draft = (look, layer, placement)
    }

    func clearDraft() {
        draft = nil
        guides = ([], [])
    }

    func record(_ placements: LivePlacements) {
        if history.last != placements { history.append(placements) }
        if history.count > Self.undoLimit { history.removeFirst(history.count - Self.undoLimit) }
    }

    func popUndo() -> LivePlacements? { history.popLast() }

    /// Vị trí đã lưu cộng phần đang kéo dở.
    func applyingDraft(to placements: LivePlacements) -> LivePlacements {
        guard let draft else { return placements }
        var value = placements
        value.set(draft.placement, look: draft.look, layer: draft.layer)
        return value
    }
}

extension PlacedLayer {
    /// Hai khối chọn được ở hàng Chỉnh vị trí. Dải Zoom chiếm chỗ khối Zoom khi lớp Zoom đang ở kiểu Dải
    /// (``AppEnvironment/storedPlacementLayer(_:)``).
    static let editable: [PlacedLayer] = [.zoom, .captions]
}

extension AppEnvironment {
    /// Khối thật được chỉnh khi chọn `layer`: chọn Zoom lúc lớp Zoom đang ở kiểu Dải là chỉnh khối Dải Zoom (Phuoc
    /// 2026-12-31: "Dải Zoom có thể thay đổi vị trí như lớp Zoom", chọn A "Luôn đè").
    func storedPlacementLayer(_ layer: PlacedLayer) -> PlacedLayer {
        layer == .zoom && isZoomRibbonLive ? .ribbon : layer
    }

    /// Tên khối trên giao diện: "Dải Zoom" khi đang chỉnh dải.
    func placementTitle(_ layer: PlacedLayer) -> String {
        storedPlacementLayer(layer).title
    }

    /// Khối `layer` trên Màn LED lúc này; `nil` khi không chỉnh được (chưa có hình Zoom, Cảnh ẩn khối). Chọn Zoom lúc
    /// Dải Zoom đang lên thì trả khối Dải Zoom.
    func livePlacementGeometry(_ layer: PlacedLayer) -> LivePlacementGeometry? {
        guard let show, let content else { return nil }
        return SceneResolver().livePlacementGeometry(
            storedPlacementLayer(layer), state: show.state, provider: content)
    }

    /// Dải Zoom đang lên và che chữ trang chiếu trên LED (chỉ báo ở hàng Chỉnh vị trí, không lên LED).
    var zoomRibbonCoversText: Bool {
        guard isZoomRibbonLive, let scene = show?.lastProgramPublished else { return false }
        return ZoomRibbonPlacement.covers(text: scene, band: zoomRibbonPlacement.band)
    }

    /// `⌃⌘K`, nút ở khung LED: vào hoặc thoát chế độ Chỉnh vị trí. Vào thì chọn khối đang có trên LED.
    func toggleLivePlacementEditing() {
        let editor = livePlacementEditor
        if editor.isEditing {
            endLivePlacementEditing()
            return
        }
        let other: PlacedLayer = editor.layer == .zoom ? .captions : .zoom
        if livePlacementGeometry(editor.layer) == nil, livePlacementGeometry(other) != nil {
            editor.layer = other
        }
        LivePlacementEditor.keyHandler = { [weak self] keyCode, flags in
            self?.handleLivePlacementKey(keyCode, flags: flags) ?? false
        }
        editor.isEditing = true
        // Khung xem trước LED đang gập: lớp kéo thả không hiện được thì thoát luôn (G12).
        livePlacementOverlayVisible(true)
        livePlacementOverlayVisible(false)
    }

    func endLivePlacementEditing() {
        commitLivePlacementDraft()
        livePlacementEditor.isEditing = false
        LivePlacementEditor.keyHandler = nil
    }

    /// Lớp kéo thả hiện ra hay biến mất. Khung xem trước bị gập (không còn lớp nào hiện) quá 0,3 giây thì thoát
    /// Chỉnh vị trí (G12): phím mũi tên trả về sang trang, không dời khối không ai thấy. Chờ 0,3 giây để lần dựng lại
    /// giao diện (biến mất rồi hiện lại ngay) không làm thoát.
    func livePlacementOverlayVisible(_ visible: Bool) {
        let editor = livePlacementEditor
        editor.visibleOverlays = max(0, editor.visibleOverlays + (visible ? 1 : -1))
        guard !visible, editor.visibleOverlays == 0, editor.isEditing else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, self.livePlacementEditor.isEditing, self.livePlacementEditor.visibleOverlays == 0 else {
                return
            }
            placementLog.notice("Khung xem trước LED bị gập: thoát Chỉnh vị trí")
            self.endLivePlacementEditing()
        }
    }

    /// Phím khi đang Chỉnh vị trí (G12), do bộ nghe phím Trực tiếp gọi: mũi tên dời 0,5% (Shift 5%), Esc thoát,
    /// ⌘Z hoàn tác, Z chữ thường không làm gì (không xoá lớp).
    func handleLivePlacementKey(_ keyCode: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        let large = flags.contains(.shift)
        switch keyCode {
        case 53: endLivePlacementEditing()
        case 123: nudgeLivePlacement(dx: -1, dy: 0, large: large)
        case 124: nudgeLivePlacement(dx: 1, dy: 0, large: large)
        case 125: nudgeLivePlacement(dx: 0, dy: 1, large: large)
        case 126: nudgeLivePlacement(dx: 0, dy: -1, large: large)
        case 6:
            guard flags.contains(.command) else { return false }
            undoLivePlacement()
        default: return false
        }
        return true
    }

    /// Dời khối đang chọn một bước theo hướng `dx`, `dy` (−1, 0, 1).
    func nudgeLivePlacement(dx: Int, dy: Int, large: Bool) {
        let layer = livePlacementEditor.layer
        let step = large ? 0.05 : 0.005
        guard let geometry = livePlacementGeometry(layer) else { return }
        var frame = geometry.frame
        frame.x += Double(dx) * step
        frame.y += Double(dy) * step
        setLivePlacement(LivePlacement(frame: frame, bleed: geometry.bleed), layer: layer, lookID: geometry.lookID)
    }

    /// Kéo dở: đổi ngay trên LED và xem trước, chưa ghi cài đặt. Gọi ``commitLivePlacementDraft()`` khi thả chuột.
    func dragLivePlacement(_ frame: UnitRect, layer: PlacedLayer, lookID: UUID, bleed: Bool) {
        livePlacementEditor.setDraft(
            LivePlacement(frame: frame, bleed: bleed), look: lookID, layer: storedPlacementLayer(layer))
        show?.updateSettings(showSettings)
        show?.tick()
        syncRibbonPlacement(layer)
    }

    /// Thả chuột: ghi vị trí đang kéo vào cài đặt (một bước Hoàn tác).
    func commitLivePlacementDraft() {
        guard let draft = livePlacementEditor.draft else { return }
        livePlacementEditor.clearDraft()
        setLivePlacement(draft.placement, layer: draft.layer, lookID: draft.look)
    }

    /// Đặt (hoặc bỏ, `nil` là "Đặt lại theo Cảnh") vị trí của khối trên Cảnh `lookID`; có hiệu lực ngay.
    func setLivePlacement(_ placement: LivePlacement?, layer requested: PlacedLayer, lookID: UUID) {
        let layer = storedPlacementLayer(requested)
        defer { syncRibbonPlacement(layer) }
        var value = settings.value.livePlacements
        guard value.placement(look: lookID, layer: layer) != placement else {
            show?.updateSettings(showSettings)
            return
        }
        livePlacementEditor.record(value)
        value.set(placement, look: lookID, layer: layer)
        settings.value.livePlacements = value
        show?.updateSettings(showSettings)
        show?.tick()
        placementLog.notice(
            "Vị trí \(layer.rawValue, privacy: .public): \(placement == nil ? "theo Cảnh" : "đã chỉnh", privacy: .public)"
        )
    }

    /// Hoàn tác bước chỉnh vị trí gần nhất.
    func undoLivePlacement() {
        livePlacementEditor.clearDraft()
        guard let previous = livePlacementEditor.popUndo() else { return }
        settings.value.livePlacements = previous
        show?.updateSettings(showSettings)
        show?.tick()
        syncRibbonPlacement(.ribbon)
    }

    /// Dải đổi chỗ, đổi cỡ: bộ dựng dải dựng lại theo cỡ mới.
    private func syncRibbonPlacement(_ layer: PlacedLayer) {
        guard storedPlacementLayer(layer) == .ribbon else { return }
        syncZoomRibbon()
    }

    /// Kết quả "Lưu vào Cảnh…".
    enum LookSaveOutcome {
        case saved
        case unavailable
    }

    /// Ghi vị trí đang chỉnh của khối vào tệp Cảnh.
    ///
    /// Khối Zoom (``OutputLook/savingLivePlacements(_:zoomInput:)``): dời vùng của Cảnh đang giữ chỗ cho lớp Zoom (đúng
    /// mã nguồn, vùng "chỗ lớp Zoom", hay vùng mang nguồn Zoom khác như "Nguồn Zoom" khi lớp Zoom là Sân khấu), giữ nguồn
    /// đã soạn; Cảnh chưa có vùng nào thì thêm vùng "chỗ lớp Zoom", chỉ giữ chỗ, không tự hiện Zoom. Trước 2026-12-28
    /// chỉ so đúng mã nguồn nên Cảnh có "Nguồn Zoom" mà lớp Zoom là Sân khấu cũng báo thiếu vùng (Phuoc: "Lưu cảnh nhưng
    /// ko đc", "Trong cảnh đã có nguồn Zoom nhưng khi lưu bố cục này lại bị báo lỗi đó").
    @discardableResult
    func saveLivePlacementToLook(_ layer: PlacedLayer) -> LookSaveOutcome {
        commitLivePlacementDraft()
        // Dải Zoom không phải vùng của Cảnh: chỉ nhớ theo Cảnh trên máy này.
        guard storedPlacementLayer(layer) != .ribbon else { return .unavailable }
        guard let show, let library, let geometry = livePlacementGeometry(layer), geometry.isPlaced,
            let look = content?.look(geometry.lookID), !look.builtIn,
            let placement = settings.value.livePlacements.placement(look: geometry.lookID, layer: layer)
        else { return .unavailable }
        var zoomInput: InputSourceID?
        if case .input(let ref)? = show.state.layers[.zoom] { zoomInput = ref.id }
        if layer == .zoom, zoomInput == nil { return .unavailable }
        library.save(look.savingLivePlacements([layer: placement], zoomInput: zoomInput))
        setLivePlacement(nil, layer: layer, lookID: geometry.lookID)
        return .saved
    }
}
