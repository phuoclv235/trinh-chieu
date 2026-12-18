import Foundation
import Testing

@testable import CoreModel

@Suite("TL.8 PR 3: dòng Cảnh đèn của bảng Hành động của mục, kéo nút Cảnh đèn lên mục")
struct LightItemEditingTests {
    let base1 = fixedID(11)
    let base2 = fixedID(12)
    let overlay = fixedID(13)
    let gone = fixedID(14)

    var lights: LightSceneDirectory {
        .available([
            base1: LightSceneRef(id: base1, name: "Thờ phượng", isOverlay: false),
            base2: LightSceneRef(id: base2, name: "Giảng luận", isOverlay: false),
            overlay: LightSceneRef(id: overlay, name: "Sáng bục giảng", isOverlay: true),
        ])
    }

    @Test("Dòng Cảnh đèn đọc cảnh nền đầu tiên; cảnh chồng, cảnh đã xoá vẫn ở danh sách")
    func readBase() {
        let actions: [SlideAction] = [
            .runLightScene(gone, fade: nil), .runLightScene(overlay, fade: nil), .runLightScene(base1, fade: 3),
            .runLightScene(base2, fade: nil),
        ]
        #expect(ItemActionsEditing.lightBase(in: actions, lights: lights) == base1)
        #expect(ItemActionsEditing.listedIndices(actions, lights: lights) == [0, 1, 3])
        // Công tắc Đèn tắt: không có dòng sẵn, mọi hành động đèn ở danh sách (chữ mờ, xoá được).
        #expect(ItemActionsEditing.lightBase(in: actions, lights: .unavailable) == nil)
        #expect(ItemActionsEditing.listedIndices(actions) == [0, 1, 2, 3])
    }

    @Test("Chọn cảnh nền: thay tại chỗ giữ thời gian mờ; chưa có thì chèn sau dòng Cảnh, Nền; Không đổi là xoá")
    func setBase() {
        let wave: MediaID = "0123456789ab"
        var actions: [SlideAction] = [
            .setLook(.stage, lookID: fixedID(1)), .setLayerMedia(.background, wave), .setMediaMuted(true),
        ]
        #expect(ItemActionsEditing.setLightBase(base1, in: &actions, lights: lights))
        #expect(actions[2] == .runLightScene(base1, fade: nil))
        ItemActionsEditing.setLightFade(3, at: 2, in: &actions)
        #expect(ItemActionsEditing.setLightBase(base2, in: &actions, lights: lights))
        #expect(actions[2] == .runLightScene(base2, fade: 3))
        #expect(ItemActionsEditing.setLightBase(nil, in: &actions, lights: lights))
        #expect(
            actions == [.setLook(.stage, lookID: fixedID(1)), .setLayerMedia(.background, wave), .setMediaMuted(true)])
        // "Không đổi" khi chưa có: không đổi gì.
        #expect(ItemActionsEditing.setLightBase(nil, in: &actions, lights: lights))
        #expect(actions.count == 3)
    }

    @Test("Đủ 16 hành động thì không thêm cảnh nền mới, nhưng vẫn thay được cảnh đang gắn")
    func setBaseFull() {
        var actions = Array(repeating: SlideAction.setMediaMuted(true), count: SlideAction.maxPerItem)
        #expect(!ItemActionsEditing.setLightBase(base1, in: &actions, lights: lights))
        actions[5] = .runLightScene(base1, fade: nil)
        #expect(ItemActionsEditing.setLightBase(base2, in: &actions, lights: lights))
        #expect(actions[5] == .runLightScene(base2, fade: nil))
    }

    @Test("Ô thời gian mờ: theo cảnh, cắt ngay, giây; số lạ bị kẹp; hành động khác không đổi")
    func fade() {
        var actions: [SlideAction] = [.releaseLightScene(overlay, fade: nil), .setMediaMuted(true)]
        ItemActionsEditing.setLightFade(0, at: 0, in: &actions)
        #expect(actions[0] == .releaseLightScene(overlay, fade: 0))
        ItemActionsEditing.setLightFade(nil, at: 0, in: &actions)
        #expect(actions[0] == .releaseLightScene(overlay, fade: nil))
        ItemActionsEditing.setLightFade(.infinity, at: 0, in: &actions)
        #expect(actions[0] == .releaseLightScene(overlay, fade: nil))
        ItemActionsEditing.setLightFade(5, at: 1, in: &actions)
        ItemActionsEditing.setLightFade(5, at: 9, in: &actions)
        #expect(actions[1] == .setMediaMuted(true))
        #expect(ItemActionsEditing.lightFadeChoices == [nil, 0, 1, 2, 3, 5, 10])
    }

    @Test("Kéo nút cảnh nền lên mục thay cảnh nền cũ; cảnh chồng thêm một lần; mục không chiếu được thì từ chối")
    func attach() {
        var item = ServicePlanItem.presentation(PlanPresentationItem(presentationID: fixedID(30)))
        let baseRef = LightSceneRef(id: base1, name: "Thờ phượng", isOverlay: false)
        let otherRef = LightSceneRef(id: base2, name: "Giảng luận", isOverlay: false)
        let overlayRef = LightSceneRef(id: overlay, name: "Sáng bục giảng", isOverlay: true)
        #expect(ItemActionsEditing.attach(.lightScene(baseRef), to: &item, lights: lights))
        #expect(ItemActionsEditing.attach(.lightScene(otherRef), to: &item, lights: lights))
        #expect(ItemActionsEditing.attach(.lightScene(overlayRef), to: &item, lights: lights))
        #expect(ItemActionsEditing.attach(.lightScene(overlayRef), to: &item, lights: lights))
        #expect(item.entryActions == [.runLightScene(base2, fade: nil), .runLightScene(overlay, fade: nil)])
        var heading = ServicePlanItem.header(PlanHeaderItem(title: "Ca ngợi"))
        #expect(!ItemActionsEditing.attach(.lightScene(baseRef), to: &heading, lights: lights))
    }

    @Test("Dời lên xuống bỏ qua dòng Cảnh đèn sẵn")
    func moveSkipsLightRow() {
        var actions: [SlideAction] = [
            .setMediaMuted(true), .runLightScene(base1, fade: nil), .setStageMessage("A"),
        ]
        #expect(ItemActionsEditing.move(2, by: -1, in: &actions, lights: lights))
        #expect(actions == [.setStageMessage("A"), .runLightScene(base1, fade: nil), .setMediaMuted(true)])
    }
}
