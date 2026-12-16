import Foundation
import Testing

@testable import CoreModel

@Suite("TD.9 PR 2: sửa hành động của mục")
struct ItemActionsEditingTests {
    let look = fixedID(1)
    let other = fixedID(2)
    let wave: MediaID = "0123456789ab"

    @Test("Dòng Cảnh sẵn: đọc cái cuối, đặt lại thì thay mọi cái cũ và đứng đầu, bỏ thì xoá")
    func quickLooks() {
        var actions: [SlideAction] = [
            .setStageMessage("A"), .setLook(.stage, lookID: other), .setLook(.stage, lookID: look),
        ]
        #expect(ItemActionsEditing.look(.stage, in: actions) == look)
        #expect(ItemActionsEditing.look(.broadcast, in: actions) == nil)
        ItemActionsEditing.setLook(.stage, other, in: &actions)
        #expect(actions == [.setLook(.stage, lookID: other), .setStageMessage("A")])
        ItemActionsEditing.setLook(.stage, nil, in: &actions)
        #expect(actions == [.setStageMessage("A")])
    }

    @Test("Dòng Nền sẵn: đứng sau các dòng Cảnh, trước hành động khác; bỏ ghim nền vẫn là hành động thường")
    func quickBackground() {
        var actions: [SlideAction] = [.setLook(.broadcast, lookID: look), .setMediaMuted(true)]
        ItemActionsEditing.setBackground(wave, in: &actions)
        #expect(
            actions == [.setLook(.broadcast, lookID: look), .setLayerMedia(.background, wave), .setMediaMuted(true)])
        #expect(ItemActionsEditing.background(in: actions) == wave)
        #expect(ItemActionsEditing.isQuickRow(.setLayerMedia(.background, nil)) == false)
        ItemActionsEditing.setBackground(nil, in: &actions)
        #expect(actions == [.setLook(.broadcast, lookID: look), .setMediaMuted(true)])
    }

    @Test("Danh sách bên dưới bỏ dòng sẵn; dời lên xuống nhảy qua dòng sẵn")
    func listedAndMove() {
        var actions: [SlideAction] = [
            .setStageMessage("A"), .setLook(.stage, lookID: look), .setMediaMuted(true),
            .setLook(.program, lookID: look),
        ]
        #expect(ItemActionsEditing.listedIndices(actions) == [0, 2, 3])
        #expect(ItemActionsEditing.move(2, by: -1, in: &actions))
        #expect(actions[0] == .setMediaMuted(true))
        #expect(actions[2] == .setStageMessage("A"))
        #expect(!ItemActionsEditing.move(0, by: -1, in: &actions))
        #expect(!ItemActionsEditing.move(1, by: 1, in: &actions))
    }

    @Test("Mục có gì đổi khi vào mục")
    func hasEntryChanges() {
        var item = ServicePlanItem.presentation(PlanPresentationItem(presentationID: fixedID(9)))
        #expect(!ItemActionsEditing.hasEntryChanges(item))
        item.audio = PlanItemAudio(mediaID: wave, autoPlay: false)
        #expect(!ItemActionsEditing.hasEntryChanges(item))
        item.audio?.autoPlay = true
        #expect(ItemActionsEditing.hasEntryChanges(item))
        var header = ServicePlanItem.header(PlanHeaderItem(title: "A"))
        header.audio = PlanItemAudio(mediaID: wave)
        #expect(header.audio == nil)
    }
}
