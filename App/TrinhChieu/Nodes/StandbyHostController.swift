import AppKit
import CoreModel
import Foundation
import NodeSync
import Observation
import RenderEngine
import SettingsTransfer
import os

/// Máy dự phòng nhìn từ **máy chính** (TM.11 PR 3): giữ vai đã chọn, gửi nhịp tim, trạng thái buổi nhóm, thư viện, cài đặt,
/// danh sách máy con; tình trạng cho giao diện; chuyển quyền có chủ ý; hộp hỏi khi thấy máy khác đang cầm quyền.
///
/// ``NodeBridge`` giữ một bản và gọi vào ở `start`, nhịp 1 giây, `stop`. Mọi việc nặng ở nền có thời hạn; vai dự phòng hỏng
/// thế nào cũng chỉ thành một dòng tình trạng, không đụng tới trình chiếu. Chưa chọn máy nào thì không chạy gì.
@MainActor @Observable final class StandbyHostController {
    /// Hộp hỏi "Máy dự phòng đang điều khiển buổi nhóm…" (mẫu `standby-return`).
    struct ReturnRequest: Equatable {
        var text: StandbyText.ReturnPrompt
        /// Máy này đang chiếu: có thêm "Để sau" để không khoá màn điều khiển.
        var isPresenting: Bool
    }

    enum ReturnChoice: Sendable {
        case follow
        /// Lấy lại quyền êm: làm máy dự phòng của máy kia, chép đủ rồi xin giao quyền.
        case reclaim
        /// Giành quyền ngay; chỉ có khi không nối được tới máy kia.
        case seize
        case later
    }

    /// Máy dự phòng xin lấy lại quyền điều khiển, đang chờ người trực ở máy này.
    struct ControlRequest: Equatable {
        var id: UUID
        var name: String
        var secondsLeft: TimeInterval
    }

    /// Số vạch nhịp tim ở thẻ máy con.
    static let beatCount = 12
    /// Vừa mở, vừa nối thì chưa báo "chưa sẵn sàng" trong chừng này giây.
    static let grace: TimeInterval = 15
    static let postponeTime: TimeInterval = 600

    /// Dữ kiện của máy dự phòng; `nil` khi chưa chọn máy nào hay Máy chủ đang tắt.
    private(set) var facts: StandbyReplicaFacts?
    /// Các nhịp gần nhất: `true` là máy dự phòng đang nối lúc gửi. Mới nhất ở cuối.
    private(set) var beats: [Bool] = []
    /// Lời báo của lần chuyển quyền gần nhất.
    private(set) var handoverNotice: String?
    private(set) var isHandingOver = false
    private(set) var returnRequest: ReturnRequest?
    private(set) var controlRequest: ControlRequest?
    /// Sắp mở lại theo lựa chọn của người trực: bỏ hộp hỏi thoát.
    private(set) var isRelaunching = false

    var readiness: StandbyReadiness? { facts.map(StandbyReadiness.init) }

    /// Bọc sổ trạng thái và đường tệp thư viện (đọc ngoài luồng chính).
    @ObservationIgnored let stateFeed = StandbyStateFeed()
    @ObservationIgnored let access = StandbyAccess()
    @ObservationIgnored private let libraryFeed = StandbyLibraryFeed()
    /// Nhiệm kỳ máy này đang cầm; ``NodeBridge`` dựng `NodeHub` theo số này.
    @ObservationIgnored private(set) var term = StandbyTermRecord()

    @ObservationIgnored private var router: NodeRouter?
    @ObservationIgnored private var active: NodeID?
    @ObservationIgnored private var beatTask: Task<Void, Never>?
    @ObservationIgnored private let live = OSAllocatedUnfairLock(initialState: false)
    @ObservationIgnored private var lag = StandbyStateLag()
    @ObservationIgnored private var wasConnected = false
    @ObservationIgnored private var notReadySince: Date?
    @ObservationIgnored private var libraryRoot: URL?
    @ObservationIgnored private var masterToken: String?
    @ObservationIgnored private var tokenRetryAt = Date.distantPast
    @ObservationIgnored private var sentEntries: [SettingsEntry]?
    @ObservationIgnored private var settingsVersion: UInt64 = 0
    @ObservationIgnored private var sentRegistry: NodeRegistryArchive?
    @ObservationIgnored private var registryVersion: UInt64 = 0
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var noticeUntil: Date?
    @ObservationIgnored private var answer: CheckedContinuation<ReturnChoice, Never>?
    @ObservationIgnored private var askAgainAt = Date.distantPast
    @ObservationIgnored private var postponed: String?
    @ObservationIgnored private let logger = Logger(.node, "StandbyHost")

    // MARK: - Lựa chọn (Cài đặt › Máy con)

    /// Công tắc "Dùng làm máy dự phòng" của một máy con; bật máy này thì máy cũ thôi vai.
    func setStandby(_ on: Bool, node: NodeID, name: String, environment: AppEnvironment) {
        var next = environment.settings.value.nodeHost.standby
        guard on != (next.node == node) else { return }
        next.node = on ? node : nil
        next.name = on ? name : nil
        next.address = nil
        environment.settings.value.nodeHost.standby = next
        logger.notice("Máy dự phòng: \(on ? "chọn một máy con" : "bỏ chọn", privacy: .public)")
    }

    func setAutoTakeover(_ seconds: Int?, environment: AppEnvironment) {
        environment.settings.value.nodeHost.standby.autoTakeover = seconds
    }

    /// "Lưu lệnh" ở hộp Lệnh thiết bị khi nhận quyền; máy dự phòng nhận ở lượt gửi cài đặt kế (2 giây).
    func setDeviceSteps(_ steps: [StandbyDeviceStep], environment: AppEnvironment) {
        guard steps != environment.settings.value.nodeHost.standby.deviceSteps else { return }
        environment.settings.value.nodeHost.standby.deviceSteps = steps
        logger.notice("Lệnh thiết bị khi nhận quyền: \(steps.count, privacy: .public) lệnh")
    }

    func deviceSummary(_ environment: AppEnvironment) -> String {
        let steps = environment.settings.value.nodeHost.standby.deviceSteps
        let devices = environment.settings.value.externalDevices
        return StandbyText.deviceCommandSummary(
            count: steps.count, devices: steps.compactMap { step in devices.first { $0.id == step.device }?.name })
    }

    // MARK: - Vòng đời (NodeBridge gọi)

    func attach(_ router: NodeRouter) {
        self.router = router
        notReadySince = nil
    }

    func detach() {
        router = nil
        clearRole()
    }

    /// Nhịp 1 giây trên luồng chính, sau khi `NodeBridge` đã đọc tình trạng máy con.
    func tick(_ environment: AppEnvironment, router: NodeRouter, statuses: [NodeID: NodeStatus], now: Date) async {
        guard self.router === router else { return }
        ticks &+= 1
        if let noticeUntil, now > noticeUntil {
            self.noticeUntil = nil
            handoverNotice = nil
        }
        await checkHigherTerm(environment, hub: router.hub, now: now)
        guard self.router === router else { return }
        guard let node = environment.settings.value.nodeHost.standby.node, let status = statuses[node] else {
            if active != nil {
                clearRole()
                await router.hub.setStandby(nil)
            }
            return
        }
        if active != node {
            guard await activate(node, environment: environment, hub: router.hub), self.router === router else {
                return
            }
        }
        let isLive = environment.settings.value.mainOutputAttached
        live.withLock { $0 = isLive }
        updateLibrary(environment, hub: router.hub)
        await updateSettings(environment, hub: router.hub)
        await updateRegistry(environment, router: router, node: node, now: now)
        guard self.router === router, active == node else { return }
        // Thân đã đặt xong mới đổi số: máy dự phòng thấy số mới là kéo được ngay.
        await router.hub.setStandbyNotice(
            StandbyNotice(
                library: libraryFeed.version, settings: settingsVersion, registry: registryVersion,
                autoTakeover: environment.settings.value.nodeHost.standby.autoTakeover))
        await updateFacts(environment, hub: router.hub, node: node, status: status, now: now)
        await updateControlRequest(router.hub, node: node, now: now)
    }

    private func activate(_ node: NodeID, environment: AppEnvironment, hub: NodeHub) async -> Bool {
        clearRole()
        guard await hub.setStandby(node) else { return false }
        // C11: máy chủ của máy con dựng lại trong lúc chờ thì không gắn nhịp tim vào bộ cũ.
        guard router?.hub === hub else { return false }
        active = node
        await stateFeed.activate(hub: hub, state: environment.show?.state)
        guard router?.hub === hub, active == node else { return false }
        startBeats(environment, hub: hub)
        logger.notice("Bắt đầu gửi bản sao cho máy dự phòng, nhiệm kỳ \(hub.term, privacy: .public)")
        return true
    }

    /// Dừng mọi việc của vai dự phòng; máy con đó vẫn chiếu như thường.
    private func clearRole() {
        beatTask?.cancel()
        beatTask = nil
        libraryFeed.stop()
        access.files = nil
        access.forgetAddress()
        libraryRoot = nil
        controlRequest = nil
        guard active != nil || facts != nil else { return }
        active = nil
        facts = nil
        beats = []
        lag.reset()
        wasConnected = false
        notReadySince = nil
        sentEntries = nil
        sentRegistry = nil
        let feed = stateFeed
        Task { await feed.deactivate() }
    }

    /// Nhịp tim ở nền: vẫn chạy khi luồng chính đứng, và nói đúng luồng chính, vòng vẽ của Đầu ra chính đã đứng bao lâu.
    private func startBeats(_ environment: AppEnvironment, hub: NodeHub) {
        let beacon = environment.diagnostics.mainThreadBeacon
        let stalls = environment.engine?.renderStalls
        let live = live
        beatTask = Task.detached(priority: .high) {
            while !Task.isCancelled {
                let stuck = min(stalls?.stuckSeconds(role: .program) ?? 0, 86_400)
                await hub.beat(
                    StandbyBeat(
                        term: hub.term, at: Date(), uiAge: beacon.busyMilliseconds, frameAge: Int(stuck * 1000),
                        live: live.withLock { $0 }))
                try? await Task.sleep(for: .seconds(StandbyBeat.interval))
            }
        }
    }

    // MARK: - Ba bản sao

    private func updateLibrary(_ environment: AppEnvironment, hub: NodeHub) {
        guard let root = environment.library?.root, root != libraryRoot else { return }
        libraryRoot = root
        let feed = libraryFeed
        access.files = StandbyLibraryFiles(root: root, onStale: { _ in feed.setNeedsScan() })
        feed.start(root: root, hub: hub)
    }

    /// Cài đặt không bí mật, so mỗi 2 giây; đổi thì gửi. Khoá API không bao giờ đi đường này (`StandbySettings`).
    private func updateSettings(_ environment: AppEnvironment, hub: NodeHub) async {
        guard sentEntries == nil || ticks % 2 == 0, let interpretation = environment.preflight.interpretation else {
            return
        }
        let bundle = SettingsTransferController(environment: environment, interpretation: interpretation)
            .standbyBundle()
        guard bundle.entries != sentEntries else { return }
        let body = await StandbyBackground.run(timeout: 5, fallback: nil as Data?) { StandbySettings.encode(bundle) }
        guard let body, active != nil else {
            if active != nil { logger.warning("Không mã hoá được gói cài đặt cho máy dự phòng") }
            return
        }
        sentEntries = bundle.entries
        await hub.setStandbySettings(body)
        settingsVersion = max(settingsVersion &+ 1, StandbySequence.start(now: Date()))
    }

    private func updateRegistry(_ environment: AppEnvironment, router: NodeRouter, node: NodeID, now: Date) async {
        if masterToken == nil, now >= tokenRetryAt {
            tokenRetryAt = now.addingTimeInterval(60)
            masterToken = await StandbyMasterToken.loadOrCreate()
        }
        let archive = await router.registry.archive
        let bundle = StandbyRegistry.bundle(
            archive, standby: node, master: Self.masterNode(environment), masterName: NodeBridge.computerName,
            masterToken: masterToken ?? "", assignment: Self.ownAssignment(environment), now: now)
        if let sentRegistry, StandbyRegistry.isSame(sentRegistry, bundle) { return }
        guard active == node else { return }
        sentRegistry = bundle
        await router.hub.setStandbyRegistry(Data(bundle.encoded().utf8))
        registryVersion = max(registryVersion &+ 1, StandbySequence.start(now: now))
    }

    /// Mã máy con của chính máy này, dùng khi nó vào Chế độ máy con (cùng mã với `NodeModeController`).
    private static func masterNode(_ environment: AppEnvironment) -> NodeID {
        if let saved = environment.settings.value.nodeMode.nodeID { return NodeID(saved) }
        let created = UUID()
        environment.settings.value.nodeMode.nodeID = created
        return NodeID(created)
    }

    /// Mã máy con của máy này nếu đã có (dò lúc mở chỉ đọc, không tạo mã mới).
    private static func savedMasterNode(_ environment: AppEnvironment) -> NodeID? {
        environment.settings.value.nodeMode.nodeID.map { NodeID($0) }
    }

    /// Màn đang cắm ở máy này giữ nguyên vai khi nó thành máy con của máy kia.
    private static func ownAssignment(_ environment: AppEnvironment) -> NodeAssignment {
        var displays: [String: OutputTarget] = [:]
        for target in [OutputTarget.program, .stage] {
            for assignment in environment.settings.value.outputAssignments where assignment.role == target.outputRole {
                displays[assignment.displayUUID] = target
            }
        }
        return NodeAssignment(displays: displays)
    }

    // MARK: - Tình trạng

    private func updateFacts(
        _ environment: AppEnvironment, hub: NodeHub, node: NodeID, status: NodeStatus, now: Date
    ) async {
        let ack = await hub.currentStandbyAck
        let mark = await hub.currentStandbyAckMark
        guard active == node else { return }
        for sent in stateFeed.takeSent() {
            lag.sent(seq: sent.seq, at: sent.at)
        }
        if status.connected, !wasConnected { lag.connected(at: now) }
        wasConnected = status.connected
        lag.acknowledged(mark)
        let saved = environment.settings.value.nodeHost.standby
        let name = environment.nodes.rows.first { $0.id == node }?.name ?? saved.name ?? NodeRegistry.defaultName
        let next = StandbyReplicaFacts(
            name: name, status: status, ack: ack, lag: lag, hasSentSettings: sentEntries != nil,
            masterVersion: NodeBridge.appVersion, lastRehearsal: saved.lastRehearsal, now: now)
        if next != facts { facts = next }
        beats = Array((beats + [status.connected]).suffix(Self.beatCount))
        if case .notReady = StandbyReadiness(next) {
            if notReadySince == nil { notReadySince = now }
        } else {
            notReadySince = nil
        }
        // Nhớ tên, địa chỉ cho lần mở sau (dò nhiệm kỳ khi chưa nối ai).
        let address = access.address ?? saved.address
        if saved.name != name || saved.address != address {
            environment.settings.value.nodeHost.standby.name = name
            environment.settings.value.nodeHost.standby.address = address
        }
    }

    /// Cảnh báo nhẹ cho `WarningCenter`, nối vào danh sách của `NodeBridge`.
    func problems(now: Date) -> [WarningCenter.NodeProblem] {
        var found: [WarningCenter.NodeProblem] = []
        if let postponed {
            found.append(.init(key: "node-standby-term", message: postponed))
        }
        if let handoverNotice {
            found.append(.init(key: "node-standby-handover", message: handoverNotice))
        }
        if showsBanner(now: now), let facts, let text = StandbyText.notReadyBanner(facts) {
            found.append(.init(key: "node-standby", message: text))
        }
        return found
    }

    /// Đang báo riêng máy này là máy dự phòng chưa sẵn sàng: bỏ dòng "mất liên lạc", "khác phiên bản" trùng ý của nó.
    func coversWarning(of node: NodeID, now: Date) -> Bool {
        node == active && showsBanner(now: now)
    }

    private func showsBanner(now: Date) -> Bool {
        notReadySince.map { now.timeIntervalSince($0) >= Self.grace } ?? false
    }

    /// Các điểm cho Kiểm tra trước buổi nhóm; rỗng khi chưa chọn máy nào.
    func preflightFindings(now: Date) -> [PreflightFinding] {
        facts.map { StandbyText.preflightFindings($0, now: now, timeZone: .current) } ?? []
    }

    /// Dòng "đã kiểm" khi máy dự phòng sẵn sàng.
    var preflightReady: StandbyText.Line? {
        guard let facts, StandbyReadiness(facts) == .ready else { return nil }
        return StandbyText.preflightReady(facts, timeZone: .current)
    }

    // MARK: - Chuyển quyền có chủ ý (mục 5.5)

    /// Nút "Chuyển sang máy dự phòng…", lệnh ⌘K, "Diễn tập…": soát, hỏi, rồi chuyển.
    func requestHandover(_ environment: AppEnvironment) {
        guard !isHandingOver, !isRelaunching else { return }
        // Đọc phím ngay lúc bấm.
        let optionHeld = NSEvent.modifierFlags.contains(.option)
        Task { @MainActor [weak self] in
            await self?.confirmHandover(environment, optionHeld: optionHeld)
        }
    }

    // MARK: - Máy dự phòng xin lấy lại quyền (mục 5.5)

    private func updateControlRequest(_ hub: NodeHub, node: NodeID, now: Date) async {
        let pending = await hub.pendingHandoverRequest(now: now)
        guard active == node else { return }
        let next = pending.map {
            ControlRequest(id: $0.id, name: $0.name, secondsLeft: $0.secondsLeft(now: now))
        }
        if let next, next.id != controlRequest?.id {
            logger.notice("Máy dự phòng xin lấy lại quyền điều khiển; chờ người trực")
        }
        if next != controlRequest { controlRequest = next }
    }

    /// "Giao quyền": hộp hỏi đã là lời xác nhận nên không hỏi thêm; mọi phép soát của việc chuyển quyền vẫn giữ.
    func giveControl(_ environment: AppEnvironment) {
        guard let request = controlRequest, !isHandingOver, !isRelaunching else { return }
        // Đọc phím ngay lúc bấm.
        let optionHeld = NSEvent.modifierFlags.contains(.option)
        Task { @MainActor [weak self] in
            await self?.confirmHandover(environment, optionHeld: optionHeld, answering: request.id)
        }
    }

    /// "Để sau": máy kia biết ở lượt hỏi thăm kế.
    func postponeControl() {
        guard let request = controlRequest, !isHandingOver, let hub = router?.hub else { return }
        controlRequest = nil
        logger.notice("Người trực chưa giao quyền điều khiển")
        Task { await hub.declineHandoverRequest(request.id) }
    }

    /// `answering`: yêu cầu đang được trả lời; `nil` là người trực tự bấm chuyển.
    private func confirmHandover(
        _ environment: AppEnvironment, optionHeld: Bool, answering request: UUID? = nil
    ) async {
        guard let facts, let router else {
            await Self.inform(StandbyText.handoverNoStandby.title, StandbyText.handoverNoStandby.detail)
            return
        }
        if environment.isShowLocked, !optionHeld {
            environment.lockFeedback.noteBlocked()
            await Self.inform(StandbyText.handoverRefused, StandbyText.handoverLocked + ".")
            return
        }
        if let blocked = StandbyText.handoverBlocked(StandbyReadiness(facts)) {
            await Self.inform(StandbyText.handoverRefused, blocked + ".")
            return
        }
        if let request {
            guard !isHandingOver, !isRelaunching else { return }
            await handOver(environment, router: router, name: facts.name)
            guard !isRelaunching else { return }
            // Giao không xong: đóng yêu cầu để máy kia báo và cho gửi lại.
            controlRequest = nil
            await router.hub.declineHandoverRequest(request)
            return
        }
        let line = StandbyText.confirmHandover(standbyName: facts.name)
        let alert = NSAlert()
        alert.messageText = line.title
        alert.informativeText =
            environment.recording.isActive ? line.detail + "\n\n" + StandbyText.handoverRecording : line.detail
        alert.addButton(withTitle: StandbyText.confirmHandoverButton)
        alert.addButton(withTitle: String(localized: "Huỷ"))
        // "Huỷ" là nút mặc định: lỡ bấm ⏎ không làm đổi máy điều khiển.
        alert.buttons.first?.keyEquivalent = ""
        alert.buttons.last?.keyEquivalent = "\r"
        guard await Self.present(alert) == .alertFirstButtonReturn, self.router === router, !isHandingOver else {
            return
        }
        await handOver(environment, router: router, name: facts.name)
    }

    private func handOver(_ environment: AppEnvironment, router: NodeRouter, name: String) async {
        isHandingOver = true
        defer { isHandingOver = false }
        let hub = router.hub
        let seen = await hub.higherTermSeen ?? 0
        let next = StandbyTerm.next(after: term.term, seen)
        // Cất mã nối trước: chuyển xong mà máy này không vào lại được thì phải ghép tay.
        let previous = await NodeCredentialStore.load(attempts: 1)
        guard await saveCredentials(environment, masterName: name) else {
            report(StandbyText.handoverNotSaved)
            return
        }
        await stateFeed.flush()
        let started = Date()
        let deadline = started.addingTimeInterval(StandbyHandover.window)
        guard await hub.handOver(StandbyHandover(term: next, deadline: deadline), now: started) else {
            await restoreCredentials(previous)
            report(StandbyText.handoverNotSent)
            return
        }
        logger.notice("Chuyển quyền điều khiển: đã gửi lời giao, nhiệm kỳ \(next, privacy: .public)")
        while true {
            let now = Date()
            let status = await hub.handoverStatus(now: now)
            switch status {
            case .waiting:
                handoverNotice = StandbyText.handover(status, standbyName: name, now: now)
                noticeUntil = nil
            case .accepted(let accepted):
                handoverNotice = StandbyText.handover(status, standbyName: name, now: now)
                logger.notice("Máy dự phòng đã nhận quyền, nhiệm kỳ \(accepted, privacy: .public)")
                environment.settings.value.nodeHost.standby.lastRehearsal = now
                await becomeStandby(
                    environment, term: accepted, name: name,
                    address: environment.settings.value.nodeHost.standby.address)
                return
            case .expired, .none:
                await hub.cancelHandOver()
                await restoreCredentials(previous)
                report(StandbyText.handover(.expired, standbyName: name, now: now) ?? StandbyText.handoverNotSent)
                logger.warning("Máy dự phòng không nhận quyền trong hạn; đã huỷ")
                return
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    private func report(_ text: String) {
        handoverNotice = text
        noticeUntil = Date().addingTimeInterval(30)
    }

    // MARK: - Vào vai máy dự phòng của máy kia (mục 5.4, 5.5)

    /// Ghi dấu ``StandbyReturnMarker`` rồi mở lại ứng dụng. Mã nối phải đã cất (``saveCredentials(_:masterName:)``).
    ///
    /// Lần mở sau, ``NodeModeController`` đọc dấu, coi `term` là nhiệm kỳ cao nhất từng thấy (không theo nhầm máy cũ), nối
    /// được thì bỏ dấu. Máy kia đã chọn sẵn máy này làm máy dự phòng (``StandbyTakeover``). Thư viện đang có dùng luôn làm
    /// bản sao: chỉ chép ngược phần đổi, tệp bị thay nằm thùng rác 30 ngày.
    ///
    /// `wantsControl`: chép đủ bản sao xong thì máy này tự xin giao quyền (``StandbyReplica``).
    private func becomeStandby(
        _ environment: AppEnvironment, term: Int, name: String?, address: String?, wantsControl: Bool = false
    ) async {
        let host = environment.settings.value.nodeHost
        guard let masterID = host.masterID else { return }
        let marker = StandbyReturnMarker(
            term: term, masterID: masterID, masterName: name, address: address, at: Date(),
            wantsControl: wantsControl ? true : nil)
        if await StandbyFiles.saveReturn(marker) == false {
            logger.warning("Không ghi được dấu mở lại làm máy dự phòng")
        }
        var mode = environment.settings.value.nodeMode
        mode.lastMasterName = name
        mode.lastAssignment = Self.ownAssignment(environment).displays
        mode.standbyFolder = environment.settings.value.libraryURL.path
        // Chỉ dùng địa chỉ đọc được; không thì Chế độ máy con tự tìm bằng Bonjour.
        if let address, case .valid = NodeManualAddress.check(address) {
            mode.masterAddress = address
        } else {
            mode.masterAddress = ""
        }
        environment.settings.value.nodeMode = mode
        environment.settings.value.appMode = .node
        environment.settings.value.appModeChosen = true
        isRelaunching = true
        // Màn chắn giữ hình thì chính nó mở lại; lời hẹn chậm hơn chỉ để phòng nó không mở được.
        AppRelaunch.relaunch(delay: environment.curtain.isHolding ? 3 : 0)
    }

    private func saveCredentials(_ environment: AppEnvironment, masterName: String?) async -> Bool {
        if masterToken == nil { masterToken = await StandbyMasterToken.load() }
        guard let masterToken, let masterID = environment.settings.value.nodeHost.masterID else { return false }
        return await NodeCredentialStore.save(
            NodeCredentialStore.Credentials(token: masterToken, masterID: masterID, masterName: masterName))
    }

    private func restoreCredentials(_ previous: NodeCredentialStore.Credentials?) async {
        if let previous {
            await NodeCredentialStore.save(previous)
        } else {
            await NodeCredentialStore.clear()
        }
    }

    // MARK: - Máy khác đang cầm quyền (mục 5.4 điều 3, 4)

    /// Lúc mở ứng dụng, trước khi mở thư viện và phát cảnh. `false`: máy sắp mở lại làm máy dự phòng, đừng chạy tiếp.
    /// Chưa từng có máy dự phòng thì chỉ đọc một tệp nhỏ.
    /// `takenOver`: máy này vừa nhận điều khiển theo lệnh của người trực; không dò, không hỏi, và không chạy dưới nhiệm kỳ
    /// đó dù tệp nhiệm kỳ hỏng.
    func prepareToStart(_ environment: AppEnvironment, takenOver: StandbyTermRecord? = nil) async -> Bool {
        let loaded = await StandbyFiles.loadTerm()
        term = loaded.record
        if let takenOver {
            term.raise(to: takenOver.term, since: takenOver.since)
            return true
        }
        if loaded.recovered { logger.warning("Tệp nhiệm kỳ hỏng hay đọc quá hạn; coi như chưa chắc đang cầm quyền") }
        let host = environment.settings.value.nodeHost
        guard host.enabled, host.standby.node != nil || loaded.recovered || term.term > 0, let masterID = host.masterID
        else { return true }
        masterToken = await StandbyMasterToken.load()
        let hits = await StandbyProbe.run(
            masterID: masterID, address: host.standby.address, token: masterToken,
            nodeID: Self.savedMasterNode(environment))
        guard case .ask(let found) = MasterStartup.decide(own: loaded, found: hits.map(\.found)) else { return true }
        logger.notice("Lúc mở thấy máy khác đang cầm quyền, nhiệm kỳ \(found.term, privacy: .public)")
        let same = hits.filter { $0.term == found.term }
        let hit = same.first { $0.since != nil } ?? same.first
        let name = host.standby.name ?? hit?.name ?? StandbyText.badge
        let choice = await ask(
            name: name, since: hit?.since, isPresenting: false, isReachable: same.contains { $0.isReachable })
        guard choice == .follow || choice == .reclaim else {
            await raiseTerm(above: found.term)
            return true
        }
        if await saveCredentials(environment, masterName: name) == false {
            logger.warning("Không cất được mã nối; máy này sẽ phải ghép lại bằng mã 6 số")
        }
        await becomeStandby(
            environment, term: found.term, name: name, address: hit.map { "\($0.host):\($0.port)" },
            wantsControl: choice == .reclaim)
        return false
    }

    /// Đang chạy mà máy con cho biết đã theo máy có nhiệm kỳ cao hơn: hỏi, không tự đổi gì.
    private func checkHigherTerm(_ environment: AppEnvironment, hub: NodeHub, now: Date) async {
        guard returnRequest == nil, answer == nil, !isHandingOver, !isRelaunching, now >= askAgainAt,
            let seen = await hub.higherTermSeen
        else { return }
        askAgainAt = now.addingTimeInterval(Self.postponeTime)
        logger.notice("Máy con đang theo nhiệm kỳ cao hơn: \(seen, privacy: .public)")
        // Hỏi ở một tác vụ riêng: nhịp 1 giây của máy chủ không chờ người trực.
        Task { @MainActor [weak self] in
            await self?.resolveHigherTerm(seen, environment: environment)
        }
    }

    private func resolveHigherTerm(_ seen: Int, environment: AppEnvironment) async {
        let standby = environment.settings.value.nodeHost.standby
        let name = standby.name ?? StandbyText.badge
        // Dò lại máy kia: còn nối được thì lấy lại quyền êm, không giành.
        var hits: [StandbyProbe.Hit] = []
        if let masterID = environment.settings.value.nodeHost.masterID {
            if masterToken == nil { masterToken = await StandbyMasterToken.load() }
            hits = await StandbyProbe.run(
                masterID: masterID, address: standby.address, token: masterToken,
                nodeID: Self.savedMasterNode(environment)
            )
            .filter { $0.term >= seen }
            guard !isHandingOver, !isRelaunching else { return }
        }
        let hit = hits.first { $0.isReachable } ?? hits.first
        let term = max(seen, hit?.term ?? 0)
        let address = hit.map { "\($0.host):\($0.port)" } ?? standby.address
        let choice = await ask(
            name: name, since: hit?.since, isPresenting: true, isReachable: hit?.isReachable ?? false)
        switch choice {
        case .later:
            postponed =
                StandbyText.returnPrompt(standbyName: name, since: nil, isPresenting: true, timeZone: .current)
                .title
        case .seize:
            postponed = nil
            askAgainAt = .distantPast
            await raiseTerm(above: term)
            await environment.nodes.restart(environment)
        case .follow, .reclaim:
            postponed = nil
            _ = await saveCredentials(environment, masterName: name)
            await becomeStandby(
                environment, term: term, name: name, address: address, wantsControl: choice == .reclaim)
        }
    }

    private func ask(name: String, since: Date?, isPresenting: Bool, isReachable: Bool) async -> ReturnChoice {
        guard answer == nil else { return .later }
        return await withCheckedContinuation { continuation in
            answer = continuation
            returnRequest = ReturnRequest(
                text: StandbyText.returnPrompt(
                    standbyName: name, since: since, isPresenting: isPresenting, isReachable: isReachable,
                    timeZone: .current),
                isPresenting: isPresenting)
        }
    }

    /// Nút ở hộp hỏi.
    func choose(_ choice: ReturnChoice) {
        returnRequest = nil
        let waiting = answer
        answer = nil
        waiting?.resume(returning: choice)
    }

    /// Cầm lại quyền: nhiệm kỳ mới ghi xuống đĩa trước rồi mới dùng.
    private func raiseTerm(above seen: Int) async {
        let next = StandbyTerm.next(after: term.term, seen)
        term.raise(to: next, since: Date())
        let saved = await StandbyFiles.saveTerm(term)
        logger.notice(
            "Giành quyền điều khiển, nhiệm kỳ \(next, privacy: .public), ghi đĩa \(saved ? "xong" : "lỗi", privacy: .public)"
        )
    }

    // MARK: - Hộp thoại

    /// Hướng dẫn "Cách cập nhật".
    func showUpdateHelp() {
        Task { @MainActor in
            await Self.inform(StandbyText.updateHelp.title, StandbyText.updateHelp.detail)
        }
    }

    private static func inform(_ title: String, _ text: String) async {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "Xong")
        _ = await present(alert)
    }

    /// Gắn vào cửa sổ để không chặn luồng chính; chờ một nhịp cho Bảng lệnh hay bảng nhỏ đóng xong.
    private static func present(_ alert: NSAlert) async -> NSApplication.ModalResponse {
        try? await Task.sleep(for: .milliseconds(150))
        let windows = [NSApp.keyWindow, NSApp.mainWindow].compactMap { $0 } + NSApp.orderedWindows
        guard
            let window = windows.first(where: { $0.isVisible && $0.canBecomeMain && $0.attachedSheet == nil })
        else {
            // C15: không có cửa sổ để gắn thì không mở hộp chặn cả app (`runModal`); coi như Huỷ, an toàn hơn.
            Logger(.node, "StandbyHost").notice("Không có cửa sổ để hỏi chuyển quyền, coi như Huỷ")
            return .abort
        }
        return await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
    }
}
