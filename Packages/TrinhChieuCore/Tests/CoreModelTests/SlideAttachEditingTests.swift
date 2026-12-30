import Foundation
import Testing

@testable import CoreModel

/// Gắn vào trang từ màn Trực tiếp (T1.29): bảng thả mục 4.1, luật thay, giới hạn, đường lưu mục 4.2.
@Suite("SlideAttachEditing: gắn vào trang")
struct SlideAttachEditingTests {
    static let photo: MediaID = "111111111111"
    static let clip: MediaID = "222222222222"
    static let hymn: MediaID = "333333333333"
    static let look = UUID(hashing: "test:look")
    static let baseLight = LightSceneRef(id: UUID(hashing: "test:light-base"), name: "Ấm", isOverlay: false)
    static let otherBase = LightSceneRef(id: UUID(hashing: "test:light-base-2"), name: "Lạnh", isOverlay: false)
    static let flash = LightSceneRef(id: UUID(hashing: "test:light-overlay"), name: "Chớp", isOverlay: true)
    static let lights = LightSceneDirectory.available(
        [baseLight.id: baseLight, otherBase.id: otherBase, flash.id: flash])

    @Test("Bảng thả: Nền là nền riêng, ⌥ là ghim nền; Lớp phủ, Âm thanh, Cảnh, Cảnh đèn là hành động")
    func dropTable() {
        #expect(
            SlideAttachment.from(.layerMedia(.background, Self.photo), mediaKind: .image)
                == .ownBackground(Self.photo, kind: .image))
        #expect(
            SlideAttachment.from(.layerMedia(.background, Self.photo), holdsOption: true)
                == .action(.setLayerMedia(.background, Self.photo)))
        #expect(
            SlideAttachment.from(.layerMedia(.overlay, Self.photo), holdsOption: true)
                == .action(.setLayerMedia(.overlay, Self.photo)))
        #expect(SlideAttachment.from(.audio(Self.hymn)) == .action(.playAudio(Self.hymn, loop: false)))
        #expect(SlideAttachment.from(.look(Self.look)) == .action(.setLook(.program, lookID: Self.look)))
        #expect(SlideAttachment.from(.lightScene(Self.flash)) == .action(.runLightScene(Self.flash.id, fade: nil)))
        // Thẻ Clip không có Attachment (không nhận).
        #expect(ItemActionsEditing.Attachment.media(Self.clip, kind: .video, role: .clip) == nil)
    }

    @Test("Nền riêng: video lặp và tắt tiếng, ảnh không cờ; gỡ về nền mẫu")
    func ownBackground() {
        var slide = Slide()
        #expect(SlideAttachEditing.attach(.ownBackground(Self.clip, kind: .video), to: &slide))
        #expect(slide.background == .media(Self.clip, loop: true, muted: true))
        #expect(SlideAttachEditing.attach(.ownBackground(Self.photo, kind: .image), to: &slide))
        #expect(slide.background == SlideBackground(kind: .media, mediaID: Self.photo))
        #expect(!SlideAttachEditing.attach(.ownBackground(Self.hymn, kind: .audio), to: &slide))
        #expect(SlideAttachEditing.detachBackground(from: &slide))
        #expect(slide.background == .none)
        #expect(!SlideAttachEditing.detachBackground(from: &slide))
    }

    @Test("Cùng loại, cùng lớp thì thay; khác lớp, khác đầu ra thì thêm")
    func replaceSameKind() {
        var slide = Slide()
        SlideAttachEditing.attach(.action(.setLayerMedia(.overlay, Self.photo)), to: &slide)
        SlideAttachEditing.attach(.action(.setLayerMedia(.overlay, Self.clip)), to: &slide)
        SlideAttachEditing.attach(.action(.setLayerMedia(.background, Self.photo)), to: &slide)
        SlideAttachEditing.attach(.action(.playAudio(Self.hymn, loop: false)), to: &slide)
        SlideAttachEditing.attach(.action(.playAudio(Self.hymn, loop: true)), to: &slide)
        SlideAttachEditing.attach(.action(.setLook(.program, lookID: Self.look)), to: &slide)
        SlideAttachEditing.attach(.action(.setLook(.stage, lookID: Self.look)), to: &slide)
        #expect(
            slide.actions == [
                .setLayerMedia(.overlay, Self.clip), .setLayerMedia(.background, Self.photo),
                .playAudio(Self.hymn, loop: true), .setLook(.program, lookID: Self.look),
                .setLook(.stage, lookID: Self.look),
            ])
    }

    @Test("Cảnh đèn: nền thay nền, chồng thêm một lần")
    func lightScenes() {
        var slide = Slide()
        let lights = Self.lights
        SlideAttachEditing.attach(.action(.runLightScene(Self.baseLight.id, fade: nil)), to: &slide, lights: lights)
        SlideAttachEditing.attach(.action(.runLightScene(Self.flash.id, fade: nil)), to: &slide, lights: lights)
        SlideAttachEditing.attach(.action(.runLightScene(Self.otherBase.id, fade: nil)), to: &slide, lights: lights)
        #expect(
            SlideAttachEditing.attach(.action(.runLightScene(Self.flash.id, fade: nil)), to: &slide, lights: lights))
        #expect(
            slide.actions == [.runLightScene(Self.flash.id, fade: nil), .runLightScene(Self.otherBase.id, fade: nil)])
    }

    @Test("Đủ 16 hành động: không gắn thêm, trang giữ nguyên; gỡ theo chỉ số")
    func limitAndDetach() {
        var slide = Slide(actions: (0..<SlideAction.maxPerSlide).map { _ in .clearLayer(.overlay) })
        let before = slide
        #expect(!SlideAttachEditing.attach(.action(.playAudio(Self.hymn, loop: false)), to: &slide))
        #expect(slide == before)
        #expect(SlideAttachEditing.detach(actionAt: 0, from: &slide))
        #expect(slide.actions.count == SlideAction.maxPerSlide - 1)
        #expect(!SlideAttachEditing.detach(actionAt: 99, from: &slide))
    }

    @Test("Media, Cảnh không còn: attach có provider trả false, trang không đổi")
    @MainActor func missingTargets() {
        let library = SampleLibrary()
        library.provider.mediaURLs[Self.photo] = URL(fileURLWithPath: "/tmp/111111111111.jpg")
        var slide = Slide()
        #expect(
            !SlideAttachEditing.attach(.ownBackground(Self.clip, kind: .video), to: &slide, provider: library.provider))
        #expect(
            !SlideAttachEditing.attach(
                .action(.setLook(.program, lookID: UUID(hashing: "mat"))), to: &slide, provider: library.provider))
        #expect(slide == Slide(id: slide.id))
        #expect(
            SlideAttachEditing.attach(.ownBackground(Self.photo, kind: .image), to: &slide, provider: library.provider))
    }

    @Test("Sửa trang theo mã trong bài; mã lạ thì false")
    func editSlideInPresentation() throws {
        let slide = Slide()
        var presentation = Presentation(
            kind: .song, title: "Thử", createdAt: Date(timeIntervalSince1970: 0),
            modifiedAt: Date(timeIntervalSince1970: 0),
            groups: [SlideGroup(label: GroupLabel(kind: .verse), slides: [slide])])
        #expect(
            SlideAttachEditing.edit(slide: slide.id, in: &presentation) {
                SlideAttachEditing.attach(.ownBackground(Self.photo, kind: .image), to: &$0)
            })
        #expect(presentation.groups[0].slides[0].background.mediaID == Self.photo)
        #expect(!SlideAttachEditing.edit(slide: UUID(), in: &presentation) { _ in true })
    }
}

/// Đường lưu (mục 4.2): `DraftPolicy.route` với `changesLiveOutput`, và `LiveEditImpact`.
@Suite("DraftPolicy, LiveEditImpact: gắn vào trang khi bài đang lên màn")
struct SlideAttachRouteTests {
    @Test("Năm tình huống của bảng mục 4.2 (trừ bài đang mở ở Soạn thảo, phần Mac)")
    func routes() {
        // Có nháp: vào nháp.
        #expect(DraftPolicy.route(mode: .immediate, isOnAir: false, hasDraft: true) == .holdAsDraft)
        // Không lên màn, hay cập nhật ngay: lưu.
        #expect(DraftPolicy.route(mode: .manualApply, isOnAir: false, hasDraft: false) == .saveToLibrary)
        #expect(DraftPolicy.route(mode: .immediate, isOnAir: true, hasDraft: false) == .saveToLibrary)
        // Lên màn, chế độ nháp, không đổi hình đang chiếu: lưu.
        #expect(
            DraftPolicy.route(mode: .manualApply, isOnAir: true, hasDraft: false, changesLiveOutput: false)
                == .saveToLibrary)
        // Lên màn, chế độ nháp, đổi hình đang chiếu: nháp (mặc định như cũ).
        #expect(DraftPolicy.route(mode: .manualApply, isOnAir: true, hasDraft: false) == .holdAsDraft)
        #expect(
            DraftPolicy.route(mode: .manualApply, isOnAir: true, hasDraft: false, changesLiveOutput: true)
                == .holdAsDraft)
    }

    @Test("Thả, gỡ ở Trực tiếp (Phuoc 29/12, 30/12): chế độ nháp lưu ngay, kể cả bài có nháp; gõ dở vào nháp")
    func detachAppliesNow() {
        #expect(
            DraftPolicy.route(
                mode: .manualApply, isOnAir: true, hasDraft: false, changesLiveOutput: true, appliesNow: true)
                == .saveToLibrary)
        #expect(
            DraftPolicy.route(
                mode: .manualApply, isOnAir: true, hasDraft: true, changesLiveOutput: true, appliesNow: true)
                == .saveToLibrary)
        #expect(
            DraftPolicy.route(mode: .manualApply, isOnAir: true, hasDraft: true, changesLiveOutput: false)
                == .holdAsDraft)
    }

    @Test("Gỡ nền riêng: trang về nền mẫu, ảnh hay video đều gỡ được; trang không có nền riêng thì không đổi")
    func detachBackground() {
        var slide = Slide()
        #expect(SlideAttachEditing.attach(.ownBackground(SlideAttachEditingTests.photo, kind: .video), to: &slide))
        #expect(SlideAttachEditing.detachBackground(from: &slide))
        #expect(slide.background == .none)
        #expect(!SlideAttachEditing.detachBackground(from: &slide))
    }

    static func state(live slide: Slide) -> ShowState {
        var state = ShowState()
        state.live = LivePosition(
            source: .presentation(id: UUID(), arrangementID: nil), slideIndex: 0, slideID: slide.id,
            wentLiveAt: Date(timeIntervalSince1970: 0))
        state.layers[.slide] = .slide(slideID: slide.id)
        state.layers[.background] = .background(slide.background, origin: slide.id)
        return state
    }

    @Test("Nền trang kế đổi: không đổi hình; nền trang đang chiếu đổi: đổi hình; chỉ đổi hành động: không")
    func impact() {
        let current = Slide()
        let next = Slide()
        let state = Self.state(live: current)
        var newNext = next
        newNext.background = .media("111111111111")
        #expect(!LiveEditImpact.changesLiveOutput(old: [current, next], new: [current, newNext], state: state))
        var newCurrent = current
        newCurrent.background = .media("111111111111")
        #expect(LiveEditImpact.changesLiveOutput(old: [current, next], new: [newCurrent, next], state: state))
        var actionsOnly = current
        actionsOnly.setActions([.playAudio("333333333333", loop: false)])
        #expect(!LiveEditImpact.changesLiveOutput(old: [current, next], new: [actionsOnly, next], state: state))
        // Trang đang chiếu bị xoá: đổi hình.
        #expect(LiveEditImpact.changesLiveOutput(old: [current, next], new: [next], state: state))
        // Không chiếu gì: không đổi hình.
        #expect(!LiveEditImpact.changesLiveOutput(old: [current], new: [newCurrent], state: ShowState()))
    }

    @Test("Hành động không chạy lại khi nội dung đổi: contentDidChange giữ nguyên hành động đã chạy")
    @MainActor func actionsNotRerun() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let audioBefore = harness.state.audio
        harness.controller.send(.contentDidChange(ids: [harness.library.song.id]))
        #expect(harness.state.audio == audioBefore)
    }
}
