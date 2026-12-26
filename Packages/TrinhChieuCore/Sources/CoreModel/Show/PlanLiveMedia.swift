import Foundation

/// Mục media của chương trình đang chạy trên một lớp (Phuoc 2026-12-20: "Chỗ dòng rundown đang chạy chưa có
/// gradient"). Mục media có lớp chiếu riêng, hay clip bấm từ khung Media, lên lớp mà không đổi trang đang chiếu, nên
/// `ShowState.live` không trỏ tới mục. Hàm này tìm mục ứng với media đang trên lớp để Chương trình sáng dòng đó.
public enum PlanLiveMedia {
    public struct Hit: Sendable, Equatable {
        public var itemID: UUID
        public var layer: LayerKind
        /// Lúc media lên lớp.
        public var startedAt: Date
    }

    /// Lớp Clip/Ảnh nhận mọi mục media cùng tệp; lớp Nền, Lớp phủ chỉ nhận mục chọn đúng lớp đó (ảnh nền ghim chung
    /// cho nhiều mục không làm sáng nhầm mục).
    static let layers: [LayerKind] = [.clip, .background, .overlay]

    /// Mục media ứng với media đang trên lớp; nhiều lớp cùng khớp thì lớp lên sau cùng. Nhiều mục cùng tệp thì theo
    /// thứ tự `preferred` (mục vừa bấm, rồi mục đang chọn), không có thì mục đầu tiên trong chương trình.
    public static func hit(plan: ServicePlan, layers state: [LayerKind: LayerState], preferred: [UUID]) -> Hit? {
        var best: Hit?
        for layer in layers {
            guard case .media(let mediaID, let since)? = state[layer] else { continue }
            let candidates: [PlanMediaItem] = plan.items.compactMap { item in
                guard case .media(let media) = item, media.mediaID == mediaID else { return nil }
                if layer == .clip { return media }
                return media.layer == layer ? media : nil
            }
            guard !candidates.isEmpty else { continue }
            let chosen = preferred.lazy.compactMap { id in candidates.first { $0.id == id } }.first ?? candidates[0]
            if best.map({ since > $0.startedAt }) ?? true {
                best = Hit(itemID: chosen.id, layer: layer, startedAt: since)
            }
        }
        return best
    }
}
