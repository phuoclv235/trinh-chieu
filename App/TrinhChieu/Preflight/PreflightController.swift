import CoreGraphics
import CoreModel
import CoreText
import Foundation
import IOKit.ps
import LibraryStore
import Network
import Observation
import RenderEngine

/// Kiểm tra trước buổi nhóm trên máy Mac (TD.8 PR 2, mẫu `design/service-flow.html` phần "Kiểm tra"):
/// - tự kiểm phần Nội dung mỗi khi nạp hoặc sửa chương trình, đặt đèn cạnh tên chương trình;
/// - bấm "Kiểm tra" (`⌥⌘P`) thì kiểm cả phần Máy: đầu ra, âm thanh, phiên dịch, quyền, phông, giải mã thử media.
/// Không bao giờ chặn chiếu, không tự sửa. Đang có gì trên màn thì không giải mã thử (tránh rớt khung).
@MainActor @Observable final class PreflightController {
    enum Phase: Equatable {
        case idle
        /// Đang kiểm: đã xong bao nhiêu tệp, tổng số tệp, tên tệp đang giải mã thử.
        case running(done: Int, total: Int, file: String)
        case finished
    }

    private(set) var phase: Phase = .idle
    /// Kết quả lần bấm gần nhất và chương trình của nó.
    private(set) var report: PreflightReport?
    private(set) var reportPlanID: UUID?
    /// Lần bấm gần nhất kiểm mất bao lâu (giây).
    private(set) var elapsed: TimeInterval = 0
    /// Lần bấm gần nhất bỏ phần giải mã thử vì đang chiếu.
    private(set) var machineDeferred = false
    /// Kết quả tự kiểm phần Nội dung theo chương trình (đèn cạnh tên).
    private(set) var autoReports: [UUID: PreflightReport] = [:]
    /// Bảng nổi Kiểm tra đang mở (`FloatingPanelAnchor` dưới nút Kiểm tra; đổi giá trị là mở hay đóng bảng).
    var isPanelShown = false
    /// Dải "Live đang tắt" cũ (T1.25), nay là một dòng của cửa sổ Kiểm tra: chỉ nhắc khi mở app mà Live đang tắt.
    var wasLiveOffAtLaunch: Bool?
    /// Đã bấm Ẩn dòng "Live đang tắt".
    var liveOffDismissed = false

    @ObservationIgnored private var task: Task<Void, Never>?
    /// Chương trình của lần kiểm đang chạy.
    @ObservationIgnored private var runningPlanID: UUID?
    /// Bộ phiên dịch của cửa sổ chính (gắn lúc mở app), để kiểm micro và trạng thái phiên dịch.
    @ObservationIgnored weak var interpretation: InterpretationController?

    /// Mức nặng nhất của lần tự kiểm (hoặc lần bấm, nếu mới hơn) cho chương trình `planID`; `nil` là sạch hoặc chưa
    /// kiểm. Trả về cả trạng thái đã kiểm chưa để đèn phân biệt "sạch" với "chưa kiểm".
    func lampState(for planID: UUID?) -> (checked: Bool, worst: PreflightFinding.Severity?) {
        guard let report = latestReport(for: planID) else { return (false, nil) }
        return (true, report.worst)
    }

    /// Kết quả mới nhất của chương trình `planID`: lần bấm (hay lần tự kiểm đầy đủ lúc mở app) nếu mới hơn lần tự kiểm
    /// phần Nội dung; `nil` là chưa kiểm. Nút Kiểm tra trên thanh công cụ đếm số điểm cần xem từ đây.
    func latestReport(for planID: UUID?) -> PreflightReport? {
        guard let planID else { return nil }
        let auto = autoReports[planID]
        if reportPlanID == planID, let report, report.checkedAt >= (auto?.checkedAt ?? .distantPast) {
            return report
        }
        return auto
    }

    /// Đang kiểm đầy đủ (bấm Kiểm tra hay tự kiểm lúc mở app).
    var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    // MARK: - Tự kiểm phần Nội dung

    /// Tự kiểm phần Nội dung của chương trình đang mở (chỉ đọc thư viện, thời hạn 5 giây mỗi phép).
    func autoCheck(_ environment: AppEnvironment) async {
        guard let plan = environment.activePlan, let provider = environment.content else { return }
        let content = Self.capture(plan: plan, provider: provider, environment: environment)
        var report = await Preflight().run(content, now: Date())
        guard !Task.isCancelled else { return }
        // Dòng sao lưu đọc nhanh trên luồng chính (không đụng đĩa): hiện ngay khi sửa chương trình, không chờ bấm ↻
        // (Mac Studio thử PR 687).
        let backup = environment.library.flatMap {
            environment.backup.preflightMissing(plan: environment.activePlan, library: $0)
        }
        report = Self.settingBackupFinding(backup, in: report, itemOrder: content.itemOrder)
        autoReports[plan.id] = report
        // Kết quả bấm Kiểm tra của chương trình này lấy luôn phần Nội dung mới (đổi Cảnh, sửa mục), giữ dòng nhóm Máy
        // tới lần bấm sau; đang kiểm đầy đủ thì lần đó tự ghi đè khi xong (Phuoc 31/12).
        if reportPlanID == plan.id, let full = self.report, !isRunning, report.checkedAt >= full.checkedAt {
            let merged = full.replacingContent(with: report, itemOrder: content.itemOrder)
            self.report = Self.settingBackupFinding(backup, in: merged, itemOrder: content.itemOrder)
        }
    }

    /// Thay dòng "chưa có bản sao lưu mới" của `report` bằng tình trạng hiện tại (`nil` là bỏ dòng).
    static func settingBackupFinding(
        _ missing: String?, in report: PreflightReport, itemOrder: [UUID: Int]
    ) -> PreflightReport {
        var findings = report.findings.filter { $0.kind != .backupMissing }
        if let missing {
            findings.append(PreflightFinding(kind: .backupMissing, severity: .shouldFix, subject: missing))
        }
        return PreflightReport(
            findings: PreflightReport.sorted(findings, itemOrder: itemOrder), checkedAt: report.checkedAt,
            itemCount: report.itemCount)
    }

    /// Bỏ các dòng loại `kind` khỏi kết quả đang có, khi việc đó vừa được làm xong (sao lưu xong).
    func dropFindings(of kind: PreflightFinding.Kind) {
        guard let report, report.findings.contains(where: { $0.kind == kind }) else { return }
        self.report = PreflightReport(
            findings: report.findings.filter { $0.kind != kind }, checkedAt: report.checkedAt,
            itemCount: report.itemCount)
    }

    // MARK: - Bấm "Kiểm tra"

    /// Kiểm đầy đủ chương trình đang mở. Bấm lại khi đang kiểm thì bắt đầu lại. `showsPanel` sai khi tự kiểm lúc mở app
    /// (Phuoc 2026-12-30): chỉ đổi biểu tượng của nút Kiểm tra, không bật bảng lên che màn.
    func runFull(_ environment: AppEnvironment, showsPanel: Bool = true) {
        guard let plan = environment.activePlan, let provider = environment.content else { return }
        task?.cancel()
        runningPlanID = plan.id
        if showsPanel {
            isPanelShown = true
        }
        let started = Date()
        let content = Self.capture(plan: plan, provider: provider, environment: environment)
        let fonts = PreflightContent.fonts(plan: plan, provider: provider)
        let textBoxes = PreflightContent.textBoxes(plan: plan, provider: provider)
        let screenBusy = environment.isScreenBusy
        let facts = MachineFactsReader.capture(environment, interpretation: interpretation)
        let libraryRoot = environment.library?.root
        let cameras = content.ptzDevices.compactMap { id in environment.ptzCameras.first { $0.id == id } }
        let mediaCount = Set(content.items.flatMap { $0.media.compactMap(\.url) }).count
        // Ghi hình và camera (dò lỗi 25/12, R5): trước đây hai phép kiểm này có trong lõi mà chưa được nối.
        let recordingSettings = environment.settings.value.recording
        let recordingFolder = RecordingController.folder(for: recordingSettings, fallback: false)
        let captureSources = environment.captureSources
        let cameraList = captureSources.list
        let neededCameras = Set(content.usedInputs).intersection(cameraList.cameras.map(\.id))
        phase = .running(done: 0, total: screenBusy ? 0 : mediaCount, file: "")
        // Bộ điều khiển sống suốt phiên ứng dụng: giữ mạnh `self` trong tác vụ (có hạn) là an toàn.
        task = Task {
            var complete = await MachineFactsReader.complete(
                facts, libraryRoot: libraryRoot, probesScreenCapture: showsPanel)
            complete.silentPTZCameras = await MachineFactsReader.silentCameras(cameras)
            complete.recording = await MachineFactsReader.recordingFolder(
                recordingFolder, chosen: recordingSettings.folderPath != nil, settings: recordingSettings)
            if !neededCameras.isEmpty {
                let candidates = await captureSources.connectedCameraCandidates()
                complete.missingCameras = CameraMatcher.missing(
                    needed: neededCameras, in: cameraList, among: candidates)
            }
            let textFit = TextOverflowCheck(boxes: textBoxes) { block, size in
                TextRenderer.overflows(block, frameSize: CGSize(width: size.width, height: size.height))
            }
            let checks = Preflight.contentChecks + [MachineFactsCheck(facts: complete, fonts: fonts), textFit]
            var report = await Preflight(checks: checks).run(content, now: started)
            var deferred = screenBusy
            if !screenBusy {
                let decode = MediaDecodeCheck(
                    progress: { done, total, file in
                        Task { @MainActor in self.noteProgress(done: done, total: total, file: file) }
                    },
                    mayContinue: { @MainActor in !environment.isScreenBusy })
                let decoded: [PreflightFinding]
                do {
                    decoded = try await decode.run(content)
                } catch let stopped as MediaDecodeCheck.Interrupted {
                    // R14: bắt đầu chiếu giữa lúc giải thử: giữ phần đã giải, báo phần còn lại hoãn như khi đang chiếu.
                    decoded = stopped.found
                    deferred = true
                } catch {
                    let incomplete = PreflightFinding(kind: .checkIncomplete, severity: .info, subject: decode.name)
                    decoded = Task.isCancelled ? [] : [incomplete]
                }
                let decodeReport = PreflightReport(findings: decoded, checkedAt: started, itemCount: 0)
                report = report.merging(decodeReport, itemOrder: content.itemOrder)
            }
            guard !Task.isCancelled else { return }
            self.finish(report, planID: plan.id, started: started, deferred: deferred)
        }
    }

    /// Dừng lần kiểm đang chạy; giữ kết quả cũ.
    func stop() {
        task?.cancel()
        task = nil
        // R15: kết quả cũ của chương trình khác không hiện lại như kết quả của lần vừa dừng.
        if reportPlanID != runningPlanID {
            report = nil
            reportPlanID = nil
        }
        runningPlanID = nil
        phase = report == nil ? .idle : .finished
    }

    private func noteProgress(done: Int, total: Int, file: String) {
        guard case .running = phase else { return }
        phase = .running(done: done, total: total, file: file)
    }

    private func finish(_ report: PreflightReport, planID: UUID, started: Date, deferred: Bool) {
        self.report = report
        reportPlanID = planID
        elapsed = Date().timeIntervalSince(started)
        machineDeferred = deferred
        phase = .finished
        task = nil
        runningPlanID = nil
    }

    private static func capture(
        plan: ServicePlan, provider: any ShowContentProvider, environment: AppEnvironment
    ) -> PreflightContent {
        PreflightContent.capture(
            plan: plan, provider: provider, looks: checkedLooks(environment),
            translations: Set(environment.translations.map(\.code)))
    }

    /// Cảnh của các đầu ra được dùng trên máy này: màn hình nhắc chỉ tính khi đã gán một màn cho vai đó (Phuoc 31/12:
    /// báo nguồn vào thiếu ở Cảnh của đầu ra không dùng). Màn LED và hình gửi Zoom luôn tính.
    static func checkedLooks(_ environment: AppEnvironment) -> [OutputTarget: UUID] {
        let looks = environment.show?.state.looks ?? [:]
        let roles = Set(environment.settings.value.outputAssignments.map(\.role))
        return looks.filter { target, _ in
            guard target == .stage else { return true }
            return roles.contains(.stage)
        }
    }
}

extension AppEnvironment {
    /// Có gì đang lên màn (trang, lớp media): giải mã thử lúc này có thể làm rớt khung.
    var isScreenBusy: Bool {
        guard let state = show?.state else { return false }
        return !state.layers.isEmpty || state.live != nil
    }
}

/// Đọc các điều kiện của máy cho ``MachineFactsCheck``: phần đọc nhanh trên luồng chính, phần chậm (Keychain, mạng,
/// đĩa, danh sách phông) ở nền có thời hạn.
enum MachineFactsReader {
    /// Tên các khoá phiên dịch cần có.
    static let interpretationKeys = ["gemini", "anthropic"]

    @MainActor static func capture(
        _ environment: AppEnvironment, interpretation: InterpretationController?
    ) -> PreflightMachineFacts {
        var facts = PreflightMachineFacts()
        let outputs = environment.outputs
        facts.unattachedOutputs = outputs.missing.map {
            PreflightMachineFacts.Output(role: $0.role.localizedName, screen: $0.displayName)
        }
        let failedUUIDs = Set(outputs.attachFailures.keys)
        let assignments = environment.settings.value.outputAssignments
        facts.unavailableOutputs =
            outputs.blocked.map { PreflightMachineFacts.Output(role: $0.role.localizedName, screen: $0.displayName) }
            + assignments.filter { failedUUIDs.contains($0.displayUUID) }.map {
                PreflightMachineFacts.Output(role: $0.role.localizedName, screen: $0.displayName)
            }
        let byScreen = Dictionary(grouping: assignments, by: \.displayUUID)
        facts.sharedScreens = byScreen.values.filter { $0.count > 1 }.compactMap { $0.first?.displayName }.sorted()
        if let device = environment.settings.value.audioOutputDeviceID,
            AudioDevices.deviceID(forUniqueID: device) == nil
        {
            facts.missingAudioDevice = environment.warnings.audioDeviceMissing ?? device
        }
        if let interpretation {
            facts.interpretationInUse =
                interpretation.isRunning || interpretation.listensOnly || interpretation.listensWhenOff
            if let uid = interpretation.inputDeviceUID, !uid.isEmpty,
                !AudioDevices.inputs().contains(where: { $0.uniqueID == uid })
            {
                facts.missingMicrophone = uid
            }
        }
        facts.needsScreenCapture =
            environment.settings.value.zoomSource.windowTitle != nil
            || !environment.captureSources.list.sources.isEmpty
        facts.hasScreenCapturePermission = ScreenCaptureAccess.isGranted
        facts.isHot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        facts.isOnBattery = isOnBattery()
        let shared = environment.sharedOutputs.statuses.values
        facts.failedSharedOutputs = shared.filter(\.failed).map(\.serverName).sorted()
        facts.receivingSharedOutputs = shared.filter(\.receiving).count
        facts.outputModes = outputModes(environment)
        facts.nodes = environment.nodes.preflightNodes
        facts.farRooms = environment.nodes.preflightFarRooms(environment)
        facts.standby = environment.nodes.standby.preflightFindings(now: Date())
        facts.lighting = environment.lighting.diagnostics.preflightFacts
        let pagesWithSound = environment.captureSources.list.sources.contains { source in
            if case .webPage(let page) = source.kind { return !page.muted }
            return false
        }
        if pagesWithSound { facts.webPageAudioProblem = environment.captureSources.webPages.audio.problem }
        if let library = environment.library {
            facts.backupMissing = environment.backup.preflightMissing(plan: environment.activePlan, library: library)
        }
        return facts
    }

    /// Chế độ hiện tại của các màn đang giữ đầu ra, kèm khung vẽ bạn nhập (nếu có) để so tỉ lệ.
    @MainActor static func outputModes(_ environment: AppEnvironment) -> [PreflightMachineFacts.OutputMode] {
        let targets: [OutputTarget] = [.program, .stage]
        return targets.compactMap { target in
            guard let role = target.outputRole, let display = environment.outputs.attached[role] else { return nil }
            return PreflightMachineFacts.OutputMode(
                role: role.localizedName, screen: display.name,
                pixelSize: PixelSize(width: Double(display.pixelWidth), height: Double(display.pixelHeight)),
                refreshRate: display.refreshRate, canvas: environment.customCanvas(for: target))
        }
    }

    /// Phần chậm, chạy ở nền: khoá trong Keychain (đọc tên, không đọc giá trị), mạng, đĩa, phông đã cài.
    /// `probesScreenCapture`: bạn vừa bấm Kiểm tra, được hỏi thẳng ScreenCaptureKit; tự kiểm lúc mở app thì không (mỗi lần
    /// hỏi khi chưa có quyền làm macOS hiện hộp xin quyền, Phuoc 02/01/2027).
    static func complete(
        _ captured: PreflightMachineFacts, libraryRoot: URL?, probesScreenCapture: Bool = true
    ) async -> PreflightMachineFacts {
        var facts = captured
        let stored = Set(await KeychainSecrets.storedNames())
        facts.missingInterpretationKeys = interpretationKeys.filter { !stored.contains($0) }
        // Đã lưu một trong hai khoá là định dùng phiên dịch: kiểm luôn, kể cả khi đang tắt.
        if !stored.isDisjoint(with: interpretationKeys) {
            facts.interpretationInUse = true
        }
        if facts.interpretationInUse {
            facts.isOnline = await isOnline()
        }
        // Quyền vừa bật lúc app đang chạy: preflight của macOS còn trả "chưa có" tới khi mở lại app (Phuoc 30/12).
        if facts.needsScreenCapture && !facts.hasScreenCapturePermission {
            facts.hasScreenCapturePermission = await ScreenCaptureAccess.confirm(userInitiated: probesScreenCapture)
        }
        if let libraryRoot {
            // Hỏi ổ ở hàng đợi nền có hạn: ổ NAS treo không giữ phép kiểm mãi (dò lỗi 25/12, R4).
            facts.freeDiskBytes =
                await offMain(seconds: 3) {
                    let values = try? libraryRoot.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]
                    )
                    return values?.volumeAvailableCapacityForImportantUsage
                } ?? nil
        }
        let families = await Preflight.withDeadline(.seconds(3), priority: .utility) {
            CTFontManagerCopyAvailableFontFamilyNames() as? [String]
        }
        facts.installedFonts = families.map(Set.init)
        let loads = await Preflight.withDeadline(.seconds(3), priority: .utility) {
            await ProcessLoadSampler.sample(window: .seconds(1))
        }
        facts.processLoads = loads ?? []
        return facts
    }

    /// Camera PTZ không trả lời lệnh dừng (vô hại, không làm camera quay) trong 2 giây (TV.4 PR 3c). Hỏi song song,
    /// mỗi lần gửi đã có hạn của ``DeviceTransport``; thêm hạn chung 3 giây để phép kiểm không bao giờ treo.
    static func silentCameras(_ cameras: [ExternalDevice]) async -> [String] {
        guard !cameras.isEmpty else { return [] }
        let silent = await Preflight.withDeadline(.seconds(3), priority: .utility) {
            await withTaskGroup(of: (Int, Bool).self) { group in
                for (index, camera) in cameras.enumerated() {
                    group.addTask {
                        let result = await DeviceTransport.send(.visca(.stop), link: camera.link, password: nil)
                        if case .ok = result { return (index, true) }
                        return (index, false)
                    }
                }
                var answered = Set<Int>()
                for await (index, ok) in group where ok {
                    answered.insert(index)
                }
                return cameras.indices.filter { !answered.contains($0) }.map { cameras[$0].name }
            }
        }
        return silent ?? cameras.map(\.name)
    }

    /// Thư mục ghi hình: chỉ kiểm khi bạn đã chọn thư mục hoặc thư mục mặc định đã có (đã từng ghi). Ổ không trả lời
    /// trong 3 giây thì báo thư mục không dùng được.
    static func recordingFolder(
        _ folder: URL, chosen: Bool, settings: RecordingSettings
    ) async -> PreflightMachineFacts.RecordingFolderFacts? {
        let path = folder.path
        let checked = await offMain(seconds: 3) { () -> PreflightMachineFacts.RecordingFolderFacts? in
            var isDirectory: ObjCBool = false
            let exists =
                FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
            guard exists || chosen else { return nil }
            let writable = exists && FileManager.default.isWritableFile(atPath: path)
            return PreflightMachineFacts.RecordingFolderFacts(
                path: path, isWritable: writable,
                freeBytes: writable ? RecordingController.freeBytes(at: folder) : nil, settings: settings)
        }
        guard let checked else {
            return PreflightMachineFacts.RecordingFolderFacts(
                path: path, isWritable: false, freeBytes: nil, settings: settings)
        }
        return checked
    }

    /// Chạy việc chặn (hỏi đĩa) trên hàng đợi Dispatch, không trên bể luồng async; quá `seconds` thì trả `nil`.
    static func offMain<Value: Sendable>(
        seconds: Double, _ work: @escaping @Sendable () -> Value
    ) async -> Value? {
        await Preflight.withDeadline(.seconds(seconds), priority: .utility) {
            await withCheckedContinuation { (continuation: CheckedContinuation<Value?, Never>) in
                DispatchQueue.global(qos: .utility).async { continuation.resume(returning: work()) }
            }
        }
    }

    /// Máy đang chạy pin (không cắm sạc).
    static func isOnBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
        else { return false }
        return (source as String) == kIOPMBatteryPowerKey
    }

    /// Có mạng không: đọc trạng thái đường mạng một lần, thời hạn 1 giây (quá hạn coi như có mạng, không báo nhầm).
    static func isOnline() async -> Bool {
        let result = await Preflight.withDeadline(.seconds(1), priority: .utility) { () async -> Bool? in
            // Lần cập nhật đầu tiên là trạng thái hiện tại; ra khỏi vòng lặp thì bộ theo dõi tự dừng.
            for await path in NWPathMonitor() {
                return path.status == .satisfied
            }
            return nil
        }
        return result ?? true
    }
}
