import CoreModel
import Foundation
import Lighting
import LightingIO
import Observation
import os

/// Nối mảng Đèn với ứng dụng (TL.5 mục 3.2, 4.4): công tắc "Dùng điều khiển đèn" ở Cài đặt › Đèn dựng hoặc huỷ
/// ``LightingSession``. Tắt là không có phiên: không luồng gửi, không mở dây, không đọc ghi tệp `lighting/` hay sổ đèn.
///
/// Quy tắc an toàn: bật không làm đèn đổi; tắt, đổi dây, đổi thư viện, thoát không bao giờ gửi khung 0 (đèn giữ khung
/// cuối). Lỗi của mảng Đèn chỉ đổi trạng thái của nó và một cảnh báo; hình, tiếng, phím không đổi.
@MainActor @Observable final class LightingModule {
    /// Dựng phiên (test thay bằng phiên dùng đường gửi giả).
    typealias SessionFactory =
        @MainActor (_ libraryRoot: URL, _ journalDirectory: URL, LightingSettings) -> LightingSession

    /// Nhịp gọi `session.tick()`.
    nonisolated static let tickInterval = 0.25
    /// Dựng phiên quá ngần này thì báo "Chưa mở được mảng Đèn" (vẫn chờ tiếp ở nền).
    nonisolated static let startTimeout = 5.0
    /// Lời báo khi dựng phiên quá hạn.
    nonisolated static let startProblemText = String(
        localized: "Chưa mở được mảng Đèn. Hệ thống vẫn đang thử; bấm Thử lại nếu cần.")

    /// Phiên đang chạy; `nil` khi công tắc tắt, chưa mở thư viện, hoặc đang dừng.
    private(set) var session: LightingSession?
    /// Dựng phiên quá hạn (độ bền mục 0): ô Đèn và Cài đặt hiện lời này kèm nút thử lại.
    private(set) var startProblem: String?
    /// Lần sửa Giàn đèn gần nhất không làm được (ví dụ đường DMX hết chỗ): Cài đặt › Đèn hiện dưới bảng.
    private(set) var rigEditProblem: String?
    /// Bảng Thử kênh đang mở (TL.5 PR 3); `nil` là đóng, đèn theo cảnh đang chạy.
    private(set) var channelTest: ChannelTest?
    /// Tên Cảnh đèn nền trước lần bấm cảnh gần nhất (ô Đèn: "Giảng luận → Thờ phượng" khi đang chuyển).
    private(set) var previousBaseName: String?

    @ObservationIgnored private weak var store: SettingsStore?
    @ObservationIgnored private weak var warnings: WarningCenter?
    /// Sổ sự kiện: dây USB-DMX rớt, cắm lại (TR.9 PR 6).
    @ObservationIgnored private weak var appDiagnostics: AppDiagnostics?
    @ObservationIgnored private let journalDirectory: URL
    @ObservationIgnored private let makeSession: SessionFactory
    @ObservationIgnored private var libraryRoot: URL?
    /// Đã qua bước mở ứng dụng (`startIfEnabled`): trước đó mở thư viện không dựng phiên.
    @ObservationIgnored private var activated = false
    @ObservationIgnored private var isShutDown = false
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    /// Lần dừng đang dở: phiên mới chờ xong mới dựng, để hai phiên không tranh một dây.
    @ObservationIgnored private var pendingStop: Task<Void, Never>?
    @ObservationIgnored private var lastLink: LightingLinkStatus?
    @ObservationIgnored private let logger = Logger(.light, "LightingModule")

    init(journalDirectory: URL = AppEnvironment.journalDirectory(), makeSession: SessionFactory? = nil) {
        self.journalDirectory = journalDirectory
        self.makeSession =
            makeSession ?? { root, journal, settings in
                LightingSession(libraryRoot: root, journalDirectory: journal, settings: settings)
            }
    }

    /// Công tắc "Dùng điều khiển đèn".
    var isEnabled: Bool { store?.value.lighting.isEnabled ?? false }

    /// Thiết lập đang lưu (mặc định khi chưa nối cài đặt).
    var settings: LightingSettings { store?.value.lighting ?? LightingSettings() }

    // MARK: - Vòng đời

    /// Lúc mở ứng dụng, sau khi mở thư viện: dựng phiên nếu công tắc đang bật. Sổ dưới 12 giờ thì đèn tự về đúng cảnh
    /// (TL.3 mục 7.3), trừ khi lần trước bạn tự tắt công tắc lúc đang có cảnh.
    func startIfEnabled(_ environment: AppEnvironment) {
        connect(environment)
        activated = true
        guard isEnabled, !isShutDown else { return }
        startSession(recovery: settings.handedOff ? .offerOnly : .automatic)
    }

    /// Công tắc ở Cài đặt › Đèn: lưu rồi dựng hoặc huỷ phiên ngay.
    func setEnabled(_ enabled: Bool, environment: AppEnvironment) {
        connect(environment)
        activated = true
        guard enabled != isEnabled else { return }
        store?.value.lighting.isEnabled = enabled
        if enabled {
            logger.info("Bật mảng Đèn")
            // Bật lại bằng tay không giật đèn về cảnh cũ: chỉ mời chạy lại.
            startSession(recovery: .offerOnly)
        } else {
            logger.info("Tắt mảng Đèn: đèn giữ khung cuối")
            if let session, session.controller.state.hasRunningScene {
                store?.value.lighting.handedOff = true
            }
            stopSession(.hold)
        }
    }

    /// Thiết lập vừa đổi từ ngoài (nhập `.tccfg`): khớp phiên với công tắc, đổi dây, cách thoát.
    func settingsDidChange() {
        guard activated, !isShutDown else { return }
        if isEnabled, session == nil {
            startSession(recovery: .offerOnly)
        } else if !isEnabled, session != nil {
            stopSession(.hold)
        } else {
            session?.apply(settings)
        }
    }

    /// Mở, đóng thư viện (`nil` là đóng). Đang có phiên thì dừng giữ khung rồi dựng phiên mới với thư viện mới, chỉ mời
    /// chạy lại (TL.5 mục 3.2).
    func libraryDidChange(root: URL?) async {
        libraryRoot = root
        guard activated, !isShutDown else { return }
        if session != nil {
            stopSession(.hold)
        }
        await pendingStop?.value
        if root != nil, isEnabled {
            startSession(recovery: .offerOnly)
        }
    }

    /// Thử dựng lại phiên sau khi dựng quá hạn.
    func retry() {
        guard activated, !isShutDown, isEnabled else { return }
        logger.notice("Thử dựng lại mảng Đèn")
        if session != nil { stopSession(.hold) }
        startSession(recovery: .offerOnly)
    }

    /// Thoát ứng dụng: chạy theo "Khi thoát" (giữ nguyên hoặc chạy cảnh nghỉ tối đa 10 giây), ghi sổ, dừng giữ khung.
    func shutdown() async {
        guard !isShutDown else { return }
        isShutDown = true
        if session != nil {
            stopSession(settings.exitMode.controllerMode)
        }
        await pendingStop?.value
    }

    // MARK: - Dây, cách thoát (Cài đặt › Đèn)

    /// "Dùng dây này" cho một cổng chưa chắc là dây USB-DMX: nhớ tên dây, chế độ tự nhận dùng được nó.
    func confirmCable(_ name: String) {
        store?.value.lighting.confirm(cable: name)
        logger.info("Xác nhận dây \(name, privacy: .public)")
        session?.apply(settings)
    }

    /// Chọn cố định một dây (khi thấy nhiều dây), hoặc `nil` để về tự nhận.
    func chooseCable(_ name: String?) {
        store?.value.lighting.cable = name.map { .fixed($0) } ?? .automatic
        if let name { store?.value.lighting.confirm(cable: name) }
        session?.apply(settings)
    }

    /// "Khi thoát": giữ nguyên đèn, hoặc chạy một cảnh.
    func setExitMode(_ mode: LightingSettings.ExitMode) {
        store?.value.lighting.exitMode = mode
        session?.apply(settings)
    }

    // MARK: - Ô Đèn ở Trực tiếp (TL.5 PR 4)

    /// Bấm một cảnh: cảnh nền thì mờ chéo; cảnh chồng đang chạy thì nhả, chưa chạy thì bật. Lời báo (đủ 8 cảnh chồng,
    /// cảnh không còn) vào trung tâm cảnh báo của ô.
    func pressScene(_ id: UUID) {
        guard let session, session.phase == .running, let scene = session.controller.scenes[id] else { return }
        let state = session.controller.state
        let notes: [LightingNote]
        if scene.stacking == .overlay, state.overlays.contains(where: { $0.sceneID == id && $0.releasingSince == nil })
        {
            notes = session.controller.send(.releaseScene(id, fade: nil))
        } else {
            if scene.stacking == .base, state.base?.sceneID != id { previousBaseName = state.base?.name }
            notes = session.controller.send(.runScene(id, fade: nil))
        }
        liveNote = notes.first.map(\.message)
        logger.info("Bấm Cảnh đèn \(scene.name, privacy: .public)")
    }

    /// Danh mục Cảnh đèn cho trình chiếu (TL.8): công tắc tắt hoặc chưa có phiên chạy là
    /// ``LightSceneDirectory/unavailable``.
    var sceneDirectory: LightSceneDirectory {
        guard isEnabled, let session, session.phase == .running else { return .unavailable }
        var scenes: [UUID: LightSceneRef] = [:]
        for scene in session.controller.scenes.values {
            scenes[scene.id] = LightSceneRef(id: scene.id, name: scene.name, isOverlay: scene.stacking == .overlay)
        }
        return .available(scenes)
    }

    /// "Nhả mọi Cảnh đèn chồng" (Bảng lệnh, TL.8 PR 3).
    func releaseAllOverlays() {
        guard isEnabled, let session, session.phase == .running else { return }
        liveNote = session.controller.send(.releaseAllOverlays(fade: nil)).first.map(\.message)
        logger.info("Nhả mọi Cảnh đèn chồng")
    }

    /// Cảnh đèn theo thứ tự ô Đèn cho trình đơn, dòng "Cảnh đèn", Bảng lệnh, nhóm phím (TL.8 PR 3). Rỗng khi công tắc
    /// tắt hoặc chưa có phiên chạy.
    var menuScenes: [SceneSummary] {
        guard isEnabled, let session, session.phase == .running else { return [] }
        return session.controller.state.scenes
    }

    /// Cảnh nền đang sáng do một mục đặt (TL.8 mục 7.7): cảnh nền hiện tại trùng cảnh nền mục đang chiếu đã đặt.
    func baseSetByItem(_ restore: ItemRestore?) -> UUID? {
        guard let baseSet = restore?.light?.baseSet, let session, session.phase == .running,
            session.controller.state.base?.sceneID == baseSet
        else { return nil }
        return baseSet
    }

    /// Phím "Cảnh đèn N" (TL.8 mục 6.2): bấm cảnh thứ `index` theo thứ tự ở ô Đèn. Công tắc tắt, chưa có phiên hay
    /// không có cảnh ở vị trí đó thì không làm gì (`false`).
    func pressScene(at index: Int) -> Bool {
        guard isEnabled, let session, session.phase == .running else { return false }
        let scenes = session.controller.state.scenes
        guard scenes.indices.contains(index) else { return false }
        pressScene(scenes[index].id)
        return true
    }

    /// Lời báo của lệnh gần nhất ở ô Đèn (`nil` là không có).
    private(set) var liveNote: String?

    /// Mức cần tổng hiện tại (cần gạt MIDI, TL.13); `nil` khi công tắc tắt hay chưa có phiên chạy.
    var grandMasterLevel: Double? {
        guard isEnabled, let session, session.phase == .running else { return nil }
        return session.controller.state.grandMaster
    }

    /// Cảnh đèn theo thứ tự ô Đèn và các cảnh đang sáng (cảnh nền, cảnh chồng chưa nhả) cho đèn nút bàn MIDI (TL.13).
    /// `nil` khi công tắc tắt hay chưa có phiên chạy.
    var padSnapshot: (order: [UUID], lit: Set<UUID>)? {
        guard isEnabled, let session, session.phase == .running else { return nil }
        let state = session.controller.state
        var lit = Set(state.overlays.filter { $0.releasingSince == nil && !$0.sceneDeleted }.map(\.sceneID))
        if let base = state.base, base.releasingSince == nil { lit.insert(base.sceneID) }
        return (state.scenes.map(\.id), lit)
    }

    /// Cần tổng 0...1.
    func setGrandMaster(_ value: Double) {
        guard let session, session.phase == .running else { return }
        session.controller.send(.setGrandMaster(min(max(value, 0), 1)))
    }

    /// Tắt đèn (giữ nút 0,5 giây hoặc ⇧ bấm), "Bật lại đèn" (bấm một lần). Đèn có "Giữ khi tắt" không đổi.
    func setBlackout(_ on: Bool) {
        guard let session, session.phase == .running else { return }
        session.controller.send(.setBlackout(on, fade: nil))
        logger.notice("\(on ? "Tắt đèn sân khấu" : "Bật lại đèn", privacy: .public)")
    }

    /// "Chạy lại" cảnh đèn lần trước.
    func restoreLastSession() {
        guard let session, session.phase == .running else { return }
        liveNote = session.controller.send(.restoreLastSession).first.map(\.message)
    }

    /// "Thôi xem thử": nhả Xem thử trên đèn (kể cả bảng Thử kênh).
    func stopPreview() {
        if channelTest != nil {
            closeChannelTest()
        } else if let session, session.phase == .running {
            session.controller.send(.preview(nil))
        }
    }

    func dismissLiveNote() { liveNote = nil }

    // MARK: - Cửa sổ Cảnh đèn (TL.5 PR 5)

    /// "Xem thử trên đèn" của trình soạn: đèn thật theo cảnh đang soạn; `nil` nhả, đèn về cảnh đang chạy trong 0,3 giây.
    /// Bảng Thử kênh đang mở thì đóng trước (một nguồn xem thử tại một lúc).
    func previewScene(_ scene: LightScene?) {
        guard let session, session.phase == .running else { return }
        if scene != nil, channelTest != nil { channelTest = nil }
        session.controller.send(.preview(scene))
    }

    /// "Lưu": ghi cảnh (cảnh đang chạy thì đèn đổi theo, mờ 0,5 giây). Trả lời báo khi không lưu được.
    @discardableResult func saveScene(_ scene: LightScene) -> String? {
        guard let session, session.phase == .running else {
            return String(localized: "Mảng Đèn chưa chạy, chưa lưu được.")
        }
        let note = session.controller.send(.saveScene(scene)).first.map(\.message)
        if note == nil { logger.info("Lưu Cảnh đèn \(scene.name, privacy: .public)") }
        return note
    }

    /// Xoá cảnh: tệp chuyển vào thùng rác của thư viện (`lighting/scenes/.trash/`), khôi phục được.
    func deleteScene(_ id: UUID) {
        guard let session, session.phase == .running else { return }
        session.controller.send(.deleteScene(id))
        logger.info("Xoá Cảnh đèn \(id.uuidString, privacy: .public)")
    }

    /// Kéo đổi thứ tự trong danh sách: thứ tự mới của mọi cảnh.
    func reorderScenes(_ order: [UUID]) {
        guard let session, session.phase == .running else { return }
        session.controller.send(.reorderScenes(order))
    }

    /// "Chạy cảnh này" (bản đã lưu). Cảnh chồng đang chạy thì giữ nguyên.
    func runScene(_ id: UUID) {
        guard let session, session.phase == .running, let scene = session.controller.scenes[id] else { return }
        let state = session.controller.state
        if scene.stacking == .base, state.base?.sceneID != id { previousBaseName = state.base?.name }
        liveNote = session.controller.send(.runScene(id, fade: nil)).first.map(\.message)
    }

    // MARK: - Giàn đèn, Nhóm đèn (Cài đặt › Đèn, TL.5 PR 3)

    /// Sửa giàn bằng một phép của ``RigEditing``; lỗi thì giàn giữ nguyên và hiện lời báo. Bảng thử đang mở thì đi
    /// theo giàn mới.
    func editRig(_ change: (LightRig) throws -> LightRig) {
        guard let session, session.phase == .running else { return }
        do {
            let rig = try change(session.controller.rig)
            rigEditProblem = nil
            session.editRig(rig)
            refreshChannelTest()
        } catch {
            rigEditProblem =
                (error as? LocalizedError)?.errorDescription ?? String(localized: "Không sửa được Giàn đèn.")
        }
    }

    /// Lời báo của một ô gõ sai (ví dụ địa chỉ không đọc được); giàn không đổi.
    func reportRigProblem(_ text: String) { rigEditProblem = text }

    /// "Gom nhóm tự động".
    func autoGroup() {
        rigEditProblem = nil
        session?.autoGroup()
    }

    /// Hoàn tác lần sửa giàn gần nhất (kể cả gom nhóm).
    func undoRigEdit() {
        rigEditProblem = nil
        session?.undoRigEdit()
        refreshChannelTest()
    }

    /// Đóng lời báo gom nhóm.
    func dismissRigMessage() { session?.dismissBootstrapMessage() }

    // MARK: - Thử kênh

    /// Mở bảng thử ở đèn `start` (không có thì đèn số nhỏ nhất). Mức đầu đi ra đèn ngay qua Xem thử trên đèn.
    func openChannelTest(start: UUID? = nil) {
        guard let session, session.phase == .running,
            let test = ChannelTest(rig: session.controller.rig, profiles: session.controller.profiles, start: start)
        else { return }
        channelTest = test
        logger.info("Mở Thử kênh")
        sendChannelTest()
    }

    func setChannelTest(_ part: ChannelTest.Part, _ value: Int) {
        guard channelTest != nil else { return }
        channelTest?.set(part, value)
        sendChannelTest()
    }

    /// "Đèn kế" (`forward`) hoặc "Đèn trước".
    func stepChannelTest(forward: Bool) {
        guard let session, var test = channelTest else { return }
        if forward {
            test.next(rig: session.controller.rig, profiles: session.controller.profiles)
        } else {
            test.previous(rig: session.controller.rig, profiles: session.controller.profiles)
        }
        channelTest = test
        sendChannelTest()
    }

    /// "Đóng bảng thử", rời tab, đóng Cài đặt: nhả Xem thử, đèn về cảnh đang chạy.
    func closeChannelTest() {
        guard channelTest != nil else { return }
        channelTest = nil
        logger.info("Đóng Thử kênh")
        if let session, session.phase == .running { session.controller.send(.preview(nil)) }
    }

    private func sendChannelTest() {
        guard let session, session.phase == .running, let test = channelTest else { return }
        session.controller.send(.preview(test.scene))
    }

    /// Giàn đổi khi bảng thử mở: giữ đèn đang thử nếu còn, không còn đèn nào có địa chỉ thì đóng bảng.
    private func refreshChannelTest() {
        guard let session, let current = channelTest else { return }
        guard
            let test = ChannelTest(
                rig: session.controller.rig, profiles: session.controller.profiles, start: current.fixtureID)
        else {
            closeChannelTest()
            return
        }
        channelTest = test
        sendChannelTest()
    }

    // MARK: - Chẩn đoán (để sẵn cho TL.8)

    /// Trạng thái gọn cho Kiểm tra trước buổi nhóm.
    struct Diagnostics: Equatable {
        var enabled: Bool
        var link: LightingLinkStatus?
        var rigIssueCount: Int
        var sessionIssueCount: Int
        var isBlackout = false
        var grandMaster = 1.0
        var isPreviewing = false

        /// Số liệu cho Kiểm tra trước buổi nhóm (TL.8 mục 5.5); `nil` khi công tắc tắt.
        var preflightFacts: PreflightMachineFacts.LightingFacts? {
            guard enabled else { return nil }
            let connected: Bool
            switch link {
            case .ready, .sending: connected = true
            default: connected = false
            }
            return PreflightMachineFacts.LightingFacts(
                cableConnected: connected, rigIssueCount: rigIssueCount, isBlackout: isBlackout,
                grandMaster: grandMaster, isPreviewing: isPreviewing)
        }
    }

    var diagnostics: Diagnostics {
        let state = session?.controller.state
        return Diagnostics(
            enabled: isEnabled, link: session?.link, rigIssueCount: state?.rigIssues.count ?? 0,
            sessionIssueCount: session?.sessionIssues.count ?? 0, isBlackout: state?.isBlackout ?? false,
            grandMaster: state?.grandMaster ?? 1, isPreviewing: state?.isPreviewing ?? false)
    }

    // MARK: - Riêng

    private func connect(_ environment: AppEnvironment) {
        if store == nil { store = environment.settings }
        if warnings == nil { warnings = environment.warnings }
        if appDiagnostics == nil { appDiagnostics = environment.diagnostics }
    }

    private func startSession(recovery: LightingRecovery.Policy) {
        guard session == nil, let root = libraryRoot, let store else { return }
        let previousStop = pendingStop
        let session = makeSession(root, journalDirectory, store.value.lighting)
        self.session = session
        startProblem = nil
        lastLink = nil
        logger.info("Dựng phiên đèn (\(recovery == .automatic ? "tự khôi phục" : "chỉ mời", privacy: .public))")
        Task { [weak self] in
            await previousStop?.value
            let watchdog = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(Self.startTimeout * 1e9))
                guard !Task.isCancelled, let self, self.session === session, session.phase == .loading else { return }
                self.logger.error("Dựng phiên đèn quá \(Self.startTimeout, privacy: .public) giây")
                self.startProblem = Self.startProblemText
            }
            await session.start(recovery: recovery)
            watchdog.cancel()
            guard let self, self.session === session, session.phase == .running else { return }
            self.startProblem = nil
            if self.store?.value.lighting.handedOff == true { self.store?.value.lighting.handedOff = false }
            self.logger.info("Mảng Đèn đang chạy")
            self.startTicking()
        }
    }

    private func stopSession(_ mode: LightingExitMode) {
        guard let session else { return }
        self.session = nil
        startProblem = nil
        rigEditProblem = nil
        liveNote = nil
        previousBaseName = nil
        // Phiên tự nhả Xem thử khi dừng.
        channelTest = nil
        tickTask?.cancel()
        tickTask = nil
        warnings?.lightingProblem = nil
        let previousStop = pendingStop
        let logger = logger
        pendingStop = Task {
            await previousStop?.value
            await session.stop(mode)
            logger.info("Đã dừng phiên đèn, đèn giữ khung cuối")
        }
    }

    private func startTicking() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(nanoseconds: UInt64(Self.tickInterval * 1e9))
            }
        }
    }

    /// Một nhịp: dọn cảnh, chọn dây, cảnh báo. Dưới 1 ms, không đụng đĩa.
    private func tick() {
        guard let session else { return }
        session.tick()
        let link = session.link
        guard link != lastLink else { return }
        log(link, previous: lastLink)
        reportCable(link, previous: lastLink)
        lastLink = link
        let problem = link.isProblem ? link.message : nil
        if warnings?.lightingProblem != problem { warnings?.lightingProblem = problem }
    }

    /// Đang gửi mà rớt dây là vắng; gửi tiếp hay sẵn sàng sau khi rớt là có lại. Tắt Đèn thì thôi theo dõi.
    private func reportCable(_ link: LightingLinkStatus, previous: LightingLinkStatus?) {
        switch link {
        case .dropped:
            appDiagnostics?.linkLost(.dmxCable, device: "dmx")
        case .sending, .ready:
            appDiagnostics?.linkBack(.dmxCable, device: "dmx")
        case .busy, .noCable, .unconfirmed, .choose:
            break
        }
    }

    private func log(_ link: LightingLinkStatus, previous: LightingLinkStatus?) {
        switch link {
        case .ready(let name):
            logger.info("Nhận dây \(name, privacy: .public)")
        case .sending(let name):
            if case .dropped = previous {
                logger.notice("Dây \(name, privacy: .public) cắm lại, gửi tiếp")
            } else {
                logger.info("Bắt đầu gửi qua dây \(name, privacy: .public)")
            }
        case .dropped(let name, _):
            logger.error("Rớt dây \(name, privacy: .public): đèn giữ cảnh cuối")
        case .busy(let name):
            logger.error("Dây \(name, privacy: .public) đang bị phần mềm khác giữ")
        case .unconfirmed(let names):
            logger.info("Thấy cổng chưa chắc là dây USB-DMX: \(names.joined(separator: ", "), privacy: .public)")
        case .choose(let names):
            logger.info("Thấy nhiều dây USB-DMX: \(names.joined(separator: ", "), privacy: .public)")
        case .noCable:
            logger.info("Chưa thấy dây USB-DMX")
        }
    }
}

extension LightingState {
    /// Có Cảnh đèn đang chạy (nền hoặc chồng): tắt công tắc lúc này là trao đèn cho bàn cũ.
    var hasRunningScene: Bool { base != nil || !overlays.isEmpty }
}
