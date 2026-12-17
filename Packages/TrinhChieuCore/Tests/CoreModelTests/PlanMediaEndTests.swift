import Foundation
import Testing

@testable import CoreModel

/// T1.19 PR 3b: mục media trong chương trình "Sang mục kế" khi video phát hết; báo trước ở Màn hình nhắc.
@MainActor @Suite("T1.19 PR 3b: Sang mục kế, báo trước ở màn nhắc")
struct PlanMediaEndTests {
    static let planID = fixedID(780)
    static let videoItem = fixedID(781)
    static let nextItem = fixedID(782)

    /// Chương trình: mục video A (có hay không "Sang mục kế"), một ghi chú, rồi bộ "Ngắn".
    func makeWorld(advance: Bool?, layer: LayerKind? = nil, duration: Double? = 30, advanceToNextItem: Bool = false)
        -> EndWorld
    {
        let world = EndWorld()
        let provider = world.library.provider
        provider.mediaInfos[world.clipA] = MediaAssetInfo(
            id: world.clipA, kind: .video, originalName: "thong-bao.mp4", fileExtension: "mp4", duration: duration,
            importedAt: Date(timeIntervalSince1970: 1_700_000_000), hasAudio: true)
        let items: [ServicePlanItem] = [
            .media(PlanMediaItem(id: Self.videoItem, mediaID: world.clipA, layer: layer, advanceOnEnd: advance)),
            .note(PlanNoteItem(id: fixedID(783), text: "Mời Hội Thánh đứng")),
            .presentation(PlanPresentationItem(id: Self.nextItem, presentationID: world.library.short.id)),
        ]
        let plan = ServicePlan(id: Self.planID, title: "Chúa Nhật", date: "2026-12-20", items: items)
        provider.plans[plan.id] = plan
        world.controller.updateSettings(ShowSettings(advanceToNextItem: advanceToNextItem))
        return world
    }

    func goLive(_ world: EndWorld) {
        world.controller.send(.goLive(.planItem(planID: Self.planID, itemID: Self.videoItem), slideIndex: 0))
    }

    @Test("Bật Sang mục kế: video hết thì lên mục kế (bỏ qua ghi chú), dù cài đặt Hết trang thì sang mục kế đang tắt")
    func advancesOnEnd() {
        let world = makeWorld(advance: true)
        goLive(world)
        #expect(world.state.autoAdvance?.onMediaEnd == true)
        #expect(world.state.autoAdvance?.then == .nextItem)
        world.clock.advance(by: 25)
        #expect(world.end(world.pageBackgroundID) == .applied)
        #expect(world.state.live?.source == .planItem(planID: Self.planID, itemID: Self.nextItem))
    }

    @Test("Trần chờ là thời lượng cộng 2 giây; chưa biết thời lượng thì 3.600 giây")
    func ceilings() {
        let known = makeWorld(advance: true, duration: 30)
        goLive(known)
        #expect(known.state.autoAdvance?.remaining == 32)
        known.wait(31)
        #expect(known.state.live?.source == .planItem(planID: Self.planID, itemID: Self.videoItem))
        known.wait(1.5)
        #expect(known.state.live?.source == .planItem(planID: Self.planID, itemID: Self.nextItem))

        let unknown = makeWorld(advance: true, duration: nil)
        goLive(unknown)
        #expect(unknown.state.autoAdvance?.remaining == SlideSequence.planMediaUnknownCeiling)
    }

    @Test("Mặc định (thiếu trường): giữ khung cuối, không sang; mục có lớp chiếu riêng không tự sang")
    func defaultHolds() {
        let world = makeWorld(advance: nil)
        goLive(world)
        #expect(world.state.autoAdvance == nil)
        let id = world.pageBackgroundID
        #expect(world.end(id) == .applied)
        #expect(world.state.endedPlaybacks.contains(id ?? UUID()))
        #expect(world.state.live?.source == .planItem(planID: Self.planID, itemID: Self.videoItem))

        let layered = makeWorld(advance: true, layer: .clip)
        let source = LiveSource.planItem(planID: Self.planID, itemID: Self.videoItem)
        let sequence = layered.library.provider.sequence(for: source)
        #expect(sequence?.slides.first?.slide.actions.isEmpty == true)
    }

    @Test("Video của mục hỏng hẳn: sang mục kế sau tối đa 8 giây")
    func failedAdvances() {
        let world = makeWorld(advance: true)
        goLive(world)
        world.end(world.pageBackgroundID, failed: true)
        world.wait(8.5)
        #expect(world.state.live?.source == .planItem(planID: Self.planID, itemID: Self.nextItem))
    }

    @Test("Mục cuối của chương trình: hết video thì đứng yên, không lỗi")
    func lastItemStays() {
        let world = makeWorld(advance: true)
        let provider = world.library.provider
        var plan = provider.plans[Self.planID]
        plan?.items.removeLast()
        provider.plans[Self.planID] = plan
        goLive(world)
        world.end(world.pageBackgroundID)
        #expect(world.state.live?.source == .planItem(planID: Self.planID, itemID: Self.videoItem))
    }

    @Test("JSON: chỉ ghi advanceOnEnd khi bật; tệp cũ đọc ra nil; giá trị lạ bỏ qua")
    func coding() throws {
        let off = PlanMediaItem(id: fixedID(1), mediaID: "abcdef012345")
        let offJSON = String(decoding: try JSONEncoder().encode(off), as: UTF8.self)
        #expect(!offJSON.contains("advanceOnEnd"))
        let on = PlanMediaItem(id: fixedID(1), mediaID: "abcdef012345", advanceOnEnd: true)
        let data = try JSONEncoder().encode(on)
        #expect(String(decoding: data, as: UTF8.self).contains("\"advanceOnEnd\":true"))
        #expect(try JSONDecoder().decode(PlanMediaItem.self, from: data).advanceOnEnd == true)
        let odd = Data(
            #"{"id":"\#(fixedID(1).uuidString)","mediaID":"abcdef012345","advanceOnEnd":"có"}"#.utf8)
        #expect(try JSONDecoder().decode(PlanMediaItem.self, from: odd).advanceOnEnd == nil)
    }
}

@MainActor @Suite("T1.19 PR 3b: báo trước ở Màn hình nhắc")
struct StageClipNoticeTests {
    func widgetLabel(notice: Bool, action: EndAction, elapsed: Double, cueName: String? = nil) -> String? {
        let world = EndWorld(endActions: [world0A: action])
        if let cueName {
            world.library.provider.mediaInfos[world.clipB] = MediaAssetInfo(
                id: world.clipB, kind: .video, originalName: cueName, fileExtension: "mp4", duration: 20,
                importedAt: Date(timeIntervalSince1970: 1_700_000_000))
        }
        var settings = ShowSettings()
        settings.stage.clipNotice(notice)
        world.controller.updateSettings(settings)
        world.controller.send(.setLayerMedia(.clip, world.clipA))
        world.clock.advance(by: elapsed)
        return StageLayout.clipWidget(state: world.state, provider: world.library.provider, now: world.clock.now)?
            .label
    }

    @Test("Tắt (mặc định): chỉ tên clip; bật: mười giây cuối nói trước việc sắp xảy ra")
    func notice() {
        #expect(widgetLabel(notice: false, action: .hold, elapsed: 25) == "Clip: \(world0A.rawValue)")
        #expect(widgetLabel(notice: true, action: .hold, elapsed: 15) == "Clip: \(world0A.rawValue)")
        #expect(
            widgetLabel(notice: true, action: .hold, elapsed: 25) == "Clip: \(world0A.rawValue) · rồi giữ khung cuối")
        #expect(widgetLabel(notice: true, action: .clear, elapsed: 25) == "Clip: \(world0A.rawValue) · rồi trả lớp")
        #expect(
            widgetLabel(notice: true, action: .cue(world0B), elapsed: 25, cueName: "nen-chao-mung.mp4")
                == "Clip: \(world0A.rawValue) · rồi → nen-chao-mung")
        #expect(widgetLabel(notice: true, action: .loop, elapsed: 25) == "Clip: \(world0A.rawValue)")
    }

    @Test("Tuỳ chọn: chỉ ghi ra JSON khi bật; tệp cũ đọc ra tắt")
    func coding() throws {
        let off = String(decoding: try JSONEncoder().encode(StageDisplayOptions()), as: UTF8.self)
        #expect(!off.contains("clipEndNotice"))
        let on = try JSONEncoder().encode(StageDisplayOptions(clipEndNotice: true))
        #expect(try JSONDecoder().decode(StageDisplayOptions.self, from: on).clipEndNotice)
        let old = Data(#"{"hidden":[],"scales":{},"widgetsAtBottom":false,"clipWarning":10}"#.utf8)
        #expect(try JSONDecoder().decode(StageDisplayOptions.self, from: old).clipEndNotice == false)
    }

    @Test("Cần đọc lại tệp: video thiếu thời lượng hay thiếu hasAudio; ảnh, âm thanh đủ thời lượng thì không")
    func needsProbe() {
        let at = Date(timeIntervalSince1970: 1_700_000_000)
        func info(_ kind: MediaKind, duration: Double?, hasAudio: Bool?) -> MediaAssetInfo {
            MediaAssetInfo(
                id: "abcdef012345", kind: kind, originalName: "a", fileExtension: "mp4", duration: duration,
                importedAt: at, hasAudio: hasAudio)
        }
        #expect(info(.video, duration: 30, hasAudio: nil).needsProbe)
        #expect(info(.video, duration: nil, hasAudio: true).needsProbe)
        #expect(!info(.video, duration: 30, hasAudio: false).needsProbe)
        #expect(!info(.audio, duration: 30, hasAudio: nil).needsProbe)
        #expect(info(.audio, duration: nil, hasAudio: nil).needsProbe)
        #expect(!info(.image, duration: nil, hasAudio: nil).needsProbe)
    }
}

extension StageDisplayOptions {
    fileprivate mutating func clipNotice(_ on: Bool) {
        clipEndNotice = on
    }
}
