import CoreGraphics
import CoreModel
import CoreVideo
import Foundation
import Observation
import RenderEngine
import VideoToolbox
import os

/// Chia sẻ hình sang app khác qua Syphon (TX.1 PR 3): mỗi Hình chia sẻ là một đầu ra bề mặt của lõi dựng hình cộng
/// một máy chủ Syphon.
///
/// - Nhịp 0,5 giây trên luồng chính (chỉ đọc cờ): có app nhận thì chạy vòng vẽ bề mặt, hết thì dừng hẳn. Bật công tắc
///   mà chưa app nào nhận thì CPU, GPU thêm bằng 0.
/// - Mỗi giây so lại kế hoạch (cài đặt, khung vẽ) và hỏi bộ canh ``SharedOutputGovernor``: màn LED rớt khung thì hạ
///   nhịp hay tạm dừng hình chia sẻ, không bao giờ hạ màn LED.
/// - Không mở được máy chủ: cảnh báo nhẹ, thử lại sau 5, 15, 60 giây; các đầu ra khác không bị ảnh hưởng.
@MainActor @Observable final class SharedOutputController {
    /// Tình trạng một Hình chia sẻ trên giao diện.
    struct Status: Equatable, Sendable {
        var serverName: String
        var receiving = false
        var failed = false
    }

    /// Tình trạng theo `outputID` (`share-1`, `share-2`).
    private(set) var statuses: [String: Status] = [:]
    /// Bậc vẽ hiện tại của bộ canh.
    private(set) var tier: SharedOutputTier = .full
    /// Khung gần nhất của từng Hình chia sẻ cho ô xem trước, chỉ cập nhật khi Cài đặt đang mở (``watchPreviews()``).
    private(set) var previews: [String: CGImage] = [:]

    /// Lời báo của bộ canh, `nil` khi đủ nhịp.
    var governorNotice: String? { SharedOutputText.governorNotice(tier) }
    /// Có Hình chia sẻ không mở được.
    var hasFailure: Bool { statuses.values.contains { $0.failed } }
    /// Số Hình chia sẻ đang có app nhận (Syphon chỉ cho biết có hay không, không đếm app).
    var receivingCount: Int { statuses.values.filter(\.receiving).count }

    private struct Running {
        var plan: SharedOutputPlan
        var publisher: SyphonPublisher?
        var attachedRate: Int?
        var active = false
        var failures = 0
        var retryAt: ContinuousClock.Instant?
    }

    static let retryDelays: [Duration] = [.seconds(5), .seconds(15), .seconds(60)]

    @ObservationIgnored private weak var engine: RenderEngine?
    @ObservationIgnored private var settings: () -> SharedOutputSettings = { SharedOutputSettings() }
    @ObservationIgnored private var canvas: (OutputTarget) -> PixelSize = { _ in .fullHD }
    @ObservationIgnored private var pressure: () -> OutputPressure = { .normal }
    @ObservationIgnored private var running: [String: Running] = [:]
    @ObservationIgnored private var governor = SharedOutputGovernor()
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private var previewWatchers = 0
    @ObservationIgnored private let previewQueue = DispatchQueue(label: "app.trinhchieu.share.preview", qos: .utility)
    @ObservationIgnored private let epoch = ContinuousClock.now
    @ObservationIgnored private let logger = Logger(.output, "SharedOutput")

    /// Bắt đầu theo dõi. Gọi một lần sau khi lõi dựng hình sẵn sàng.
    func start(
        engine: RenderEngine, settings: @escaping () -> SharedOutputSettings,
        canvas: @escaping (OutputTarget) -> PixelSize, pressure: @escaping () -> OutputPressure
    ) {
        guard self.engine == nil else { return }
        self.engine = engine
        self.settings = settings
        self.canvas = canvas
        self.pressure = pressure
        apply()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                self?.tick()
            }
        }
    }

    /// Dừng mọi máy chủ và đầu ra bề mặt (khi thoát).
    func stop() {
        tickTask?.cancel()
        tickTask = nil
        for id in running.keys {
            remove(id)
        }
        statuses = [:]
    }

    /// Cài đặt vừa đổi: áp ngay, không chờ nhịp kế.
    func apply() {
        guard engine != nil else { return }
        let plans = SharedOutputPlanner.plans(for: settings(), canvas: canvas)
        let wanted = Dictionary(plans.map { ($0.outputID, $0) }, uniquingKeysWith: { first, _ in first })
        for id in running.keys where wanted[id] == nil {
            remove(id)
        }
        for (id, plan) in wanted {
            if let current = running[id], current.plan == plan {
                continue
            }
            if running[id] != nil {
                remove(id)
            }
            running[id] = Running(plan: plan)
            open(id)
        }
        if wanted.isEmpty {
            governor.reset(now: now)
            tier = governor.tier
        }
        publishStatuses()
    }

    /// Nút "Chạy lại" sau khi bộ canh tạm dừng.
    func resume() {
        governor.reset(now: now)
        tier = governor.tier
        refreshRates()
    }

    /// Ô xem trước hiện ra: bắt đầu lấy khung mỗi giây. Gọi ``unwatchPreviews()`` khi ô khuất.
    func watchPreviews() {
        previewWatchers += 1
    }

    func unwatchPreviews() {
        previewWatchers = max(0, previewWatchers - 1)
        if previewWatchers == 0 {
            previews = [:]
        }
    }

    // MARK: - Nhịp

    private var now: Duration { ContinuousClock.now - epoch }

    private func tick() {
        ticks += 1
        if ticks % 2 == 0 {
            apply()
            retryFailed()
            observeGovernor()
            refreshPreviews()
        }
        for id in running.keys {
            updateActive(id)
        }
        publishStatuses()
    }

    /// Đổi khung gần nhất sang ảnh ở hàng đợi nền (không chạm luồng chính, không chạm vòng vẽ).
    private func refreshPreviews() {
        guard previewWatchers > 0 else { return }
        for (id, entry) in running {
            guard let frame = entry.publisher?.latestFrame else {
                if previews[id] != nil { previews[id] = nil }
                continue
            }
            let box = PreviewFrame(buffer: frame)
            previewQueue.async { [weak self] in
                var image: CGImage?
                guard VTCreateCGImageFromCVPixelBuffer(box.buffer, options: nil, imageOut: &image) == noErr,
                    let image
                else { return }
                let result = PreviewImage(image: image)
                Task { @MainActor [weak self] in
                    guard let self, self.previewWatchers > 0, self.running[id] != nil else { return }
                    self.previews[id] = result.image
                }
            }
        }
    }

    private func observeGovernor() {
        guard running.values.contains(where: \.active) else {
            if tier != .full {
                governor.reset(now: now)
                tier = governor.tier
            }
            return
        }
        if governor.observe(pressure: pressure(), now: now) {
            tier = governor.tier
            logger.info("Bộ canh hình chia sẻ: bậc \(String(describing: self.tier), privacy: .public)")
            refreshRates()
        }
    }

    /// Bậc đổi: gắn lại đầu ra bề mặt với nhịp mới (giữ máy chủ Syphon, app nhận không mất nguồn).
    private func refreshRates() {
        for id in running.keys {
            guard let entry = running[id], entry.publisher != nil else { continue }
            let rate = tier.frameRate(chosen: entry.plan.frameRate)
            if rate > 0, entry.attachedRate != rate {
                attachSurface(id, rate: rate)
            }
            updateActive(id)
        }
    }

    private func updateActive(_ id: String) {
        guard var entry = running[id], let engine else { return }
        let receiving = entry.publisher?.hasClients ?? false
        let active = receiving && tier != .paused && entry.attachedRate != nil
        if active != entry.active {
            entry.active = active
            running[id] = entry
            engine.setSurfaceOutputActive(OutputID(id), active)
            logger.info("Hình chia sẻ \(id, privacy: .public) \(active ? "chạy" : "dừng", privacy: .public)")
        }
    }

    // MARK: - Mở, gỡ

    private func open(_ id: String) {
        guard var entry = running[id] else { return }
        switch SyphonPublisher.make(name: entry.plan.serverName) {
        case .success(let publisher):
            entry.publisher = publisher
            entry.failures = 0
            entry.retryAt = nil
            running[id] = entry
            attachSurface(id, rate: max(1, tier.frameRate(chosen: entry.plan.frameRate)))
        case .failure(let error):
            let delay = Self.retryDelays[min(entry.failures, Self.retryDelays.count - 1)]
            entry.failures += 1
            entry.retryAt = ContinuousClock.now + delay
            running[id] = entry
            logger.error(
                "Không mở được máy chủ Syphon \(entry.plan.serverName, privacy: .public): \(error.message, privacy: .public)"
            )
        }
    }

    private func retryFailed() {
        let current = ContinuousClock.now
        for (id, entry) in running where entry.publisher == nil {
            if let retryAt = entry.retryAt, retryAt <= current {
                open(id)
            }
        }
    }

    private func attachSurface(_ id: String, rate: Int) {
        guard var entry = running[id], let engine, let publisher = entry.publisher else { return }
        let plan = entry.plan
        do {
            try engine.attachSurfaceOutput(
                id: OutputID(id), role: Self.role(for: plan.target), pixelSize: plan.pixelSize, frameRate: Float(rate),
                fill: plan.fill
            ) { buffer, _ in
                publisher.send(buffer)
            }
            entry.attachedRate = rate
            entry.active = false
        } catch {
            entry.attachedRate = nil
            entry.active = false
            logger.error(
                "Không gắn được đầu ra hình chia sẻ \(id, privacy: .public): \(String(describing: error), privacy: .public)"
            )
        }
        running[id] = entry
    }

    private func remove(_ id: String) {
        guard let entry = running.removeValue(forKey: id) else { return }
        previews[id] = nil
        if entry.attachedRate != nil {
            engine?.detachOutput(OutputID(id))
        }
        entry.publisher?.stop()
    }

    private func publishStatuses() {
        var next: [String: Status] = [:]
        for (id, entry) in running {
            next[id] = Status(
                serverName: entry.plan.serverName, receiving: entry.publisher?.hasClients ?? false,
                failed: entry.publisher == nil)
        }
        if next != statuses {
            statuses = next
        }
    }

    /// Vai của lõi dựng hình cho một đầu ra của lõi trình chiếu (cùng tên).
    nonisolated static func role(for target: OutputTarget) -> OutputRole {
        switch target {
        case .program: return .program
        case .stage: return .stage
        case .broadcast: return .broadcast
        }
    }
}

/// Đệm khung gửi sang hàng đợi xem trước; chỉ đọc.
private final class PreviewFrame: @unchecked Sendable {
    let buffer: CVPixelBuffer
    init(buffer: CVPixelBuffer) { self.buffer = buffer }
}

/// Ảnh xem trước trả về luồng chính; `CGImage` không đổi sau khi tạo.
private struct PreviewImage: @unchecked Sendable {
    let image: CGImage
}

extension AppEnvironment {
    /// Bật hoặc tắt Chia sẻ hình (Bảng lệnh ⌘K). Bật lần đầu mà chưa có hình nào thì thêm hình "Lời trong suốt".
    func toggleSharedOutputs() {
        settings.value.sharedOutputs.enabled.toggle()
        if settings.value.sharedOutputs.outputs.isEmpty {
            settings.value.sharedOutputs.outputs = [SharedOutputSettings.suggestedOutput(index: 0)]
        }
        sharedOutputs.apply()
    }
}
