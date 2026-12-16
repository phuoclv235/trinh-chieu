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

    @Test("Gắn thẻ: Cảnh, nền, lớp phủ, nhạc; thẻ Clip không gắn; thả lại là thay, không chồng")
    func attachCards() {
        var item = ServicePlanItem.presentation(PlanPresentationItem(presentationID: fixedID(9)))
        #expect(ItemActionsEditing.attach(.look(look), to: &item))
        #expect(item.lookID == look)
        let bg = ItemActionsEditing.Attachment.media(MediaID("bg"), kind: .video, role: nil)
        #expect(bg == .layerMedia(.background, MediaID("bg")))
        #expect(bg.map { ItemActionsEditing.attach($0, to: &item) } == true)
        #expect(ItemActionsEditing.attach(.layerMedia(.background, MediaID("bg2")), to: &item))
        #expect(ItemActionsEditing.background(in: item.entryActions) == MediaID("bg2"))
        #expect(ItemActionsEditing.Attachment.media(MediaID("c"), kind: .video, role: .clip) == nil)
        #expect(!ItemActionsEditing.attach(.layerMedia(.clip, MediaID("c")), to: &item))
        let overlay = ItemActionsEditing.Attachment.media(MediaID("o"), kind: .image, role: .overlay)
        #expect(overlay.map { ItemActionsEditing.attach($0, to: &item) } == true)
        #expect(ItemActionsEditing.attach(.layerMedia(.overlay, MediaID("o2")), to: &item))
        #expect(
            item.entryActions == [.setLayerMedia(.background, MediaID("bg2")), .setLayerMedia(.overlay, MediaID("o2"))])
        #expect(ItemActionsEditing.Attachment.media(wave, kind: .audio, role: .overlay) == .audio(wave))
        #expect(ItemActionsEditing.attach(.audio(wave), to: &item))
        #expect(item.audio == PlanItemAudio(mediaID: wave, autoPlay: true, loop: false))
        item.audio?.loop = true
        item.audio?.autoPlay = false
        #expect(ItemActionsEditing.attach(.audio(MediaID("w2")), to: &item))
        #expect(item.audio == PlanItemAudio(mediaID: MediaID("w2"), autoPlay: false, loop: true))
    }

    @Test("Gắn thẻ: mục tiêu đề không nhận; đủ 16 hành động thì bỏ qua")
    func attachLimits() {
        var header = ServicePlanItem.header(PlanHeaderItem(title: "A"))
        #expect(!ItemActionsEditing.attach(.look(look), to: &header))
        var item = ServicePlanItem.presentation(PlanPresentationItem(presentationID: fixedID(9)))
        item.entryActions = (0..<SlideAction.maxPerItem).map { _ in .setMediaMuted(true) }
        #expect(!ItemActionsEditing.attach(.layerMedia(.overlay, MediaID("o")), to: &item))
        #expect(item.entryActions.count == SlideAction.maxPerItem)
        #expect(ItemActionsEditing.attach(.look(look), to: &item))
    }
}
