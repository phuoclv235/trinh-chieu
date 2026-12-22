import CoreFoundation
import CoreModel
import Darwin
import Foundation
import Synchronization

/// Mốc bận, rảnh của luồng chính (TR.4 PR 2), ghi bằng số nguyên tử: luồng chính ghi, luồng canh đọc, không khoá.
/// Đơn vị là nano giây theo đồng hồ thức (`CLOCK_UPTIME_RAW`, không chạy khi máy ngủ); 0 là chưa có.
final class MainThreadBeacon: Sendable {
    /// Mốc vòng chạy chính bắt đầu phần việc hiện tại; 0 khi đang nghỉ.
    let busySince = Atomic<UInt64>(0)
    /// Mốc vòng chạy chính về nghỉ gần nhất.
    let lastBusyEnded = Atomic<UInt64>(0)

    /// Luồng chính đã bận liên tục bao nhiêu mili giây; 0 khi đang nghỉ. Đọc được từ mọi luồng (nhịp tim của máy chính,
    /// TM.11).
    var busyMilliseconds: Int {
        let since = busySince.load(ordering: .relaxed)
        let now = Self.uptimeNanoseconds()
        guard since > 0, now > since else { return 0 }
        return Int((now - since) / 1_000_000)
    }

    static func uptimeNanoseconds() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
    }

    static func continuousNanoseconds() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
    }
}

/// Bộ canh luồng chính (TR.4 PR 2, phương án 1.1 B).
///
/// - Hai `CFRunLoopObserver` trên vòng chạy chính (chế độ chung: thường, kéo chuột, mở menu, hộp thoại): một chạy
///   **đầu tiên** ở mọi bước của vòng (thức dậy, trước hẹn giờ, trước nguồn, vào, ra) ghi mốc bắt đầu bận; một chạy
///   **cuối cùng** trước khi vòng về nghỉ (sau cả lượt vẽ của Core Animation) ghi mốc rảnh. Không đánh thức luồng chính
///   thêm lần nào; mỗi bước tốn một lần đọc đồng hồ và một lần ghi số nguyên tử.
/// - Một hẹn giờ `DispatchSourceTimer` ưu tiên thấp, mỗi 50 ms, đọc hai mốc, đưa vào ``WatchdogSampler`` (bỏ mẫu khi
///   máy vừa ngủ hoặc trình gỡ lỗi dừng chương trình). Nhịp không có phát hiện thì không cấp phát gì.
/// - Có phát hiện thì gọi `onFinding` **trên luồng canh** (luồng chính có thể đang treo): bên nhận phải trả về ngay.
final class MainThreadWatchdog: @unchecked Sendable {
    typealias Handler = @Sendable (_ finding: WatchdogFinding, _ startedAt: Date) -> Void

    let beacon: MainThreadBeacon
    private let queue = DispatchQueue(label: "TrinhChieu.MainThreadWatchdog", qos: .utility)
    private let onFinding: Handler
    /// Gọi định kỳ khi đã có `hitch` chờ gộp, để bản gộp được ghi sau khi hết cửa sổ 10 giây.
    private let onIdleFlush: @Sendable () -> Void

    // Chỉ đụng trên luồng chính.
    private var observers: [CFRunLoopObserver] = []
    private var timer: (any DispatchSourceTimer)?

    // Chỉ đụng trên `queue`.
    private var sampler = WatchdogSampler()
    private var lastHitchAt: TimeInterval?

    init(
        beacon: MainThreadBeacon = MainThreadBeacon(), onFinding: @escaping Handler,
        onIdleFlush: @escaping @Sendable () -> Void
    ) {
        self.beacon = beacon
        self.onFinding = onFinding
        self.onIdleFlush = onIdleFlush
    }

    /// Gắn bộ quan sát và bật luồng canh. Gọi một lần trên luồng chính.
    @MainActor func start() {
        guard observers.isEmpty, timer == nil else { return }
        guard let made = Self.makeObservers(beacon) else { return }
        // Luồng chính đang chạy đúng đoạn này: tính là bận từ bây giờ.
        beacon.busySince.store(MainThreadBeacon.uptimeNanoseconds(), ordering: .relaxed)
        for observer in made {
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
        observers = made
        timer = makeTimer()
    }

    /// Tạo hai bộ quan sát. Hàm không gắn với actor nào: khối lệnh bên trong không mang giả định chạy trên actor.
    private static func makeObservers(_ beacon: MainThreadBeacon) -> [CFRunLoopObserver]? {
        let busyActivities: CFRunLoopActivity = [.entry, .beforeTimers, .beforeSources, .afterWaiting, .exit]
        let busy = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, busyActivities.rawValue, true, CFIndex.min
        ) { _, _ in
            beacon.busySince.store(MainThreadBeacon.uptimeNanoseconds(), ordering: .relaxed)
        }
        let idle = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max
        ) { _, _ in
            beacon.lastBusyEnded.store(MainThreadBeacon.uptimeNanoseconds(), ordering: .relaxed)
            beacon.busySince.store(0, ordering: .relaxed)
        }
        guard let busy, let idle else { return nil }
        return [busy, idle]
    }

    /// Hẹn giờ của luồng canh. Hàm không gắn với actor nào: khối lệnh chạy trên `queue`, không phải luồng chính.
    private func makeTimer() -> any DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(flags: [], queue: queue)
        let interval = DispatchTimeInterval.milliseconds(Int(WatchdogSampler.interval * 1000))
        timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(20))
        timer.setEventHandler { [weak self] in
            self?.tick()
        }
        timer.resume()
        return timer
    }

    /// Gỡ bộ quan sát và dừng luồng canh (khi thoát).
    @MainActor func stop() {
        timer?.cancel()
        timer = nil
        for observer in observers {
            CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
            CFRunLoopObserverInvalidate(observer)
        }
        observers = []
    }

    /// Một nhịp của luồng canh (trên `queue`).
    private func tick() {
        let uptime = Self.seconds(MainThreadBeacon.uptimeNanoseconds())
        let continuous = Self.seconds(MainThreadBeacon.continuousNanoseconds())
        let busy = beacon.busySince.load(ordering: .relaxed)
        let ended = beacon.lastBusyEnded.load(ordering: .relaxed)
        let findings = sampler.sample(
            busySince: busy == 0 ? nil : Self.seconds(busy),
            lastBusyEnded: ended == 0 ? nil : Self.seconds(ended),
            uptime: uptime, continuous: continuous)
        if !findings.isEmpty {
            let wallNow = Date()
            for finding in findings {
                if finding.kind == .hitch {
                    lastHitchAt = uptime
                }
                onFinding(finding, wallNow.addingTimeInterval(finding.startedAt - uptime))
            }
        }
        if let lastHitchAt, uptime - lastHitchAt > IncidentThrottle.mergeWindow + 0.5 {
            self.lastHitchAt = nil
            onIdleFlush()
        }
    }

    private static func seconds(_ nanoseconds: UInt64) -> TimeInterval {
        TimeInterval(nanoseconds) / 1_000_000_000
    }
}
