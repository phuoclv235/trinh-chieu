import Foundation

/// Nguồn vào ghim ở lớp Nền hoặc Lớp phủ (T1.27): camera làm nền dưới lời, khung người tách nền trên cùng. Lớp Zoom
/// (T1.25) đi đường riêng trong ``SceneResolver/outputScene`` và ``SceneResolver/layeredLayers``.
extension SceneResolver {
    /// Nguồn ở lớp `layer` (Nền hoặc Lớp phủ) cần vẽ trên đầu ra này, hoặc `nil`. Không vẽ khi:
    /// - lớp không mang nguồn vào;
    /// - đầu ra không mang hình Zoom (`showsInputs` tắt: hình gửi Zoom) mà nguồn là nguồn Zoom;
    /// - Cảnh đã có vùng hiện cho đúng camera đó (`cameras`, TV.2): vùng của Cảnh thắng, không vẽ hai lần.
    nonisolated static func pinnedLayerInput(
        _ layer: LayerKind, state: ShowState, cameras: [InputSourceID: InputRef], showsInputs: Bool
    ) -> InputRef? {
        guard case .input(let ref)? = state.layers[layer] else {
            return nil
        }
        if !showsInputs && ref.id.isZoom {
            return nil
        }
        if cameras.values.contains(where: { $0.id == ref.id }) {
            return nil
        }
        return ref
    }

    /// `contentID` gốc của nguồn ghim ở `layer`: khác mã của lớp Zoom để chuyển nguồn giữa các lớp thì lớp hoà tan.
    nonisolated static func pinnedInputContentID(_ id: InputSourceID, layer: LayerKind) -> UUID {
        UUID(hashing: "input:\(layer.rawValue):\(id.rawValue)")
    }

    /// Lớp nền mang nguồn vào, phủ `frame` kiểu "lấp đầy".
    static func inputBackgroundLayer(_ ref: InputRef, frame: PixelRect, in look: OutputLook) -> RenderLayer {
        let origin = pinnedInputContentID(ref.id, layer: .background)
        return RenderLayer(
            kind: .background, contentID: contentID(origin, in: look), items: [.input(ref, frame: frame, fit: .fill)])
    }

    /// Lớp phủ mang nguồn vào ở `frame`, kiểu `fit` của vùng (mặc định "vừa khung").
    static func inputOverlayLayer(
        _ ref: InputRef, frame: PixelRect, fit: ContentFit, in look: OutputLook
    ) -> RenderLayer {
        let origin = pinnedInputContentID(ref.id, layer: .overlay)
        return RenderLayer(
            kind: .overlay, contentID: contentID(origin, in: look), items: [.input(ref, frame: frame, fit: fit)])
    }

    /// Lớp nền vẽ ở vùng `background` khi nền đang là nguồn vào (gọi khi ``ShowState/layers`` có `.input` ở Nền):
    /// nguồn nếu vẽ được, không thì nền theo trang nằm dưới (hình gửi Zoom bỏ nguồn Zoom nhưng vẫn có nền).
    func pinnedInputBackground(
        state: ShowState, look: OutputLook, frame: PixelRect, fit: ContentFit, cameras: [InputSourceID: InputRef],
        showsInputs: Bool, provider: any ShowContentProvider, now: Date
    ) -> RenderLayer? {
        if let ref = Self.pinnedLayerInput(.background, state: state, cameras: cameras, showsInputs: showsInputs) {
            return Self.inputBackgroundLayer(ref, frame: frame, in: look)
        }
        guard
            let (page, origin, startedAt) = Self.backgroundSource(
                state.backgroundUnderInput, state: state, provider: provider, now: now)
        else {
            return nil
        }
        var layer = backgroundLayer(
            page, origin: origin, frame: frame, fit: fit, startedAt: startedAt, muted: state.mediaMuted,
            provider: provider)
        layer?.contentID = Self.contentID(origin, in: look)
        return layer
    }

    /// `true` khi lớp Nền đang là nguồn vào.
    nonisolated static func backgroundIsInput(_ state: ShowState) -> Bool {
        if case .input? = state.layers[.background] {
            return true
        }
        return false
    }
}
