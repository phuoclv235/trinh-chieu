import Foundation

/// Nguồn vào ghim ở lớp Nền hoặc Lớp phủ (T1.27): camera làm nền dưới lời, khung người tách nền trên cùng. Lớp Zoom
/// (T1.25) đi đường riêng trong ``SceneResolver/outputScene`` và ``SceneResolver/layeredLayers``.
extension SceneResolver {
    /// Nguồn vào nào được vẽ trên một đầu ra.
    ///
    /// - ``all``: Màn LED và bản xem trước của nó; màn hình nhắc có vùng hiện cho nguồn ở lớp Zoom.
    /// - ``pinnedOnly``: hình gửi Zoom mặc định, màn hình nhắc không có vùng cho nguồn. Nguồn ở lớp Zoom bị bỏ (hình gửi
    ///   đi theo bố cục riêng); nguồn ở Nền, Lớp phủ vẫn vẽ trừ nguồn mang hình họp.
    /// - ``exceptMeeting``: hình gửi Zoom khi bật "Gửi cả nguồn vào lên Zoom" (Phuoc 2026-12-23, phương án A): mọi
    ///   nguồn ở mọi lớp, trừ nguồn mang hình họp.
    ///
    /// "Nguồn mang hình họp" là nguồn Zoom (``InputSourceID/isZoom``) hoặc Nguồn bắt hình chụp cửa sổ, ứng dụng họp
    /// (``ShowContentProvider/carriesMeeting(_:)``): không bao giờ lên hình gửi Zoom, để hình Zoom không quay vòng.
    enum InputGate: Sendable, Equatable {
        case all
        case pinnedOnly
        case exceptMeeting

        /// Hình gửi Zoom theo công tắc ``BroadcastOverrides/sendInputs``.
        static func broadcast(sendInputs: Bool) -> InputGate {
            sendInputs ? .exceptMeeting : .pinnedOnly
        }

        /// Nguồn `id` ở lớp Zoom (`onZoomLayer`) hay ở Nền, Lớp phủ được vẽ trên đầu ra này.
        @MainActor func allows(_ id: InputSourceID, onZoomLayer: Bool, provider: any ShowContentProvider) -> Bool {
            switch self {
            case .all:
                return true
            case .pinnedOnly where onZoomLayer:
                return false
            case .pinnedOnly, .exceptMeeting:
                return !SceneResolver.carriesMeeting(id, provider: provider)
            }
        }
    }

    /// Nguồn mang hình họp: nguồn Zoom hoặc Nguồn bắt hình chụp phần mềm họp (bí danh đổi ra mã thật trước khi tra).
    @MainActor static func carriesMeeting(_ id: InputSourceID, provider: any ShowContentProvider) -> Bool {
        if id.isZoom || provider.carriesMeeting(id) {
            return true
        }
        guard let real = provider.inputRef(for: id)?.id, real != id else {
            return false
        }
        return real.isZoom || provider.carriesMeeting(real)
    }

    /// Nguồn ở lớp `layer` (Nền hoặc Lớp phủ) cần vẽ trên đầu ra này, hoặc `nil`. Không vẽ khi:
    /// - lớp không mang nguồn vào;
    /// - đầu ra không cho nguồn đó (`gate`: hình gửi Zoom bỏ nguồn mang hình họp);
    /// - Cảnh đã có vùng hiện cho đúng camera đó (`cameras`, TV.2): vùng của Cảnh thắng, không vẽ hai lần.
    @MainActor static func pinnedLayerInput(
        _ layer: LayerKind, state: ShowState, cameras: [InputSourceID: InputRef], gate: InputGate,
        provider: any ShowContentProvider
    ) -> InputRef? {
        guard case .input(let ref)? = state.layers[layer] else {
            return nil
        }
        if !gate.allows(ref.id, onZoomLayer: false, provider: provider) {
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
        gate: InputGate, provider: any ShowContentProvider, now: Date
    ) -> RenderLayer? {
        if let ref = Self.pinnedLayerInput(
            .background, state: state, cameras: cameras, gate: gate, provider: provider)
        {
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
