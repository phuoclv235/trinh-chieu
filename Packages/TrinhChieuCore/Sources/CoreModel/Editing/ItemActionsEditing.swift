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

    /// Thứ gắn vào mục bằng kéo thẻ thả lên dòng mục hoặc chuột phải thẻ › "Gắn vào mục đang chọn" (TD.9 PR 2b).
    public enum Attachment: Hashable, Sendable {
        /// Thẻ Cảnh: Cảnh Màn LED khi vào mục.
        case look(UUID)
        /// Thẻ Nền, Lớp phủ: ghim media lên lớp đó khi vào mục.
        case layerMedia(LayerKind, MediaID)
        /// Thẻ Âm thanh: nhạc của mục.
        case audio(MediaID)

        /// Thẻ media theo ngăn của nó; âm thanh luôn là nhạc của mục. Thẻ Clip không gắn (`nil`): lớp Clip phát một lần
        /// theo mục media riêng (`setLayerMedia` chỉ ghim Nền, Lớp phủ), nên thả thẻ Clip lên dòng mục là thêm mục mới.
        public static func media(_ id: MediaID, kind: MediaKind, role: MediaRole?) -> Attachment? {
            switch kind {
            case .audio:
                return .audio(id)
            case .image, .video:
                switch role ?? .background {
                case .background: return .layerMedia(.background, id)
                case .clip: return nil
                case .overlay: return .layerMedia(.overlay, id)
                }
            }
        }
    }

    /// Gắn một thẻ vào mục. Cùng lớp, cùng loại thì thay cái cũ (thả lại là đổi, không chồng). Nhạc giữ Tự phát và
    /// Lặp đã chọn lần trước (mặc định Tự phát). `false` khi mục không chiếu được hoặc đã đủ hành động.
    @discardableResult
    public static func attach(_ attachment: Attachment, to item: inout ServicePlanItem) -> Bool {
        guard item.isLiveable else { return false }
        switch attachment {
        case .look(let lookID):
            item.lookID = lookID
        case .audio(let media):
            item.audio = PlanItemAudio(
                mediaID: media, autoPlay: item.audio?.autoPlay ?? true, loop: item.audio?.loop ?? false)
        case .layerMedia(let layer, let media):
            guard layer == .background || layer == .overlay else { return false }
            var actions = item.entryActions
            if layer == .background {
                setBackground(media, in: &actions)
            } else {
                actions.removeAll {
                    if case .setLayerMedia(layer, _?) = $0 { return true }
                    return false
                }
                actions.append(.setLayerMedia(layer, media))
            }
            guard actions.count <= SlideAction.maxPerItem else { return false }
            item.entryActions = actions
        }
        return true
    }

    /// Mục có gì chạy khi vào mục không (để vẽ dấu trên dòng mục và ô "Sắp đổi").
    public static func hasEntryChanges(_ item: ServicePlanItem) -> Bool {
        item.lookID != nil || item.audio?.autoPlay == true || !item.entryActions.isEmpty
    }
}
