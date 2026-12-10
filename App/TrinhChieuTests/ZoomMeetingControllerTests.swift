import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

/// Phòng Zoom đã lưu trong Hệ thống (TZ.8 đợt 1a): lưu vào cài đặt máy, đọc lại, dữ liệu hỏng giữ bản `.bak`.
/// Không đụng Keychain (lưu không kèm mật khẩu) và không mở Cầu nối.
@Suite("Phòng Zoom đã lưu")
@MainActor struct ZoomMeetingControllerTests {
    private static func defaults() -> UserDefaults {
        let name = "ZoomMeetingControllerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("Lưu, đọc lại ở lần mở sau, xoá; chưa vào phòng thì không coi là đang trong phòng")
    func persists() throws {
        let defaults = Self.defaults()
        let feeds = ZoomFeedHub(device: nil)
        let meeting = ZoomMeetingController(feeds: feeds, defaults: defaults)
        let room = try #require(ZoomRoom(name: "Chúa Nhật sáng", meetingNumber: "812 3456 7890"))
        let saved = try #require(meeting.save(room, passcode: nil))
        #expect(!meeting.isInMeeting && meeting.currentRoom == nil)
        let reopened = ZoomMeetingController(feeds: feeds, defaults: defaults)
        #expect(reopened.book.rooms.map(\.name) == ["Chúa Nhật sáng"])
        reopened.remove(saved.id)
        #expect(ZoomMeetingController(feeds: feeds, defaults: defaults).book.rooms.isEmpty)
    }

    @Test("Dữ liệu hỏng: giữ bản .bak, bắt đầu danh sách trống, không sập")
    func corrupt() {
        let defaults = Self.defaults()
        defaults.set(Data("{không phải json".utf8), forKey: ZoomMeetingController.roomsKey)
        let meeting = ZoomMeetingController(feeds: ZoomFeedHub(device: nil), defaults: defaults)
        #expect(meeting.book.rooms.isEmpty)
        #expect(defaults.data(forKey: ZoomMeetingController.roomsKey + ".bak") != nil)
    }

    @Test("Lời mời không đọc được thì không vào phòng")
    func badInvite() {
        let meeting = ZoomMeetingController(feeds: ZoomFeedHub(device: nil), defaults: Self.defaults())
        #expect(meeting.joinTemporary(text: "xin chào", passcode: "", saveAs: nil) == nil)
        #expect(meeting.currentRoom == nil)
    }

    @Test("Sân khấu khi chưa vào phòng: đổi kiểu không sập, bấm khung không làm gì, bộ dựng không trả khung")
    func stageWithoutRoom() {
        let feeds = ZoomFeedHub(device: nil)
        let meeting = ZoomMeetingController(feeds: feeds, defaults: Self.defaults())
        #expect(meeting.stageMode == .grid)
        meeting.setStageMode(.speaker)
        #expect(meeting.stageMode == .speaker)
        meeting.setStageMode(.grid)
        #expect(meeting.stageMode == .grid)
        meeting.tapStage(at: CGPoint(x: 960, y: 450))
        #expect(meeting.stageMode == .grid)
        #expect(meeting.stage.latestFrame() == nil)
        meeting.leave()
        #expect(meeting.stage.latestFrame() == nil)
    }

    @Test("Bảng Sân khấu: lệnh cập nhật ảnh chụp cho Bảng, khoá và mở khoá, chưa vào phòng không sập")
    func boardCommands() {
        let meeting = ZoomMeetingController(feeds: ZoomFeedHub(device: nil), defaults: Self.defaults())
        meeting.performStage(.setLayout(.sideBySide))
        #expect(meeting.board.state.layout == .sideBySide)
        meeting.performStage(.lock)
        #expect(meeting.board.state.isLocked)
        meeting.performStage(.unlock)
        #expect(!meeting.board.state.isLocked)
        meeting.performStage(.setHidesNoVideo(true))
        #expect(meeting.board.state.hidesNoVideo)
        #expect(meeting.board.onStage.isEmpty && meeting.board.waiting.isEmpty)
        let preset = meeting.stagePreset(named: "Thử")
        #expect(preset.layout == .sideBySide && preset.hidesNoVideo)
    }
}
