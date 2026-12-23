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

    /// Chỉ số các hành động hiện ở danh sách bên dưới các dòng sẵn, theo thứ tự. Có danh mục Cảnh đèn thì hành động
    /// chạy Cảnh đèn nền đầu tiên cũng có dòng sẵn "Cảnh đèn" (TL.8 mục 7.3) nên không liệt kê.
    public static func listedIndices(_ actions: [SlideAction], lights: LightSceneDirectory = .unavailable) -> [Int] {
        let lightRow = lightBaseIndex(in: actions, lights: lights)
        return actions.indices.filter { !isQuickRow(actions[$0]) && $0 != lightRow }
    }

    // MARK: - Cảnh đèn (TL.8 mục 7.3)

    /// Chỉ số hành động chạy Cảnh đèn nền đầu tiên (dòng "Cảnh đèn" của bảng). Cảnh không có trong danh mục (đã xoá,
    /// hoặc công tắc Đèn tắt) không tính: hành động đó hiện ở danh sách để xoá được.
    public static func lightBaseIndex(in actions: [SlideAction], lights: LightSceneDirectory) -> Int? {
        actions.firstIndex { action in
            guard case .runLightScene(let id, _) = action, let scene = lights.scene(id) else { return false }
            return !scene.isOverlay
        }
    }

    /// Cảnh đèn nền mục đặt khi vào mục (dòng "Cảnh đèn"); `nil` là "Không đổi".
    public static func lightBase(in actions: [SlideAction], lights: LightSceneDirectory) -> UUID? {
        guard let index = lightBaseIndex(in: actions, lights: lights),
            case .runLightScene(let id, _) = actions[index]
        else { return nil }
        return id
    }

    /// Đặt Cảnh đèn nền khi vào mục: thay hành động cảnh nền đầu tiên (giữ thời gian mờ đã chọn), chưa có thì chèn
    /// sau các dòng Cảnh và Nền. `nil` là "Không đổi" (xoá hành động đó). `false` khi đã đủ hành động.
    @discardableResult
    public static func setLightBase(
        _ sceneID: UUID?, in actions: inout [SlideAction], lights: LightSceneDirectory
    ) -> Bool {
        if let index = lightBaseIndex(in: actions, lights: lights) {
            guard let sceneID else {
                actions.remove(at: index)
                return true
            }
            if case .runLightScene(_, let fade) = actions[index] {
                actions[index] = .runLightScene(sceneID, fade: fade)
            }
            return true
        }
        guard let sceneID else { return true }
        guard actions.count < SlideAction.maxPerItem else { return false }
        let index = actions.firstIndex { !isQuickRow($0) } ?? actions.endIndex
        actions.insert(.runLightScene(sceneID, fade: nil), at: index)
        return true
    }

    /// Thời gian mờ của hành động đèn ở `index` (`nil` là theo cảnh, 0 là cắt ngay). Không phải hành động đèn thì
    /// không làm gì.
    public static func setLightFade(_ fade: Double?, at index: Int, in actions: inout [SlideAction]) {
        guard actions.indices.contains(index) else { return }
        let value = SlideAction.validatedLightFade(fade)
        switch actions[index] {
        case .runLightScene(let id, _): actions[index] = .runLightScene(id, fade: value)
        case .releaseLightScene(let id, _): actions[index] = .releaseLightScene(id, fade: value)
        default: return
        }
    }

    /// Trần phút của hành động Bắt đầu ghi hình ở `index` (TG.2), kẹp ``SlideAction/recordingMinutesRange``. Không phải
    /// hành động đó thì không làm gì.
    public static func setRecordingMinutes(_ minutes: Int, at index: Int, in actions: inout [SlideAction]) {
        guard actions.indices.contains(index), case .startRecording = actions[index] else { return }
        actions[index] = .startRecording(maxMinutes: SlideAction.validatedRecordingMinutes(minutes))
    }

    /// Các lựa chọn của ô thời gian mờ: "Theo cảnh" (`nil`), "Cắt ngay" (0), rồi các giây hay dùng.
    public static let lightFadeChoices: [Double?] = [nil, 0, 1, 2, 3, 5, 10]

    /// Đổi chỗ hành động ở `index` với hành động liệt kê kề trên (`step` -1) hoặc kề dưới (`step` 1). Bỏ qua các dòng
    /// sẵn nằm giữa. `false` khi không dời được.
    @discardableResult
    public static func move(
        _ index: Int, by step: Int, in actions: inout [SlideAction], lights: LightSceneDirectory = .unavailable
    ) -> Bool {
        let listed = listedIndices(actions, lights: lights)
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
        /// Nút Cảnh đèn (TL.8 mục 7.6): cảnh nền thay cảnh nền đang gắn, cảnh chồng thêm mới.
        case lightScene(LightSceneRef)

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
    public static func attach(
        _ attachment: Attachment, to item: inout ServicePlanItem, lights: LightSceneDirectory = .unavailable
    ) -> Bool {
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
        case .lightScene(let scene):
            var actions = item.entryActions
            if scene.isOverlay {
                let already = actions.contains {
                    if case .runLightScene(scene.id, _) = $0 { return true }
                    return false
                }
                guard !already else { return true }
                guard actions.count < SlideAction.maxPerItem else { return false }
                actions.append(.runLightScene(scene.id, fade: nil))
            } else {
                guard setLightBase(scene.id, in: &actions, lights: lights) else { return false }
            }
            item.entryActions = actions
        }
        return true
    }

    /// Mục có gì chạy khi vào mục không (để vẽ dấu trên dòng mục và ô "Sắp đổi").
    public static func hasEntryChanges(_ item: ServicePlanItem) -> Bool {
        item.lookID != nil || item.audio?.autoPlay == true || !item.entryActions.isEmpty
    }
}
