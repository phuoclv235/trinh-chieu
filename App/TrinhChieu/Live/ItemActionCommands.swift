import CoreModel
import Foundation
import SwiftUI

/// Yêu cầu mở bảng "Hành động của mục" (TD.9 PR 2).
struct ItemActionsRequest: Identifiable, Equatable {
    let id = UUID()
    let itemID: UUID
}

/// Hành động theo mục (TD.9 PR 2, mẫu `design/service-flow.html?state=item-actions`, Phuoc duyệt 2026-12-15): mở bảng,
/// sửa hành động, nhạc, Cảnh khi vào mục và "Trả lại như trước". Mỗi lần sửa là một bước hoàn tác của chương trình;
/// đang Khoá thì bị chặn như mọi sửa mục khác (TD.2).
extension AppEnvironment {
    /// Mở bảng cho một mục chiếu được của chương trình đang mở.
    func openItemActions(for itemID: UUID) {
        guard activePlan?.items.first(where: { $0.id == itemID })?.isLiveable == true else { return }
        itemActions = ItemActionsRequest(itemID: itemID)
    }

    /// Mục chương trình đang mở theo mã.
    func planItem(id: UUID) -> ServicePlanItem? {
        activePlan?.items.first { $0.id == id }
    }

    /// Sửa được hành động của mục không (không Khoá, có thư viện).
    var canEditItemActions: Bool {
        library != nil && !isActivePlanLocked
    }

    /// Sửa một mục chương trình; mục không còn thì không làm gì.
    func editPlanItem(_ actionName: String, id: UUID, _ change: @escaping (inout ServicePlanItem) -> Void) {
        guard allowsPlanEdit(GuardedEdit.editPlanItem) else { return }
        editPlan(actionName) { plan in
            guard let index = plan.items.firstIndex(where: { $0.id == id }) else { return }
            change(&plan.items[index])
        }
    }

    /// Sửa danh sách hành động khi vào mục.
    func editItemActions(_ actionName: String, id: UUID, _ change: @escaping (inout [SlideAction]) -> Void) {
        editPlanItem(actionName, id: id) { item in
            var list = item.entryActions
            change(&list)
            item.entryActions = list
        }
    }

    /// Thêm một hành động vào cuối danh sách (bảng, kéo thả, chuột phải thẻ). Đủ 16 thì bỏ qua.
    func addItemAction(_ action: SlideAction, to id: UUID) {
        guard let item = planItem(id: id), item.isLiveable, item.entryActions.count < SlideAction.maxPerItem else {
            return
        }
        editItemActions(String(localized: "Thêm hành động của mục"), id: id) { $0.append(action) }
    }
}

/// Gắn thẻ vào mục và chạy thử (TD.9 PR 2b, mẫu `service-flow.html?state=item-actions`): kéo thẻ Nền, Lớp phủ,
/// Âm thanh hay Cảnh thả lên dòng mục, chuột phải thẻ › "Gắn vào mục đang chọn", nút "Chạy thử trên xem trước".
extension AppEnvironment {
    /// Mã kéo của thẻ Cảnh (dải Cảnh).
    static let lookDragPrefix = LibraryDrag.prefix + "look:"
    /// Mã kéo của nút Cảnh đèn ở ô Đèn (TL.8 mục 7.6).
    static let lightSceneDragPrefix = LibraryDrag.prefix + "light:"

    /// Thứ gắn được từ một mã kéo: thẻ media (mã media trần, theo ngăn của thẻ) hoặc thẻ Cảnh. Dòng thư viện
    /// (`trinhchieu:media:`, bài hát, Kinh Thánh) không gắn: thả lên dòng mục là thêm mục như trước.
    func itemAttachment(fromDrag payload: String) -> ItemActionsEditing.Attachment? {
        if payload.hasPrefix(Self.lightSceneDragPrefix) {
            let value = String(payload.dropFirst(Self.lightSceneDragPrefix.count))
            return UUID(uuidString: value).flatMap { lighting.sceneDirectory.scene($0) }.map { .lightScene($0) }
        }
        if payload.hasPrefix(Self.lookDragPrefix) {
            let value = String(payload.dropFirst(Self.lookDragPrefix.count))
            return UUID(uuidString: value).map { .look($0) }
        }
        guard !payload.hasPrefix(LibraryDrag.prefix), let info = library?.media[MediaID(payload)] else {
            return nil
        }
        return mediaAttachment(info)
    }

    /// Thẻ media gắn vào mục theo ngăn của nó (thẻ Clip: `nil`, thả lên dòng mục là thêm mục mới).
    func mediaAttachment(_ info: MediaAssetInfo) -> ItemActionsEditing.Attachment? {
        .media(info.id, kind: info.kind, role: mediaRole(of: info))
    }

    /// Gắn thẻ vào mục. Đang Khoá thì bị chặn như mọi sửa mục (có lời nhắc mở khoá).
    @discardableResult
    func attachToItem(_ attachment: ItemActionsEditing.Attachment, itemID: UUID) -> Bool {
        guard let item = planItem(id: itemID), item.isLiveable else { return false }
        var probe = item
        let lights = lighting.sceneDirectory
        guard ItemActionsEditing.attach(attachment, to: &probe, lights: lights) else { return false }
        editPlanItem(String(localized: "Gắn vào mục"), id: itemID) {
            ItemActionsEditing.attach(attachment, to: &$0, lights: lights)
        }
        return true
    }

    /// Mục đang chọn ở cột Chương trình, nếu chiếu được (đích của "Gắn vào mục đang chọn").
    var attachTargetItem: ServicePlanItem? {
        planEditing.selectedItemID.flatMap { planItem(id: $0) }.flatMap { $0.isLiveable ? $0 : nil }
    }

    /// Chạy thử trên xem trước: bật Tập dượt (Màn LED, cửa sổ phát giữ nguyên) rồi chiếu mục từ trang đầu, để thấy
    /// Cảnh, nền, hành động chạy ở khung xem trước. Nhạc không phát khi Tập dượt. Tắt Tập dượt để quay lại.
    func testRunItem(_ itemID: UUID) {
        guard let plan = activePlan, plan.items.first(where: { $0.id == itemID })?.isLiveable == true else { return }
        if show?.state.isRehearsal != true {
            send(.setRehearsal(true))
        }
        goLive(.planItem(planID: plan.id, itemID: itemID), slideIndex: 0)
    }
}

/// Chuột phải thẻ Cảnh hoặc thẻ media › "Gắn vào mục đang chọn" (tên mục ở sau). Không có mục chọn, hoặc thẻ không
/// gắn được (thẻ Clip), thì không hiện.
struct AttachToItemMenuItem: View {
    let attachment: ItemActionsEditing.Attachment?
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if let attachment, let item = environment.attachTargetItem {
            let title = PlanItemInfo(item: item, environment: environment).title
            Button {
                environment.attachToItem(attachment, itemID: item.id)
            } label: {
                Text(verbatim: UIText.s("Gắn vào mục đang chọn: %@", "\(title)"))
            }
            .disabled(!environment.canEditItemActions)
            Divider()
        }
    }
}

/// Câu chữ của hành động theo mục: dấu trên dòng mục, câu khi di chuột, ô "Sắp đổi".
@MainActor enum ItemActionText {
    /// Một dấu trên dòng mục.
    struct Mark: Hashable {
        var icon: String
        var isMissing = false
    }

    /// Dấu theo loại, mỗi loại một lần, theo thứ tự: bố cục, hình, nhạc, đồng hồ, Zoom, phụ đề, màn nhắc, khác.
    static func marks(_ item: ServicePlanItem, environment: AppEnvironment) -> [Mark] {
        var icons: [String] = []
        func add(_ icon: String) {
            if !icons.contains(icon) { icons.append(icon) }
        }
        if item.lookID != nil { add(icon(for: .setLook(.program, lookID: OutputLook.fullScreenID))) }
        if item.audio?.autoPlay == true { add("speaker.wave.2") }
        // Công tắc Đèn tắt: không dấu đèn (TL.8 mục 7).
        let lightsOn = environment.lighting.sceneDirectory.isAvailable
        for action in item.entryActions where lightsOn || action.lightFade == nil {
            add(icon(for: action))
        }
        let order = [
            "rectangle.3.group", "photo", "speaker.wave.2", "stopwatch", "video", "captions.bubble", "text.bubble",
            "speaker.slash", "bolt", "lightbulb",
        ]
        let missing = item.entryActions.contains { SlideActionText.line($0, environment: environment).isMissing }
        var sorted = icons.sorted {
            (order.firstIndex(of: $0) ?? order.count) < (order.firstIndex(of: $1) ?? order.count)
        }
        if missing {
            sorted.append("exclamationmark.triangle")
        }
        return sorted.map { Mark(icon: $0, isMissing: $0 == "exclamationmark.triangle") }
    }

    /// Nhóm biểu tượng của một hành động cho dấu trên dòng mục.
    static func icon(for action: SlideAction) -> String {
        switch action {
        case .setLook: return "rectangle.3.group"
        case .setLayerMedia, .clearLayer: return "photo"
        case .playAudio, .stopAudio: return "speaker.wave.2"
        case .setTimer, .startTimer, .pauseTimer, .resetTimer, .startItemCountdown, .setLedCountdown:
            return "stopwatch"
        case .setInputLive: return "video"
        case .setCaptionsVisible: return "captions.bubble"
        case .setStageMessage: return "text.bubble"
        case .setMediaMuted: return "speaker.slash"
        case .sendDeviceCommand: return "antenna.radiowaves.left.and.right"
        case .runLightScene, .releaseLightScene: return "lightbulb"
        case .startRecording: return "record.circle"
        case .stopRecording: return "stop.circle"
        case .showSlide: return "rectangle.on.rectangle"
        case .runMacro, .autoAdvance: return "bolt"
        }
    }

    /// Những gì đổi khi vào mục, mỗi dòng một câu: Cảnh Màn LED, nhạc của mục, rồi hành động theo thứ tự.
    static func entryLines(_ item: ServicePlanItem, environment: AppEnvironment) -> [SlideActionText.Line] {
        var lines: [SlideActionText.Line] = []
        if let lookID = item.lookID {
            let name = environment.availableLooks(for: .program, includingRemoved: true).first { $0.id == lookID }?.name
            lines.append(
                SlideActionText.Line(
                    text: "Màn LED đổi sang “\(name ?? "cảnh đã xoá")”", icon: "rectangle.3.group",
                    isMissing: name == nil))
        }
        if let audio = item.audio, audio.autoPlay {
            let name = environment.library?.media[audio.mediaID]?.originalName
            lines.append(
                SlideActionText.Line(
                    text: "Phát nhạc “\(name ?? "đã xoá")”" + (audio.loop ? String(localized: " (lặp)") : ""),
                    icon: "speaker.wave.2",
                    isMissing: name == nil))
        }
        let lights = environment.lighting.sceneDirectory
        for action in item.entryActions {
            if action.lightFade != nil {
                // Câu đèn theo lời nối (TL.8 mục 7.4); công tắc tắt thì không nói gì về đèn.
                if let line = SlideActionText.lightEntryLine(action, directory: lights) { lines.append(line) }
            } else {
                lines.append(SlideActionText.line(action, environment: environment))
            }
        }
        return lines
    }

    /// Câu khi di chuột lên dấu trên dòng mục.
    static func tooltip(_ item: ServicePlanItem, environment: AppEnvironment) -> String {
        var text = [String(localized: "VÀO MỤC")] + entryLines(item, environment: environment).map { "• " + $0.text }
        if item.restoresOnLeave {
            text += [String(localized: "RỜI MỤC"), String(localized: "• Trả lại như trước những gì mục đã đổi")]
        }
        return text.joined(separator: "\n")
    }

    /// Ô "Sắp đổi" dưới mục kế tiếp: những gì đổi khi bấm mục đó, kể cả phần mục đang chiếu trả lại. Rỗng: không hiện.
    static func upcomingLines(next item: ServicePlanItem, environment: AppEnvironment) -> [SlideActionText.Line] {
        var lines: [SlideActionText.Line] = []
        let state = environment.show?.state
        if let restore = state?.itemRestore, restore.itemID != item.id,
            !restore.changes.isEmpty || (restore.light != nil && environment.lighting.sceneDirectory.isAvailable)
        {
            lines.append(
                SlideActionText.Line(
                    text: String(localized: "Mục đang chiếu trả lại như trước"), icon: "arrow.uturn.backward"))
        }
        if let audio = state?.audio, audio.autoPlayItemID != nil, audio.autoPlayItemID != item.id,
            audio.fadeOutUntil == nil
        {
            lines.append(
                SlideActionText.Line(text: String(localized: "Nhạc đang phát mờ dần rồi dừng"), icon: "speaker.slash"))
        }
        lines += entryLines(item, environment: environment)
        return lines
    }
}
