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

    // MARK: TZ.15: Cầu nối báo cỡ thật

    /// Trả lời mỗi lệnh `subscribe` bằng tin `streams`: `decide` cho mỗi luồng (theo thứ tự lệnh) cỡ chạy thật, `nil`
    /// là bị từ chối.
    private static func reply(
        _ decide: @escaping (Int, ZoomBridgeWire.Stream) -> Int?
    ) -> (ZoomBridgeWire.Command) -> [ZoomBridgeWire.Event] {
        { command in
            let reports = (command.streams ?? []).enumerated().map { index, stream in
                let key = (stream.kind == "share" ? "s:" : "p:") + String(stream.id)
                if let res = decide(index, stream) {
                    return ZoomBridgeWire.StreamReport(key: key, res: res, state: "ok")
                }
                return ZoomBridgeWire.StreamReport(key: key, res: 0, state: "failed")
            }
            return [ZoomBridgeWire.Event(ev: "streams", streams: ZoomBridgeWire.Lossy(reports))]
        }
    }

    private func subscribes(_ fake: FakeBridge) -> [ZoomBridgeWire.Command] {
        fake.commands.filter { $0.cmd == "subscribe" }
    }

    @Test("Zoom từ chối một luồng: hạ ngân sách, lập lại kế hoạch ngay, gửi lệnh mới; chạy đủ thì không báo thiếu")
    func replansAfterRejection() async throws {
        let fake = FakeBridge()
        var replies = 0
        // Lệnh đầu: Zoom chỉ cho một luồng 720p (luồng 720p thứ hai bị từ chối); các lệnh sau cho hết.
        fake.subscribeReply = { command in
            replies += 1
            let rejectsSecond720 = replies == 1
            return Self.reply { index, stream in
                if rejectsSecond720, stream.res >= 720, index > 0 { return nil }
                return stream.kind == "share" ? 1080 : stream.res
            }(command)
        }
        let meeting = ZoomMeetingController(
            feeds: ZoomFeedHub(device: nil), defaults: Self.defaults(), makeClient: fake.makeClient)
        meeting.joinTemporary(text: "921 7281 6505", passcode: "", saveAs: nil)
        try await until { !subscribes(fake).isEmpty }
        let first = try #require(subscribes(fake).first?.streams)
        #expect(first.filter { $0.res >= 720 }.count == 2, "người nói và màn chia sẻ cùng 720p: \(first)")
        try await until { subscribes(fake).count >= 2 }
        let second = try #require(subscribes(fake).last?.streams)
        #expect(second.filter { $0.res >= 720 }.count == 1, "sau khi bị từ chối chỉ còn một luồng 720p: \(second)")
        #expect(Set(second.map(\.id)) == Set(first.map(\.id)), "không ai mất hình, chỉ hạ cỡ")
        try await until { meeting.receiveNotice == .degraded }
        try await Task.sleep(for: .milliseconds(600))
        let all = subscribes(fake).map { $0.streams?.map { "\($0.kind)\($0.id)@\($0.res)" } ?? [] }
        #expect(subscribes(fake).count == 2, "chạy đủ kế hoạch mới thì không lập lại nữa: \(all)")
        meeting.leave()
        #expect(meeting.receiveNotice == nil)
    }

    @Test("Zoom từ chối mọi luồng: không lặp vô hạn, báo thiếu hình")
    func rejectionLoopStops() async throws {
        let fake = FakeBridge()
        fake.subscribeReply = Self.reply { _, _ in nil }
        let meeting = ZoomMeetingController(
            feeds: ZoomFeedHub(device: nil), defaults: Self.defaults(), makeClient: fake.makeClient)
        meeting.joinTemporary(text: "921 7281 6505", passcode: "", saveAs: nil)
        try await until { !subscribes(fake).isEmpty }
        try await until { meeting.receiveNotice == .missing(shown: 0, of: 1) }
        try await Task.sleep(for: .milliseconds(1500))
        let settled = subscribes(fake).count
        try await Task.sleep(for: .milliseconds(1000))
        #expect(subscribes(fake).count == settled, "đã thôi gửi lệnh mới")
        #expect(settled <= 20, "số lần lập lại có giới hạn: \(settled)")
        meeting.leave()
    }

    private func until(
        timeout: Duration = .seconds(3), _ condition: @MainActor () -> Bool,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            if ContinuousClock.now > deadline {
                Issue.record("Hết giờ chờ", sourceLocation: sourceLocation)
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
