import Foundation

/// Sửa hành động của mục chương trình (TD.9 PR 2, mẫu `design/service-flow.html?state=item-actions`). Bảng "Hành động
/// của mục" có sẵn các dòng hay dùng (Cảnh Màn hình nhắc, Cảnh gửi Zoom, Nền) rồi tới danh sách các hành động khác. Các
/// dòng sẵn đọc và ghi vào chính `entryActions` (Cảnh Màn LED là `lookID` của mục, nhạc là `audio`), nên tệp không
/// có trường nào mới.
public enum ItemActionsEditing {
    /// Đầu ra có dòng Cảnh sẵn trong bảng, ngoài Màn LED (Màn LED dùng `lookID` của mục).
    public static let quickLookTargets: [OutputTarget] = [.stage, .broadcast]

    /// Hành động có dòng sẵn trong bảng (không hiện ở danh sách bên dưới).
    public static func isQuickRow(_ action: SlideAction) -> Bool {
        switch action {
        case .setLook(let target, _):
            return quickLookTargets.contains(target)
        case .setLayerMedia(.background, _?):
            return true
        default:
            return false
        }
    }

    /// Cảnh mà mục đặt cho `target` khi vào mục: hành động `setLook` cuối cùng của đầu ra đó (cái sau thắng).
    public static func look(_ target: OutputTarget, in actions: [SlideAction]) -> UUID? {
        for case .setLook(target, let lookID) in actions.reversed() {
            return lookID
        }
        return nil
    }

    /// Đặt Cảnh của `target` khi vào mục; `nil` là giữ nguyên. Bỏ mọi `setLook` cũ của đầu ra đó, chèn cái mới lên
    /// đầu (Cảnh đổi trước, các hành động sau vẫn thắng như cũ).
    public static func setLook(_ target: OutputTarget, _ lookID: UUID?, in actions: inout [SlideAction]) {
        actions.removeAll {
            if case .setLook(target, _) = $0 { return true }
            return false
        }
        if let lookID {
            actions.insert(.setLook(target, lookID: lookID), at: 0)
        }
    }

    /// Nền mà mục ghim khi vào mục.
    public static func background(in actions: [SlideAction]) -> MediaID? {
        for case .setLayerMedia(.background, let media?) in actions.reversed() {
            return media
        }
        return nil
    }

    /// Đặt nền khi vào mục; `nil` là bỏ. Nền đứng sau các dòng Cảnh, trước các hành động khác.
    public static func setBackground(_ media: MediaID?, in actions: inout [SlideAction]) {
        actions.removeAll {
            if case .setLayerMedia(.background, _?) = $0 { return true }
            return false
        }
        guard let media else {
            return
        }
        let index = actions.firstIndex { action in
            if case .setLook = action { return false }
            return true
        }
        actions.insert(.setLayerMedia(.background, media), at: index ?? actions.endIndex)
    }

    /// Chỉ số các hành động hiện ở danh sách bên dưới các dòng sẵn, theo thứ tự.
    public static func listedIndices(_ actions: [SlideAction]) -> [Int] {
        actions.indices.filter { !isQuickRow(actions[$0]) }
    }

    /// Đổi chỗ hành động ở `index` với hành động liệt kê kề trên (`step` -1) hoặc kề dưới (`step` 1). Bỏ qua các dòng
    /// sẵn nằm giữa. `false` khi không dời được.
    @discardableResult
    public static func move(_ index: Int, by step: Int, in actions: inout [SlideAction]) -> Bool {
        let listed = listedIndices(actions)
        guard let position = listed.firstIndex(of: index), listed.indices.contains(position + step) else {
            return false
        }
        actions.swapAt(index, listed[position + step])
        return true
    }

    /// Mục có gì chạy khi vào mục không (để vẽ dấu trên dòng mục và ô "Sắp đổi").
    public static func hasEntryChanges(_ item: ServicePlanItem) -> Bool {
        item.lookID != nil || item.audio?.autoPlay == true || !item.entryActions.isEmpty
    }
}
