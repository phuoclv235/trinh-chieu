import CoreModel
import Foundation
import Observation
import os

/// Phòng Zoom trong Hệ thống (TZ.8 đợt 1a, `plans/giai-doan-1b/TZ.8-TZ.12-giao-som.md`): danh sách phòng đã lưu, vào
/// và rời phòng bằng Cầu nối Chính, chọn luồng người đang nói và màn chia sẻ đưa vào Nguồn vào `zoom-speaker`,
/// `zoom-share`.
///
/// Mật khẩu phòng ở Keychain (``ZoomRoom/passcodeKey``), danh sách ở cài đặt máy (`UserDefaults`, khoá
/// ``roomsKey``). Mọi việc nặng (mở cầu nối, kiểm chữ ký, vào phòng) chạy trong ``ZoomBridgeClient`` có thời hạn,
/// không chặn luồng chính. Cầu nối chết thì Hub giữ khung cuối; Hệ thống không bị kéo theo.
@MainActor @Observable final class ZoomMeetingController {
    static let roomsKey = "zoom.rooms"
    /// Nhịp chọn lại luồng theo người đang nói (quán tính 1,5 giây nằm ở ``ActiveSpeakerTracker``).
    static let pickInterval: Duration = .milliseconds(250)

    private(set) var book: ZoomRoomBook
    /// Phòng đang vào hoặc đang trong; `nil` khi chưa vào. Phòng tạm không lưu thì có mã riêng, không nằm trong sổ.
    private(set) var currentRoom: ZoomRoom?
    /// Người đang nói hiện ở `zoom-speaker`.
    private(set) var speakerID: UInt32?
    /// Đã có Client ID và Client Secret trong Keychain.
    private(set) var hasCredentials: Bool

    @ObservationIgnored private let feeds: ZoomFeedHub
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let makeClient: @MainActor () -> ZoomBridgeClient
    @ObservationIgnored private(set) var client: ZoomBridgeClient?
    @ObservationIgnored private var tracker = ActiveSpeakerTracker()
    @ObservationIgnored private var pickTask: Task<Void, Never>?
    @ObservationIgnored private let startedAt = ContinuousClock.now
    @ObservationIgnored private let logger = Logger(subsystem: "app.trinhchieu.TrinhChieu", category: "ZoomMeeting")

    init(
        feeds: ZoomFeedHub, defaults: UserDefaults = .standard,
        makeClient: (@MainActor () -> ZoomBridgeClient)? = nil
    ) {
        self.feeds = feeds
        self.defaults = defaults
        self.book = Self.loadBook(defaults)
        self.hasCredentials = Self.storedCredentials
        self.makeClient =
            makeClient ?? {
                ZoomBridgeClient(feedHub: feeds, makeConnection: ZoomBridgeClient.serviceConnection) {
                    ZoomMeetingController.token()
                }
            }
    }

    // MARK: Trạng thái

    /// Trạng thái để hiện: chưa có khoá ứng dụng Zoom thì ``ZoomSessionStatus/notConfigured``.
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

    static var storedCredentials: Bool {
        KeychainSecrets.read(ZoomJWT.clientIDKey) != nil && KeychainSecrets.read(ZoomJWT.clientSecretKey) != nil
    }

    /// Lưu khoá ứng dụng Zoom (Client ID, Client Secret) vào Keychain. `false` khi Keychain từ chối.
    @discardableResult func saveCredentials(clientID: String, clientSecret: String) -> Bool {
        let saved =
            KeychainSecrets.write(ZoomJWT.clientIDKey, value: clientID)
            && KeychainSecrets.write(ZoomJWT.clientSecretKey, value: clientSecret)
        hasCredentials = Self.storedCredentials
        return saved
    }

    // MARK: Phòng đã lưu

    /// Lưu hoặc cập nhật phòng; `passcode` khác `nil` thì cất vào Keychain (rỗng là xoá). Trả phòng đã lưu.
    @discardableResult func save(_ room: ZoomRoom, passcode: String?) -> ZoomRoom? {
        var room = room
        if let passcode { room.hasPasscode = !passcode.isEmpty }
        guard let saved = book.save(room) else { return nil }
        if let passcode {
            KeychainSecrets.write(saved.passcodeKey, value: passcode)
            if passcode.isEmpty, let index = book.rooms.firstIndex(where: { $0.id == saved.id }) {
                var cleared = book.rooms[index]
                cleared.hasPasscode = false
                book.save(cleared)
            }
        }
        persist()
        return book[saved.id] ?? saved
    }

    func remove(_ id: UUID) {
        guard let room = book[id] else { return }
        KeychainSecrets.write(room.passcodeKey, value: "")
        book.remove(id)
        persist()
    }

    // MARK: Vào, rời

    /// Vào phòng đã lưu (mật khẩu đọc từ Keychain). Đang trong phòng khác thì rời trước.
    func join(_ room: ZoomRoom) {
        let passcode = room.hasPasscode ? (KeychainSecrets.read(room.passcodeKey) ?? "") : ""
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
        currentRoom = nil
        speakerID = nil
        tracker.reset()
        feeds.assign(.zoomFeed(.speaker), to: nil)
        feeds.assign(.zoomFeed(.share), to: nil)
    }

    /// Thoát Hệ thống: rời phòng và đóng cầu nối.
    func shutdown() {
        leave()
        client?.shutdown()
        client = nil
    }

    private func start(_ room: ZoomRoom, passcode: String) {
        if currentRoom != nil { leave() }
        let bridge = client ?? makeClient()
        client = bridge
        currentRoom = room
        bridge.join(meeting: room.meetingNumber, passcode: passcode)
        logger.info("Vào phòng Zoom \(room.formattedNumber, privacy: .private)")
        pickTask?.cancel()
        pickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                self?.pickStreams()
                try? await Task.sleep(for: Self.pickInterval)
            }
        }
    }

    // MARK: Chọn luồng (đợt 1a: người đang nói 720p, màn chia sẻ 1080p)

    private func pickStreams() {
        guard let bridge = client, bridge.status == .receiving else { return }
        let now = ContinuousClock.now - startedAt
        tracker.excluded = Set(bridge.roster.participants.filter(\.isSelf).map(\.id))
        let tracked = tracker.observe(bridge.roster, now: now)
        let others = guests
        let speaker =
            others.first { bridge.spotlight.contains($0.id) }?.id ?? tracked
            ?? others.first { $0.hasVideo }?.id
        let share = bridge.roster.latestShare
        var wanted: [ZoomStreamTarget: ZoomResolution] = [:]
        if let speaker { wanted[.participant(speaker)] = .p720 }
        if let share { wanted[.share(share.id)] = .p1080 }
        guard wanted != bridge.subscriptions || speaker != speakerID else { return }
        bridge.subscribe(wanted)
        speakerID = speaker
        feeds.assign(.zoomFeed(.speaker), to: speaker.map { ZoomStreamKey(bridge: .main, target: .participant($0)) })
        feeds.assign(.zoomFeed(.share), to: share.map { ZoomStreamKey(bridge: .main, target: .share($0.id)) })
    }

    // MARK: Lưu

    private func persist() {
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

    private static func token() -> String? {
        if let preset = ProcessInfo.processInfo.environment["ZOOM_BRIDGE_JWT"], !preset.isEmpty { return preset }
        guard let id = KeychainSecrets.read(ZoomJWT.clientIDKey),
            let secret = KeychainSecrets.read(ZoomJWT.clientSecretKey)
        else { return nil }
        return ZoomJWT.make(clientID: id, clientSecret: secret)
    }
}
