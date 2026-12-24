import CoreModel
import Foundation
import LibraryStore
import Observation
import os

private let placementLog = Logger(.output, "LivePlacement")

/// Chế độ Chỉnh vị trí (TB.8, mẫu `design/layer-placement.html`): kéo, đổi cỡ khối Zoom và khối phụ đề ngay trên
/// khung xem trước LED. Vị trí nhớ theo từng Cảnh trong ``AppSettings/livePlacements`` (đi theo `.tccfg`), không sửa
/// tệp Cảnh; "Lưu vào Cảnh…" mới ghi vào Cảnh.
@MainActor @Observable final class LivePlacementEditor {
    /// Đang ở chế độ Chỉnh vị trí.
    var isEditing = false {
        didSet { Self.capturesKeys = isEditing }
    }
    /// Bộ nghe phím Trực tiếp nhường các phím ``capturedKeyCodes`` khi đang Chỉnh vị trí.
    static var capturesKeys = false
    /// Mũi tên (123–126), Esc (53), Z (6).
    static let capturedKeyCodes: Set<UInt16> = [123, 124, 125, 126, 53, 6]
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

extension AppEnvironment {
    /// Khối `layer` trên Màn LED lúc này; `nil` khi không chỉnh được (chưa có hình Zoom, đang Dải Zoom, Cảnh ẩn khối).
    func livePlacementGeometry(_ layer: PlacedLayer) -> LivePlacementGeometry? {
        guard let show, let content else { return nil }
        return SceneResolver().livePlacementGeometry(layer, state: show.state, provider: content)
    }

    /// `⌃⌘K`, nút ở khung LED: vào hoặc thoát chế độ Chỉnh vị trí. Vào thì chọn khối đang có trên LED.
    func toggleLivePlacementEditing() {
        let editor = livePlacementEditor
        if editor.isEditing {
            endLivePlacementEditing()
            return
        }
        let other: PlacedLayer = editor.layer == .zoom ? .captions : .zoom
        let ribbon = isZoomRibbonLive
        if livePlacementGeometry(editor.layer) == nil, !(editor.layer == .zoom && ribbon),
            livePlacementGeometry(other) != nil || (other == .zoom && ribbon)
        {
            editor.layer = other
        }
        editor.isEditing = true
    }

    func endLivePlacementEditing() {
        commitLivePlacementDraft()
        livePlacementEditor.isEditing = false
    }

    /// Kéo dở: đổi ngay trên LED và xem trước, chưa ghi cài đặt. Gọi ``commitLivePlacementDraft()`` khi thả chuột.
    func dragLivePlacement(_ frame: UnitRect, layer: PlacedLayer, lookID: UUID, bleed: Bool) {
        livePlacementEditor.setDraft(LivePlacement(frame: frame, bleed: bleed), look: lookID, layer: layer)
        show?.updateSettings(showSettings)
        show?.tick()
    }

    /// Thả chuột: ghi vị trí đang kéo vào cài đặt (một bước Hoàn tác).
    func commitLivePlacementDraft() {
        guard let draft = livePlacementEditor.draft else { return }
        livePlacementEditor.clearDraft()
        setLivePlacement(draft.placement, layer: draft.layer, lookID: draft.look)
    }

    /// Đặt (hoặc bỏ, `nil` là "Đặt lại theo Cảnh") vị trí của khối trên Cảnh `lookID`; có hiệu lực ngay.
    func setLivePlacement(_ placement: LivePlacement?, layer: PlacedLayer, lookID: UUID) {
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
    }

    /// Ghi vị trí đang chỉnh vào tệp Cảnh (cho mọi buổi sau, mọi máy dùng thư viện này), rồi bỏ vị trí trực tiếp.
    /// Cảnh dựng sẵn không ghi được: trả `false`.
    @discardableResult
    func saveLivePlacementToLook(_ layer: PlacedLayer) -> Bool {
        commitLivePlacementDraft()
        guard let show, let library, let geometry = livePlacementGeometry(layer), geometry.isPlaced,
            let look = content?.look(geometry.lookID), !look.builtIn,
            let placement = settings.value.livePlacements.placement(look: geometry.lookID, layer: layer)
        else { return false }
        var zoomInput: InputSourceID?
        if case .input(let ref)? = show.state.layers[.zoom] { zoomInput = ref.id }
        library.save(look.applying([layer: placement], zoomInput: zoomInput))
        setLivePlacement(nil, layer: layer, lookID: geometry.lookID)
        return true
    }
}
