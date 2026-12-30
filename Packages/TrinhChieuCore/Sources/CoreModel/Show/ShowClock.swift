import Foundation

/// Đồng hồ của trình chiếu: thời điểm hiện tại và nhịp mỗi giây để màn hình nhắc cập nhật đồng hồ.
/// Test dùng đồng hồ giả.
@MainActor public protocol ShowClock: AnyObject {
    var now: Date { get }
    /// Bắt đầu gọi `handler` mỗi giây. Gọi lại thì thay `handler` cũ.
    func startTicking(_ handler: @escaping @MainActor () -> Void)
    func stopTicking()
    /// Nhịp nhanh, chỉ chạy khi có thứ chuyển động trên màn hình nhắc (lời nhắn nhấp nháy): gọi `handler` mỗi
    /// `interval` giây kể từ lúc gọi. Gọi lại thì thay nhịp cũ. Mặc định không làm gì (đồng hồ giả của test tự gọi).
    func startFastTicking(interval: Double, _ handler: @escaping @MainActor () -> Void)
    func stopFastTicking()
}

extension ShowClock {
    public func startFastTicking(interval: Double, _ handler: @escaping @MainActor () -> Void) {}
    public func stopFastTicking() {}
}

/// Đồng hồ hệ thống, đếm nhịp bằng một `Task` trên luồng chính.
@MainActor public final class SystemShowClock: ShowClock {
    private var tickTask: Task<Void, Never>?
    private var fastTask: Task<Void, Never>?

    public init() {}

    public var now: Date { Date() }

    public func startTicking(_ handler: @escaping @MainActor () -> Void) {
        tickTask?.cancel()
        tickTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled {
                    return
                }
                handler()
            }
        }
    }

    public func stopTicking() {
        tickTask?.cancel()
        tickTask = nil
    }

    public func startFastTicking(interval: Double, _ handler: @escaping @MainActor () -> Void) {
        fastTask?.cancel()
        // Kẹp: giá trị hỏng không thành vòng quay rỗng chiếm luồng chính.
        let step = interval.isFinite ? min(max(interval, 0.05), 5) : 0.5
        let start = ContinuousClock.now
        fastTask = Task { @MainActor in
            var beat = 1
            while !Task.isCancelled {
                // Ngủ tới mốc tuyệt đối: nhịp không trôi dần theo độ trễ của mỗi lần gọi.
                try? await Task.sleep(until: start + .seconds(step * Double(beat)), clock: .continuous)
                if Task.isCancelled {
                    return
                }
                beat += 1
                handler()
            }
        }
    }

    public func stopFastTicking() {
        fastTask?.cancel()
        fastTask = nil
    }
}
