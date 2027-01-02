import CoreModel
import Darwin
import Foundation
import IOSurface
import Observation
import os

/// Một Cầu nối Zoom nhìn từ Hệ thống (TZ.7): mở dịch vụ XPC, vào phòng, theo dõi trạng thái và danh sách người dự,
/// giám sát treo và crash theo bảng chịu lỗi 5.4 của `TZ.5-tach-luong-zoom-meeting-sdk.md`.
///
/// Cầu nối chết hay treo chỉ làm mất hình Zoom: Hệ thống không chờ trên luồng chính, mở lại cầu nối theo nhịp 1, 2, 5
/// giây rồi mỗi 5 giây (``ZoomBridgeRestartPolicy``), quá 3 lần trong 60 giây thì dừng.
@MainActor @Observable final class ZoomBridgeClient {
    struct Timing: Sendable {
        var pingInterval: Duration = .seconds(1)
        /// Không trả lời ping quá lâu là treo. SDK Zoom có lúc giữ luồng chính vài giây ngay sau khi vào phòng (thử phòng thật
        /// 2026-12-10: 4 lần trong 3 phút với hạn 3 giây); mở lại oan làm mất hình khoảng 15 giây.
        var hangTimeout: Duration = .seconds(8)
        /// Mở cầu nối: kiểm chữ ký thành phần 600 MB mất vài giây, quá hạn này là treo.
        var openTimeout: Duration = .seconds(30)
        /// Mọi lời gọi tới Zoom có thời hạn.
        var joinTimeout: Duration = .seconds(15)
        /// Nhân nhịp chờ mở lại (test đặt nhỏ).
        var restartScale: Double = 1

        static let standard = Timing()
    }

    typealias ConnectionFactory = @MainActor () -> NSXPCConnection
    /// Mã JWT cho lần vào phòng; `nil` khi chưa có khoá ứng dụng Zoom.
    typealias TokenProvider = @MainActor () async -> String?
    /// Mã ZAK của tài khoản Zoom đã đăng nhập (TZ.17); `nil` khi chưa đăng nhập hoặc Zoom không trả: vào như khách.
    /// Người gọi tự giữ thời hạn (không chặn lâu lần vào phòng).
    typealias ZAKProvider = @MainActor () async -> String?

    let role: ZoomBridgeRole
    private(set) var status: ZoomSessionStatus = .idle {
        didSet {
            if let back = ZoomSessionStatus.linkChange(from: oldValue, to: status, cause: reconnectCause) {
                onLinkChange?(back)
            }
        }
    }
    /// Lý do của lần `reconnecting` gần nhất: Zoom tự nối lại phòng thì không ghi Cầu nối rớt vào sổ.
    @ObservationIgnored private var reconnectCause: ZoomReconnectCause = .bridgeRestart
    /// Đang nhận hình mà rớt (`false`) hay nối lại về nhận hình (`true`) (TR.9 PR 6).
    @ObservationIgnored var onLinkChange: ((Bool) -> Void)?
    /// Phòng bắt đầu không nhận tiếng gửi (lần đầu `recovering`/`failed` của mỗi đợt), cho sổ sự kiện (TR.9 PR 8).
    @ObservationIgnored var onSendAudioStall: (() -> Void)?
    /// Danh sách người dự vừa đổi (ai vào, ra, bật tắt camera): bên điều Sân khấu xếp lại ngay, không chờ nhịp kế.
    @ObservationIgnored var onRosterChange: (() -> Void)?
    private(set) var roster: ZoomRoster = .empty
    /// Người dự đang được chủ phòng đặt tiêu điểm.
    private(set) var spotlight: [UInt32] = []
    /// Vai của Cầu nối trong phòng (tin `role`, TZ.20). `nil`: chưa trong phòng hoặc Cầu nối cũ không báo.
    private(set) var meetingRole: ZoomRoomSpotlight.Role?
    /// Lệnh Tiêu điểm phòng Zoom đang chờ Cầu nối trả lời (TZ.20); một lệnh mỗi lúc.
    private(set) var roomSpotlightPending: ZoomRoomSpotlight.Operation?
    /// Lần Zoom từ chối gần nhất (TZ.20), cho lời báo nhẹ; người gọi tự xoá sau khi hiện.
    private(set) var roomSpotlightFailure: ZoomRoomSpotlight.Failure?
    /// Gửi hình lên phòng (TZ.14), theo tin `send` của cầu nối.
    private(set) var sendState: ZoomSendState = .off
    /// Khung/giây Zoom nhận hình gửi (tin `send`); `nil` khi chưa gửi hoặc Cầu nối cũ.
    private(set) var sendFrameRate: Float?
    /// Hệ thống muốn gửi hình; gửi lại sau mỗi lần cầu nối mở lại.
    private(set) var sendsVideo = false
    /// Hệ thống muốn gửi tiếng hội trường (TZ.13b).
    private(set) var sendsAudio = false
    /// Khử vọng của Zoom cho tiếng gửi lên (gửi kèm lệnh `send`, nhắc lại mỗi lần cầu nối mở lại).
    private(set) var sendsEchoCancellation = false
    /// Gửi tiếng: `waiting`, `sending`, `recovering`, `failed`, `noMuteSpeaker`, `off`.
    private(set) var sendAudioState: String?
    /// Kèm tin `sendAudio` cuối: lý do khi `recovering` (`stalled`, `notStarted`, `roomChange`), mã lỗi khi `failed`.
    private(set) var sendAudioReason: String?
    private(set) var sendAudioCode: Int?
    /// Tiếng về (TZ.13a): `receiving`, `failed`, `noMuteSpeaker` (không có loa câm, Cầu nối không nối tiếng).
    private(set) var audioState: String?
    /// Cỡ đang chạy thật của từng luồng, theo tin `streams` cuối của Cầu nối (TZ.15). Luồng Cầu nối chưa báo thì không có.
    private(set) var actual: [ZoomStreamTarget: ZoomResolution] = [:]
    /// Luồng Hệ thống xin mà Cầu nối không tạo được bộ nhận (Zoom từ chối), theo tin `streams` cuối.
    private(set) var failed: Set<ZoomStreamTarget> = []
    /// Luồng bị từ chối vì lý do khác hết ngân sách (người đã rời, chưa có hình…): không hạ ngân sách đã học (L1).
    private(set) var notBudget: Set<ZoomStreamTarget> = []
    /// Số tin `streams` đã nhận; tăng mỗi lần Cầu nối áp xong một lệnh `subscribe` (kể cả khi kết quả không đổi).
    private(set) var streamReports = 0
    /// Lần vào phòng gần nhất có dùng ZAK (vào như người trong tài khoản), TZ.17.
    private(set) var joinedWithZAK = false
    /// Zoom từ chối ZAK, Cầu nối đã vào lại như khách (tin `zak` của Cầu nối).
    private(set) var zakRejected = false

    @ObservationIgnored private let feedHub: ZoomFeedHub?
    /// Nơi nhận tiếng trộn của phòng (TZ.13a); `nil` thì không xin tiếng.
    @ObservationIgnored private let audioSink: ZoomAudioOutput?
    /// Luồng đang muốn nhận; gửi lại sau mỗi lần cầu nối mở lại.
    @ObservationIgnored private(set) var subscriptions: [ZoomStreamTarget: ZoomResolution] = [:]
    /// Thứ tự ưu tiên của `subscriptions` (Cầu nối tạo, nâng cỡ theo thứ tự này và dừng ở lần bị từ chối đầu tiên).
    @ObservationIgnored private(set) var subscriptionOrder: [ZoomStreamTarget] = []
    @ObservationIgnored private let makeConnection: ConnectionFactory
    @ObservationIgnored private let token: TokenProvider
    @ObservationIgnored private let zak: ZAKProvider
    @ObservationIgnored private let baseName: String
    @ObservationIgnored private let timing: Timing
    @ObservationIgnored private let clock = ContinuousClock()
    @ObservationIgnored private let startedAt = ContinuousClock.now
    @ObservationIgnored private var connection: NSXPCConnection?
    /// Mỗi kết nối một số; tin từ kết nối cũ bị bỏ.
    @ObservationIgnored private var generation = 0
    /// Kết nối hiện tại đã mở thành phần Cầu nối thành công (dùng lại được khi vào phòng lần nữa, Z4).
    @ObservationIgnored private var isOpen = false
    /// Cầu nối đang mở đã bị xếp qua phòng phụ (tin `room`). Sự cố 31/12/2026: Rời rồi Vào lại trên Cầu nối đó thì
    /// không vào được, nên lần vào sau mở Cầu nối mới (SDK sạch) thay vì dùng lại.
    @ObservationIgnored private var bridgeSwitchedRoom = false
    /// Cầu nối đang ở phòng phụ của Zoom (tin `room`), để ô Zoom báo đúng thay vì "chưa có ai bật camera".
    private(set) var breakout = ZoomBreakoutPresence.none
    @ObservationIgnored private var regainTask: Task<Void, Never>?
    /// Phiên trước trên Cầu nối đang mở đã xong êm (đã vào phòng hẳn, hay chưa từng vào). Phuoc 1/1/2027: vào phòng có phòng
    /// chờ thì kẹt, quá hạn hay Rời lúc còn ở phòng chờ, rồi vào phòng khác cũng không được. SDK có thể còn giữ phiên dở,
    /// nên lần vào sau mở Cầu nối mới (SDK sạch) thay vì dùng lại.
    @ObservationIgnored private var lastSessionClean = true
    @ObservationIgnored private var meeting: (number: String, passcode: String)?
    @ObservationIgnored private var policy = ZoomBridgeRestartPolicy()
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var joinDeadline: Task<Void, Never>?
    /// Lần vào phòng này đã tự thử lại sau quá hạn chưa (thử thật 2/1/2027: SDK kẹt ở Connecting, không mã lỗi, khi vào
    /// lại ít phút sau khi rời hay lần đầu sau khi cài gói Cầu nối mới). Đặt lại mỗi lần người điều khiển bấm Vào.
    @ObservationIgnored private var timeoutRetried = false
    /// Tiếng gửi đang gắn lại vì đổi phòng (chưa tính là sự cố).
    @ObservationIgnored private var sendAudioRoomChange = false
    /// macOS đang hỏi quyền Keychain (đọc khoá Zoom, mã đăng nhập chưa xong): không tính quá hạn vào phòng.
    @ObservationIgnored private let keychainWaiting: @MainActor () -> Bool
    @ObservationIgnored private var restartTask: Task<Void, Never>?
    /// Hạn chờ trả lời của lệnh Tiêu điểm phòng Zoom.
    @ObservationIgnored private var roomSpotlightDeadline: Task<Void, Never>?
    @ObservationIgnored private var lastPong = ContinuousClock.now
    @ObservationIgnored private let logger = Logger(.zoom, "ZoomBridge")
    /// Kết nối hiện tại cho khung gửi đi, đọc từ hàng đợi của đầu ra bề mặt (không qua luồng chính).
    @ObservationIgnored private let framePort = OSAllocatedUnfairLock<NSXPCConnection?>(uncheckedState: nil)

    init(
        role: ZoomBridgeRole = .main, baseName: String = "Oneway Studio", timing: Timing = .standard,
        feedHub: ZoomFeedHub? = nil, audioSink: ZoomAudioOutput? = nil, makeConnection: @escaping ConnectionFactory,
        zak: @escaping ZAKProvider = { nil }, token: @escaping TokenProvider,
        keychainWaiting: @escaping @MainActor () -> Bool = { KeychainSecrets.waitingForPermission }
    ) {
        self.zak = zak
        self.keychainWaiting = keychainWaiting
        self.role = role
        self.feedHub = feedHub
        self.audioSink = audioSink
        self.baseName = baseName
        self.timing = timing
        self.makeConnection = makeConnection
        self.token = token
    }

    /// Kết nối tới dịch vụ XPC Cầu nối đóng trong ứng dụng.
    /// Z21: kết nối đòi đầu kia ký cùng Team ID (xem ``KitLoader/protect(_:)``).
    static func serviceConnection() -> NSXPCConnection {
        let connection = NSXPCConnection(
            serviceName: ZoomBridgeIdentity.serviceName(hostBundleID: Bundle.main.bundleIdentifier))
        KitLoader.protect(connection)
        return connection
    }

    // MARK: Lệnh

    /// Vào phòng. Mật khẩu chỉ giữ trong bộ nhớ của phiên.
    func join(meeting number: String, passcode: String) {
        meeting = (number, passcode)
        policy.reset()
        timeoutRetried = false
        restartTask?.cancel()
        Task { await connectAndJoin() }
    }

    /// Đặt các luồng hình muốn nhận (thay toàn bộ). Luồng bỏ đi thì Hub giữ khung cuối 5 giây.
    ///
    /// `priority`: thứ tự ưu tiên của kế hoạch (TZ.15 mục 4.4); Cầu nối tạo và nâng cỡ theo thứ tự này. Luồng không có
    /// trong `priority` đi sau, theo mã.
    func subscribe(_ wanted: [ZoomStreamTarget: ZoomResolution], priority: [ZoomStreamTarget] = []) {
        for target in subscriptions.keys where wanted[target] == nil {
            feedHub?.forget(ZoomStreamKey(bridge: role, target: target))
        }
        subscriptions = wanted
        subscriptionOrder = Self.ordered(wanted, priority: priority)
        sendSubscriptions()
    }

    /// Mỗi luồng của `wanted` đúng một lần: theo `priority` trước, phần còn lại theo mã.
    static func ordered(
        _ wanted: [ZoomStreamTarget: ZoomResolution], priority: [ZoomStreamTarget]
    ) -> [ZoomStreamTarget] {
        var seen: Set<ZoomStreamTarget> = []
        var result: [ZoomStreamTarget] = []
        for target in priority where wanted[target] != nil && seen.insert(target).inserted {
            result.append(target)
        }
        result += wanted.keys.filter { !seen.contains($0) }.sorted()
        return result
    }

    private func sendSubscriptions() {
        let streams = subscriptionOrder.compactMap { target in
            subscriptions[target].map { (target, $0) }
        }.map { target, resolution in
            switch target {
            case .participant(let id): ZoomBridgeWire.Stream(kind: "participant", id: id, res: resolution.rawValue)
            case .share(let id): ZoomBridgeWire.Stream(kind: "share", id: id, res: resolution.rawValue)
            }
        }
        send(.subscribe(streams))
    }

    /// Bật, tắt gửi hình của Hệ thống lên phòng như camera của Cầu nối (TZ.14).
    /// `echoCancellation`: khử vọng của Zoom cho tiếng gửi lên (công tắc ở Cài đặt › Âm thanh, mặc định tắt).
    func setSendsVideo(_ enabled: Bool, audio: Bool = false, echoCancellation: Bool = false) {
        guard sendsVideo != enabled || sendsAudio != audio || sendsEchoCancellation != echoCancellation else { return }
        sendsVideo = enabled
        sendsAudio = audio
        sendsEchoCancellation = echoCancellation
        if !enabled {
            sendState = .off
            sendFrameRate = nil
        }
        if !audio {
            sendAudioState = nil
            sendAudioReason = nil
            sendAudioCode = nil
        }
        send(.sending(video: enabled, audio: audio, echo: echoCancellation))
    }

    /// 10 ms tiếng hội trường (PCM 16 bit, 48 kHz, một kênh) gửi lên phòng. Gọi từ luồng thu; chưa nối thì bỏ.
    nonisolated func pushAudio(_ pcm: Data) {
        let connection = framePort.withLockUnchecked { $0 }
        Self.service(connection)?.pushAudio(pcm)
    }

    /// Một khung của hình gửi Zoom. Gọi từ hàng đợi của đầu ra bề mặt; không có kết nối thì bỏ khung.
    nonisolated func pushFrame(_ surface: IOSurface) {
        let connection = framePort.withLockUnchecked { $0 }
        Self.service(connection)?.pushFrame(surface)
    }

    /// Rời phòng; không tự vào lại.
    /// Gửi một thao tác Tiêu điểm phòng Zoom (TZ.20). Đang chờ lệnh trước thì bỏ qua; Cầu nối không trả lời trong
    /// ``ZoomRoomSpotlight/replyTimeout`` thì thôi chờ và báo `timeout`. Không chặn luồng chính.
    func performRoomSpotlight(_ operation: ZoomRoomSpotlight.Operation) {
        guard roomSpotlightPending == nil, connection != nil else { return }
        roomSpotlightPending = operation
        roomSpotlightFailure = nil
        send(.roomSpotlight(op: operation.wireName, id: operation.personID))
        roomSpotlightDeadline?.cancel()
        roomSpotlightDeadline = Task { [weak self] in
            try? await Task.sleep(for: ZoomRoomSpotlight.replyTimeout)
            guard !Task.isCancelled, let self, self.roomSpotlightPending != nil else { return }
            self.roomSpotlightPending = nil
            self.roomSpotlightFailure = .timeout
            self.logger.notice("Tiêu điểm phòng Zoom: Cầu nối không trả lời")
        }
    }

    /// Xoá lời báo đã hiện.
    func dismissRoomSpotlightFailure() {
        roomSpotlightFailure = nil
    }

    private func resetRoomSpotlight() {
        roomSpotlightDeadline?.cancel()
        roomSpotlightDeadline = nil
        roomSpotlightPending = nil
        meetingRole = nil
    }

    func leave() {
        breakout = .none
        if !Self.isSettled(status) { lastSessionClean = false }
        meeting = nil
        restartTask?.cancel()
        joinDeadline?.cancel()
        for target in subscriptions.keys {
            feedHub?.forget(ZoomStreamKey(bridge: role, target: target))
        }
        // Hết hạn giữ khung cuối thì trả bộ nhớ hình của phòng vừa rời (Z6): không còn khung tới để Hub tự dọn.
        if let feedHub {
            Task {
                try? await Task.sleep(for: ZoomStreamWatch.holdLastFrame + .seconds(1))
                feedHub.pruneExpired()
            }
        }
        subscriptions = [:]
        subscriptionOrder = []
        actual = [:]
        failed = []
        notBudget = []
        send(.leave)
        roster = .empty
        spotlight = []
        resetRoomSpotlight()
        sendState = .off
        sendFrameRate = nil
        status = .idle
    }

    /// Trạng thái mà SDK đã vào hẳn phòng hoặc đã ra hẳn: Rời lúc này thì Cầu nối dùng lại được. Đang vào, ở phòng chờ,
    /// đang nối lại hay vừa lỗi thì SDK có thể còn giữ phiên dở.
    static func isSettled(_ status: ZoomSessionStatus) -> Bool {
        switch status {
        case .idle, .notConfigured, .receiving, .needsRecordingPermission, .permissionRevoked, .meetingEnded: true
        case .joining, .waitingRoom, .reconnecting, .sdkOutdated, .failed: false
        }
    }

    /// Đóng hẳn cầu nối (thoát Hệ thống): rời phòng, cắt kết nối, cầu nối tự thoát.
    func shutdown() {
        leave()
        tearDown()
    }

    // MARK: Kết nối

    private func connectAndJoin() async {
        guard let meeting else { return }
        // Vào phòng lần nữa sau khi Rời (Z4): Cầu nối vẫn mở và đang trả lời ping thì dùng lại. Cắt kết nối cũ làm
        // tiến trình Cầu nối tự thoát, kết nối mới chạm tiến trình đang thoát nên bị ngắt, mỗi lần tốn thêm khoảng 3
        // giây và lượt sập cho phép của ``ZoomBridgeRestartPolicy``.
        // Chỉ dùng lại sau khi rời êm (về nghỉ, phòng kết thúc); lỗi SDK hay quá hạn thì mở Cầu nối mới cho sạch.
        if isOpen, connection != nil, policy.attempts == 0, !bridgeSwitchedRoom, lastSessionClean,
            status == .idle || status == .meetingEnded
        {
            await joinOnOpenConnection(meeting)
            return
        }
        tearDown()
        reconnectCause = .bridgeRestart
        status = policy.attempts > 0 ? .reconnecting(attempt: policy.attempts) : .joining
        guard let jwt = await token() else {
            status = .notConfigured
            return
        }
        let zakToken = await zak()
        guard self.meeting != nil else { return }
        let conn = connect()
        let opened = await open(conn)
        guard self.meeting != nil, connection === conn else { return }
        guard let opened else { return }  // kết nối đứt: lost() đã lo
        // Giám sát treo bắt đầu khi cầu nối đã mở (trước đó có thời hạn mở riêng).
        lastPong = clock.now
        startWatchdog(generation: generation)
        handle(opened)
        if case .failed = status { return }
        isOpen = true
        sendJoin(meeting, jwt: jwt, zakToken: zakToken)
    }

    /// Vào phòng trên kết nối đang mở (sau Rời phòng): không mở lại Cầu nối.
    private func joinOnOpenConnection(_ meeting: (number: String, passcode: String)) async {
        let current = generation
        status = .joining
        guard let jwt = await token() else {
            status = .notConfigured
            return
        }
        let zakToken = await zak()
        // Trong lúc chờ khoá: đã Rời, hoặc Cầu nối mất kết nối (lost() đã lo việc mở lại).
        guard let latest = self.meeting, latest == meeting, generation == current, isOpen else { return }
        sendJoin(meeting, jwt: jwt, zakToken: zakToken)
    }

    private func sendJoin(_ meeting: (number: String, passcode: String), jwt: String, zakToken: String?) {
        send(.configure(jwt: jwt, name: role.participantName(base: baseName)))
        if sendsVideo || sendsAudio {
            send(.sending(video: sendsVideo, audio: sendsAudio, echo: sendsEchoCancellation))
        }
        if audioSink != nil { send(.audio(on: true)) }
        joinedWithZAK = zakToken != nil
        zakRejected = false
        send(.join(meeting: meeting.number, passcode: meeting.passcode, zak: zakToken))
        if !subscriptions.isEmpty { sendSubscriptions() }
        armJoinDeadline()
    }

    private func connect() -> NSXPCConnection {
        generation += 1
        let current = generation
        let conn = makeConnection()
        conn.remoteObjectInterface = ZoomBridgeIdentity.makeServiceInterface()
        conn.exportedInterface = ZoomBridgeIdentity.makeEventsInterface()
        let frames = Self.frameHandler(hub: feedHub, role: role)
        conn.exportedObject = EventSink(frames: frames, audio: audioSink) { [weak self] data in
            Task { @MainActor in self?.received(data, generation: current) }
        }
        let lost: @Sendable () -> Void = { [weak self] in
            Task { @MainActor in self?.lost(generation: current) }
        }
        conn.interruptionHandler = lost
        conn.invalidationHandler = lost
        connection = conn
        framePort.withLockUnchecked { $0 = conn }
        conn.resume()
        return conn
    }

    /// Mở thành phần; `nil` khi kết nối đứt hoặc quá hạn trước khi trả lời.
    private func open(_ conn: NSXPCConnection) async -> ZoomBridgeWire.Event? {
        let current = generation
        let timeout = Task { [weak self, timing] in
            try? await Task.sleep(for: timing.openTimeout)
            guard let self, !Task.isCancelled, self.generation == current else { return }
            self.hung()
        }
        defer { timeout.cancel() }
        return await withCheckedContinuation { (continuation: CheckedContinuation<ZoomBridgeWire.Event?, Never>) in
            let once = OnceFlag()
            let proxy = Self.service(conn) { _ in
                if once.claim() { continuation.resume(returning: nil) }
            }
            guard let proxy else {
                if once.claim() { continuation.resume(returning: nil) }
                return
            }
            proxy.open { data in
                if once.claim() {
                    continuation.resume(
                        returning: ZoomBridgeWire.Event.decode(data) ?? .status("failed", failure: "kitInvalid"))
                }
            }
        }
    }

    private func send(_ command: ZoomBridgeWire.Command) {
        Self.service(connection)?.send(command.encoded())
    }

    nonisolated private static func frameHandler(
        hub: ZoomFeedHub?, role: ZoomBridgeRole
    ) -> (@Sendable (String, Int, [IOSurface]?) -> Void)? {
        guard let hub else { return nil }
        return { key, index, surfaces in
            hub.receive(bridge: role, key: key, index: index, surfaces: surfaces)
        }
    }

    /// Proxy tới dịch vụ. Hàm báo lỗi chạy trên hàng đợi của XPC nên phải không gắn với MainActor (gắn thì crash).
    nonisolated private static func service(
        _ connection: NSXPCConnection?, onError: @escaping @Sendable (any Error) -> Void = { _ in }
    ) -> ZoomBridgeServiceXPC? {
        connection?.remoteObjectProxyWithErrorHandler(onError) as? ZoomBridgeServiceXPC
    }

    /// Vừa về phòng chính: thôi báo "đang nhận lại hình" sau ``ZoomBreakoutPresence/regainWindow`` nếu chưa đổi.
    private func clearRegainingLater() {
        regainTask?.cancel()
        regainTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: ZoomBreakoutPresence.regainWindow)
            guard !Task.isCancelled, let self, self.breakout == .regaining else { return }
            self.breakout = .none
        }
    }

    private func tearDown() {
        isOpen = false
        bridgeSwitchedRoom = false
        breakout = .none
        lastSessionClean = true
        generation += 1
        watchdog?.cancel()
        joinDeadline?.cancel()
        let old = connection
        connection = nil
        framePort.withLockUnchecked { $0 = nil }
        sendState = .off
        sendFrameRate = nil
        // Cầu nối mới chưa có bộ nhận nào; tin `streams` sau lệnh `subscribe` gửi lại sẽ báo lại.
        actual = [:]
        failed = []
        notBudget = []
        old?.invalidate()
    }

    // MARK: Giám sát

    private func startWatchdog(generation current: Int) {
        watchdog?.cancel()
        watchdog = Task { [weak self, timing] in
            while !Task.isCancelled {
                try? await Task.sleep(for: timing.pingInterval)
                guard let self, !Task.isCancelled, self.generation == current else { return }
                if self.clock.now - self.lastPong > timing.hangTimeout {
                    self.hung()
                    return
                }
                Self.service(self.connection)?.ping { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, self.generation == current else { return }
                        self.lastPong = self.clock.now
                    }
                }
            }
        }
    }

    private func armJoinDeadline() {
        joinDeadline?.cancel()
        let current = generation
        joinDeadline = Task { [weak self, timing] in
            try? await Task.sleep(for: timing.joinTimeout)
            guard let self, !Task.isCancelled, self.generation == current else { return }
            if self.status == .joining || self.status == .reconnecting(attempt: self.policy.attempts) {
                if self.keychainWaiting() {
                    // Thử thật 2/1/2027: hộp hỏi quyền Keychain chưa được bấm thì hai lần quá hạn (cả lượt tự thử lại)
                    // trôi qua trước khi Keychain trả lời. Chờ Keychain: tính lại hạn, không tốn lượt thử lại.
                    self.logger.notice("Cầu nối Zoom: còn chờ Keychain, chưa tính quá hạn vào phòng")
                    self.armJoinDeadline()
                    return
                }
                self.lastSessionClean = false
                if !self.timeoutRetried, self.meeting != nil {
                    // Quá hạn lần đầu: thử lại một lần bằng Cầu nối mới (SDK sạch) trước khi báo lỗi.
                    self.timeoutRetried = true
                    self.logger.error("Cầu nối Zoom: vào phòng quá hạn, thử lại một lần bằng Cầu nối mới")
                    // Cắt kết nối trước khi giết tiến trình: tin mất kết nối của Cầu nối cũ khi đó mang thế hệ cũ, không bị
                    // tính là sập (``lost(generation:)``).
                    let pid = self.connection?.processIdentifier ?? 0
                    self.tearDown()
                    if pid > 0, pid != getpid() { kill(pid, SIGKILL) }
                    Task { await self.connectAndJoin() }
                    return
                }
                self.logger.error("Cầu nối Zoom: vào phòng quá hạn")
                self.send(.leave)
                self.meeting = nil
                self.status = .failed(.timedOut)
            }
        }
    }

    /// Cầu nối không trả lời: giết tiến trình (nếu là tiến trình riêng) rồi xử như crash.
    private func hung() {
        logger.error("Cầu nối Zoom không trả lời, mở lại")
        if let pid = connection?.processIdentifier, pid > 0, pid != getpid() {
            kill(pid, SIGKILL)
        }
        lost(generation: generation)
    }

    private func lost(generation lostGeneration: Int) {
        guard lostGeneration == generation else { return }
        logger.error("Cầu nối Zoom: mất kết nối")
        tearDown()
        roster = .empty
        spotlight = []
        resetRoomSpotlight()
        guard meeting != nil else {
            if status != .meetingEnded, !isTerminalFailure { status = .idle }
            return
        }
        let elapsed = clock.now - startedAt
        switch policy.crashed(at: elapsed) {
        case .giveUp:
            meeting = nil
            status = .failed(.bridgeCrashedRepeatedly)
        case .restart(let delay):
            reconnectCause = .bridgeRestart
            status = .reconnecting(attempt: policy.attempts)
            let scaled = delay * timing.restartScale
            restartTask?.cancel()
            restartTask = Task { [weak self] in
                try? await Task.sleep(for: scaled)
                guard let self, !Task.isCancelled else { return }
                await self.connectAndJoin()
            }
        }
    }

    private var isTerminalFailure: Bool {
        if case .failed = status { return true }
        return false
    }

    // MARK: Sự kiện

    private func received(_ data: Data, generation current: Int) {
        guard current == generation, let event = ZoomBridgeWire.Event.decode(data) else { return }
        handle(event)
    }

    private func handle(_ event: ZoomBridgeWire.Event) {
        switch event.ev {
        case "status":
            apply(state: event.state ?? "", failure: event.failure, code: event.code)
        case "roster":
            let previous = roster
            roster = ZoomRoster(
                participants: (event.participants ?? []).map {
                    ZoomParticipant(
                        id: $0.id, displayName: $0.name ?? "", hasVideo: $0.video ?? false,
                        isTalking: $0.talking ?? false, isHost: $0.host ?? false, isSelf: $0.me ?? false)
                },
                shares: (event.shares ?? []).map { ZoomShareSource(id: $0.id, ownerID: $0.owner) })
            if roster != previous { onRosterChange?() }
        case "spotlight":
            spotlight = event.ids ?? []
        case "role":
            meetingRole = event.state.flatMap(ZoomRoomSpotlight.Role.init(rawValue:))
            logger.info("Vai của Cầu nối trong phòng Zoom: \(event.state ?? "?", privacy: .public)")
        case "roomSpotlight":
            guard let operation = roomSpotlightPending else { break }
            roomSpotlightDeadline?.cancel()
            roomSpotlightPending = nil
            if event.state == "ok" {
                // Đổi ngay danh sách đang hiện; tin `spotlight` của Zoom tới sau sẽ khớp lại.
                spotlight = ZoomRoomSpotlight.applying(operation, to: spotlight)
                logger.info("Tiêu điểm phòng Zoom: \(operation.wireName, privacy: .public) đạt")
            } else {
                let failure = ZoomRoomSpotlight.Failure(wire: event.failure)
                if !failure.isBenign { roomSpotlightFailure = failure }
                logger.notice(
                    // giữ tiếng Việt: nhật ký
                    "Tiêu điểm phòng Zoom bị từ chối: \(failure.rawValue, privacy: .public) mã \(event.code ?? 0)")
            }
        case "send":
            sendState = ZoomSendState(event: event)
            sendFrameRate = ZoomSendState.frameRate(event: event)
            logger.info("Gửi hình lên phòng: \(event.state ?? "?", privacy: .public)")
        case "audio":
            audioState = event.state
        case "sendAudio":
            // Thử thật 2/1/2027: Cầu nối gỡ micro ảo lúc đổi phòng (`roomChange`) là chủ ý, gắn lại ngay khi vào phiên mới;
            // sổ sự cố không ghi "phòng không nhận tiếng" cho lần này. Sau đó vẫn hỏng (notStarted, stalled) mới ghi.
            if event.failure == "roomChange" {
                sendAudioRoomChange = true
            } else {
                let from = sendAudioRoomChange ? nil : sendAudioState
                if ZoomSendAudioHealth.troubleStarted(from: from, to: event.state) { onSendAudioStall?() }
                sendAudioRoomChange = false
            }
            sendAudioState = event.state
            sendAudioReason = event.failure
            sendAudioCode = event.code
            if event.state == "recovering" || event.state == "failed" {
                let state = event.state ?? "?"
                let reason = event.failure ?? "-"
                let code = event.code ?? 0
                logger.error(
                    "Gửi tiếng lên phòng: \(state, privacy: .public) (\(reason, privacy: .public), \(code, privacy: .public))"
                )
            } else {
                logger.info("Gửi tiếng lên phòng: \(event.state ?? "?", privacy: .public)")
            }
        case "room":
            bridgeSwitchedRoom = true
            breakout = breakout.after(room: event.state, code: event.code)
            if breakout == .regaining { clearRegainingLater() }
            let code = event.code ?? 0
            if event.state == "rejoinMain" {
                // giữ tiếng Việt: nhật ký
                logger.error("Cầu nối không có quyền rời phòng phụ, rời rồi vào lại phòng chính")
            } else if event.state == "stuckInBreakout" {
                // giữ tiếng Việt: nhật ký
                logger.error("Cầu nối không tự về phòng chính được (mã \(code, privacy: .public))")
            } else {
                logger.error("Cầu nối bị chuyển phòng (mã \(code, privacy: .public)), nhận lại hình và tiếng")
            }
        case "streams":
            guard let reports = event.streams?.elements else { break }
            applyStreams(reports)
        case "zak":
            if event.state == "rejected" {
                zakRejected = true
                joinedWithZAK = false
                logger.info("Zoom từ chối ZAK (mã \(event.code ?? 0, privacy: .public)), vào lại như khách")
            }
        case "reminder":
            // Cầu nối tự nhận bảng nhắc của Zoom (1/1/2027: bảng "trạng thái hoạt động" chặn ở phòng phụ).
            logger.info("Cầu nối nhận bảng nhắc Zoom loại \(event.code ?? -1, privacy: .public): \(event.state ?? "")")
        default:
            break
        }
    }

    /// Tin `streams`: luồng có mã lạ hoặc cỡ lạ thì bỏ luồng đó; luồng Hệ thống không còn xin thì bỏ qua (tin cũ).
    private func applyStreams(_ reports: [ZoomBridgeWire.StreamReport]) {
        var running: [ZoomStreamTarget: ZoomResolution] = [:]
        var rejected: Set<ZoomStreamTarget> = []
        var otherReasons: Set<ZoomStreamTarget> = []
        for report in reports {
            guard let target = ZoomFeedHub.target(fromKey: report.key), subscriptions[target] != nil else { continue }
            if report.budget == false { otherReasons.insert(target) }
            switch report.state {
            case "ok":
                guard let resolution = ZoomResolution(rawValue: report.res) else { continue }
                running[target] = resolution
            case "failed":
                rejected.insert(target)
            default:
                continue
            }
        }
        if running != actual { actual = running }
        if rejected != failed { failed = rejected }
        if otherReasons != notBudget { notBudget = otherReasons }
        streamReports += 1
    }

    private func apply(state: String, failure: String?, code: Int?) {
        switch state {
        case "joining":
            // Mỗi lần Cầu nối báo đang vào (vào lại như khách sau khi Zoom từ chối ZAK, chủ phòng vừa cho qua phòng chờ) là
            // Zoom còn đang xử lý: tính lại hạn chờ từ đây, để thời gian ở phòng chờ hay lần vào trước không bị tính vào.
            if meeting != nil, policy.attempts == 0 {
                status = .joining
                armJoinDeadline()
            }
        case "waitingRoom":
            joinDeadline?.cancel()
            status = .waitingRoom
        case "needsPermission":
            joinDeadline?.cancel()
            status = .needsRecordingPermission
        case "receiving":
            joinDeadline?.cancel()
            policy.recovered()
            status = .receiving
        case "permissionRevoked":
            status = .permissionRevoked
        case "reconnecting":
            // Cầu nối vẫn chạy, Zoom tự nối lại phòng: đang nối lại, chưa phải Cầu nối dừng (sổ không ghi `zoom-003`).
            if case .reconnecting = status {} else { reconnectCause = .meeting }
            status = .reconnecting(attempt: max(1, policy.attempts))
        case "ended":
            joinDeadline?.cancel()
            breakout = .none
            roster = .empty
            resetRoomSpotlight()
            // SDK báo "kết thúc" ngay sau lỗi vào phòng (phòng không có): giữ lời báo lỗi, đúng nguyên nhân hơn.
            if meeting == nil, isTerminalFailure { break }
            meeting = nil
            status = .meetingEnded
        case "idle":
            // Thử thật 2/1/2027: quá hạn rồi Cầu nối trả "idle" cho lệnh rời thì ô Zoom ghi "Chưa vào phòng" trong khi
            // bảng phòng vẫn như đang trong phòng. Giữ lời báo lỗi tới khi người điều khiển bấm Rời hay Vào lại.
            if meeting == nil, !isTerminalFailure { status = .idle }
        case "failed":
            joinDeadline?.cancel()
            lastSessionClean = false
            meeting = nil
            status = Self.status(forFailure: failure, code: code)
        default:
            break
        }
    }

    static func status(forFailure failure: String?, code: Int?) -> ZoomSessionStatus {
        switch failure {
        case "kitMissing", "kitInvalid": return .failed(.bridgeMissing)
        case "kitOutdated": return .failed(.bridgeOutdated)
        case "invalidCredentials": return .failed(.invalidCredentials)
        case "meetingNotFound": return .failed(.meetingNotFound)
        case "wrongPasscode": return .failed(.wrongPasscode)
        case "sdkOutdated": return .sdkOutdated
        default: return .failed(.sdk(code: code ?? -1))
        }
    }
}

/// Nhận sự kiện từ Cầu nối trên hàng đợi của XPC.
private final class EventSink: NSObject, ZoomBridgeEventsXPC, @unchecked Sendable {
    private let handler: @Sendable (Data) -> Void
    private let frames: (@Sendable (String, Int, [IOSurface]?) -> Void)?
    private let audioSink: ZoomAudioOutput?

    init(
        frames: (@Sendable (String, Int, [IOSurface]?) -> Void)?, audio: ZoomAudioOutput?,
        _ handler: @escaping @Sendable (Data) -> Void
    ) {
        self.frames = frames
        self.audioSink = audio
        self.handler = handler
    }

    func receive(_ event: Data) {
        handler(event)
    }

    /// Khung đi thẳng vào ``ZoomFeedHub`` trên hàng đợi XPC, không qua luồng chính.
    func frame(_ key: String, index: Int, surfaces: [IOSurface]?) {
        frames?(key, index, surfaces)
    }

    /// Tiếng đi thẳng vào bộ đệm của ``ZoomAudioOutput`` trên hàng đợi XPC.
    func audio(_ pcm: Data, sampleRate: Int, channels: Int) {
        audioSink?.receive(pcm, sampleRate: sampleRate, channels: channels)
    }
}

/// Cờ dùng một lần (trả lời và lỗi của XPC có thể cùng tới).
private final class OnceFlag: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: false)

    func claim() -> Bool {
        lock.withLock { done in
            if done { return false }
            done = true
            return true
        }
    }
}
