import CoreModel
import Darwin
import Foundation
import LibraryStore
import RenderEngine
import os

/// Bộ đo sức khoẻ (TR.9 mục 3.4): mỗi 10 giây, ở hàng đợi nền, đo bộ nhớ (`phys_footprint`), CPU, nhiệt, đĩa trống của
/// ổ thư viện và khung rớt từng đầu ra; ghi `suc-khoe/<ngày>.jsonl` và đưa qua ``HealthWatch`` để báo bộ nhớ tăng đều,
/// ổ gần đầy, máy nóng.
///
/// Ngân sách của chính bộ đo: dưới 0,3% CPU, dưới 5 MB (mỗi lần đo là vài lời gọi hệ thống). Không đụng luồng chính:
/// khung rớt được cộng dồn dưới khoá ngắn từ vòng thống kê của lõi dựng hình. Ổ thư viện là ổ mạng bị treo thì chỉ
/// hàng đợi của bộ đo chờ; lần đo kế bị bỏ qua, không xếp chồng.
final class HealthSampler: @unchecked Sendable {
    static let interval: TimeInterval = 10

    private struct Shared {
        var dropped: [String: Int] = [:]
        var diskURL: URL?
        /// Số đo 10 phút gần nhất, cho Bảng Tình trạng (không đọc lại đĩa).
        var recent: [HealthSample] = []
    }

    /// Số số đo giữ trong bộ nhớ: 10 phút.
    static let recentLimit = 60

    private let log: HealthLog
    private let queue = DispatchQueue(label: "TrinhChieu.HealthSampler", qos: .utility)
    private let shared = OSAllocatedUnfairLock(initialState: Shared())
    private let onEvents: @Sendable ([DiagnosticEvent]) -> Void
    private let logger = Logger(.diag, "HealthSampler")

    // Chỉ đụng trên `queue`.
    private var timer: DispatchSourceTimer?
    private var watch = HealthWatch(physicalMemory: ProcessInfo.processInfo.physicalMemory)
    private var lastCPU: Double?
    private var lastUptime: Double?
    private var busy = false

    /// - Parameter onEvents: sự kiện bộ đo sinh ra (bộ nhớ tăng đều, ổ gần đầy, máy nóng), gọi trên hàng đợi nền.
    init(log: HealthLog, onEvents: @escaping @Sendable ([DiagnosticEvent]) -> Void) {
        self.log = log
        self.onEvents = onEvents
    }

    func start() {
        let tick: @Sendable () -> Void = { [weak self] in self?.sample() }
        queue.async {
            guard self.timer == nil else { return }
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now() + Self.interval, repeating: Self.interval, leeway: .seconds(1))
            timer.setEventHandler(handler: tick)
            timer.resume()
            self.timer = timer
            self.lastCPU = Self.cpuSeconds()
            self.lastUptime = ProcessInfo.processInfo.systemUptime
        }
    }

    func stop() {
        queue.async {
            self.timer?.cancel()
            self.timer = nil
        }
    }

    /// Ổ để đo chỗ trống: thư mục thư viện đang mở.
    func setDiskFolder(_ url: URL?) {
        shared.withLock { $0.diskURL = url }
    }

    /// Cộng khung rớt của một giây thống kê (gọi từ vòng thống kê, rất nhẹ).
    func record(_ statistics: RenderStatistics) {
        guard statistics.outputs.contains(where: { $0.droppedFrames > 0 }) else { return }
        shared.withLock { state in
            for output in statistics.outputs where output.droppedFrames > 0 {
                let (sum, overflow) = state.dropped[output.role.rawValue, default: 0]
                    .addingReportingOverflow(output.droppedFrames)
                state.dropped[output.role.rawValue] = overflow ? .max : sum
            }
        }
    }

    /// Số đo 10 phút gần nhất, cũ trước (Bảng Tình trạng đọc mỗi 2 giây, chỉ một khoá ngắn).
    func recentSamples() -> [HealthSample] {
        shared.withLock { $0.recent }
    }

    // MARK: - Trên `queue`

    private func sample() {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let now = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        let cpu = Self.cpuSeconds()
        var cpuPercent: Double?
        if let lastCPU, let lastUptime, uptime > lastUptime {
            cpuPercent = (cpu - lastCPU) / (uptime - lastUptime) * 100
        }
        lastCPU = cpu
        lastUptime = uptime
        let taken = shared.withLock { state -> (dropped: [String: Int], disk: URL?) in
            defer { state.dropped = [:] }
            return (state.dropped, state.diskURL)
        }
        let sample = HealthSample(
            at: now, footprintMB: Self.footprintMB() ?? 0, cpuPercent: cpuPercent,
            thermal: Self.thermal(ProcessInfo.processInfo.thermalState), diskFreeGB: taken.disk.flatMap(Self.freeGB),
            droppedFrames: taken.dropped)
        log.record(sample)
        shared.withLock { state in
            state.recent.append(sample)
            if state.recent.count > Self.recentLimit { state.recent.removeFirst(state.recent.count - Self.recentLimit) }
        }
        let events = watch.observe(sample)
        if !events.isEmpty {
            for event in events { logger.warning("Sức khoẻ máy: \(event.code.rawValue, privacy: .public)") }
            onEvents(events)
        }
    }

    static func cpuSeconds() -> Double {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else { return 0 }
        let user = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1_000_000
        let system = Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1_000_000
        return user + system
    }

    /// `phys_footprint` của tiến trình này (như Activity Monitor), MB; `nil` khi không đọc được.
    static func footprintMB() -> Double? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? Double(info.ri_phys_footprint) / 1_048_576 : nil
    }

    static func thermal(_ state: ProcessInfo.ThermalState) -> ThermalLevel? {
        switch state {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return nil
        }
    }

    static func freeGB(_ url: URL) -> Double? {
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
            let bytes = values.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return Double(bytes) / 1_000_000_000
    }
}
