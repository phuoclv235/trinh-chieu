import Foundation

/// Ghi đè riêng cho hình gửi Zoom cả buổi (TE.1, TV.6; mẫu `design/text-motion.html`). Chỉ đổi Cửa sổ phát; LED, màn
/// hình nhắc và bản xem trước của chúng giữ nguyên. Bản xem trước của hình gửi Zoom dùng cùng cảnh nên vẫn giống hệt.
public struct BroadcastOverrides: Sendable, Hashable {
    /// `false`: chữ trên hình gửi Zoom chỉ Mờ chéo ("Hiệu ứng trên hình gửi Zoom: Chỉ Mờ chéo" ở Cài đặt › Trực tiếp),
    /// vì Zoom nén mạnh khi hình đổi nhiều.
    public var textMotion: Bool
    /// `true`: vùng camera đang vẽ nguyên khung thì làm mờ phông mức Vừa (nút nhanh "Phông camera: Mờ" ở ô Zoom). Chỉ
    /// camera đã cho phép tách nền; vùng đã Bỏ phông hay Làm mờ giữ như bố cục.
    public var blurCamera: Bool
    /// `true`: nguồn vào đang ở lớp Zoom của LED (chụp cửa sổ, màn hình, camera) cũng lên hình gửi Zoom (công tắc
    /// "Gửi cả nguồn vào lên Zoom", Phuoc 2026-12-23). Nguồn Zoom và nguồn chụp phần mềm họp luôn bị bỏ
    /// (``SceneResolver/InputGate``). Mặc định tắt: hình gửi Zoom dựng theo bố cục gửi đi như trước.
    public var sendInputs: Bool

    public init(textMotion: Bool = true, blurCamera: Bool = false, sendInputs: Bool = false) {
        self.textMotion = textMotion
        self.blurCamera = blurCamera
        self.sendInputs = sendInputs
    }
}

extension RenderScene {
    /// Áp ``BroadcastOverrides`` lên cảnh hình gửi Zoom. Mặc định thì không đổi gì.
    @MainActor mutating func applyBroadcastOverrides(
        _ overrides: BroadcastOverrides, provider: any ShowContentProvider
    ) {
        guard overrides != BroadcastOverrides() else { return }
        for index in layers.indices {
            if !overrides.textMotion {
                layers[index].textMotion = nil
            }
            if overrides.blurCamera, SceneResolver.isCameraLayer(layers[index]) {
                blurCameraBackdrop(layer: index, provider: provider)
            }
        }
    }

    @MainActor private mutating func blurCameraBackdrop(layer index: Int, provider: any ShowContentProvider) {
        var changed = false
        for itemIndex in layers[index].items.indices {
            guard case .input(var ref, let frame, let fit) = layers[index].items[itemIndex], ref.cutout == nil,
                provider.allowsCutout(ref.id)
            else {
                continue
            }
            ref.cutout = .blur
            ref.backdropBlur = .medium
            layers[index].items[itemIndex] = .input(ref, frame: frame, fit: fit)
            changed = true
        }
        if changed {
            // Như bật tắt ở bố cục (``SceneResolver/cameraLayer``): mã nội dung đổi để có chuyển cảnh mềm.
            let origin = layers[index].contentID
            layers[index].contentID = UUID(hashing: "\(origin.uuidString):blur:\(BackdropBlur.medium.rawValue)")
        }
    }
}
