import Foundation

/// Giấc ngủ của các vòng chép ở nền (``NodeMediaSyncer``, ``StandbyLibrarySyncer``): ngủ tới hết giờ, tới khi có việc mới
/// (`wake`), hoặc tới khi bị huỷ. Gọi `wake` lúc chưa ai ngủ thì giấc kế tiếp về ngay, không lỡ việc. Mỗi vòng một bộ.
final class NodeWakeSignal: @unchecked Sendable {
    /// Trần một giấc ngủ (giây).
    static let maxSleep: TimeInterval = 3_600

    private let lock = NSLock()
    private var waiter: CheckedContinuation<Void, Never>?
    private var pending = false

    func wake() {
        lock.lock()
        let current = waiter
        waiter = nil
        pending = current == nil
        lock.unlock()
        current?.resume()
    }

    func sleep(seconds: TimeInterval) async {
        let bounded = seconds.isFinite ? min(max(seconds, 0), Self.maxSleep) : Self.maxSleep
        let timer = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(bounded * 1_000_000_000))
            if !Task.isCancelled {
                self?.wake()
            }
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { park($0) }
        } onCancel: {
            wake()
        }
        timer.cancel()
    }

    private func park(_ continuation: CheckedContinuation<Void, Never>) {
        lock.lock()
        let previous = waiter
        let ready = pending
        pending = false
        waiter = ready ? nil : continuation
        lock.unlock()
        previous?.resume()
        if ready {
            continuation.resume()
        }
    }
}
