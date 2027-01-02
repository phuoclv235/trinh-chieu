import CoreModel
import Foundation
import IOSurface
import Testing

@testable import TrinhChieu

/// Cầu nối Zoom phía Hệ thống (TZ.7): cầu nối giả qua XPC ẩn danh, thử vào phòng, sập, treo, tin hỏng, thiếu thành phần.
@MainActor
@Suite("Cầu nối Zoom", .serialized)
struct ZoomBridgeClientTests {
    static let fastTiming = ZoomBridgeClient.Timing(
        pingInterval: .milliseconds(50), hangTimeout: .milliseconds(300), openTimeout: .seconds(2),
        joinTimeout: .seconds(1), restartScale: 0.02)

    @Test("Vào phòng: nhận trạng thái, danh sách người dự, tiêu điểm")
    func joins() async throws {
        let fake = FakeBridge()
        let client = fake.makeClient()
        client.join(meeting: "921 7281 6505", passcode: "776687")
        try await until { client.status == .receiving }
        #expect(client.roster.participants.map(\.displayName) == ["Mục sư Phước", "Oneway Studio"])
        #expect(client.roster.participants.first?.isHost == true)
        #expect(client.roster.shares == [ZoomShareSource(id: 9, ownerID: 1)])
        #expect(client.spotlight == [1])
        let commands = fake.commands.map(\.cmd)
        #expect(commands == ["configure", "join"])
        #expect(fake.commands.last?.passcode == "776687")
        #expect(fake.commands.first?.name == "Oneway Studio")
    }

    @Test("Tài khoản Zoom (TZ.17): có ZAK thì gửi kèm lệnh join; Zoom từ chối thì đánh dấu, không có thì vào như khách")
    func joinsWithZAK() async throws {
        let fake = FakeBridge()
        let client = ZoomBridgeClient(
            timing: Self.fastTiming, makeConnection: fake.connect, zak: { "zak-thu" }, token: { "jwt" })
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        #expect(fake.commands.last { $0.cmd == "join" }?.zak == "zak-thu")
        #expect(client.joinedWithZAK)
        fake.emit(Data(#"{"ev":"zak","state":"rejected","code":63}"#.utf8))
        try await until { client.zakRejected }
        #expect(!client.joinedWithZAK)

        let guest = FakeBridge()
        let plain = guest.makeClient()
        plain.join(meeting: "1", passcode: "")
        try await until { plain.status == .receiving }
        #expect(guest.commands.last { $0.cmd == "join" }?.zak == nil)
        #expect(!plain.joinedWithZAK)
    }

    @Test("Gửi hình (TZ.14): lệnh send trước join, trạng thái theo tin send, khung qua XPC, mở lại thì gửi lại lệnh")
    func sendsVideo() async throws {
        let fake = FakeBridge()
        let client = fake.makeClient()
        client.setSendsVideo(true)
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        #expect(fake.commands.map(\.cmd) == ["configure", "send", "join"])
        #expect(fake.commands[1].video == true)
        fake.emit(ZoomBridgeWire.Event(ev: "send", state: "sending", width: 1280, height: 720).encoded())
        try await until { client.sendState == .sending(width: 1280, height: 720) }
        #expect(client.sendState.pixelSize == PixelSize(width: 1280, height: 720))
        #expect(client.sendFrameRate == nil)
        fake.emit(ZoomBridgeWire.Event(ev: "send", state: "sending", width: 1920, height: 1080, fps: 30).encoded())
        try await until { client.sendState == .sending(width: 1920, height: 1080) }
        #expect(client.sendFrameRate == 30)
        let surface = try #require(
            IOSurface(properties: [.width: 16, .height: 16, .bytesPerElement: 4, .pixelFormat: UInt32(0x4247_5241)]))
        client.pushFrame(surface)
        try await until { fake.pushedFrames == 1 }
        fake.crash()
        try await until { fake.opens == 2 }
        try await until { client.status == .receiving }
        #expect(fake.commands.filter { $0.cmd == "send" }.count == 2)
        client.setSendsVideo(false)
        #expect(client.sendState == .off)
        try await until { fake.commands.last?.cmd == "send" && fake.commands.last?.video == false }
    }

    @Test("Khử vọng (Phuoc 19/12): mặc định tắt, đổi công tắc thì gửi lại lệnh send, mở lại cầu nối thì nhắc lại")
    func sendsEchoCancellation() async throws {
        let fake = FakeBridge()
        let client = fake.makeClient()
        client.setSendsVideo(true, audio: true)
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        #expect(fake.commands[1].cmd == "send")
        #expect(fake.commands[1].echo == false)
        client.setSendsVideo(true, audio: true, echoCancellation: true)
        try await until { fake.commands.last?.cmd == "send" && fake.commands.last?.echo == true }
        let sends = fake.commands.filter { $0.cmd == "send" }.count
        client.setSendsVideo(true, audio: true, echoCancellation: true)
        #expect(fake.commands.filter { $0.cmd == "send" }.count == sends)
        fake.crash()
        try await until { fake.opens == 2 }
        try await until { client.status == .receiving }
        #expect(fake.commands.last { $0.cmd == "send" }?.echo == true)
    }

    @Test("Trạng thái gửi đọc từ tin: cỡ hỏng là chờ, lạ là tắt")
    func sendStateFromEvent() {
        #expect(ZoomSendState(event: .init(ev: "send", state: "sending", width: 0, height: 720)) == .waiting)
        #expect(ZoomSendState(event: .init(ev: "send", state: "waiting")) == .waiting)
        #expect(ZoomSendState(event: .init(ev: "send", state: "failed")) == .failed)
        #expect(ZoomSendState(event: .init(ev: "send", state: "gì đó")) == .off)
    }

    @Test("Khung/giây gửi đọc từ tin: chỉ nhận 10…30 khi đang gửi, Cầu nối cũ không báo thì nil")
    func sendFrameRateFromEvent() {
        func rate(_ state: String, fps: Int?) -> Float? {
            ZoomSendState.frameRate(event: .init(ev: "send", state: state, width: 1280, height: 720, fps: fps))
        }
        #expect(rate("sending", fps: 30) == 30)
        #expect(rate("sending", fps: nil) == nil)
        #expect(rate("sending", fps: 60) == nil)
        #expect(rate("waiting", fps: 25) == nil)
        let json = #"{"ev":"send","state":"sending","width":1280,"height":720,"fps":"x"}"#
        let decoded = ZoomBridgeWire.Event.decode(Data(json.utf8))
        #expect(decoded?.width == 1280 && decoded?.fps == nil)
    }

    @Test("Cầu nối sập: tự mở lại và vào lại phòng")
    func restartsAfterCrash() async throws {
        let fake = FakeBridge()
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        fake.crash()
        try await until { fake.opens == 2 }
        try await until { client.status == .receiving }
        #expect(fake.commands.filter { $0.cmd == "join" }.count == 2)
    }

    @Test("Sập quá 3 lần trong 60 giây: dừng, báo lỗi")
    func givesUp() async throws {
        let fake = FakeBridge()
        fake.crashOnOpen = true
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until(timeout: .seconds(5)) { client.status == .failed(.bridgeCrashedRepeatedly) }
        #expect(fake.opens == 4)
    }

    @Test("Cầu nối treo (không trả lời ping): coi như sập, mở lại")
    func hangIsCrash() async throws {
        let fake = FakeBridge()
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        fake.hangPings = true
        try await until { fake.opens == 2 }
        fake.hangPings = false
        try await until { client.status == .receiving }
    }

    @Test("Tin hỏng từ cầu nối: bỏ qua, không đổi trạng thái")
    func ignoresGarbage() async throws {
        let fake = FakeBridge()
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        fake.emit(Data("không phải JSON".utf8))
        fake.emit(Data("{\"ev\":42}".utf8))
        fake.emit(Data("{\"ev\":\"status\",\"state\":\"lạ\"}".utf8))
        try await Task.sleep(for: .milliseconds(200))
        #expect(client.status == .receiving)
        #expect(client.roster.participants.count == 2)
    }

    @Test("Thiếu thành phần: báo lỗi thiếu, không mở lại")
    func kitMissing() async throws {
        let fake = FakeBridge()
        fake.openEvent = .status("failed", failure: "kitMissing")
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .failed(.bridgeMissing) }
        try await Task.sleep(for: .milliseconds(200))
        #expect(fake.opens == 1)
        #expect(fake.commands.isEmpty)
    }

    @Test("Sai mật khẩu: báo lỗi, không vào lại; lệnh vào phòng sau đó vẫn chạy")
    func wrongPasscode() async throws {
        let fake = FakeBridge()
        fake.joinReply = [.status("joining"), .status("failed", failure: "wrongPasscode", code: 4)]
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "sai")
        try await until { client.status == .failed(.wrongPasscode) }
        fake.crash()
        try await Task.sleep(for: .milliseconds(200))
        #expect(client.status == .failed(.wrongPasscode))
        fake.joinReply = nil
        client.join(meeting: "1", passcode: "đúng")
        try await until { client.status == .receiving }
    }

    @Test("Vào phòng quá hạn: tự thử lại một lần bằng Cầu nối mới, vẫn quá hạn thì báo quá hạn")
    func timesOut() async throws {
        let fake = FakeBridge()
        fake.joinReply = [.status("joining")]
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until(timeout: .seconds(5)) { client.status == .failed(.timedOut) }
        #expect(fake.opens == 2)
        try await until { fake.commands.last?.cmd == "leave" }
    }

    @Test("Quá hạn lần đầu (thử thật 2/1/2027, SDK kẹt ở Connecting): Cầu nối mới vào được thì không báo lỗi")
    func retriesOnceAfterTimeout() async throws {
        let fake = FakeBridge()
        fake.joinReply = [.status("joining")]
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .joining }
        fake.joinReply = nil
        try await until(timeout: .seconds(4)) { fake.opens == 2 }
        try await until { client.status == .receiving }
    }

    @Test("Gỡ micro ảo vì đổi phòng (2/1/2027): sổ sự cố không ghi; sau đó vẫn không gửi được thì ghi một lần")
    func roomChangeAudioIsNotAnIncident() async throws {
        let fake = FakeBridge()
        let client = fake.makeClient()
        var stalls = 0
        client.onSendAudioStall = { stalls += 1 }
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        func audio(_ state: String, _ failure: String? = nil) {
            fake.emit(ZoomBridgeWire.Event(ev: "sendAudio", state: state, failure: failure).encoded())
        }
        audio("sending")
        audio("recovering", "roomChange")
        try await until { client.sendAudioState == "recovering" }
        #expect(stalls == 0)
        audio("waiting")
        audio("recovering", "notStarted")
        try await until { client.sendAudioReason == "notStarted" }
        #expect(stalls == 1)
    }

    @Test("Chờ hộp hỏi quyền Keychain (2/1/2027): không tính quá hạn, không tốn lượt thử lại")
    func keychainWaitDoesNotTimeOut() async throws {
        let fake = FakeBridge()
        fake.joinReply = [.status("joining")]
        let waiting = LockedFlag()
        waiting.value = true
        let client = ZoomBridgeClient(
            timing: Self.fastTiming, makeConnection: fake.connect, token: { "jwt" },
            keychainWaiting: { waiting.value })
        client.join(meeting: "1", passcode: "")
        try await Task.sleep(for: .milliseconds(2_500))
        #expect(client.status == .joining)
        #expect(fake.opens == 1)
        waiting.value = false
        try await until(timeout: .seconds(3)) { fake.opens == 2 }  // quá hạn thật đầu tiên mới tự thử lại
    }

    @Test("Quá hạn rồi Cầu nối trả nghỉ cho lệnh rời: giữ lời báo quá hạn, không về Chưa vào phòng")
    func timeoutKeepsMessageAfterIdleReply() async throws {
        let fake = FakeBridge()
        fake.joinReply = [.status("joining")]
        fake.leaveReply = [.status("idle")]
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until(timeout: .seconds(5)) { client.status == .failed(.timedOut) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(client.status == .failed(.timedOut))
    }

    @Test("Phòng chờ (1/1/2027): Rời lúc còn ở phòng chờ rồi vào phòng khác thì mở Cầu nối mới, vào được")
    func leaveFromWaitingRoomOpensFreshBridge() async throws {
        let fake = FakeBridge()
        fake.joinReply = [.status("joining"), .status("waitingRoom")]
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .waitingRoom }
        try await Task.sleep(for: .milliseconds(1_300))
        #expect(client.status == .waitingRoom)  // ngồi phòng chờ lâu hơn hạn vào phòng mà không bị tính quá hạn
        client.leave()
        try await until { fake.commands.last?.cmd == "leave" }
        fake.joinReply = nil
        client.join(meeting: "2", passcode: "")
        try await until { fake.opens == 2 }
        try await until { client.status == .receiving }
    }

    @Test("Lỗi 63 rồi Rời, Cầu nối báo nghỉ (nhật ký Mac Studio 1/1/2027): vào phòng khác mở Cầu nối mới, vào được")
    func rejoinAfterJoinErrorOpensFreshBridge() async throws {
        let fake = FakeBridge()
        fake.joinReply = [
            .status("joining"), .status("failed", failure: "sdk", code: 63), .status("ended"),
        ]
        fake.leaveReply = [.status("idle")]
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .failed(.sdk(code: 63)) }
        client.leave()
        try await until { client.status == .idle }
        fake.joinReply = nil
        client.join(meeting: "2", passcode: "")
        try await until { fake.opens == 2 }
        try await until { client.status == .receiving }
    }

    @Test("Quá hạn vào phòng rồi vào lại: mở Cầu nối mới, không dùng lại Cầu nối còn giữ phiên dở")
    func rejoinAfterTimeoutOpensFreshBridge() async throws {
        let fake = FakeBridge()
        fake.joinReply = [.status("joining")]
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until(timeout: .seconds(5)) { client.status == .failed(.timedOut) }
        client.leave()
        fake.joinReply = nil
        client.join(meeting: "1", passcode: "")
        try await until { fake.opens == 3 }
        try await until { client.status == .receiving }
    }

    @Test("Phòng kết thúc: báo kết thúc, không vào lại")
    func meetingEnds() async throws {
        let fake = FakeBridge()
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        fake.emit(ZoomBridgeWire.Event.status("ended").encoded())
        try await until { client.status == .meetingEnded }
        #expect(client.roster == .empty)
        fake.crash()
        try await Task.sleep(for: .milliseconds(200))
        #expect(fake.opens == 1)
    }

    @Test("Chưa có khoá Zoom: báo chưa cài đặt, không mở cầu nối")
    func notConfigured() async throws {
        let fake = FakeBridge()
        let client = ZoomBridgeClient(timing: Self.fastTiming, makeConnection: fake.connect) { nil }
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .notConfigured }
        #expect(fake.opens == 0)
    }

    @Test(
        "Tiêu điểm phòng Zoom (TZ.20): vai từ tin role, lệnh roomSpotlight, kết quả ok đổi danh sách, từ chối thì báo")
    func roomSpotlight() async throws {
        let fake = FakeBridge()
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        #expect(client.meetingRole == nil)
        fake.emit(ZoomBridgeWire.Event(ev: "role", state: "cohost").encoded())
        try await until { client.meetingRole == .cohost }

        client.performRoomSpotlight(.replace(2))
        #expect(client.roomSpotlightPending == .replace(2))
        try await until { fake.commands.last?.cmd == "roomSpotlight" }
        #expect(fake.commands.last?.op == "set" && fake.commands.last?.id == 2)
        // Đang chờ thì lệnh thứ hai bị bỏ qua.
        client.performRoomSpotlight(.clear)
        fake.emit(ZoomBridgeWire.Event(ev: "roomSpotlight", state: "ok").encoded())
        try await until { client.roomSpotlightPending == nil }
        #expect(client.spotlight == [2])
        #expect(fake.commands.filter { $0.cmd == "roomSpotlight" }.count == 1)

        client.performRoomSpotlight(.add(1))
        fake.emit(
            ZoomBridgeWire.Event(ev: "roomSpotlight", state: "failed", failure: "notEnoughCameras", code: 1).encoded())
        try await until { client.roomSpotlightFailure == .notEnoughCameras }
        #expect(client.spotlight == [2])

        client.leave()
        #expect(client.meetingRole == nil && client.roomSpotlightPending == nil)
    }

    @Test("Rời phòng: gửi lệnh rời, về nghỉ")
    func leaves() async throws {
        let fake = FakeBridge()
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        client.leave()
        #expect(client.status == .idle)
        try await until { fake.commands.last?.cmd == "leave" }
    }

    @Test("Z4: Rời rồi vào phòng lần nữa dùng lại Cầu nối đang mở, không mở lại, không tốn lượt sập")
    func rejoinReusesOpenBridge() async throws {
        let fake = FakeBridge()
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        client.leave()
        try await until { fake.commands.last?.cmd == "leave" }
        client.join(meeting: "2", passcode: "")
        try await until { fake.commands.last { $0.cmd == "join" }?.meeting == "2" }
        try await until { client.status == .receiving }
        #expect(fake.opens == 1)
        #expect(fake.commands.map(\.cmd) == ["configure", "join", "leave", "configure", "join"])
    }

    @Test("Phòng phụ (31/12): Cầu nối bị xếp qua phòng phụ thì Rời rồi Vào lại mở Cầu nối mới, không dùng lại")
    func rejoinAfterBreakoutOpensFreshBridge() async throws {
        let fake = FakeBridge()
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        fake.emit(ZoomBridgeWire.Event(ev: "room", state: "switched", code: 14).encoded())
        fake.emit(ZoomBridgeWire.Event.status("reconnecting").encoded())
        try await until {
            if case .reconnecting = client.status { return true }
            return false
        }
        client.leave()
        try await until { fake.commands.last?.cmd == "leave" }
        client.join(meeting: "1", passcode: "")
        try await until { fake.opens == 2 }
        try await until { client.status == .receiving }
    }

    @Test("Khung qua XPC vào Hub; luồng đăng ký gửi lại sau khi cầu nối mở lại")
    func framesAndSubscriptions() async throws {
        let fake = FakeBridge()
        let feeds = ZoomFeedHub()
        let client = ZoomBridgeClient(timing: Self.fastTiming, feedHub: feeds, makeConnection: fake.connect) { "jwt" }
        let speaker = InputSourceID.zoomFeed(.speaker)
        feeds.assign(speaker, to: ZoomStreamKey(bridge: .main, target: .participant(1)))
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        client.subscribe([.participant(1): .p720, .share(9): .p1080])
        try await until { fake.commands.last?.cmd == "subscribe" }
        #expect(
            fake.commands.last?.streams == [
                .init(kind: "participant", id: 1, res: 720), .init(kind: "share", id: 9, res: 1080),
            ])
        let pool = try ZoomFeedHubTests.pool(width: 640, height: 360)
        fake.emitFrame("p:1", index: 0, surfaces: pool)
        fake.emitFrame("p:1", index: 2, surfaces: nil)
        try await until { feeds.latestIndex(of: ZoomStreamKey(bridge: .main, target: .participant(1))) == 2 }
        #expect(feeds.latestFrame(for: speaker)?.texture.width == 640)
        fake.crash()
        try await until { fake.opens == 2 }
        try await until { fake.commands.filter { $0.cmd == "subscribe" }.count == 2 }
        // Cầu nối sập: khung cuối vẫn còn (giữ 5 giây).
        #expect(feeds.latestFrame(for: speaker) != nil)
    }

    @Test("Người dự gửi cờ dạng số 0/1 vẫn đọc được; phòng không có thì báo đúng lỗi, không thành 'kết thúc'")
    func lenientRosterAndNotFound() async throws {
        let data = Data(#"{"ev":"roster","participants":[{"id":5,"name":"A","video":1,"me":0,"host":"lạ"}]}"#.utf8)
        let event = try #require(ZoomBridgeWire.Event.decode(data))
        #expect(event.participants?.first?.video == true)
        #expect(event.participants?.first?.me == false)
        #expect(event.participants?.first?.host == nil)
        let fake = FakeBridge()
        fake.joinReply = [.status("joining"), .status("failed", failure: "meetingNotFound", code: 8), .status("ended")]
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .failed(.meetingNotFound) }
        try await Task.sleep(for: .milliseconds(150))
        #expect(client.status == .failed(.meetingNotFound))
    }

    @Test("Mã lỗi cầu nối đổi đúng trạng thái")
    func failureMapping() {
        #expect(ZoomBridgeClient.status(forFailure: "invalidCredentials", code: 7) == .failed(.invalidCredentials))
        #expect(ZoomBridgeClient.status(forFailure: "meetingNotFound", code: 8) == .failed(.meetingNotFound))
        #expect(ZoomBridgeClient.status(forFailure: "kitInvalid", code: nil) == .failed(.bridgeMissing))
        #expect(ZoomBridgeClient.status(forFailure: "kitOutdated", code: nil) == .failed(.bridgeOutdated))
        #expect(ZoomBridgeClient.status(forFailure: "sdkOutdated", code: 6) == .sdkOutdated)
        #expect(ZoomBridgeClient.status(forFailure: nil, code: 3) == .failed(.sdk(code: 3)))
    }

    @Test("TZ.15: lệnh subscribe giữ thứ tự ưu tiên của kế hoạch; luồng ngoài danh sách đi sau theo mã")
    func subscribeKeepsPriority() async throws {
        #expect(
            ZoomBridgeClient.ordered(
                [.participant(5): .p180, .participant(1): .p360, .share(9): .p720, .participant(3): .p90],
                priority: [.share(9), .participant(5), .participant(5), .participant(42)])
                == [.share(9), .participant(5), .participant(1), .participant(3)])
        let fake = FakeBridge()
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        client.subscribe(
            [.participant(1): .p360, .participant(7): .p720], priority: [.participant(7), .participant(1)])
        try await until { fake.commands.last?.cmd == "subscribe" }
        #expect(fake.commands.last?.streams?.map(\.id) == [7, 1])
    }

    @Test("TZ.15: tin streams cho cỡ thật và luồng bị từ chối; tin hỏng, phần tử hỏng, luồng lạ bị bỏ")
    func streamReports() async throws {
        let fake = FakeBridge()
        let client = fake.makeClient()
        client.join(meeting: "1", passcode: "")
        try await until { client.status == .receiving }
        client.subscribe([.participant(1): .p720, .participant(2): .p360, .share(9): .p720])
        try await until { fake.commands.last?.cmd == "subscribe" }

        let good =
            Data(
                #"{"ev":"streams","streams":[{"key":"p:1","res":360,"state":"ok"},{"key":"s:9","res":1080,"state":"ok"},"#
                    .utf8)
            + Data(#"{"key":"p:2","res":0,"state":"failed"},{"key":"p:77","res":360,"state":"ok"}]}"#.utf8)
        fake.emit(good)
        try await until { client.streamReports == 1 }
        #expect(client.actual == [.participant(1): .p360, .share(9): .p1080])
        #expect(client.failed == [.participant(2)])

        // Phần tử hỏng (thiếu trường, sai kiểu, mã lạ, cỡ lạ, trạng thái lạ) bị bỏ; phần tử tốt vẫn đọc.
        let mixed =
            Data(
                #"{"ev":"streams","streams":[{"key":"p:1"},{"key":7,"res":"a","state":1},{"key":"x:1","res":360,"state":"ok"},"#
                    .utf8)
            + Data(#"{"key":"p:2","res":333,"state":"ok"},{"key":"p:2","res":180,"state":"lạ"},"#.utf8)
            + Data(#"{"key":"p:1","res":720,"state":"ok"}]}"#.utf8)
        fake.emit(mixed)
        try await until { client.streamReports == 2 }
        #expect(client.actual == [.participant(1): .p720])
        #expect(client.failed.isEmpty)

        // Cả mảng hỏng hoặc không phải JSON: bỏ tin, giữ kết quả cũ, không sập.
        fake.emit(Data(#"{"ev":"streams","streams":"hỏng"}"#.utf8))
        fake.emit(Data(#"{"ev":"streams"}"#.utf8))
        fake.emit(Data("không phải JSON".utf8))
        fake.emit(Data(#"{"ev":"streams","streams":[]}"#.utf8))
        try await until { client.streamReports == 3 }
        #expect(client.actual.isEmpty)
        #expect(ZoomBridgeWire.Event.decode(Data(#"{"ev":"streams","streams":"hỏng"}"#.utf8))?.streams == nil)

        // Cầu nối mở lại: chưa có bộ nhận nào cho tới tin streams mới.
        fake.emit(good)
        try await until { client.streamReports == 4 }
        fake.crash()
        try await until { fake.opens == 2 }
        #expect(client.actual.isEmpty && client.failed.isEmpty)
        client.leave()
        #expect(client.actual.isEmpty)
    }

    @Test("Mã JWT: đúng dạng HS256, hạn 2 giờ, chữ ký kiểm lại được")
    func jwt() throws {
        let token = ZoomJWT.make(clientID: "abc", clientSecret: "bí mật", now: Date(timeIntervalSince1970: 1_000_000))
        let parts = token.split(separator: ".").map(String.init)
        #expect(parts.count == 3)
        let payload = try #require(Data(base64URL: parts[1]))
        let json = try #require(try JSONSerialization.jsonObject(with: payload) as? [String: Any])
        #expect(json["appKey"] as? String == "abc")
        #expect(json["iat"] as? Int == 1_000_000 - 30)
        #expect(json["exp"] as? Int == 1_000_000 - 30 + 7200)
        #expect(
            token == ZoomJWT.make(clientID: "abc", clientSecret: "bí mật", now: Date(timeIntervalSince1970: 1_000_000)))
        #expect(
            token != ZoomJWT.make(clientID: "abc", clientSecret: "khác", now: Date(timeIntervalSince1970: 1_000_000)))
        #expect(!token.contains("=") && !token.contains("+") && !token.contains("/"))
    }

    private func until(
        timeout: Duration = .seconds(2), _ condition: @MainActor () -> Bool,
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

extension Data {
    fileprivate init?(base64URL text: String) {
        var base = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base += String(repeating: "=", count: (4 - base.count % 4) % 4)
        self.init(base64Encoded: base)
    }
}

/// Cầu nối giả: dịch vụ XPC ẩn danh trong cùng tiến trình (dùng chung với `ZoomMeetingControllerTests`).
@MainActor
final class FakeBridge {
    var openEvent = ZoomBridgeWire.Event.status("loaded")
    /// Trả lời lệnh `subscribe` (TZ.15: tin `streams`); `nil` là không trả lời.
    var subscribeReply: ((ZoomBridgeWire.Command) -> [ZoomBridgeWire.Event])?
    /// Sự kiện trả cho lệnh `join`; `nil` là vào phòng trơn tru.
    var joinReply: [ZoomBridgeWire.Event]?
    /// Tin Cầu nối trả sau lệnh `leave` (Kit thật báo `idle` khi SDK đã ra).
    var leaveReply: [ZoomBridgeWire.Event]?
    var crashOnOpen = false
    var hangPings: Bool {
        get { service.hangPings.value }
        set { service.hangPings.value = newValue }
    }
    private(set) var opens = 0
    private(set) var commands: [ZoomBridgeWire.Command] = []

    private let listener = NSXPCListener.anonymous()
    private let service = FakeService()

    init() {
        service.owner = self
        listener.delegate = service
        listener.resume()
    }

    func makeClient() -> ZoomBridgeClient {
        ZoomBridgeClient(timing: ZoomBridgeClientTests.fastTiming, makeConnection: connect) { "jwt-thu" }
    }

    func connect() -> NSXPCConnection {
        NSXPCConnection(listenerEndpoint: listener.endpoint)
    }

    func crash() {
        service.connection?.invalidate()
        service.connection = nil
    }

    func emitFrame(_ key: String, index: Int, surfaces: [IOSurface]?) {
        (service.connection?.remoteObjectProxy as? ZoomBridgeEventsXPC)?.frame(key, index: index, surfaces: surfaces)
    }

    var pushedFrames: Int { service.pushedFrames.value }

    func emit(_ data: Data) {
        (service.connection?.remoteObjectProxy as? ZoomBridgeEventsXPC)?.receive(data)
    }

    fileprivate func opened() -> ZoomBridgeWire.Event? {
        opens += 1
        if crashOnOpen {
            crash()
            return nil
        }
        return openEvent
    }

    fileprivate func received(_ command: ZoomBridgeWire.Command) {
        commands.append(command)
        if command.cmd == "subscribe", let reply = subscribeReply {
            for event in reply(command) { emit(event.encoded()) }
            return
        }
        if command.cmd == "leave", let reply = leaveReply {
            for event in reply { emit(event.encoded()) }
            return
        }
        guard command.cmd == "join" else { return }
        let replies =
            joinReply ?? [
                .status("joining"),
                ZoomBridgeWire.Event(
                    ev: "roster",
                    participants: [
                        .init(id: 1, name: "Mục sư Phước", video: true, talking: false, host: true, me: false),
                        .init(id: 2, name: "Oneway Studio", video: false, talking: false, host: false, me: true),
                    ],
                    shares: [.init(id: 9, owner: 1)]),
                ZoomBridgeWire.Event(ev: "spotlight", ids: [1]),
                .status("needsPermission"),
                .status("receiving"),
            ]
        for event in replies { emit(event.encoded()) }
    }
}

private final class FakeService: NSObject, NSXPCListenerDelegate, ZoomBridgeServiceXPC, @unchecked Sendable {
    weak var owner: FakeBridge?
    private let lock = NSLock()
    private var current: NSXPCConnection?
    var connection: NSXPCConnection? {
        get { lock.withLock { current } }
        set { lock.withLock { current = newValue } }
    }
    let hangPings = LockedFlag()

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        newConnection.exportedInterface = ZoomBridgeIdentity.makeServiceInterface()
        newConnection.exportedObject = self
        newConnection.remoteObjectInterface = ZoomBridgeIdentity.makeEventsInterface()
        connection = newConnection
        newConnection.resume()
        return true
    }

    func open(reply: @escaping @Sendable (Data) -> Void) {
        DispatchQueue.main.async {
            let event = MainActor.assumeIsolated { self.owner?.opened() }
            if let event { reply(event.encoded()) }
        }
    }

    func send(_ command: Data) {
        guard let decoded = try? JSONDecoder().decode(ZoomBridgeWire.Command.self, from: command) else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.owner?.received(decoded) }
        }
    }

    func ping(reply: @escaping @Sendable () -> Void) {
        if !hangPings.value { reply() }
    }

    let pushedFrames = LockedCount()

    func pushFrame(_ surface: IOSurface) {
        pushedFrames.increment()
    }

    let pushedAudio = LockedCount()

    func pushAudio(_ pcm: Data) {
        pushedAudio.increment()
    }
}

private final class LockedCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int { lock.withLock { count } }

    func increment() { lock.withLock { count += 1 } }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    var value: Bool {
        get { lock.withLock { flag } }
        set { lock.withLock { flag = newValue } }
    }
}
