import CoreModel
import Foundation
import QuartzCore
import os

/// Một lần đầu ra đứng hình: lần vẽ của đầu ra kẹt quá ngưỡng `renderStall` (TR.4 mục 3, vòng dựng hình).
public struct RenderStallEvent: Sendable, Equatable {
    /// Cùng một lần đứng: sự kiện lúc bắt đầu và lúc hết mang cùng `id`.
    public let id: UUID
    public let output: OutputID
    public let role: OutputRole
    /// Mốc bắt đầu kẹt (`CACurrentMediaTime`).
    public let startedAt: CFTimeInterval
    /// Thời lượng (giây); `nil` khi còn đang kẹt.
    public let duration: Double?

    public var hasEnded: Bool { duration != nil }
}

/// Một lần macOS ngừng gọi nhịp vẽ của một đầu ra còn gắn quá ``RenderStallMonitor/tickGapThreshold``.
struct RenderTickGap: Sendable, Equatable {
    let output: OutputID
    let role: OutputRole
    /// Nhịp cuối trước khi ngừng (`CACurrentMediaTime`).
    let lastTickAt: CFTimeInterval
    /// Khoảng ngừng (giây); `nil` khi còn đang ngừng.
    let duration: Double?
}

/// Canh vòng vẽ của các đầu ra màn hình (LED, màn hình nhắc, cửa sổ phát): một lần vẽ chạy quá `limits.renderStall`
/// (0,5 giây) là đứng hình, kể cả khi giao diện vẫn chạy bình thường.
///
/// Chỉ đo **lần vẽ kẹt** (luồng vẽ đang ở trong một lần vẽ mà chưa ra), không đo "lâu không có khung mới": đầu ra vẽ
/// theo nhu cầu, màn ngủ hay cảnh đứng yên đều không có khung mà không phải lỗi. GPU kẹt mà luồng vẽ vẫn chạy thì không
/// bắt được (giả định, ghi ở `plans/CHECKLIST.md`).
///
/// Riêng khoảng **mất nhịp màn** (macOS ngừng gọi vòng vẽ dù đầu ra còn gắn, ví dụ khi một màn khác rớt làm cả hệ
/// thống màn hình đứng) chỉ ghi nhật ký, không báo người dùng: màn ngủ cũng mất nhịp mà không phải lỗi. Dòng này phân
/// biệt "macOS ngừng nhịp" với "vòng vẽ của app kẹt" khi màn đứng hình.
///
/// Lấy mẫu 10 lần mỗi giây trên hàng đợi riêng, chỉ khi có đầu ra; đọc số nguyên tử của vòng vẽ, không khoá vòng vẽ.
/// `onEvent` gọi trên hàng đợi đó: lúc vượt ngưỡng (còn kẹt, để ghi kể cả khi không bao giờ hết) và lúc hết.
public final class RenderStallMonitor: @unchecked Sendable {
    static let sampleInterval: DispatchTimeInterval = .milliseconds(100)
    /// Mất nhịp màn từ ngưỡng này (giây) thì ghi nhật ký.
    static let tickGapThreshold: CFTimeInterval = 1

    private struct Watched {
        let role: OutputRole
        let busySince: @Sendable () -> CFTimeInterval?
        let lastTickAt: @Sendable () -> CFTimeInterval?
        var detector: RenderStallDetector
        var episode: UUID?
        /// Nhịp cuối của khoảng mất nhịp đang mở; `nil` khi nhịp đều.
        var gapSince: CFTimeInterval?
    }

    private let queue = DispatchQueue(label: "TrinhChieu.RenderStallMonitor", qos: .utility)
    private let limits: StallLimits
    private let now: @Sendable () -> CFTimeInterval
    /// Chỉ đụng trên `queue`.
    private var watched: [OutputID: Watched] = [:]
    private var timer: (any DispatchSourceTimer)?
    private let handler = OSAllocatedUnfairLock<(@Sendable (RenderStallEvent) -> Void)?>(initialState: nil)
    private let gapHandler = OSAllocatedUnfairLock<(@Sendable (RenderTickGap) -> Void)?>(initialState: nil)
    private let logger = Logger(.render, "RenderStallMonitor")

    public init(limits: StallLimits = .standard, now: @escaping @Sendable () -> CFTimeInterval = CACurrentMediaTime) {
        self.limits = limits
        self.now = now
    }

    /// Nơi nhận sự kiện (gọi trên hàng đợi của bộ canh).
    public var onEvent: (@Sendable (RenderStallEvent) -> Void)? {
        get { handler.withLock { $0 } }
        set { handler.withLock { $0 = newValue } }
    }

    /// Nhận khoảng mất nhịp màn (test); nhật ký vẫn ghi dù không có ai nhận.
    var onTickGap: (@Sendable (RenderTickGap) -> Void)? {
        get { gapHandler.withLock { $0 } }
        set { gapHandler.withLock { $0 = newValue } }
    }

    /// Canh một đầu ra; `busySince` trả mốc bắt đầu lần vẽ đang chạy, `nil` khi rảnh; `lastTickAt` trả nhịp màn gần
    /// nhất, `nil` khi chưa có nhịp nào (không canh mất nhịp).
    func watch(
        _ id: OutputID, role: OutputRole, busySince: @escaping @Sendable () -> CFTimeInterval?,
        lastTickAt: @escaping @Sendable () -> CFTimeInterval? = { nil }
    ) {
        let limits = limits
        queue.async { [self] in
            watched[id] = Watched(
                role: role, busySince: busySince, lastTickAt: lastTickAt, detector: RenderStallDetector(limits: limits))
            startTimerIfNeeded()
        }
    }

    /// Thôi canh một đầu ra (gỡ đầu ra). Lần đứng đang mở được đóng với thời lượng tới lúc gỡ.
    func unwatch(_ id: OutputID) {
        queue.async { [self] in
            if let entry = watched.removeValue(forKey: id) {
                // Đầu ra bị gỡ khi đang kẹt hay mất nhịp: đóng lại để nhật ký không treo một dòng chưa có thời lượng.
                let current = now()
                if let since = entry.gapSince {
                    emitGap(
                        RenderTickGap(output: id, role: entry.role, lastTickAt: since, duration: current - since))
                }
                if let episode = entry.episode {
                    var detector = entry.detector
                    for event in detector.observe(lastFrameAt: current, isExpectingFrames: false, now: current) {
                        emit(event, id: id, role: entry.role, episode: episode)
                    }
                }
            }
            if watched.isEmpty {
                timer?.cancel()
                timer = nil
            }
        }
    }

    /// Lần vẽ đang chạy lâu nhất trong các đầu ra của `role` đã chạy bao nhiêu giây; 0 khi rảnh hay không có đầu ra nào
    /// của vai đó. Nhịp tim của máy chính (TM.11) đọc mỗi giây. Gọi từ hàng đợi nền: chờ một mẫu đang lấy (vài micrô
    /// giây), không khoá vòng vẽ.
    public func stuckSeconds(role: OutputRole) -> Double {
        queue.sync {
            let current = now()
            return watched.values.filter { $0.role == role }.compactMap { $0.busySince() }
                .map { max(current - $0, 0) }.max() ?? 0
        }
    }

    /// Lấy một mẫu cho mọi đầu ra (bộ hẹn giờ gọi; test gọi thẳng qua ``sampleNow()``).
    private func sample() {
        let current = now()
        for (id, var entry) in watched {
            let busy = entry.busySince()
            let events = entry.detector.observe(
                lastFrameAt: busy ?? current, isExpectingFrames: busy != nil, now: current)
            for event in events {
                switch event {
                case .began:
                    let episode = UUID()
                    entry.episode = episode
                    emit(event, id: id, role: entry.role, episode: episode)
                case .ended:
                    emit(event, id: id, role: entry.role, episode: entry.episode ?? UUID())
                    entry.episode = nil
                }
            }
            observeTicks(id, entry: &entry, now: current)
            watched[id] = entry
        }
    }

    /// Mở, đóng khoảng mất nhịp. Lần vẽ đang chạy thì không tính: đó là `renderStall`.
    private func observeTicks(_ id: OutputID, entry: inout Watched, now current: CFTimeInterval) {
        guard let tick = entry.lastTickAt() else { return }
        if let since = entry.gapSince {
            guard tick > since else { return }
            entry.gapSince = nil
            emitGap(RenderTickGap(output: id, role: entry.role, lastTickAt: since, duration: tick - since))
        } else if entry.busySince() == nil, current - tick >= Self.tickGapThreshold {
            entry.gapSince = tick
            emitGap(RenderTickGap(output: id, role: entry.role, lastTickAt: tick, duration: nil))
        }
    }

    private func emitGap(_ gap: RenderTickGap) {
        let name = "\(gap.role.rawValue) \(gap.output.rawValue)"
        if let duration = gap.duration {
            let seconds = String(format: "%.1f", duration)
            logger.notice("Nhịp màn \(name, privacy: .public): có lại hoặc đã gỡ sau \(seconds, privacy: .public) giây")
        } else {
            logger.notice("Nhịp màn \(name, privacy: .public): macOS ngừng gọi vẽ quá 1 giây")
        }
        gapHandler.withLock { $0 }?(gap)
    }

    /// Lấy mẫu ngay và chờ xong (test).
    func sampleNow() {
        queue.sync { sample() }
    }

    private func emit(_ event: StallEvent, id: OutputID, role: OutputRole, episode: UUID) {
        let output: RenderStallEvent
        switch event {
        case .began(_, let startedAt):
            output = RenderStallEvent(id: episode, output: id, role: role, startedAt: startedAt, duration: nil)
        case .ended(_, let startedAt, let duration):
            output = RenderStallEvent(id: episode, output: id, role: role, startedAt: startedAt, duration: duration)
        }
        handler.withLock { $0 }?(output)
    }

    private func startTimerIfNeeded() {
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(
            deadline: .now() + Self.sampleInterval, repeating: Self.sampleInterval, leeway: .milliseconds(20))
        source.setEventHandler { [weak self] in self?.sample() }
        source.resume()
        timer = source
    }
}
