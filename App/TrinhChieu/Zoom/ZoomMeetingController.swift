import CoreModel
import Foundation
import Observation
import os

/// Phòng Zoom trong Hệ thống (TZ.8 đợt 1a, `plans/giai-doan-1b/TZ.8-TZ.12-giao-som.md`): danh sách phòng đã lưu, vào
/// và rời phòng bằng Cầu nối Chính, chọn luồng người đang nói và màn chia sẻ đưa vào Nguồn vào `zoom-speaker`,
/// `zoom-share`; đợt 1b thêm ``StageDirector`` cho Sân khấu (`zoom-stage`, vẽ ở ``ZoomStageSource``).
///
/// Mật khẩu phòng ở Keychain (``ZoomRoom/passcodeKey``), danh sách ở cài đặt máy (`UserDefaults`, khoá
/// ``roomsKey``). Mọi việc nặng (mở cầu nối, kiểm chữ ký, vào phòng) chạy trong ``ZoomBridgeClient`` có thời hạn,
/// không chặn luồng chính. Cầu nối chết thì Hub giữ khung cuối; Hệ thống không bị kéo theo.
@MainActor @Observable final class ZoomMeetingController {
    static let roomsKey = "zoom.rooms"
    /// Nhịp chọn lại luồng theo người đang nói (quán tính 1,5 giây nằm ở ``ActiveSpeakerTracker``).
    static let pickInterval: Duration = .milliseconds(250)
    /// Chỉ có Cầu nối Chính: lưới 16 ô mỗi trang (TZ.15 mục 4.6), mọi người bật camera đều có luồng.
    static let receive = ZoomReceiveConfig.mainBridge16Tiles
    /// Bố cục Sân khấu lấy số ô mỗi trang từ ``receive`` (một nguồn sự thật).
    static let stageParameters = StageLayoutParameters(maxGridTiles: receive.maxGridTiles)

    /// Ba kiểu Sân khấu của ô Zoom (mẫu `design/zoom-stage.html`, trạng thái "dot1").
    enum StageMode: String, CaseIterable, Sendable {
        /// Lưới, người nói được nhấn.
        case grid
        /// Tiêu điểm kèm dải: người được bấm.
        case spotlight
        /// Tiêu điểm kèm dải, tự theo người đang nói.
        case speaker

        var title: String {
            switch self {
            case .grid: return String(localized: "Lưới")
            case .spotlight: return String(localized: "Tiêu điểm")
            case .speaker: return String(localized: "Người nói")
            }
        }
    }

    private(set) var book: ZoomRoomBook
    /// Phòng đang vào hoặc đang trong; `nil` khi chưa vào. Phòng tạm không lưu thì có mã riêng, không nằm trong sổ.
    private(set) var currentRoom: ZoomRoom?
    /// Người đang nói hiện ở `zoom-speaker`.
    private(set) var speakerID: UInt32?
    /// Đã có Client ID và Client Secret trong Keychain.
    private(set) var hasCredentials: Bool
    /// Kiểu Sân khấu đang dùng.
    private(set) var stageMode: StageMode = .grid
    /// Trạng thái và ô đích của Sân khấu cho Bảng Sân khấu (chỉ gán khi đổi thật, không theo nhịp 250 ms).
    private(set) var board = StageBoardSnapshot()
    /// Chuyển động và dáng ô của Sân khấu (Bảng Sân khấu › Chuyển động). Nhớ qua các lần mở, lưu cùng bố cục.
    private(set) var stageMotion = StageMotion.standard
    /// Lời báo nhận hình cho dòng trạng thái của ô Zoom (TZ.15 mục 4.5): thiếu hình, hạ độ nét. Chỉ gán khi đổi thật.
    private(set) var receiveNotice: ZoomReceiveFeedback.Notice?

    /// Tài khoản Zoom đã đăng nhập (TZ.17): có thì Cầu nối vào phòng bằng ZAK, đi thẳng qua phòng chờ.
    @ObservationIgnored let account: ZoomAccount
    @ObservationIgnored private let feeds: ZoomFeedHub
    /// Tiếng của phòng ra hội trường (TZ.13a).
    @ObservationIgnored let audio: ZoomAudioOutput?
    /// Bộ dựng Sân khấu (`zoom-stage`).
    @ObservationIgnored let stage: ZoomStageSource
    /// Bộ dựng Dải Zoom dưới LED (`zoom-ribbon`, TB.6).
    @ObservationIgnored let ribbon: ZoomRibbonSource
    /// Dải Zoom đang lên LED (``AppEnvironment`` gán theo `ShowState.zoomRibbon`): xin luồng cho người trong dải.
    @ObservationIgnored private(set) var ribbonActive = false
    /// Kiểu Dải Zoom: ẩn người tắt camera lọc danh sách ở đây, phần còn lại do bộ dựng dùng.
    @ObservationIgnored private(set) var ribbonStyle = ZoomRibbonStyle()
    /// Hỏi lõi dải có đang lên không, mỗi nhịp chọn luồng: lệnh đi đường khác (khôi phục sau crash, máy con) vẫn khớp.
    @ObservationIgnored var ribbonWanted: (@MainActor () -> Bool)?
    /// Dáng khối Zoom trên LED (lõi tính, ``SceneResolver/zoomStageCanvas(state:provider:)``): Sân khấu xếp người vừa
    /// đúng khối người trực kéo to nhỏ (Phuoc 2026-12-28). `nil`: giữ chỗ xếp mặc định.
    @ObservationIgnored var stageCanvas: (@MainActor () -> ZoomStageCanvas?)?
    @ObservationIgnored private(set) var director = StageDirector(
        area: ZoomStageSource.area, parameters: ZoomMeetingController.stageParameters)
    @ObservationIgnored private var plan = ZoomSubscriptionPlan.empty
    @ObservationIgnored private var budgets = ZoomBridgeBudgets()
    /// Kế hoạch đã gửi Cầu nối lần cuối (tin `streams` kế tiếp là kết quả của nó) và số tin `streams` lúc gửi.
    @ObservationIgnored private var sentPlan = ZoomSubscriptionPlan.empty
    @ObservationIgnored private var reportsAtSend = 0
    @ObservationIgnored private var handledReports = 0
    @ObservationIgnored private var rejectionGuard = ZoomRejectionGuard()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let makeClient: @MainActor () -> ZoomBridgeClient
    @ObservationIgnored private(set) var client: ZoomBridgeClient?
    @ObservationIgnored private var tracker = ActiveSpeakerTracker()
    @ObservationIgnored private var pickTask: Task<Void, Never>?
    /// Cầu nối đang đổi phòng (vào phòng phụ, chưa nhận hình lại ở phòng chính): Sân khấu giữ khung cuối.
    @ObservationIgnored private var roomSwitching = false
    /// Câu trạng thái ô Zoom đã ghi nhật ký lần cuối.
    @ObservationIgnored private var loggedDetail = ""
    @ObservationIgnored private let startedAt = ContinuousClock.now
    @ObservationIgnored private let logger = Logger(.zoom, "ZoomMeeting")

    init(
        feeds: ZoomFeedHub, stage: ZoomStageSource? = nil, ribbon: ZoomRibbonSource? = nil,
        audio: ZoomAudioOutput? = nil, defaults: UserDefaults = .standard, account: ZoomAccount? = nil,
        makeClient: (@MainActor () -> ZoomBridgeClient)? = nil
    ) {
        let account = account ?? ZoomAccount(defaults: defaults)
        self.account = account
        self.audio = audio
        self.feeds = feeds
        self.stage = stage ?? ZoomStageSource(feeds: feeds)
        self.ribbon = ribbon ?? ZoomRibbonSource(feeds: feeds)
        self.defaults = defaults
        // Bản Debug có ``ZoomRoomsSample``: phòng mẫu trong bộ nhớ, coi như đã có khoá, không đọc `zoom.rooms`.
        self.book = ZoomRoomsSample.enabled ? ZoomRoomsSample.book : Self.loadBook(defaults)
        // Không đọc Keychain trên luồng chính (macOS có thể hỏi quyền và chặn tới khi có người bấm): đọc ở nền.
        self.hasCredentials = ZoomRoomsSample.enabled || Self.cachedCredentials
        self.makeClient =
            makeClient ?? {
                ZoomBridgeClient(
                    feedHub: feeds, audioSink: audio, makeConnection: ZoomBridgeClient.serviceConnection,
                    zak: { await account.zakForJoin() }, token: { await ZoomMeetingController.token() })
            }
        if let data = defaults.data(forKey: Self.stageMotionKey),
            let motion = try? JSONDecoder().decode(StageMotion.self, from: data)
        {
            stageMotion = motion
        }
        director.setMotion(stageMotion, at: self.stage.now())
        self.stage.setCornerFraction(stageMotion.corner.fraction)
        self.ribbon.setCornerFraction(stageMotion.corner.fraction)
        Task { [weak self] in await self?.refreshCredentials() }
    }

    static let stageMotionKey = "zoom.stage.motion"

    /// Đổi chuyển động, khe, bo góc của Sân khấu: áp ngay (khe đổi thì các ô dời tới chỗ mới theo kiểu mới).
    func setStageMotion(_ motion: StageMotion) {
        guard motion != stageMotion else { return }
        applyMotion(motion, at: stage.now())
        stageChanged()
    }

    private func applyMotion(_ motion: StageMotion, at now: Duration) {
        stageMotion = motion
        if let data = try? JSONEncoder().encode(motion) {
            defaults.set(data, forKey: Self.stageMotionKey)
        }
        stage.setCornerFraction(motion.corner.fraction)
        ribbon.setCornerFraction(motion.corner.fraction)
        director.setMotion(motion, at: now)
    }

    // MARK: Trạng thái

    /// Trạng thái để hiện: chưa có khoá ứng dụng Zoom thì ``ZoomSessionStatus/notConfigured``.
    /// Lần vào phòng này Cầu nối dùng tài khoản Zoom (ZAK), TZ.17.
    var joinedAsAccount: Bool { client?.joinedWithZAK ?? false }
    /// Zoom từ chối ZAK, Cầu nối đã vào lại như khách.
    var accountRejected: Bool { client?.zakRejected ?? false }
    /// Cầu nối đang ở phòng phụ của Zoom (ô Zoom báo thay "chưa có ai bật camera").
    var breakout: ZoomBreakoutPresence { client?.breakout ?? .none }

    var status: ZoomSessionStatus {
        if let client { return client.status }
        return hasCredentials ? .idle : .notConfigured
    }

    var roster: ZoomRoster { client?.roster ?? .empty }

    /// Đã vào phòng (kể cả đang chờ quyền, đang nối lại): nút Lên LED dùng hình SDK thay chụp cửa sổ.
    var isInMeeting: Bool {
        guard currentRoom != nil else { return false }
        switch status {
        case .idle, .notConfigured, .failed, .meetingEnded, .sdkOutdated: return false
        default: return true
        }
    }

    /// Người dự thật (không tính các người dự "Oneway Studio" của Hệ thống).
    var guests: [ZoomParticipant] { roster.participants.filter { !$0.isSelf } }

    // MARK: Tiêu điểm phòng Zoom (TZ.20)

    /// Cầu nối đang chạy biết lệnh Tiêu điểm phòng Zoom (đã báo vai trong phòng). Cầu nối cũ không báo: ẩn hẳn mọi nút
    /// Tiêu điểm phòng để không có nút bấm không ăn.
    var roomSpotlightAvailable: Bool { isInMeeting && client?.meetingRole != nil }
    /// Người đang được tiêu điểm cho cả phòng Zoom (theo Zoom, kể cả do chủ phòng đặt từ app Zoom).
    var roomSpotlight: [UInt32] { client?.spotlight ?? [] }
    /// Lệnh đang chờ Zoom xác nhận (nút nhấp nháy).
    var roomSpotlightPending: ZoomRoomSpotlight.Operation? { client?.roomSpotlightPending }
    /// Lần Zoom từ chối gần nhất, cho lời báo nhẹ.
    var roomSpotlightFailure: ZoomRoomSpotlight.Failure? { client?.roomSpotlightFailure }
    /// Lý do mọi nút hồng mờ (chưa vào phòng, Cầu nối cũ, thiếu quyền); `nil` thì bấm được.
    var roomSpotlightBlocker: ZoomRoomSpotlight.Failure? {
        ZoomRoomSpotlight.globalBlocker(role: client?.meetingRole, inMeeting: isInMeeting)
    }

    /// Lý do không đặt được tiêu điểm phòng cho người này (tắt camera, thiếu người bật camera…); `nil` thì được.
    func personSpotlightBlocker(for id: StageTileID, additive: Bool = false) -> ZoomRoomSpotlight.Failure? {
        guard case .participant(let user) = id else { return .notAllowed }
        let operation = ZoomRoomSpotlight.operation(tapping: user, current: roomSpotlight, additive: additive)
        return ZoomRoomSpotlight.blocker(
            for: operation, role: client?.meetingRole, inMeeting: isInMeeting, roster: roster, current: roomSpotlight)
    }

    /// Bấm nút hồng của một người: thay hết, ⌥ thêm, đang hồng thì bỏ. Bị chặn thì hiện lời báo, không gửi.
    func tapRoomSpotlight(_ id: StageTileID, additive: Bool) {
        guard case .participant(let user) = id, let client else { return }
        let operation = ZoomRoomSpotlight.operation(tapping: user, current: roomSpotlight, additive: additive)
        performRoomSpotlight(operation, client: client)
    }

    /// Bỏ riêng một người khỏi tiêu điểm phòng.
    func removeRoomSpotlight(_ id: StageTileID) {
        guard case .participant(let user) = id, let client else { return }
        performRoomSpotlight(.remove(user), client: client)
    }

    /// Gỡ hết tiêu điểm phòng Zoom (nút ở ô Zoom và dải đầu cột Người dự).
    func clearRoomSpotlight() {
        guard let client, roomSpotlightAvailable, !roomSpotlight.isEmpty else { return }
        performRoomSpotlight(.clear, client: client)
    }

    func dismissRoomSpotlightFailure() {
        client?.dismissRoomSpotlightFailure()
        localRoomSpotlightFailure = nil
    }

    /// Lời báo do kiểm trước (không qua Cầu nối).
    private(set) var localRoomSpotlightFailure: ZoomRoomSpotlight.Failure?

    /// Lời báo đang hiện: kiểm trước hoặc Zoom từ chối.
    var roomSpotlightNotice: ZoomRoomSpotlight.Failure? { localRoomSpotlightFailure ?? roomSpotlightFailure }

    private func performRoomSpotlight(_ operation: ZoomRoomSpotlight.Operation, client: ZoomBridgeClient) {
        if let blocker = ZoomRoomSpotlight.blocker(
            for: operation, role: client.meetingRole, inMeeting: isInMeeting, roster: roster, current: roomSpotlight)
        {
            localRoomSpotlightFailure = blocker
            return
        }
        localRoomSpotlightFailure = nil
        client.performRoomSpotlight(operation)
    }

    /// Khoá ứng dụng Zoom đã biết trong bộ nhớ (không chạm Keychain).
    static var cachedCredentials: Bool {
        KeychainSecrets.cachedValue(ZoomJWT.clientIDKey) != nil
            && KeychainSecrets.cachedValue(ZoomJWT.clientSecretKey) != nil
    }

    /// Đọc lại khoá ứng dụng Zoom ở nền (có thời hạn) rồi cập nhật ``hasCredentials``.
    func refreshCredentials() async {
        guard !ZoomRoomsSample.enabled else {
            hasCredentials = true
            return
        }
        let id = await KeychainSecrets.value(ZoomJWT.clientIDKey)
        let secret = await KeychainSecrets.value(ZoomJWT.clientSecretKey)
        hasCredentials = id != nil && secret != nil
    }

    /// Lưu khoá ứng dụng Zoom (Client ID, Client Secret) vào Keychain. `false` khi Keychain từ chối.
    @discardableResult func saveCredentials(clientID: String, clientSecret: String) -> Bool {
        let saved =
            KeychainSecrets.write(ZoomJWT.clientIDKey, value: clientID)
            && KeychainSecrets.write(ZoomJWT.clientSecretKey, value: clientSecret)
        hasCredentials = Self.cachedCredentials
        return saved
    }

    // MARK: Phòng đã lưu

    /// Lưu hoặc cập nhật phòng; `passcode` khác `nil` thì cất vào Keychain (rỗng là xoá). Trả phòng đã lưu.
    @discardableResult func save(_ room: ZoomRoom, passcode: String?) -> ZoomRoom? {
        var room = room
        if let passcode { room.hasPasscode = !passcode.isEmpty }
        guard let saved = book.save(room) else { return nil }
        if let passcode, !ZoomRoomsSample.enabled {
            KeychainSecrets.saveSoon(saved.passcodeKey, value: passcode)
            if passcode.isEmpty { book.setHasPasscode(false, for: saved.id) }
        }
        persist()
        return book[saved.id] ?? saved
    }

    func remove(_ id: UUID) {
        guard let room = book[id] else { return }
        if !ZoomRoomsSample.enabled { KeychainSecrets.saveSoon(room.passcodeKey, value: "") }
        book.remove(id)
        persist()
    }

    // MARK: Vào, rời

    /// Vào phòng đã lưu (mật khẩu đọc từ Keychain). Đang trong phòng khác thì rời trước.
    func join(_ room: ZoomRoom) {
        guard room.hasPasscode else {
            enter(room, passcode: "")
            return
        }
        Task { [weak self] in
            let passcode = await KeychainSecrets.value(room.passcodeKey) ?? ""
            self?.enter(room, passcode: passcode)
        }
    }

    private func enter(_ room: ZoomRoom, passcode: String) {
        start(room, passcode: passcode)
        book.markJoined(room.id, at: Date())
        persist()
    }

    /// Vào phòng tạm từ số phòng hoặc lời mời đã dán. `saveAs` khác rỗng thì lưu vào danh sách với tên đó.
    /// `nil` khi không đọc được số phòng.
    @discardableResult func joinTemporary(text: String, passcode: String, saveAs name: String?) -> ZoomRoom? {
        guard let invite = ZoomInvite.parse(text) else { return nil }
        let code = passcode.isEmpty ? (invite.passcode ?? "") : passcode
        guard var room = ZoomRoom(name: name ?? "", meetingNumber: invite.meetingNumber, hasPasscode: !code.isEmpty)
        else { return nil }
        if let name, !name.isEmpty, let saved = save(room, passcode: code) {
            room = saved
            join(saved)
        } else {
            start(room, passcode: code)
        }
        return room
    }

    func leave() {
        pickTask?.cancel()
        pickTask = nil
        client?.leave()
        audio?.reset()
        currentRoom = nil
        speakerID = nil
        tracker.reset()
        plan = .empty
        budgets.reset()
        sentPlan = .empty
        reportsAtSend = 0
        handledReports = 0
        rejectionGuard.reset()
        receiveNotice = nil
        let now = stage.now()
        director.update(roster: .empty, speaker: nil, at: now)
        director = StageDirector(
            area: director.area, state: director.state, parameters: Self.stageParameters, now: now)
        director.setMotion(stageMotion, at: now)
        roomSwitching = false
        stage.setSwitching(false)
        stage.publish(nil, names: [:])
        ribbon.publish(tiles: [], speaker: nil, names: [:])
        board = StageBoardSnapshot(state: director.state, frame: director.frame)
        feeds.assign(.zoomFeed(.speaker), to: nil)
        feeds.assign(.zoomFeed(.share), to: nil)
    }

    // MARK: Sân khấu

    /// Lệnh của Bảng Sân khấu (đợt 2): bố cục, tiêu điểm, ẩn, kéo đổi chỗ, khoá, trang, đổi tên, gọi bố cục đã lưu.
    func performStage(_ command: StageDirector.Command) {
        let now = stage.now()
        // Bấm chọn một người là ý của người trực: thôi tự theo người nói.
        if case .tap = command {
            director.perform(.setFollowsSpeaker(false), at: now)
        }
        // Bố cục đã lưu kèm chuyển động: áp chuyển động trước để lần chuyển tới bố cục đó theo kiểu đã lưu.
        if case .apply(let preset) = command, let motion = preset.motion, motion != stageMotion {
            applyMotion(motion, at: now)
        }
        director.perform(command, at: now)
        stageChanged()
    }

    /// Sân khấu vừa được đưa lên LED (`F4`): các khung tụ lại và rõ dần thay vì hiện sẵn.
    func replayStageEntrance() {
        guard currentRoom != nil else { return }
        director.replayEntrance(at: stage.now())
        publishStage()
    }

    /// Sân khấu sắp rời LED (`F4`): các khung tản ra, mờ hẳn. Trả số giây cần chờ trước khi gỡ khỏi LED.
    func playStageExit() -> Double {
        guard currentRoom != nil else { return 0 }
        let seconds = director.playExit(at: stage.now())
        publishStage()
        return seconds
    }

    /// Đã gỡ Sân khấu khỏi LED: các khung về đứng yên (cho ô Zoom thu nhỏ, Bảng Sân khấu).
    func settleStage() {
        guard currentRoom != nil else { return }
        director.settle(at: stage.now())
        publishStage()
    }

    /// Chụp cách xếp hiện tại thành Bố cục sân khấu có tên.
    func stagePreset(named name: String) -> StagePreset {
        var preset = director.state.preset(name: name)
        preset.motion = stageMotion
        return preset
    }

    /// Đổi kiểu Sân khấu từ hàng nút của ô Zoom.
    func setStageMode(_ mode: StageMode) {
        let now = stage.now()
        switch mode {
        case .grid:
            director.perform(.setFollowsSpeaker(false), at: now)
            director.perform(.setLayout(.grid), at: now)
        case .spotlight:
            director.perform(.setFollowsSpeaker(false), at: now)
            if director.state.spotlit.isEmpty, let first = speakerID ?? guests.first?.id {
                director.perform(.tap(.participant(first)), at: now)
            } else {
                director.perform(.setLayout(.spotlightStrip), at: now)
            }
        case .speaker:
            director.perform(.setFollowsSpeaker(true), at: now)
            director.perform(.setLayout(.spotlightStrip), at: now)
            director.update(roster: roster, speaker: tracker.current, excluded: selfIDs, at: now)
        }
        stageChanged()
    }

    /// Bấm một điểm trên Sân khấu (toạ độ của mặt dựng 1920 × 1080): người ở đó lên tiêu điểm, bấm lại thì về Lưới.
    func tapStage(at point: CGPoint) {
        let hit = director.frame.targets.last { target in
            let rect = target.rect
            return point.x >= rect.x && point.x <= rect.x + rect.width && point.y >= rect.y
                && point.y <= rect.y + rect.height
        }
        guard let hit else { return }
        let now = stage.now()
        director.perform(.setFollowsSpeaker(false), at: now)
        director.perform(.tap(hit.id), at: now)
        stageChanged()
    }

    private var selfIDs: Set<UInt32> {
        Set(roster.participants.filter(\.isSelf).map(\.id))
    }

    /// Sau một lệnh: cập nhật nút, đưa lần chuyển mới cho bộ dựng, xin luồng nét ngay (không chờ nhịp chọn sau).
    private func stageChanged() {
        let state = director.state
        let mode: StageMode =
            state.layout == .grid ? .grid : (state.followsSpeaker ? .speaker : .spotlight)
        if mode != stageMode { stageMode = mode }
        publishStage()
        pickStreams()
    }

    private func publishStage() {
        let snapshot = StageBoardSnapshot(state: director.state, frame: director.frame)
        if snapshot != board { board = snapshot }
        guard currentRoom != nil else { return }
        let state = director.state
        var names: [StageTileID: String] = [:]
        for id in state.order {
            let name = state.displayName(of: id)
            if case .share = id {
                names[id] = name.isEmpty ? String(localized: "Màn chia sẻ") : UIText.s("Màn chia sẻ · %@", "\(name)")
            } else {
                names[id] = name
            }
        }
        // Tắt camera thì thẻ tên ngay, dù Cầu nối còn giữ khung cuối (Phuoc 2026-12-31 "tôi muốn chuyển liền").
        let cameraOff = Set(roster.participants.filter { !$0.hasVideo }.map { StageTileID.participant($0.id) })
        stage.publish(director.transition, names: names, cameraOff: cameraOff)
        let tiles = ribbonTiles
        ribbon.publish(tiles: tiles, speaker: ribbonSpeaker(in: tiles), names: names, cameraOff: cameraOff)
    }

    // MARK: Dải Zoom (TB.6)

    /// Bật, tắt việc xin luồng cho Dải Zoom (khi `ShowState.zoomRibbon` đổi). Bật thì xin ngay, không chờ nhịp sau.
    func setRibbonActive(_ active: Bool) {
        guard active != ribbonActive else { return }
        ribbonActive = active
        logger.info("Dải Zoom \(active ? "lên LED" : "rời LED", privacy: .public)")
        pickStreams()
    }

    /// Kiểu dải mới (Cài đặt đổi): bộ dựng áp ngay; ẩn người tắt camera thì lọc lại danh sách.
    func setRibbonStyle(_ style: ZoomRibbonStyle) {
        ribbon.setStyle(style)
        guard style != ribbonStyle else { return }
        let refilter = style.hidesNoVideo != ribbonStyle.hidesNoVideo
        ribbonStyle = style
        if refilter { publishStage() }
    }

    /// Người trong dải theo thứ tự Sân khấu: người Sân khấu cho hiện (bỏ người bị ẩn, người mới vào khi khoá), bỏ màn
    /// chia sẻ, người đã rời, chính Hệ thống; bỏ người tắt camera khi bật tuỳ chọn của dải.
    var ribbonTiles: [StageTileID] {
        guard currentRoom != nil else { return [] }
        let roster = self.roster
        let state = director.state
        return state.visibleTiles.filter { id in
            guard case .participant(let number) = id, let person = roster[number], !person.isSelf else {
                return false
            }
            return !ribbonStyle.hidesNoVideo || person.hasVideo
        }
    }

    private func ribbonSpeaker(in tiles: [StageTileID]) -> StageTileID? {
        guard let current = tracker.current else { return nil }
        let id = StageTileID.participant(current)
        return tiles.contains(id) ? id : nil
    }

    /// Thoát Hệ thống: rời phòng và đóng cầu nối.
    func shutdown() {
        leave()
        client?.shutdown()
        client = nil
    }

    /// Cầu nối đang nhận hình mà rớt (`false`) hay nối lại được (`true`), cho sổ sự kiện (TR.9 PR 6).
    @ObservationIgnored var onBridgeLink: ((Bool) -> Void)?
    /// Phòng bắt đầu không nhận tiếng gửi lên (TR.9 PR 8, `zoom-010`).
    @ObservationIgnored var onSendAudioStall: (() -> Void)?

    private func start(_ room: ZoomRoom, passcode: String) {
        if currentRoom != nil { leave() }
        audio?.resume()
        let bridge = client ?? makeClient()
        client = bridge
        bridge.onLinkChange = { [weak self] back in self?.onBridgeLink?(back) }
        bridge.onSendAudioStall = { [weak self] in self?.onSendAudioStall?() }
        // Tắt, bật camera: xếp lại Sân khấu ngay khi Cầu nối báo, không chờ nhịp chọn luồng 250 ms kế tiếp.
        bridge.onRosterChange = { [weak self] in
            Task { @MainActor [weak self] in self?.pickStreams() }
        }
        currentRoom = room
        bridge.join(meeting: room.meetingNumber, passcode: passcode)
        logger.info("Vào phòng Zoom \(room.formattedNumber, privacy: .private)")
        pickTask?.cancel()
        pickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.trackRoomSwitch()
                self?.pickStreams()
                try? await Task.sleep(for: Self.pickInterval)
            }
        }
    }

    /// Đổi phòng (đề xuất A 2/1/2027): từ lúc Cầu nối vào phòng phụ tới khi về phòng chính nhận hình lại, Sân khấu trên
    /// LED giữ khung cuối thay vì xếp lại theo danh sách phòng phụ (``ZoomSwitchHold``).
    private func trackRoomSwitch() {
        guard let bridge = client else { return }
        if bridge.breakout.inBreakout {
            roomSwitching = true
        } else if bridge.status == .receiving || bridge.status == .idle || bridge.status == .meetingEnded {
            roomSwitching = false
        }
        stage.setSwitching(roomSwitching)
        // Câu ô Zoom lúc chưa có hình: ghi nhật ký khi đổi, để kiểm quãng đổi phòng (vài giây) bằng nhật ký.
        // Ô Zoom chỉ hiện câu khi chưa có hình (`ZoomMeetingFrame`): ghi đúng điều người điều khiển thấy.
        let shown = bridge.status != .receiving || speakerID == nil
        // giữ tiếng Việt: nhật ký
        let hidden = "(có hình, không hiện câu)"
        let detail = shown ? ZoomStatusText.detail(bridge.status, breakout: bridge.breakout) : hidden
        if detail != loggedDetail {
            loggedDetail = detail
            logger.info("Ô Zoom: \(detail, privacy: .public)")
        }
    }

    // MARK: Chọn luồng (người đang nói 720p, màn chia sẻ, các khung của Sân khấu theo cỡ khung)

    private func pickStreams() {
        guard let bridge = client, bridge.status == .receiving else { return }
        if let wanted = ribbonWanted?(), wanted != ribbonActive {
            ribbonActive = wanted
        }
        let now = ContinuousClock.now - startedAt
        let excluded = Set(bridge.roster.participants.filter(\.isSelf).map(\.id))
        tracker.excluded = excluded
        let tracked = tracker.observe(bridge.roster, now: now)
        let others = guests
        let speaker =
            others.first { bridge.spotlight.contains($0.id) }?.id ?? tracked
            ?? others.first { $0.hasVideo }?.id
        let share = bridge.roster.latestShare

        let stageNow = stage.now()
        if let canvas = stageCanvas?(), canvas.area != director.area {
            director.resize(to: canvas.area, at: stageNow)
            stage.setArea(canvas.area)
        }
        director.update(roster: bridge.roster, speaker: tracked, excluded: excluded, at: stageNow)
        publishStage()
        var demands = director.streamDemands(at: stageNow)
        if ribbonActive {
            // Dải đang trên LED: người trong dải đứng trước các ô Sân khấu (Sân khấu không ở trên LED lúc này).
            let ids = ribbonTiles.compactMap { id -> UInt32? in
                if case .participant(let number) = id { return number }
                return nil
            }
            let inputs = ZoomDemandInputs(
                activeFeeds: [.ribbon], roster: bridge.roster, ribbon: ids, ownIDs: excluded)
            demands.insert(contentsOf: ZoomSubscriptionPlanner.demands(for: inputs, config: Self.receive), at: 0)
        }
        if let share {
            demands.insert(ZoomStreamDemand(target: .share(share.id), resolution: .p1080, placement: .prominent), at: 0)
        }
        if let speaker {
            let demand = ZoomStreamDemand(target: .participant(speaker), resolution: .p720, placement: .prominent)
            demands.insert(demand, at: 0)
        }
        // Người tắt camera vẫn giữ ô (hiện tên) nhưng không chiếm chỗ trong ngân sách luồng (TZ.15 mục 4.2).
        demands = ZoomSubscriptionPlanner.droppingVideoOff(demands, roster: bridge.roster)
        let rejected = learnRejection(from: bridge)
        let next = ZoomSubscriptionPlanner.plan(
            demands: demands, config: Self.receive, budgets: budgets, previous: plan)
        let (wanted, order) = Self.wanted(next)
        if rejected {
            rejectionGuard.replanned(changed: wanted != bridge.subscriptions)
        }
        if next != plan {
            logPlan(next)
        }
        plan = next
        updateNotice(demands: demands, bridge: bridge)
        guard wanted != bridge.subscriptions || speaker != speakerID else { return }
        if wanted != bridge.subscriptions {
            sentPlan = plan
            reportsAtSend = bridge.streamReports
        }
        bridge.subscribe(wanted, priority: order)
        speakerID = speaker
        feeds.assign(.zoomFeed(.speaker), to: speaker.map { ZoomStreamKey(bridge: .main, target: .participant($0)) })
        feeds.assign(.zoomFeed(.share), to: share.map { ZoomStreamKey(bridge: .main, target: .share($0.id)) })
    }

    /// Luồng của Cầu nối Chính theo kế hoạch, cỡ lớn nhất mỗi luồng, kèm thứ tự ưu tiên của kế hoạch.
    static func wanted(_ plan: ZoomSubscriptionPlan) -> ([ZoomStreamTarget: ZoomResolution], [ZoomStreamTarget]) {
        var wanted: [ZoomStreamTarget: ZoomResolution] = [:]
        var order: [ZoomStreamTarget] = []
        for item in plan.subscriptions where item.bridge == .main {
            if wanted[item.target] == nil { order.append(item.target) }
            wanted[item.target] = max(wanted[item.target] ?? item.resolution, item.resolution)
        }
        return (wanted, order)
    }

    /// Đọc tin `streams` mới (kết quả của kế hoạch đã gửi, TZ.15 mục 4.4): luồng bị từ chối hoặc chạy thấp hơn kế hoạch
    /// thì hạ ngân sách đã học của Cầu nối Chính để lần lập kế hoạch ngay sau vừa với trần thật của Zoom. Mỗi tin chỉ đọc
    /// một lần, nên tối đa một lần mỗi nhịp; ``ZoomRejectionGuard`` chặn lặp vô hạn. `true` khi đã hạ.
    private func learnRejection(from bridge: ZoomBridgeClient) -> Bool {
        let reports = bridge.streamReports
        guard reports > handledReports else { return false }
        handledReports = reports
        // Tin của lệnh trước lệnh đang chờ: chưa phải kết quả của kế hoạch đã gửi.
        guard reports > reportsAtSend else { return false }
        let (planned, order) = Self.wanted(sentPlan)
        let items = order.compactMap { target in planned[target].map { (target: target, resolution: $0) } }
        guard
            let resolution = ZoomReceiveFeedback.shortfall(
                planned: items, actual: bridge.actual, failed: bridge.failed, notBudget: bridge.notBudget)
        else {
            rejectionGuard.satisfied()
            return false
        }
        guard rejectionGuard.allows(rosterKey: Self.rosterKey(bridge.roster)) else { return false }
        budgets.recordRejection(on: .main, applying: sentPlan, resolution: resolution)
        logger.notice(
            "Zoom từ chối luồng \(resolution.rawValue, privacy: .public)p: hạ ngân sách, lập lại kế hoạch (\(bridge.failed.count, privacy: .public) luồng không có)"
        )
        return true
    }

    /// Dấu của danh sách người dự (ai, bật camera hay không) để ``ZoomRejectionGuard`` cho báo lại khi phòng đổi.
    static func rosterKey(_ roster: ZoomRoster) -> Int {
        var hasher = Hasher()
        for person in roster.participants {
            hasher.combine(person.id)
            hasher.combine(person.hasVideo)
        }
        return hasher.finalize()
    }

    private func updateNotice(demands: [ZoomStreamDemand], bridge: ZoomBridgeClient) {
        // Chưa có kết quả của kế hoạch đang chờ thì giữ lời báo cũ (không nháy "thiếu hình" lúc vừa đổi người).
        guard bridge.streamReports > reportsAtSend else { return }
        let degraded =
            !plan.degraded.isEmpty
            || sentPlan.subscriptions.contains { item in
                bridge.actual[item.target].map { $0 < item.resolution } ?? false
            }
        let notice = ZoomReceiveFeedback.notice(
            wanted: demands.map(\.target), actual: bridge.actual, degraded: degraded)
        if notice != receiveNotice { receiveNotice = notice }
    }

    /// Một dòng nhật ký mỗi lần kế hoạch đổi: số luồng mỗi cỡ, số bị hạ, số bị từ chối (không có tên người dự).
    private func logPlan(_ plan: ZoomSubscriptionPlan) {
        let counts = plan.counts(on: .main).filter { $0.count > 0 }
            .map { "\($0.count)x\($0.resolution.rawValue)p" }.joined(separator: " + ")
        logger.notice(
            "Kế hoạch nhận Zoom: \(counts.isEmpty ? "0" : counts, privacy: .public); hạ \(plan.degraded.count, privacy: .public), từ chối \(plan.denied.count, privacy: .public)"
        )
    }

    // MARK: Lưu

    private func persist() {
        guard !ZoomRoomsSample.enabled else { return }
        guard let data = try? JSONEncoder().encode(book) else { return }
        defaults.set(data, forKey: Self.roomsKey)
    }

    /// Đọc khoan dung: dữ liệu hỏng thì giữ một bản `.bak` trong cài đặt rồi bắt đầu danh sách trống.
    private static func loadBook(_ defaults: UserDefaults) -> ZoomRoomBook {
        guard let data = defaults.data(forKey: roomsKey) else { return ZoomRoomBook() }
        if let book = try? JSONDecoder().decode(ZoomRoomBook.self, from: data) { return book }
        defaults.set(data, forKey: roomsKey + ".bak")
        return ZoomRoomBook()
    }

    private static func token() async -> String? {
        if let preset = ProcessInfo.processInfo.environment["ZOOM_BRIDGE_JWT"], !preset.isEmpty { return preset }
        guard let id = await KeychainSecrets.value(ZoomJWT.clientIDKey),
            let secret = await KeychainSecrets.value(ZoomJWT.clientSecretKey)
        else { return nil }
        return ZoomJWT.make(clientID: id, clientSecret: secret)
    }
}

/// Ảnh chụp Sân khấu cho Bảng Sân khấu: trạng thái (thứ tự, ẩn, tiêu điểm, khoá, tên hiện) và ô đích đã giải.
struct StageBoardSnapshot: Equatable {
    var state = StageState()
    var frame = StageFrame(area: ZoomStageSource.area, layout: .grid, targets: [])

    /// Người đang trên Sân khấu, đang ẩn (kể cả tắt camera khi bật "Ẩn người tắt camera"), và người mới vào lúc khoá.
    var onStage: [StageTileID] { state.order.filter { state.isVisible($0) } }
    var hidden: [StageTileID] {
        state.order.filter { id in
            !state.isVisible(id) && (state.hidden.contains(id) || !state.isLocked)
        }
    }
    var waiting: [StageTileID] {
        guard state.isLocked else { return [] }
        return state.order.filter { !state.isVisible($0) && !state.hidden.contains($0) }
    }
}
