import CoreModel
import Foundation

/// Quyền của một thiết bị đã ghép (giai đoạn 5, mục 2.3). Tên trong JSON là hợp đồng với trang remote.
public enum RemoteRole: String, Sendable, Hashable, Codable, CaseIterable {
    /// "Chỉ sang trang": chỉ `next`, `previous`. Mặc định khi ghép.
    case advance
    /// "Điều khiển đầy đủ": mọi hành động trong danh sách cho phép của remote.
    case `operator`

    /// Hành động này có được gửi từ thiết bị mang quyền này không. Hành động ngoài `ControlAction.isRemoteSafe` luôn bị
    /// từ chối, dù quyền nào.
    public func allows(_ action: ControlAction) -> Bool {
        guard action.isRemoteSafe else {
            return false
        }
        switch self {
        case .advance:
            return action.isAdvance
        case .operator:
            return true
        }
    }
}
