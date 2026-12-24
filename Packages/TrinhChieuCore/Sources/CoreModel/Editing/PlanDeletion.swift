import Foundation

/// Lý do không xoá được một chương trình buổi nhóm lúc này (xoá chương trình, 2026-12-20).
public enum PlanDeletionBlock: Sendable, Equatable {
    /// Chương trình đang chạy và đang Khoá khi đang nhóm (TD.2): mở khoá trước.
    case locked
    /// Một mục của chương trình đang lên màn: xoá lớp chữ hoặc chuyển sang mục khác trước.
    case onAir

    /// Câu giải thích trên menu, hộp xác nhận.
    public var message: String {
        switch self {
        case .locked: UIText.t("Chương trình đang khoá khi đang nhóm. Mở khoá rồi xoá.")
        case .onAir: UIText.t("Một mục của chương trình đang lên màn. Xoá lớp chữ hoặc chiếu mục khác rồi xoá.")
        }
    }
}

extension ShowState {
    /// Chương trình `planID` có xoá vào thùng rác được không; `nil` là được.
    ///
    /// Chỉ chặn khi việc xoá làm hỏng phần đang chạy: chương trình đang chạy bị khoá, hoặc nguồn đang lên màn là một
    /// mục của chương trình. Chương trình khác vẫn xoá được khi đang khoá, vì khoá chỉ giữ chương trình đang chạy. Bộ
    /// trình chiếu, media mà chương trình trỏ tới không bị xoá theo, nên lớp nền, Clip đang lấy từ đó vẫn chạy tiếp.
    public func planDeletionBlock(_ planID: UUID) -> PlanDeletionBlock? {
        if isLocked, activePlanID == planID {
            return .locked
        }
        if case .planItem(let livePlanID, _)? = live?.source, livePlanID == planID {
            return .onAir
        }
        return nil
    }
}
