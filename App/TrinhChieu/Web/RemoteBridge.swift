import ControlWeb
import CoreModel
import Foundation
import LocalWeb
import Observation
import os

/// Nối remote web với ứng dụng (giai đoạn 5, X3, X5): tạo `ControlWebRouter`, máy chủ `LocalWebServer`, nạp và lưu
/// thiết bị đã ghép, chép trạng thái cho remote (gộp 100 ms) và chạy lệnh remote trên luồng chính qua
/// ``AppEnvironment/perform(_:origin:)``.
///
/// Remote mặc định tắt; bật ở Cài đặt > Từ xa (`AppSettings.remoteWeb.enabled`). Mã ghép chỉ mở khi hộp Ghép đang mở
/// (tự đổi khi hết hạn), không ghi nhật ký, không lên đầu ra.
@MainActor @Observable final class RemoteBridge {
    /// Tình trạng máy chủ cho Cài đặt và cảnh báo.
    private(set) var status: LocalWebServer.Status = .stopped
    /// Danh sách thiết bị lưu được đọc không được (đã báo nhẹ, coi như chưa ghép).
    private(set) var devicesUnreadable = false
    /// Keychain chưa trả danh sách đã ghép (D10): đọc lại mỗi 15 giây; trong lúc chờ, điện thoại đã ghép nhận `503` (không
    /// quên mã) và danh sách cũ không bị ghi đè.
    private(set) var devicesUnavailable = false
    /// Thiết bị đã ghép, theo thứ tự ghép. Khi remote tắt là bản đọc từ Keychain (chỉ để xem).
    private(set) var devices: [RemoteDevice] = []
    /// Id các thiết bị đang nối luồng trạng thái.
    private(set) var connected: Set<String> = []
    /// Địa chỉ của máy, đọc lại mỗi giây khi remote bật.
    private(set) var addresses: [String] = []
    /// Mã đang mở khi hộp Ghép đang mở; `nil` khi đóng.
    private(set) var pairing: PairingCode?
    /// Quyền của thiết bị sắp ghép (chọn trong hộp Ghép).
    private(set) var pairingRole: RemoteRole = .advance
    /// Thiết bị vừa ghép lúc hộp Ghép mở: hộp tự đóng và thẻ Từ xa báo "Đã ghép …". Thẻ xoá sau khi báo.
    var justPaired: RemoteDevice?

    @ObservationIgnored private var router: ControlWebRouter?
    @ObservationIgnored private weak var host: LocalWebHost?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private weak var warnings: WarningCenter?
    @ObservationIgnored private var pairingOpen = false
    @ObservationIgnored private var lastInput: RemoteStateInput?
    @ObservationIgnored private var lastContent: RemoteContentInput?
    /// Nội dung (chương trình, trang của mục, Bảng bấm nhanh) chỉ dựng lại khi khoá này đổi hoặc mỗi 5 giây.
    @ObservationIgnored private var contentKey: ContentKey?
    @ObservationIgnored private var contentBuiltAt = Date.distantPast
    @ObservationIgnored private var savedDevices: [RemoteDevice] = []
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private let logger = Logger(.remote, "RemoteBridge")

    /// Cổng mặc định (để báo "đã chuyển cổng").
    nonisolated static let preferredPort = ConnectionPolicy.standard.ports.lowerBound
    /// Thời gian sống của một mã ghép.
    nonisolated static let codeLifetime = PairingRegistry.Limits().codeLifetime

    var isRunning: Bool { router != nil }

    /// Cổng đang nghe, nếu có.
    var port: Int? {
        if case .listening(let port) = status { port } else { nil }
    }

    /// Bật remote nếu Cài đặt > Từ xa đang bật (lúc mở ứng dụng).
    func startIfEnabled(_ environment: AppEnvironment) {
        guard environment.settings.value.remoteWeb.enabled else { return }
        start(environment)
    }

    /// Công tắc "Cho điện thoại điều khiển": lưu và bật hoặc tắt máy chủ ngay.
    func setEnabled(_ enabled: Bool, environment: AppEnvironment) {
        environment.settings.value.remoteWeb.enabled = enabled
        if enabled {
            start(environment)
        } else {
            stop()
        }
    }

    func start(_ environment: AppEnvironment) {
        guard router == nil else { return }
        warnings = environment.warnings
        let registry = PairingRegistry()
        let hub = RemoteHub(limits: SSEFanout.Limits(firstSequence: SSEFanout.launchSequenceBase()))
        // Trang điều khiển từ xa theo ngôn ngữ giao diện (TQ.1).
        let assets = RemoteAssets.bundled.localized(InterfaceLanguage.current.rawValue)
        let router = ControlWebRouter(registry: registry, hub: hub, assets: assets) {
            [weak environment] action, device in
            await MainActor.run {
                guard let environment else { return RemoteActionResult.ignored("unavailable") }
                return Self.result(environment.perform(action, origin: .remote(deviceID: device.id)))
            }
        }
        self.router = router
        let host = environment.webHost
        self.host = host
        loop = Task { [weak self, weak environment, weak host] in
            await self?.loadDevices(into: registry, router: router)
            guard !Task.isCancelled else { return }
            // Máy chủ dùng chung với trang phụ đề (TP.7 PR 2): gắn remote vào, không mở máy chủ riêng.
            host?.listen("remote") { [weak self] status in self?.update(status) }
            host?.setRemote(router)
            await self?.refresh(router)
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, let environment else { return }
                await self.push(environment, hub: hub)
                ticks += 1
                if ticks % 10 == 0 {
                    await self.refresh(router)
                }
                if ticks % 20 == 0 {
                    await self.saveDevicesIfNeeded(registry)
                }
                if ticks % 150 == 0, self.devicesUnavailable {
                    await self.retryDevices(registry, router: router)
                }
                if ticks % 50 == 0 {
                    await hub.sendKeepAlives()
                }
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        host?.stopListening("remote")
        host?.setRemote(nil)
        host = nil
        if let router {
            // Lưu lần cuối (lần cuối thấy) trước khi bỏ bộ ghép. D4: máy chủ dùng chung không đóng kết nối khi gỡ
            // remote, nên đóng luồng đang mở để điện thoại không treo im lặng và không giữ chỗ trong trần kết nối.
            Task { [weak self] in
                await router.hub.closeAll()
                await self?.saveDevicesIfNeeded(router.registry, force: true)
            }
        }
        router = nil
        devicesUnavailable = false
        pairingOpen = false
        pairing = nil
        connected = []
        lastInput = nil
        lastContent = nil
        contentKey = nil
        update(.stopped)
    }

    private struct ContentKey: Equatable {
        var revision: Int
        var planID: UUID?
        var source: LiveSource?
    }

    nonisolated static func result(_ outcome: ControlOutcome) -> RemoteActionResult {
        switch outcome {
        case .applied: return .applied
        case .ignored(let reason): return .ignored(reason)
        }
    }

    // MARK: - Hộp Ghép

    /// Mở hộp Ghép: mở mã mới với quyền đã chọn; mã tự đổi khi hết hạn cho tới khi đóng hộp.
    func beginPairing(role: RemoteRole) {
        guard let router else { return }
        pairingOpen = true
        pairingRole = role
        justPaired = nil
        Task { [weak self] in
            let code = await router.registry.openCode(role: role)
            guard let self, self.pairingOpen else { return }
            self.pairing = code
        }
    }

    func setPairingRole(_ role: RemoteRole) {
        pairingRole = role
        guard let router else { return }
        Task { await router.registry.setPairingRole(role) }
    }

    /// Đóng hộp Ghép: huỷ mã đang mở (mã cũ không ghép được nữa).
    func endPairing() {
        pairingOpen = false
        pairing = nil
        guard let router else { return }
        Task { await router.registry.closeCode() }
    }

    // MARK: - Thiết bị

    /// Đổi quyền một thiết bị: trang trên máy đó nối lại với quyền mới.
    func setRole(_ role: RemoteRole, for id: String) {
        guard let router else { return }
        if let index = devices.firstIndex(where: { $0.id == id }) {
            devices[index].role = role
        }
        Task { [weak self] in
            await router.setRole(role, deviceID: id)
            await self?.refresh(router)
            await self?.saveDevicesIfNeeded(router.registry, force: true)
        }
    }

    /// Gỡ một thiết bị: mất quyền ngay, phải ghép lại bằng mã mới.
    func revoke(_ id: String) {
        guard let router else { return }
        devices.removeAll { $0.id == id }
        connected.remove(id)
        Task { [weak self] in
            await router.revoke(deviceID: id)
            await self?.refresh(router)
            await self?.saveDevicesIfNeeded(router.registry, force: true)
        }
    }

    /// Sự kiện phát ra (ĐC14) cho `/api/v1/events`.
    func publish(_ events: [ShowEvent]) {
        guard let router else { return }
        Task { await router.hub.publish(showEvents: events) }
    }

    /// Tạo mã cho Bộ điều khiển (N11.4: Companion, kịch bản gọi `/api/v1/do`). `nil` khi remote đang tắt hay đã đủ
    /// trần thiết bị. Mã (`token`) chỉ hiện một lần ở Cài đặt › Thiết bị.
    func createController(name: String? = nil) async -> RemoteDevice? {
        guard let router else { return nil }
        guard let device = await router.registry.createController(name: name) else { return nil }
        await refresh(router)
        await saveDevicesIfNeeded(router.registry, force: true)
        return device
    }

    /// Đổi tên một thiết bị đã ghép hay bộ điều khiển.
    func rename(_ id: String, to name: String) {
        guard let router else { return }
        Task { [weak self] in
            _ = await router.registry.rename(id, to: name)
            await self?.refresh(router)
            await self?.saveDevicesIfNeeded(router.registry, force: true)
        }
    }

    /// Khi remote tắt, đọc danh sách đã lưu để thẻ Từ xa vẫn hiện (mờ, chỉ xem).
    func loadStoredDevicesForDisplay() {
        guard router == nil else { return }
        Task { [weak self] in
            let loaded = await RemoteDeviceStore.load()
            guard let self, self.router == nil else { return }
            switch loaded {
            case .devices(let list): self.devices = list
            case .empty: self.devices = []
            case .unreadable: self.devicesUnreadable = true
            case .unavailable: self.devicesUnavailable = true
            }
        }
    }

    /// Mỗi giây: danh sách thiết bị, máy đang nối, địa chỉ; nhận ra thiết bị vừa ghép; mở lại mã khi hết hạn.
    private func refresh(_ router: ControlWebRouter) async {
        let list = await router.registry.devices
        let online = await router.hub.connectedDevices
        if pairingOpen, let fresh = list.first(where: { device in !devices.contains { $0.id == device.id } }) {
            justPaired = fresh
            endPairing()
        }
        if list != devices { devices = list }
        if online != connected { connected = online }
        let current = LocalAddresses.current()
        if current != addresses { addresses = current }
        if pairingOpen, await router.registry.currentCode == nil {
            // D12: mã bị đóng vì đoán sai quá nhiều thì không tự mở mã mới (trần 20 lần sai mới có tác dụng).
            if await router.registry.closedByGuesses {
                logger.warning("Đóng hộp Ghép: mã bị đoán sai quá nhiều lần")
                endPairing()
            } else {
                let code = await router.registry.openCode(role: pairingRole)
                if pairingOpen { pairing = code }
            }
        }
    }

    private func update(_ status: LocalWebServer.Status) {
        self.status = status
        warnings?.remoteProblem = Self.problem(
            status: status, devicesUnreadable: devicesUnreadable, devicesUnavailable: devicesUnavailable)
    }

    /// Lời cảnh báo cho thanh cảnh báo; `nil` khi ổn hay remote tắt.
    nonisolated static func problem(
        status: LocalWebServer.Status, devicesUnreadable: Bool, devicesUnavailable: Bool = false
    ) -> String? {
        switch status {
        case .failed(let reason):
            return UIText.s("Không mở được điều khiển từ xa: %@ Trình chiếu vẫn chạy bình thường.", "\(reason)")
        case .listening where devicesUnavailable:
            return String(
                localized:
                    "Chưa đọc được danh sách điện thoại đã ghép (Keychain chưa trả lời). Hệ thống đang đọc lại; điện thoại đã ghép chờ nối lại, không cần ghép lại."
            )
        case .listening where devicesUnreadable:
            return String(
                localized: "Không đọc được danh sách điện thoại đã ghép; các máy cần ghép lại ở Cài đặt > Từ xa.")
        case .listening, .stopped:
            return nil
        }
    }

    private func loadDevices(into registry: PairingRegistry, router: ControlWebRouter) async {
        switch await RemoteDeviceStore.load() {
        case .devices(let devices):
            let dropped = await registry.load(devices)
            let kept = await registry.devices
            savedDevices = kept
            lastSave = Date()
            let count = kept.count
            logger.notice("Đã nạp \(count, privacy: .public) thiết bị đã ghép, bỏ \(dropped, privacy: .public)")
        case .empty:
            savedDevices = []
        case .unreadable:
            devicesUnreadable = true
            savedDevices = []
            update(status)
        case .unavailable:
            devicesUnavailable = true
            savedDevices = []
            await router.setCredentialsPending(true)
            update(status)
        }
    }

    /// Đọc lại danh sách khi lần trước Keychain chưa trả lời (D10): gộp với thiết bị vừa ghép trong lúc chờ (thiết bị mới
    /// thắng khi trùng), lưu ngay, bỏ `503` chờ.
    private func retryDevices(_ registry: PairingRegistry, router: ControlWebRouter) async {
        let loaded = await RemoteDeviceStore.load(attempts: 1)
        guard self.router === router, devicesUnavailable else { return }
        switch loaded {
        case .unavailable:
            return
        case .devices(let saved):
            let fresh = await registry.devices
            let merged = fresh + saved.filter { old in !fresh.contains { $0.id == old.id } }
            _ = await registry.load(merged)
            let count = merged.count
            logger.notice("Đã nạp lại \(count, privacy: .public) thiết bị đã ghép sau khi Keychain trả lời")
        case .empty:
            break
        case .unreadable:
            devicesUnreadable = true
        }
        devicesUnavailable = false
        await router.setCredentialsPending(false)
        update(status)
        await saveDevicesIfNeeded(registry, force: true)
    }

    private func saveDevicesIfNeeded(_ registry: PairingRegistry, force: Bool = false) async {
        // Chưa đọc được danh sách cũ: ghi lúc này sẽ đè mất các máy đã ghép (D10).
        guard !devicesUnavailable else { return }
        let current = await registry.devices
        let now = Date()
        guard
            force
                ? current != savedDevices
                : RemoteDeviceArchive.needsSave(saved: savedDevices, current: current, lastSave: lastSave, now: now)
        else {
            return
        }
        if await RemoteDeviceStore.save(current) {
            savedDevices = current
            lastSave = now
            if devicesUnreadable {
                devicesUnreadable = false
                update(status)
            }
        }
    }

    // MARK: - Trạng thái

    /// Chép trạng thái khi đổi (gộp 100 ms); mã hoá JSON và phát SSE chạy ở actor của hub, không ở luồng chính.
    private func push(_ environment: AppEnvironment, hub: RemoteHub) async {
        guard let state = environment.show?.state else { return }
        let liveSource = state.live?.source
        let sequence = environment.sequence(for: liveSource)
        let input = RemoteStateMapper.input(
            state: state, sequence: sequence, names: names(environment, state: state, sequence: sequence),
            now: Date())
        if input != lastInput {
            lastInput = input
            await hub.update(input)
        }
        let key = ContentKey(
            revision: environment.contentRevision, planID: environment.activePlan?.id, source: liveSource)
        let now = Date()
        guard key != contentKey || now.timeIntervalSince(contentBuiltAt) >= 5 else { return }
        contentKey = key
        contentBuiltAt = now
        let content = content(environment, sequence: sequence)
        if content != lastContent {
            lastContent = content
            await hub.updateContent(content)
        }
    }

    private func names(_ environment: AppEnvironment, state: ShowState, sequence: SlideSequence?)
        -> RemoteStateMapper.Names
    {
        var layers: [LayerKind: String] = [:]
        for (kind, layer) in state.layers {
            switch layer {
            case .slide: layers[kind] = sequence?.title ?? "Trang"
            case .media(let id, _): layers[kind] = environment.library?.media[id]?.originalName ?? "Media"
            case .background(let background, _):
                layers[kind] =
                    background.mediaID.flatMap { environment.library?.media[$0]?.originalName }
                    ?? String(localized: "Nền")
            case .input: layers[kind] = String(localized: "Nguồn vào")
            }
        }
        let audio = state.audio.flatMap { environment.library?.media[$0.mediaID]?.originalName }
        let active = environment.quickBoardAllSlots.filter(\.isActive).map(\.index)
        return RemoteStateMapper.Names(
            itemTitle: sequence?.title, layers: layers, audio: audio, activeQuickSlots: active,
            look: activeLookIndex(environment, state: state))
    }

    private func activeLookIndex(_ environment: AppEnvironment, state: ShowState) -> Int? {
        guard let id = state.looks[.program] else { return nil }
        return environment.stripLooks().firstIndex { $0.id == id }
    }

    private func content(_ environment: AppEnvironment, sequence: SlideSequence?) -> RemoteContentInput {
        let plan = environment.activePlan
        let items = (plan?.items ?? []).map { item in
            RemotePlanItem(id: item.id, title: Self.title(item, environment: environment), kind: Self.kind(item))
        }
        // Mọi ô của 4 trang kèm mã ô: remote chia theo trang và bấm theo mã, không lệch khi màn điều khiển đổi trang.
        let quick = environment.quickBoardAllSlots.map { slot in
            RemoteQuickSlot(
                index: slot.index, id: slot.item.id, title: QuickBoardEdit.title(for: slot, environment: environment),
                kind: QuickBoardEdit.kindLabel(slot.item.target) ?? "Media", available: slot.isAvailable)
        }
        return RemoteContentInput(
            planTitle: plan?.title, items: items, slides: RemoteStateMapper.slides(sequence), quickSlots: quick,
            looks: environment.stripLooks().map(\.name),
            macros: environment.sortedMacros.map { RemoteMacro(id: $0.id, name: $0.name) })
    }

    private static func title(_ item: ServicePlanItem, environment: AppEnvironment) -> String {
        switch item {
        case .header(let header): return header.title
        case .note(let note): return note.text
        case .presentation(let value):
            return environment.library?.presentations[value.presentationID]?.title ?? String(localized: "Bài")
        case .scripture(let value): return value.reference
        case .media(let value): return environment.library?.media[value.mediaID]?.originalName ?? "Media"
        }
    }

    private static func kind(_ item: ServicePlanItem) -> String {
        switch item {
        case .header: return "header"
        case .note: return "note"
        case .presentation: return "song"
        case .scripture: return "scripture"
        case .media: return "media"
        }
    }
}
