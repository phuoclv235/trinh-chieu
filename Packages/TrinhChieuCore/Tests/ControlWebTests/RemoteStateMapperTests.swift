import CoreModel
import Foundation
import Testing

@testable import ControlWeb

@Suite("Giai đoạn 5 X3: chép trạng thái cho remote, lưu thiết bị")
struct RemoteStateMapperTests {
    static func slide(_ text: String, enabled: Bool = true) -> Slide {
        Slide(enabled: enabled, elements: [.text(TextElement(text: text))])
    }

    static func sequence(planID: UUID, itemID: UUID) -> SlideSequence {
        let slides = [
            SequencedSlide(
                slide: slide("Dòng một\nDòng hai"), groupID: nil, groupLabel: GroupLabel(kind: .verse, number: 1),
                indexInGroup: 0, presentationID: nil),
            SequencedSlide(
                slide: slide("Trang tắt", enabled: false), groupID: nil, groupLabel: nil, indexInGroup: 1,
                presentationID: nil),
            SequencedSlide(
                slide: slide("Trang ba"), groupID: nil, groupLabel: nil, indexInGroup: 2, presentationID: nil),
        ]
        return SlideSequence(source: .planItem(planID: planID, itemID: itemID), title: "Bài GIA", slides: slides)
    }

    @Test("Trang đang lên, trang kế bỏ qua trang tắt, cờ trạng thái")
    func liveSlide() {
        let planID = UUID()
        let itemID = UUID()
        let sequence = Self.sequence(planID: planID, itemID: itemID)
        let first = sequence.slides[0].slide
        var state = ShowState(isFrozen: true, isLocked: true)
        state.live = LivePosition(
            source: .planItem(planID: planID, itemID: itemID), slideIndex: 0, slideID: first.id, wentLiveAt: Date())
        let input = RemoteStateMapper.input(
            state: state, sequence: sequence, names: .init(activeQuickSlots: [2]), now: Date())
        #expect(input.itemID == itemID)
        #expect(input.itemTitle == "Bài GIA")
        #expect(input.slideIndex == 0)
        #expect(input.slideCount == 3)
        #expect(input.slideText == "Dòng một\nDòng hai")
        #expect(input.nextText == "Trang ba")
        #expect(input.frozen && input.locked && !input.rehearsal)
        #expect(input.activeQuickSlots == [2])
    }

    @Test("Không có gì trên màn: không có trang, không sập khi chỉ số lệch")
    func nothingLive() {
        let input = RemoteStateMapper.input(state: ShowState(), sequence: nil, names: .init(), now: Date())
        #expect(input.slideIndex == nil)
        #expect(input.slideCount == 0)
        var state = ShowState()
        let planID = UUID()
        let itemID = UUID()
        state.live = LivePosition(
            source: .planItem(planID: planID, itemID: itemID), slideIndex: 99, slideID: UUID(), wentLiveAt: Date())
        let stale = RemoteStateMapper.input(
            state: state, sequence: Self.sequence(planID: planID, itemID: itemID), names: .init(), now: Date())
        #expect(stale.slideIndex == nil)
        #expect(stale.slideText == nil)
    }

    @Test("Đồng hồ đếm ngược có giờ đích; trang của mục có nhãn đoạn và đầu trang một dòng")
    func timersAndSlides() {
        var state = ShowState()
        let now = Date(timeIntervalSince1970: 1_000)
        state.timers[1] = TimerState(setup: .countdown(duration: 300), startedAt: now)
        let input = RemoteStateMapper.input(state: state, sequence: nil, names: .init(), now: now)
        #expect(input.timers.count == 1)
        #expect(input.timers.first?.dueAt == now.addingTimeInterval(300))
        #expect(input.timers.first?.running == true)
        // D8: đặt mà chưa chạy thì gửi giây còn lại, gói không đổi theo thời gian (không đẩy 10 lần mỗi giây).
        state.timers[1] = TimerState(setup: .countdown(duration: 300))
        let paused = RemoteStateMapper.input(state: state, sequence: nil, names: .init(), now: now)
        let later = RemoteStateMapper.input(
            state: state, sequence: nil, names: .init(), now: now.addingTimeInterval(0.3))
        #expect(paused.timers.first?.dueAt == nil)
        #expect(paused.timers.first?.remaining == 300)
        #expect(paused == later)
        let previews = RemoteStateMapper.slides(Self.sequence(planID: UUID(), itemID: UUID()))
        #expect(previews.count == 3)
        #expect(previews[0].label == GroupLabel(kind: .verse, number: 1).displayName)
        #expect(previews[0].preview == "Dòng một / Dòng hai")
    }

    @Test("Khối đếm ngược trên LED: chỉ quyền đầy đủ thấy khe, nút bật tắt được gửi từ remote")
    func ledCountdown() {
        var state = ShowState()
        state.ledCountdown = LedCountdown(slot: 3, styleID: UUID())
        let input = RemoteStateMapper.input(state: state, sequence: nil, names: .init(), now: Date())
        #expect(input.ledCountdown == 3)
        let full = RemoteStateBuilder.state(input, role: .operator, rev: 1, serverTime: Date())
        #expect(full.ledCountdown == 3)
        let advance = RemoteStateBuilder.state(input, role: .advance, rev: 1, serverTime: Date())
        #expect(advance.ledCountdown == nil)
        #expect(RemoteRole.operator.allows(.toggleLedCountdown))
        #expect(!RemoteRole.advance.allows(.toggleLedCountdown))
        let empty = RemoteStateMapper.input(state: ShowState(), sequence: nil, names: .init(), now: Date())
        #expect(empty.ledCountdown == nil)
    }

    @Test("Dải Zoom (TB.6): chỉ quyền đầy đủ thấy cờ, nút bật tắt được gửi từ remote")
    func zoomRibbon() {
        var state = ShowState()
        state.zoomRibbon = true
        let input = RemoteStateMapper.input(state: state, sequence: nil, names: .init(), now: Date())
        #expect(input.zoomRibbon)
        #expect(RemoteStateBuilder.state(input, role: .operator, rev: 1, serverTime: Date()).zoomRibbon == true)
        #expect(RemoteStateBuilder.state(input, role: .advance, rev: 1, serverTime: Date()).zoomRibbon == nil)
        let off = RemoteStateMapper.input(state: ShowState(), sequence: nil, names: .init(), now: Date())
        #expect(RemoteStateBuilder.state(off, role: .operator, rev: 1, serverTime: Date()).zoomRibbon == nil)
        #expect(RemoteRole.operator.allows(.toggleZoomRibbon))
        #expect(!RemoteRole.advance.allows(.toggleZoomRibbon))
    }

    static func device(_ id: String, name: String = "iPhone GIA", seen: Date = Date(timeIntervalSince1970: 0))
        -> RemoteDevice
    {
        RemoteDevice(
            id: id, token: String(repeating: "a", count: 63) + id.prefix(1), name: name, role: .advance,
            pairedAt: Date(timeIntervalSince1970: 0), lastSeen: seen)
    }

    @Test("Danh sách thiết bị lưu rồi đọc lại y nguyên; chuỗi hỏng là nil")
    func archiveRoundTrip() {
        let devices = [Self.device("1"), Self.device("2", name: "iPad GIA")]
        let text = RemoteDeviceArchive.encode(devices)
        #expect(RemoteDeviceArchive.decode(text) == devices)
        for bad in ["", "{", "[]", "{\"version\":2,\"devices\":[]}", "\u{0}rác"] {
            #expect(RemoteDeviceArchive.decode(bad) == nil)
        }
    }

    @Test("Ghi ngay khi danh sách đổi; lần cuối thấy thì ghi thưa")
    func saveCadence() {
        let start = Date(timeIntervalSince1970: 0)
        let saved = [Self.device("1")]
        #expect(RemoteDeviceArchive.needsSave(saved: saved, current: [], lastSave: start, now: start))
        #expect(
            RemoteDeviceArchive.needsSave(
                saved: saved, current: [Self.device("1", name: "Khác")], lastSave: start,
                now: start))
        let seen = [Self.device("1", seen: Date(timeIntervalSince1970: 60))]
        #expect(!RemoteDeviceArchive.needsSave(saved: saved, current: seen, lastSave: start, now: start + 60))
        #expect(RemoteDeviceArchive.needsSave(saved: saved, current: seen, lastSave: start, now: start + 301))
        #expect(!RemoteDeviceArchive.needsSave(saved: saved, current: saved, lastSave: start, now: start + 9_999))
    }
}
