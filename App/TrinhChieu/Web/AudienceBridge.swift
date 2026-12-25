import AppKit
import AudienceWeb
import CoreModel
import Foundation
import LocalWeb
import Observation
import os

/// Trang hội chúng (TI.1 PR 3, mẫu `design/audience-web.html` và `audience-control.html`): người dự mở bằng điện thoại
/// trong Wi-Fi của Hội Thánh để theo dõi lời bài hát, câu Kinh Thánh đang chiếu. Gắn ``AudienceRouter`` (lõi
/// `AudienceWeb`) vào máy chủ dùng chung (``LocalWebHost``) dưới `/live/`, chép trang đang lên Màn LED 5 lần mỗi giây
/// khi đổi (lõi gộp 150 ms, bỏ qua khi nội dung không đổi).
///
/// Mặc định tắt; bật ở Cài đặt › Tương tác (lưu theo máy ở ``settingsKey``). Trang chỉ đọc: điện thoại không đổi được
/// gì của Hệ thống; Tập dượt thì trang trống; không bao giờ có ghi chú trang hay chữ Màn hình nhắc.
///
/// Độ bền: mọi việc với người xem chạy ở actor ``AudienceHub``; luồng chính chỉ dựng bản chép gọn. Không mở được cổng chỉ
/// đổi ``status``, đầu ra không đổi.
@MainActor @Observable final class AudienceBridge {
    nonisolated static let settingsKey = "audience.settings"

    private(set) var settings: AudienceSettings
    private(set) var status: LocalWebServer.Status = .stopped
    /// Số người đang xem, đọc lại mỗi 2 giây khi bật.
    private(set) var viewers = 0
    private(set) var addresses: [String] = []
    /// Thẻ mã QR đang ở Lớp phủ của đầu ra.
    private(set) var cardMediaID: MediaID?
    /// Đang nhận lời nhắn hội chúng (TI.1 PR 4): công tắc ở khối "Lời nhắn hội chúng" màn Trực tiếp. Mỗi lần mở là một
    /// mã buổi mới (nằm trong mã QR), tắt trang hay tắt "Nhận lời nhắn" ở Cài đặt thì tự đóng.
    private(set) var receivingMessages = false
    /// Lời nhắn chưa ẩn, mới nhất trước. Chỉ ở bộ nhớ: đóng app là mất, không ghi đĩa, không vào nhật ký.
    private(set) var messages: [AudienceMessage] = []
    private(set) var waitingMessages = 0

    @ObservationIgnored private var hub: AudienceHub?
    @ObservationIgnored private var inbox: AudienceInbox?
    @ObservationIgnored private var inboxWatch: Task<Void, Never>?
    /// Mã buổi đang mở nhận lời nhắn; `nil` khi đóng.
    @ObservationIgnored private var sessionCode: String?
    @ObservationIgnored private weak var host: LocalWebHost?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lastInput: AudienceInput?
    @ObservationIgnored private let box = SettingsBox()
    @ObservationIgnored private let logger = Logger(.remote, "Audience")

    init() {
        let stored = UserDefaults.standard.data(forKey: Self.settingsKey)
            .flatMap { try? JSONDecoder().decode(AudienceSettings.self, from: $0) }
        settings = stored ?? AudienceSettings()
        box.set(settings)
    }

    var isRunning: Bool { hub != nil }

    var port: Int? {
        if case .listening(let port) = status { port } else { nil }
    }

    /// Địa chỉ in vào mã QR: `http://<máy>:<cổng>/live/`, kèm `?c=<mã buổi>` khi đang nhận lời nhắn; `nil` khi chưa
    /// nghe hay chưa có mạng.
    var url: URL? {
        guard let port, let base = JoinInfo.url(addresses: addresses, port: port) else { return nil }
        var path = AudienceRouter.prefix
        if let sessionCode {
            path += "?c=" + sessionCode
        }
        return URL(string: path, relativeTo: base)?.absoluteURL
    }

    func startIfEnabled(_ environment: AppEnvironment) {
        guard settings.enabled else { return }
        start(environment)
    }

    /// Đổi cài đặt (công tắc, hiện gì): lưu, áp ngay cho người đang xem.
    func update(_ change: (inout AudienceSettings) -> Void, environment: AppEnvironment) {
        var value = settings
        change(&value)
        guard value != settings else { return }
        let wasEnabled = settings.enabled
        let oldMaxViewers = settings.maxViewers
        settings = value
        box.set(value)
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: Self.settingsKey)
        }
        if value.enabled, !wasEnabled {
            start(environment)
        } else if !value.enabled, wasEnabled {
            stop(environment)
        } else {
            if !value.messagesEnabled, receivingMessages {
                setReceivingMessages(false, environment: environment)
            }
            if value.maxViewers != oldMaxViewers, let hub {
                let max = value.maxViewers
                Task { await hub.setMaxViewers(max) }
            }
            lastInput = nil
            // Đổi Tên Hội Thánh hay nội dung cho thấy: phát lại ngay, không chờ trang chiếu đổi.
            if let hub { Task { await push(environment, hub: hub) } }
        }
    }

    // MARK: - Lời nhắn hội chúng (TI.1 PR 4)

    /// Mở, đóng nhận lời nhắn. Mở cần trang đang bật và "Nhận lời nhắn" ở Cài đặt › Tương tác. Mở là mã buổi mới: thẻ
    /// mã QR đang chiếu thì dựng lại với mã mới (mã cũ không gửi được nữa).
    func setReceivingMessages(_ on: Bool, environment: AppEnvironment) {
        guard let inbox else { return }
        let open = on && settings.messagesEnabled
        guard open != receivingMessages else { return }
        receivingMessages = open
        let code = open ? AudienceInbox.randomCode() : nil
        sessionCode = code
        lastInput = nil
        Task {
            if let code {
                await inbox.open(sessionCode: code)
            } else {
                await inbox.close()
            }
        }
        if cardMediaID != nil {
            setCardVisible(true, environment: environment)
        }
        logger.notice("\(open ? "Mở" : "Đóng", privacy: .public) nhận lời nhắn hội chúng")
    }

    /// Chép chữ lời nhắn vào bộ nhớ tạm (để dán vào một trang) và đánh dấu đã đọc.
    func copyMessage(_ id: UUID) {
        guard let message = messages.first(where: { $0.id == id }) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(message.text, forType: .string)
        setMessageStatus(.read, id: id)
    }

    func setMessageStatus(_ status: AudienceMessage.Status, id: UUID) {
        guard let inbox else { return }
        Task { await inbox.setStatus(status, id: id) }
    }

    /// Bỏ mọi lời nhắn chờ của người gửi lời nhắn `id` và chặn tới khi đóng nhận.
    func muteSender(of id: UUID) {
        guard let inbox else { return }
        Task { await inbox.muteSender(of: id) }
    }

    func clearMessages() {
        guard let inbox else { return }
        Task { await inbox.clear() }
    }

    private func watchInbox(_ inbox: AudienceInbox) {
        inboxWatch?.cancel()
        inboxWatch = Task { [weak self] in
            for await count in await inbox.updates {
                let all = await inbox.messages()
                guard let self, !Task.isCancelled else { return }
                self.waitingMessages = count
                self.messages = all.filter { $0.status != .hidden }.sorted { $0.receivedAt > $1.receivedAt }
            }
        }
    }

    private func start(_ environment: AppEnvironment) {
        guard hub == nil else { return }
        var limits = AudienceHub.defaultLimits
        limits.maxSubscribers = settings.maxViewers
        limits.firstSequence = SSEFanout.launchSequenceBase()
        let hub = AudienceHub(limits: limits)
        self.hub = hub
        let box = box
        let inbox = AudienceInbox()
        self.inbox = inbox
        watchInbox(inbox)
        let router = AudienceRouter(hub: hub, inbox: inbox, settings: { box.get() })
        let host = environment.webHost
        self.host = host
        host.listen("audience") { [weak self] status in self?.status = status }
        host.setAudience { request, peer in await router.reply(to: request, peerAddress: peer.address) }
        lastInput = nil
        loop = Task { [weak self, weak environment] in
            var ticks = 0
            while !Task.isCancelled {
                guard let self, let environment else { return }
                await self.push(environment, hub: hub)
                if ticks % 10 == 0 {
                    self.addresses = LocalAddresses.current()
                    let count = await hub.viewerCount
                    if count != self.viewers { self.viewers = count }
                }
                // Mỗi 5 giây (D2): dòng giữ kết nối tới trước khi trang coi là mất kết nối (30 giây).
                if ticks % 25 == 0 { await hub.sendKeepAlives() }
                ticks += 1
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        logger.notice("Bật trang hội chúng")
    }

    private func stop(_ environment: AppEnvironment) {
        guard let hub else { return }
        hideCard(environment)
        loop?.cancel()
        loop = nil
        Task { await hub.closeAll() }
        // Tắt trang: đóng nhận và bỏ hết lời nhắn (chỉ ở bộ nhớ, không giữ sang lần bật sau).
        inboxWatch?.cancel()
        inboxWatch = nil
        if let inbox {
            Task {
                await inbox.close()
                await inbox.clear()
            }
        }
        inbox = nil
        sessionCode = nil
        receivingMessages = false
        messages = []
        waitingMessages = 0
        host?.stopListening("audience")
        host?.setAudience(nil)
        host = nil
        self.hub = nil
        viewers = 0
        status = .stopped
        logger.notice("Tắt trang hội chúng")
    }

    // MARK: - Chép trang đang chiếu

    private func push(_ environment: AppEnvironment, hub: AudienceHub) async {
        var input = Self.input(environment)
        input.messagesOpen = receivingMessages
        guard input != lastInput else { return }
        lastInput = input
        let previous = await hub.current
        let state = AudienceStateBuilder.build(input, settings: settings, previous: previous)
        await hub.publish(state)
    }

    /// Bản chép gọn của trang đang lên Màn LED: chỉ chữ các phần tử chữ (không ghi chú, không chữ Màn hình nhắc).
    static func input(_ environment: AppEnvironment) -> AudienceInput {
        guard let state = environment.show?.state else { return AudienceInput(slideLayerEmpty: true) }
        let plan = environment.activePlan
        let program = (plan?.items ?? []).compactMap { programTitle($0, environment: environment) }
        var programIndex: Int?
        if case .planItem(let planID, let itemID)? = state.live?.source, planID == plan?.id {
            let titled = (plan?.items ?? []).filter { programTitle($0, environment: environment) != nil }
            programIndex = titled.firstIndex { $0.id == itemID }
        }
        guard let live = state.live, let sequence = environment.sequence(for: live.source),
            sequence.slides.indices.contains(live.slideIndex)
        else {
            return AudienceInput(
                program: program, programIndex: programIndex, frozen: state.isFrozen, rehearsal: state.isRehearsal,
                slideLayerEmpty: true)
        }
        let kind: AudienceInput.ItemKind
        if case .scripture = live.source {
            kind = .scripture
        } else if let id = sequence.slides.first?.presentationID,
            environment.library?.presentations[id]?.kind == .song
        {
            kind = .song
        } else {
            kind = .other
        }
        let slide: Slide? = state.layers[.slide] == nil ? nil : sequence.slides[live.slideIndex].slide
        return AudienceInput(
            slide: slide, itemKind: kind, title: sequence.title, itemTitle: sequence.title, program: program,
            programIndex: programIndex, frozen: state.isFrozen, rehearsal: state.isRehearsal)
    }

    /// Tên mục trong chương trình cho người dự: bỏ ghi chú (chỉ dành cho người trực).
    private static func programTitle(_ item: ServicePlanItem, environment: AppEnvironment) -> String? {
        switch item {
        case .header(let header): return header.title
        case .note: return nil
        case .presentation(let value): return environment.library?.presentations[value.presentationID]?.title
        case .scripture(let value): return value.reference
        case .media: return nil
        }
    }

    // MARK: - Thẻ mã QR trên đầu ra

    /// "Chiếu mã QR": dựng ảnh thẻ ở nền, nhập vào ngăn Lớp phủ, đưa lên Lớp phủ như mọi media (xem trước như LED).
    func setCardVisible(_ visible: Bool, environment: AppEnvironment) {
        guard visible else {
            hideCard(environment)
            return
        }
        guard let url else { return }
        Task { [weak self] in
            let text = url.absoluteString
            let file = await Task.detached(priority: .userInitiated) {
                QRCardImage.write(
                    url: text, title: String(localized: "Theo dõi lời trên điện thoại"),
                    subtitle: "Follow along on your phone",
                    fileName: "Ma QR hoi chung")
            }.value
            guard let self, let file else {
                self?.logger.error("Không dựng được thẻ mã QR trang hội chúng")
                return
            }
            await environment.importLibraryMedia([file], playlist: nil, role: .overlay)
            let name = file.lastPathComponent
            guard let id = environment.library?.media.values.first(where: { $0.originalName == name })?.id else {
                return
            }
            self.cardMediaID = id
            environment.send(.setLayerMedia(.overlay, id))
        }
    }

    func isCardShowing(_ environment: AppEnvironment) -> Bool {
        guard let id = cardMediaID, case .media(let current, _)? = environment.show?.state.layers[.overlay] else {
            return false
        }
        return current == id
    }

    private func hideCard(_ environment: AppEnvironment) {
        guard let id = cardMediaID else { return }
        cardMediaID = nil
        if case .media(let current, _)? = environment.show?.state.layers[.overlay], current == id {
            environment.send(.setLayerMedia(.overlay, nil))
        }
    }

    /// Cài đặt đọc từ luồng của máy chủ (không ở luồng chính).
    private final class SettingsBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value = AudienceSettings()

        func get() -> AudienceSettings {
            lock.lock()
            defer { lock.unlock() }
            return value
        }

        func set(_ newValue: AudienceSettings) {
            lock.lock()
            value = newValue
            lock.unlock()
        }
    }
}
