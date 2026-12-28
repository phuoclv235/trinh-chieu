import AppKit
import CoreModel
import Foundation

// Mờ dần khi xoá lớp (TD.3 PR 2): phím xoá từng lớp, nút xoá ở dải lớp và `F1` xoá tất cả mờ dần theo Cài đặt
// (Phuoc 2026-12-28: 0,8 giây); giữ `⇧` cùng phím xoá một lớp là cắt ngay. Bấm lặp khi đang mờ (kể cả `F1` lần hai)
// thì lõi tự cắt (``ShowState/isFadingOut(_:at:)``).
extension AppEnvironment {
    /// Khoá mới từ 2026-12-28: mặc định đổi 0,5 → 0,8 giây theo lời Phuoc, nên mọi máy bỏ giá trị nhớ của khoá cũ
    /// `live.clearFade` và về 0,8; ai cần khác thì chỉnh lại thanh trượt.
    static let clearFadeKey = "live.clearFade.v2"

    /// Thời lượng mờ khi xoá lớp mà máy này nhớ, mặc định ``ShowSettings/defaultClearFade``, kẹp 0 đến 3.
    static var storedClearFade: Double {
        let range = ShowSettings.clearFadeRange
        guard let value = UserDefaults.standard.object(forKey: clearFadeKey) as? Double, value.isFinite else {
            return ShowSettings.defaultClearFade
        }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    /// Thanh trượt trong Cài đặt: bước 0,1 giây, có hiệu lực ngay.
    func setClearFade(_ seconds: Double) {
        let range = ShowSettings.clearFadeRange
        let value = (min(max(seconds, range.lowerBound), range.upperBound) * 10).rounded() / 10
        UserDefaults.standard.set(value, forKey: Self.clearFadeKey)
        show?.updateSettings(showSettings)
    }

    /// Xoá một lớp: `cut` là cắt ngay (`fade: 0`), không thì theo Cài đặt. Lớp đã trống mà còn đang mờ vẫn gửi để lõi
    /// cắt nốt (bấm lặp).
    @discardableResult func clearLayer(_ layer: LayerKind, cut: Bool) -> Bool {
        guard let state = show?.state else { return false }
        let hasContent = state.layers[layer] != nil || (layer == .slide && state.live != nil)
        guard hasContent || state.isFadingOut(layer, at: Date()) else { return false }
        return send(.clearLayer(layer, fade: cut ? 0 : nil)) == .applied
    }

    /// Nút xoá ở dải lớp: giữ `⇧` khi bấm là cắt ngay.
    @discardableResult func clearLayerFromButton(_ layer: LayerKind) -> Bool {
        clearLayer(layer, cut: NSEvent.modifierFlags.contains(.shift))
    }
}
