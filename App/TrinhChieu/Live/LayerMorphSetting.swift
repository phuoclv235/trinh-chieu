import CoreModel
import Foundation

// Morph lớp trên LED (Phuoc chọn A 2026-12-28): nhịp lưu theo máy (Cài đặt › Trực tiếp), kéo trong Chỉnh vị trí thì lớp
// bám tay (``ShowSettings/placementDragging``).
extension AppEnvironment {
    static let layerMorphKey = "live.layerMorph"

    /// Nhịp morph máy này nhớ; chưa chọn hay giá trị lạ thì Vừa (0,6 giây).
    static var storedLayerMorph: LayerMorphPace {
        UserDefaults.standard.string(forKey: layerMorphKey).flatMap(LayerMorphPace.init(rawValue:)) ?? .medium
    }

    /// Đổi nhịp morph, có hiệu lực ngay.
    func setLayerMorph(_ pace: LayerMorphPace) {
        UserDefaults.standard.set(pace.rawValue, forKey: Self.layerMorphKey)
        show?.updateSettings(showSettings)
    }
}
