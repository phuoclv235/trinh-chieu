import CoreModel
import Foundation

/// Một lần bấm "Về đang chiếu" (Phuoc 2026-12-20, `⌃⌘L`). `token` tăng mỗi lần bấm để các khung nhận ra lần bấm mới
/// cả khi đích không đổi.
struct LiveRevealRequest: Equatable {
    let token: Int
    /// Thẻ media khung Media mở tới; `nil` khi không có media nào đang lên (khung Media giữ nguyên).
    let media: LiveReveal.MediaTarget?
}

/// "Về đang chiếu": đưa các khung của màn điều khiển về đúng thứ đang lên màn. Chỉ đổi cách xem, không gửi lệnh nào
/// làm đổi màn (`selectItem`, `loadPlan` chỉ đổi nguồn đang xem).
extension AppEnvironment {
    /// Có gì để quay về không: trang đang chiếu hoặc một media ghim ở Nền, Clip, Lớp phủ.
    var canRevealLive: Bool {
        guard let state = show?.state else { return false }
        return state.live != nil || !LiveReveal.mediaTargets(in: state).isEmpty
    }

    /// Đang xem chỗ khác: lưới trang hoặc dòng chọn ở Chương trình lệch nguồn đang lên. Nút sáng cam.
    var isAwayFromLive: Bool {
        guard let live = show?.state.live else { return false }
        if let selected = show?.state.selected, selected != live.source {
            return true
        }
        if case .planItem(let planID, let itemID) = live.source {
            if planID != activePlan?.id {
                return true
            }
            if let selected = planEditing.selectedItemID, selected != itemID {
                return true
            }
        }
        return false
    }

    /// Lưới trang về nguồn đang chiếu, cuộn tới trang đang lên; Chương trình mở đúng chương trình, chọn, cuộn tới
    /// mục đang chiếu; Bảng Sân khấu đóng; khung Media mở đúng ngăn, nháy thẻ media đang lên (Clip, Nền, Lớp phủ).
    /// Bấm lại trong vòng ``LiveReveal/repeatWindow`` giây thì khung Media sang lớp media kế.
    @discardableResult func revealLive(now: Date = Date()) -> Bool {
        guard let state = show?.state, canRevealLive else { return false }
        if let live = state.live {
            if case .planItem(let planID, let itemID) = live.source {
                // Đang Khoá thì không đổi được sang chương trình khác: lõi cũng chặn, lưới vẫn về nguồn đang chiếu.
                if planID != activePlan?.id, !state.isLocked || planID == state.activePlanID {
                    openPlan(planID)
                }
                if planID == activePlan?.id {
                    planEditing.selectedItemID = itemID
                }
            }
            if show?.state.selected != live.source {
                send(.selectItem(live.source))
            }
        }
        let isRepeat = lastLiveReveal.map { now.timeIntervalSince($0.at) <= LiveReveal.repeatWindow } ?? false
        let media = LiveReveal.mediaTarget(
            among: LiveReveal.mediaTargets(in: state), after: isRepeat ? lastLiveReveal?.layer : nil)
        lastLiveReveal = (now, media?.layer)
        pendingMediaReveal = media
        liveReveal = LiveRevealRequest(token: (liveReveal?.token ?? 0) &+ 1, media: media)
        return true
    }
}

extension MediaRoleTab {
    /// Ngăn của khung Media ứng với một lớp media.
    init?(revealing layer: LayerKind) {
        switch layer {
        case .background: self = .background
        case .clip: self = .clip
        case .overlay: self = .overlay
        default: return nil
        }
    }
}
