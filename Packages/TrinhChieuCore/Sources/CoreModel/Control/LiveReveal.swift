import Foundation

/// "Về đang chiếu" (Phuoc 2026-12-20, `⌃⌘L`): chọn thẻ media mà khung Media phải mở tới. Chỉ là cách xem của màn điều
/// khiển, không đổi gì trên màn.
///
/// Thứ tự ưu tiên: Clip (video đang phát, dễ cần tua nhất), rồi Nền đang ghim, rồi Lớp phủ. Bấm lại ngay sau một lần
/// về (truyền `previous`) thì sang lớp media kế đang lên, hết thì vòng lại lớp đầu.
public enum LiveReveal {
    /// Một thẻ media đang lên màn.
    public struct MediaTarget: Equatable, Sendable {
        public var layer: LayerKind
        public var mediaID: MediaID

        public init(layer: LayerKind, mediaID: MediaID) {
            self.layer = layer
            self.mediaID = mediaID
        }
    }

    /// Thứ tự ưu tiên của các lớp media.
    public static let mediaOrder: [LayerKind] = [.clip, .background, .overlay]

    /// Các thẻ media đang lên màn theo thứ tự ưu tiên.
    public static func mediaTargets(in state: ShowState) -> [MediaTarget] {
        mediaTargets(clip: state.clipMedia, background: state.backgroundOverride, overlay: state.overlayMedia)
    }

    public static func mediaTargets(clip: MediaID?, background: MediaID?, overlay: MediaID?) -> [MediaTarget] {
        var list: [MediaTarget] = []
        if let clip { list.append(MediaTarget(layer: .clip, mediaID: clip)) }
        if let background { list.append(MediaTarget(layer: .background, mediaID: background)) }
        if let overlay { list.append(MediaTarget(layer: .overlay, mediaID: overlay)) }
        return list
    }

    /// Thẻ cần mở tới. `previous` là lớp của lần về ngay trước (bấm lặp), `nil` khi là lần bấm mới.
    public static func mediaTarget(among targets: [MediaTarget], after previous: LayerKind?) -> MediaTarget? {
        guard !targets.isEmpty else { return nil }
        guard let previous, let index = targets.firstIndex(where: { $0.layer == previous }) else {
            return targets[0]
        }
        return targets[(index + 1) % targets.count]
    }

    /// Lần bấm cách lần trước tối đa bấy nhiêu giây thì tính là bấm lặp (sang lớp media kế).
    public static let repeatWindow: TimeInterval = 4
}
