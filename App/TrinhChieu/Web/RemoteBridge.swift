import ControlWeb
import CoreModel
import Foundation
import LocalWeb
import Observation
import os

/// Nối remote web với ứng dụng (giai đoạn 5, X3): tạo `ControlWebRouter`, máy chủ `LocalWebServer`, nạp và lưu thiết
/// bị đã ghép, chép trạng thái cho remote (gộp 100 ms) và chạy lệnh remote trên luồng chính qua
/// ``AppEnvironment/perform(_:origin:)``.
///
/// Remote mặc định tắt. Bản này chưa có giao diện (thẻ Từ xa ở X5): bật bằng tham số khởi động `-remoteWeb YES`, mã
/// ghép in ra nhật ký (`remote.RemoteBridge`) và mở lại mỗi 2 phút khi còn bật.
@MainActor @Observable final class RemoteBridge {
    /// Tình trạng máy chủ cho Cài đặt và cảnh báo.
    private(set) var status: LocalWebServer.Status = .stopped
    /// Danh sách thiết bị lưu được đọc không được (đã báo nhẹ, coi như chưa ghép).
    private(set) var devicesUnreadable = false

    @ObservationIgnored private var router: ControlWebRouter?
    @ObservationIgnored private var server: LocalWebServer?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var lastInput: RemoteStateInput?
    @ObservationIgnored private var lastContent: RemoteContentInput?
    /// Nội dung (chương trình, trang của mục, Bảng bấm nhanh) chỉ dựng lại khi khoá này đổi hoặc mỗi 5 giây.
    @ObservationIgnored private var contentKey: ContentKey?
    @ObservationIgnored private var contentBuiltAt = Date.distantPast
    @ObservationIgnored private var savedDevices: [RemoteDevice] = []
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private let logger = Logger(.remote, "RemoteBridge")

    /// Khoá tham số khởi động (`-remoteWeb YES`) cho tới khi có công tắc ở Cài đặt (X5).
    nonisolated static let launchFlag = "remoteWeb"

    var isRunning: Bool { router != nil }

    func startIfRequested(_ environment: AppEnvironment) {
        guard UserDefaults.standard.bool(forKey: Self.launchFlag) else { return }
        start(environment)
    }

    func start(_ environment: AppEnvironment) {
        guard router == nil else { return }
        let registry = PairingRegistry()
        let hub = RemoteHub()
        let router = ControlWebRouter(registry: registry, hub: hub) { [weak environment] action, device in
            await MainActor.run {
                guard let environment else { return RemoteActionResult.ignored("unavailable") }
                return Self.result(environment.perform(action, origin: .remote(deviceID: device.id)))
            }
        }
        self.router = router
        let server = LocalWebServer(router: router) { [weak self] status in
            Task { @MainActor in self?.status = status }
        }
        self.server = server
        loop = Task { [weak self, weak environment] in
            await self?.loadDevices(into: registry)
            server.start()
            await self?.openCode(registry)
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, let environment else { return }
                await self.push(environment, hub: hub)
                ticks += 1
                if ticks % 20 == 0 {
                    await self.saveDevicesIfNeeded(registry)
                }
                if ticks % 50 == 0 {
                    await hub.sendKeepAlives()
                }
                if ticks % 1_200 == 0 {
                    await self.openCode(registry)
                }
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        server?.stop()
        server = nil
        router = nil
        lastInput = nil
        lastContent = nil
        contentKey = nil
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

    // MARK: - Thiết bị

    private func loadDevices(into registry: PairingRegistry) async {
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
        }
    }

    private func saveDevicesIfNeeded(_ registry: PairingRegistry) async {
        let current = await registry.devices
        let now = Date()
        guard RemoteDeviceArchive.needsSave(saved: savedDevices, current: current, lastSave: lastSave, now: now) else {
            return
        }
        if await RemoteDeviceStore.save(current) {
            savedDevices = current
            lastSave = now
            devicesUnreadable = false
        }
    }

    /// Mở mã ghép và in ra nhật ký gỡ lỗi (chưa có giao diện ở bản này). Mã sống 2 phút, dùng một lần.
    private func openCode(_ registry: PairingRegistry) async {
        let code = await registry.openCode()
        let port: Int? = if case .listening(let port) = status { port } else { nil }
        let url = port.flatMap { JoinInfo.url(addresses: LocalAddresses.current(), port: $0) }
        logger.debug(
            "Mã ghép remote: \(code.code, privacy: .public) tại \(url?.absoluteString ?? "-", privacy: .public)remote/")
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
                layers[kind] = background.mediaID.flatMap { environment.library?.media[$0]?.originalName } ?? "Nền"
            case .input: layers[kind] = "Nguồn vào"
            }
        }
        let audio = state.audio.flatMap { environment.library?.media[$0.mediaID]?.originalName }
        let active = environment.quickSlots.filter(\.isActive).map(\.index)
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
        let quick = environment.quickSlots.map { slot in
            RemoteQuickSlot(
                index: slot.index, title: QuickBoardEdit.title(for: slot, environment: environment),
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
        case .presentation(let value): return environment.library?.presentations[value.presentationID]?.title ?? "Bài"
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
