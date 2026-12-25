import Foundation
import Lighting
import Observation

/// Phiên đèn (TL.5 mục 3.2, 4.3): chỉ tồn tại khi công tắc "Dùng điều khiển đèn" bật. Gom bộ điều phối, vòng gửi, bộ
/// dò dây và đường xuất máy. Tắt công tắc là huỷ phiên: không luồng gửi, không mở cổng, không đọc ghi tệp nào.
///
/// Quy tắc an toàn: bật không làm đèn đổi (vòng gửi im cho tới khi có cảnh); tắt, đổi dây, đổi thư viện không bao giờ
/// gửi khung 0; dừng là giữ khung cuối.
@MainActor @Observable
public final class LightingSession {
    public enum Phase: Sendable, Hashable {
        case loading, running, stopped
    }

    /// Chờ ngần này sau khi nhả Xem thử trên đèn rồi mới dừng (đủ cho quãng nhả mặc định).
    public static let previewReleaseWait = 0.3
    /// Chờ cảnh lúc thoát tối đa ngần này.
    public static let maxExitWait = 10.0
    /// Chờ vòng gửi đóng hết đường gửi tối đa ngần này.
    static let closeWait = 0.5

    /// Hàm chờ (test thay để không chờ thật).
    public typealias Sleeper = @Sendable (Double) async -> Void

    public let controller: LightingController
    public private(set) var phase: Phase = .loading
    public private(set) var link: LightingLinkStatus = .noCable
    /// Kết quả chọn dây gần nhất (cho Cài đặt: danh sách dây để chọn, nút "Dùng dây này").
    public private(set) var cableResolution: CableResolution = .none
    /// Vấn đề riêng của phiên, ví dụ đèn ở Đường DMX khác 1.
    public private(set) var sessionIssues: [String] = []
    /// Lời báo gom nhóm lần đầu ("Đã gom 2 nhóm …"), giao diện hiện kèm Hoàn tác.
    public private(set) var bootstrapMessage: String?
    /// Giàn trước lần sửa gần nhất ở Cài đặt › Đèn (kể cả gom nhóm lần đầu), cho nút Hoàn tác; `nil` là không có gì
    /// để hoàn tác.
    public private(set) var undoRig: LightRig?
    public private(set) var settings: LightingSettings

    @ObservationIgnored public let runner: LightingRunner
    @ObservationIgnored public let routeSink: MachineRouteSink
    @ObservationIgnored public let cableMonitor: DMXCableMonitor
    @ObservationIgnored private let clock: any LightingClock
    @ObservationIgnored private let sleep: Sleeper
    @ObservationIgnored private let openTransports = OpenTransportCounter()
    @ObservationIgnored private var lastUsedCable: String?
    @ObservationIgnored private var lastIssueRig: LightRig?
    /// Cảnh khởi đầu sinh kèm lần gom nhóm có thể hoàn tác.
    @ObservationIgnored private var undoScenes: [UUID] = []

    /// - Parameters:
    ///   - journalDirectory: thư mục `Journal/` trong Application Support (cùng chỗ `show.json`).
    ///   - makeTransport: test tiêm đường gửi giả; mặc định là dây ENTTEC tìm qua ``CableBox``.
    ///   - store, journal: test tiêm; mặc định đọc ghi `libraryRoot/lighting/` và `journalDirectory/lighting.json`.
    public init(
        libraryRoot: URL, journalDirectory: URL, settings: LightingSettings,
        clock: any LightingClock = MonotonicLightingClock(),
        makeTransport: LightingRunner.TransportFactory? = nil,
        cableMonitor: DMXCableMonitor? = nil,
        store: (any LightingStoring)? = nil,
        journal: (any LightingJournaling)? = nil,
        sleep: Sleeper? = nil
    ) {
        self.settings = settings
        self.clock = clock
        self.sleep = sleep ?? { seconds in try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1e9)) }
        let monitor = cableMonitor ?? DMXCableMonitor()
        self.cableMonitor = monitor
        let box = monitor.box
        let counter = openTransports
        let factory: LightingRunner.TransportFactory =
            makeTransport ?? { route in
                guard case .enttecPro(let serial, _) = route.destination else { return nil }
                return EnttecProTransport(serial: serial, locate: { box.path(for: $0) })
            }
        runner = LightingRunner(clock: clock) { route in
            guard !counter.isGateClosed else { return nil }
            return factory(route).map { TrackedTransport($0, counter: counter) }
        }
        routeSink = MachineRouteSink(target: runner)
        controller = LightingController(
            clock: clock, sink: routeSink, store: store ?? LightingStore(libraryRoot: libraryRoot),
            journal: journal ?? LightingJournal(directory: journalDirectory))
    }

    /// Giờ của đồng hồ đèn (cùng gốc với `RunSummary.startedAt`), cho thanh tiến độ chuyển cảnh.
    public func now() -> Double { clock.now() }

    /// Số đường gửi đang mở (cho test và chẩn đoán).
    public var openTransportCount: Int { openTransports.open }

    /// Dò dây, đọc `lighting/` và sổ ở nền, gom nhóm lần đầu, chạy vòng gửi. Vòng gửi vẫn im cho tới khi có nguồn.
    public func start(recovery: LightingRecovery.Policy) async {
        guard phase == .loading else { return }
        cableMonitor.start()
        await controller.load(now: Date(), recovery: recovery)
        guard phase == .loading else { return }
        let before = controller.rig
        if bootstrapIfNeeded() { undoRig = before }
        runner.start()
        phase = .running
        tick()
    }

    /// Gọi mỗi 250 ms trên luồng chính: dọn cảnh, chọn dây, tính trạng thái dây. Dưới 1 ms, không đụng đĩa.
    public func tick() {
        guard phase == .running else { return }
        controller.settle()
        let resolution = DMXCableResolver.resolve(
            candidates: cableMonitor.box.candidates, cable: settings.cable, confirmed: settings.confirmedCables,
            lastUsed: lastUsedCable)
        let selected = resolution.selected
        cableMonitor.box.select(selected)
        if let selected { lastUsedCable = selected.name }
        routeSink.setCable(selected?.name ?? lastUsedCable ?? "")
        let next = LightingLinkStatus.make(
            resolution: resolution, health: runner.healthSummary()[MachineRouteSink.routeID],
            armed: routeSink.hasSubmitted, now: clock.now(), wallNow: Date(), previous: link)
        if next != link { link = next }
        if resolution != cableResolution { cableResolution = resolution }
        if controller.rig != lastIssueRig {
            lastIssueRig = controller.rig
            let issues = Self.issues(rig: controller.rig)
            if issues != sessionIssues { sessionIssues = issues }
        }
    }

    /// Đổi dây, cách thoát khi đang chạy.
    public func apply(_ settings: LightingSettings) {
        guard settings != self.settings else { return }
        if settings.cable != self.settings.cable { lastUsedCable = nil }
        self.settings = settings
        tick()
    }

    /// Bỏ lời báo gom nhóm (sau khi bạn đã đọc hoặc bấm Hoàn tác).
    public func dismissBootstrapMessage() { bootstrapMessage = nil }

    /// Sửa Giàn đèn từ Cài đặt › Đèn (TL.5 PR 3): ghi giàn mới, nhớ giàn cũ cho Hoàn tác. Lần đầu thêm đèn vào giàn
    /// rỗng thì gom nhóm tự động (và năm cảnh khởi đầu nếu chưa có cảnh), báo "Đã gom …".
    public func editRig(_ rig: LightRig) {
        guard phase == .running else { return }
        let previous = controller.rig
        guard rig != previous else { return }
        undoRig = previous
        undoScenes = []
        bootstrapMessage = nil
        controller.send(.replaceRig(rig))
        if previous.fixtures.isEmpty { bootstrapIfNeeded() }
        tick()
    }

    /// "Gom nhóm tự động" ở Cài đặt › Đèn: thay mọi nhóm bằng nhóm gom theo khả năng của đèn, báo "Đã gom …" kèm
    /// Hoàn tác. Giàn không đổi thì chỉ báo lại.
    public func autoGroup() {
        guard phase == .running else { return }
        let grouped = RigEditing.regroup(controller.rig, profiles: controller.profiles)
        editRig(grouped)
        bootstrapMessage = grouped.groups.isEmpty ? nil : LightingBootstrap.message(groups: grouped.groups)
    }

    /// Hoàn tác lần sửa giàn gần nhất: trả giàn cũ, bỏ các cảnh khởi đầu vừa sinh kèm.
    public func undoRigEdit() {
        guard phase == .running, let rig = undoRig else { return }
        for id in undoScenes { controller.send(.deleteScene(id)) }
        controller.send(.replaceRig(rig))
        undoRig = nil
        undoScenes = []
        bootstrapMessage = nil
        tick()
    }

    /// Gom nhóm, sinh cảnh khởi đầu khi giàn có đèn mà chưa có nhóm. Trả `true` nếu đã gom.
    @discardableResult
    private func bootstrapIfNeeded() -> Bool {
        guard
            let plan = LightingBootstrap.plan(
                rig: controller.rig, profiles: controller.profiles, sceneCount: controller.scenes.count)
        else { return false }
        controller.send(.replaceRig(plan.rig))
        for scene in plan.scenes { controller.send(.saveScene(scene)) }
        undoScenes = plan.scenes.map(\.id)
        bootstrapMessage = plan.message
        return true
    }

    /// Nhả Xem thử trên đèn, chuẩn bị thoát (chờ cảnh lúc thoát tối đa 10 giây), ghi sổ, dừng giữ khung cuối. Không
    /// bao giờ gửi khung 0. Xong thì không còn gói nào.
    public func stop(_ mode: LightingExitMode) async {
        guard phase != .stopped else { return }
        let wasRunning = phase == .running
        phase = .stopped
        if wasRunning {
            if controller.state.isPreviewing {
                controller.send(.preview(nil))
                await sleep(Self.previewReleaseWait)
            }
            let wait = controller.prepareForExit(mode)
            if wait > 0 { await sleep(min(wait, Self.maxExitWait)) }
        }
        runner.stop(mode: .hold)
        // Nhịp đang dở của vòng gửi (nếu có) không ra dây nữa: từ đây không còn gói nào.
        openTransports.closeGate()
        cableMonitor.stop()
        cableMonitor.box.select(nil)
        let deadline = clock.now() + Self.closeWait
        while openTransports.open > 0, clock.now() < deadline {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    /// Vấn đề riêng của bản gọn.
    static func issues(rig: LightRig) -> [String] {
        let outside = rig.fixtures.filter { fixture in
            guard let address = fixture.address else { return false }
            return address.universe != MachineRouteSink.universe
        }
        guard !outside.isEmpty else { return [] }
        let numbers = outside.map(\.number).sorted().map(String.init).joined(separator: ", ")
        return [LightingUIText.s("Bản này chỉ gửi Đường DMX 1; đèn %@ đặt ở đường khác sẽ không sáng.", "\(numbers)")]
    }
}

extension LightingSettings.ExitMode {
    /// Cách thoát cho bộ điều phối.
    public var controllerMode: LightingExitMode {
        switch self {
        case .hold: return .hold
        case .restScene(let id): return .fadeTo(id)
        }
    }
}
