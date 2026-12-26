import CoreModel
import Foundation
import LibraryStore
import NodeSync
import Observation
import SettingsTransfer
import os

/// Nửa sau của việc nhận điều khiển (TM.11 mục 5.3): lần mở ngay sau khi máy dự phòng bấm "Nhận điều khiển", hay sau khi
/// máy chính giao quyền. Nửa trước (ghi nhiệm kỳ, ghi dấu, đổi chế độ, mở lại) ở ``StandbyReplica``.
///
/// `AppEnvironment.start()` gọi theo thứ tự: ``load()`` rồi ``open(_:)`` thay cho mở thư viện thường, bật các máy chủ web
/// và Máy chủ của Máy con, cuối cùng ``finish(_:)``. Bước nào hỏng thì ghi lại và đi tiếp: máy này phải điều khiển được
/// buổi nhóm dù bản sao thiếu gì; dải "Đã nhận điều khiển" nói rõ thiếu gì.
@MainActor @Observable final class StandbyTakeover {
    /// Dữ kiện cho dải "Máy này đang điều khiển từ …"; `nil` là không hiện.
    struct Took: Equatable {
        var since: Date
        var masterName: String
        var missingFiles: Int
        var failed: [TakeoverStep]
    }

    private(set) var took: Took?
    /// Bàn trộn đang cắm vào máy này và khoá API đã có, đọc lại mỗi vài giây khi dải đang hiện.
    private(set) var hasMixer = false
    private(set) var hasKeys = true

    @ObservationIgnored private var record: StandbyTakeoverRecord?
    @ObservationIgnored private var policy = TakeoverPolicy()
    @ObservationIgnored private var next: TakeoverStep?
    @ObservationIgnored private var devices: StandbyDeviceSteps?
    /// Có lệnh thiết bị không gửi được, kể cả khi dải báo chưa hiện.
    @ObservationIgnored private var hasFailedCommand = false
    @ObservationIgnored private let logger = Logger(.node, "StandbyTakeover")

    var isResuming: Bool { record != nil }
    /// Nhiệm kỳ và lúc nhận quyền của dấu, để Máy chủ không bao giờ chạy với số thấp hơn.
    var term: StandbyTermRecord? { record.map { StandbyTermRecord(term: $0.marker.term, since: $0.at) } }

    // MARK: - Các chặng

    /// Đọc dấu nhận quyền. Đã thử ``StandbyTakeoverRecord/maxAttempts`` lần mà chưa xong thì bỏ dấu và mở như thường.
    func load() async {
        guard var found = StandbyTakeoverRecord.load(await StandbyFiles.loadReplica(StandbyFiles.takeoverName)) else {
            return
        }
        guard found.attempts < StandbyTakeoverRecord.maxAttempts else {
            logger.error("Nhận điều khiển hỏng nhiều lần liền; bỏ dấu, mở như thường")
            await StandbyFiles.removeReplica(StandbyFiles.takeoverName)
            return
        }
        found.attempts += 1
        _ = await StandbyFiles.saveReplica(found.encoded(), StandbyFiles.takeoverName)
        record = found
        policy = TakeoverPolicy(resuming: found.marker)
        absorb(policy.handle(.tick, now: NodeSession.now))
        logger.notice(
            "Mở lại để nhận điều khiển, nhiệm kỳ \(found.marker.term, privacy: .public), lý do \(found.marker.reason.rawValue, privacy: .public)"
        )
    }

    /// Mở thư viện bản sao với trạng thái của máy chính, áp cài đặt, nạp danh sách máy con.
    func open(_ environment: AppEnvironment) async {
        await run(environment, through: [.restoreState, .applySettings, .loadNodes])
    }

    /// Sau khi Máy chủ của Máy con đã bật: gửi lệnh thiết bị, bỏ dấu, hiện dải báo.
    func finish(_ environment: AppEnvironment) async {
        guard isResuming else { return }
        await run(environment, through: [.advertise, .deviceCommand, .report])
    }

    func dismiss() {
        took = nil
    }

    private func absorb(_ effects: [TakeoverPolicy.Effect]) {
        for effect in effects {
            switch effect {
            case .perform(let step, _):
                next = step
            case .takeoverFinished(let term, let failed):
                logger.notice("Máy này là máy chính, nhiệm kỳ \(term, privacy: .public)")
                show(failed: failed)
            default:
                break
            }
        }
    }

    private func run(_ environment: AppEnvironment, through steps: Set<TakeoverStep>) async {
        while let step = next, steps.contains(step), let record {
            next = nil
            let ok = await perform(step, record: record, environment: environment)
            logger.notice(
                "Bước \(step.rawValue, privacy: .public): \(ok ? "xong" : "lỗi, đi tiếp", privacy: .public)")
            absorb(policy.handle(.stepFinished(step, ok: ok), now: NodeSession.now))
        }
    }

    private func perform(_ step: TakeoverStep, record: StandbyTakeoverRecord, environment: AppEnvironment) async
        -> Bool
    {
        switch step {
        case .restoreState:
            return await restore(record, environment: environment)
        case .applySettings:
            return await applySettings(environment)
        case .loadNodes:
            return await loadNodes(record, environment: environment)
        case .advertise:
            return environment.nodes.isRunning
        case .deviceCommand:
            // Chạy ở nền: việc lên hình và dải báo không chờ chuỗi lệnh (mỗi lệnh có thể chờ tới 10 giây).
            sendCommands(environment)
            return true
        case .report:
            await StandbyFiles.removeReplica(StandbyFiles.takeoverName)
            return true
        case .saveTerm, .saveState, .switchMode, .relaunch:
            return true
        }
    }

    // MARK: - Từng bước

    private func restore(_ record: StandbyTakeoverRecord, environment: AppEnvironment) async -> Bool {
        let directory = StandbyFiles.replicaDirectory
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        // Đọc bằng sổ của lõi: bản mới nhất hỏng thì lấy bản trước.
        let snapshot = await ShowJournal(directory: directory, appBuild: build).latestSnapshot()
        let library = URL(fileURLWithPath: record.library, isDirectory: true)
        if await environment.openAfterTakeover(at: library, snapshot: snapshot) { return snapshot != nil }
        // Ổ chứa bản sao vừa rút hay thư viện hỏng: vẫn phải có máy điều khiển, mở thư viện mặc định.
        logger.error("Không mở được thư viện bản sao; mở thư viện mặc định")
        _ = await environment.openAfterTakeover(at: AppSettings.defaultLibraryURL, snapshot: snapshot)
        return false
    }

    private func applySettings(_ environment: AppEnvironment) async -> Bool {
        guard let data = await StandbyFiles.loadReplica(StandbyFiles.settingsName),
            let bundle = await StandbyBackground.run(
                timeout: 5, fallback: nil as SettingsBundle?, { StandbySettings.decode(data) }),
            let interpretation = environment.preflight.interpretation
        else { return false }
        if let found = StandbyDeviceSteps.find(in: bundle) {
            devices = found
            // Thiết bị máy này chưa khai thì thêm; đã khai thì giữ bản của máy này.
            let known = Set(environment.settings.value.externalDevices.map(\.id))
            environment.settings.value.externalDevices += found.devices.filter { !known.contains($0.id) }
        }
        let failed = SettingsTransferController(environment: environment, interpretation: interpretation)
            .applyStandby(bundle)
        if !failed.isEmpty {
            logger.warning("Không áp được \(failed.count, privacy: .public) mục cài đặt của máy chính")
        }
        return failed.isEmpty
    }

    /// Danh sách máy con của máy chính thành danh sách của máy này (cùng `masterID`, cùng mã thiết bị): máy con khác tự nối
    /// lại, không ghép lại. Máy chính cũ nằm trong đó và được chọn sẵn làm máy dự phòng cho lúc nó quay lại.
    private func loadNodes(_ record: StandbyTakeoverRecord, environment: AppEnvironment) async -> Bool {
        var host = environment.settings.value.nodeHost
        host.enabled = true
        host.masterID = record.masterID
        host.standby.node = nil
        host.standby.name = record.masterName
        host.standby.address = nil
        if record.marker.reason == .handover { host.standby.lastRehearsal = record.at }
        var saved = false
        if case .archive(let archive) = await NodeKeychainStore.load(account: NodeKeychainStore.standbyAccount) {
            host.standby.node = StandbyRegistry.master(in: archive, masterName: record.masterName)
            saved = await NodeKeychainStore.save(archive)
        }
        environment.settings.value.nodeHost = host
        return saved
    }

    /// Gửi "Lệnh thiết bị khi nhận quyền" lần lượt, mỗi lệnh hạn 2 giây. Lệnh lỗi thì báo nhẹ rồi gửi tiếp.
    private func sendCommands(_ environment: AppEnvironment) {
        guard let steps = devices?.steps, !steps.isEmpty else { return }
        Task { @MainActor [weak self] in
            let failed = await StandbyStepRunner.run(
                steps,
                send: { _, step in
                    await environment.devices.deliver(step.command, to: step.device)?.ok ?? false
                })
            guard let self else { return }
            self.logger.notice(
                "Lệnh thiết bị khi nhận quyền: \(steps.count, privacy: .public) lệnh, \(failed.count, privacy: .public) lỗi"
            )
            guard !failed.isEmpty else { return }
            self.hasFailedCommand = true
            self.took?.failed.append(.deviceCommand)
        }
    }

    // MARK: - Dải báo

    private func show(failed: [TakeoverStep]) {
        guard let record else { return }
        self.record = nil
        took = Took(
            since: record.at, masterName: record.masterName ?? String(localized: "máy chính"),
            missingFiles: record.missingFiles,
            failed: failed + (hasFailedCommand ? [.deviceCommand] : []))
        Task { [weak self] in
            // C16: đủ cả bàn trộn và khoá thì thôi dò; chưa đủ thì giãn dần nhịp dò (3 giây tới 30 giây).
            var wait = 3.0
            while self?.took != nil {
                let mixer = await StandbyBackground.run(timeout: 4, fallback: false) {
                    StandbyReplica.hasMixerDevice()
                }
                // Chỉ hỏi tên khoá, không đọc giá trị.
                let keys = Set(await KeychainSecrets.storedNames()).isSuperset(of: ["gemini", "anthropic"])
                guard let self else { return }
                if self.hasKeys != keys { self.hasKeys = keys }
                if self.hasMixer != mixer { self.hasMixer = mixer }
                if keys && mixer { return }
                try? await Task.sleep(for: .seconds(wait))
                wait = min(wait * 1.5, 30)
            }
        }
    }

    /// Những thứ còn thiếu lúc này: thứ nào có rồi thì tự mất khỏi dải.
    func missing(_ environment: AppEnvironment) -> [StandbyText.Missing] {
        guard let took else { return [] }
        var items: [StandbyText.Missing] = []
        if !hasMixer { items.append(.audio(device: StandbyText.mixerName)) }
        if environment.zoomMeeting.currentRoom == nil {
            items.append(.zoom(bridgeInstalled: !environment.zoomKit.status.blocksBridge))
        }
        if environment.preflight.interpretation?.isRunning != true {
            items.append(.interpretation(hasKeys: hasKeys))
        }
        if took.missingFiles > 0 { items.append(.files(took.missingFiles)) }
        return items + took.failed.map { .step($0) }
    }
}
