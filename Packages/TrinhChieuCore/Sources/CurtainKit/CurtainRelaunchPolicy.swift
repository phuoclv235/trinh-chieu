import Foundation

/// Màn chắn quyết khi nào mở lại Hệ thống (TR.3 mục 1.5). Kiểu giá trị, không đọc đồng hồ thật: bên gọi đưa `now`
/// (giây, đơn điệu) và gửi `tick` đều đặn (khoảng mỗi giây) để các hạn chờ được xét.
///
/// - `bye`, tắt máy, gói ứng dụng vắng: đóng cửa sổ, thoát, không mở lại nữa.
/// - Ổ cắm đóng mà không có `bye`: giữ hình, mở lại ngay.
/// - Hệ thống mới nối vào rồi sống đủ `crashLoopWindow`: bộ đếm về 0.
/// - Chết lại trước khi sống đủ, hoặc quá `helloTimeout` không thấy `hello`: một lần hỏng; lần mở 2 sau 1 giây,
///   lần 3 sau 3 giây; hỏng tiếp thì thôi, giữ hình, hiện hộp thoại.
/// - Chưa từng có Hệ thống nào nối vào trong `orphanTimeout`: thoát.
public struct CurtainRelaunchPolicy: Sendable {
    public enum Event: Sendable, Equatable {
        /// Hệ thống nối vào và chào (`hello`); mang `crashLoopWindow` của nó.
        case appConnected(crashLoopWindow: TimeInterval)
        case appSaidBye
        case connectionLost
        case tick
        case powerOff
        case bundleMissing
        case userChoseReopen
        case userChoseDismiss
    }

    public enum Action: Sendable, Equatable {
        case relaunch(after: TimeInterval)
        /// Giữ hình đang có trên mọi màn đầu ra.
        case hold
        case showGiveUpAlert
        case closeWindowsAndExit
    }

    public enum Phase: Sendable, Equatable {
        /// Màn chắn vừa chạy, chưa có Hệ thống nào nối vào.
        case waitingForFirstApp(since: TimeInterval)
        case connected(since: TimeInterval)
        /// Đã ra lệnh mở lại, chờ `hello` tới hạn `deadline`.
        case awaitingApp(deadline: TimeInterval)
        /// Đã thôi mở lại; vẫn giữ hình, hộp thoại đang hiện.
        case gaveUp
        case finished
    }

    public static let maxRelaunches = 3
    /// Khoảng chờ trước lần mở thứ 1, 2, 3.
    public static let relaunchDelays: [TimeInterval] = [0, 1, 3]
    public static let helloTimeout: TimeInterval = 20
    public static let orphanTimeout: TimeInterval = 30
    /// Mặc định khi Hệ thống chưa gửi giá trị (bằng `ShowJournal.crashLoopWindow`).
    public static let defaultCrashLoopWindow: TimeInterval = 60

    public private(set) var phase: Phase
    /// Số lần đã mở lại kể từ lần cuối Hệ thống sống đủ `crashLoopWindow`.
    public private(set) var relaunchCount = 0
    public private(set) var crashLoopWindow: TimeInterval

    public init(now: TimeInterval, crashLoopWindow: TimeInterval = defaultCrashLoopWindow) {
        phase = .waitingForFirstApp(since: now)
        self.crashLoopWindow = Self.clampedWindow(crashLoopWindow)
    }

    public mutating func handle(_ event: Event, now: TimeInterval) -> [Action] {
        if phase == .finished { return [] }
        switch event {
        case .appSaidBye, .powerOff, .bundleMissing:
            return finish()
        case .appConnected(let window):
            crashLoopWindow = Self.clampedWindow(window)
            if case .connected = phase { return [] }
            if phase == .gaveUp {
                // Người trực tự mở Hệ thống khi hộp thoại đang hiện: coi như bấm "Mở lại".
                relaunchCount = Self.maxRelaunches - 1
            }
            phase = .connected(since: now)
            return []
        case .connectionLost:
            guard case .connected(let since) = phase else { return [] }
            if now - since >= crashLoopWindow { relaunchCount = 0 }
            return failure(now: now)
        case .tick:
            switch phase {
            case .waitingForFirstApp(let since) where now - since >= Self.orphanTimeout:
                return finish()
            case .connected(let since) where now - since >= crashLoopWindow:
                relaunchCount = 0
                return []
            case .awaitingApp(let deadline) where now >= deadline:
                return failure(now: now)
            default:
                return []
            }
        case .userChoseReopen:
            guard phase == .gaveUp else { return [] }
            // Bộ đếm về 0 nhưng chỉ thử một lần: hỏng tiếp là hộp thoại hiện lại.
            relaunchCount = Self.maxRelaunches - 1
            return relaunch(delay: 0, now: now)
        case .userChoseDismiss:
            guard phase == .gaveUp else { return [] }
            return finish()
        }
    }

    private mutating func failure(now: TimeInterval) -> [Action] {
        guard relaunchCount < Self.maxRelaunches else {
            phase = .gaveUp
            return [.hold, .showGiveUpAlert]
        }
        let delay = Self.relaunchDelays[min(relaunchCount, Self.relaunchDelays.count - 1)]
        return [.hold] + relaunch(delay: delay, now: now)
    }

    private mutating func relaunch(delay: TimeInterval, now: TimeInterval) -> [Action] {
        relaunchCount += 1
        phase = .awaitingApp(deadline: now + delay + Self.helloTimeout)
        return [.relaunch(after: delay)]
    }

    private mutating func finish() -> [Action] {
        phase = .finished
        return [.closeWindowsAndExit]
    }

    private static func clampedWindow(_ value: TimeInterval) -> TimeInterval {
        guard value.isFinite else { return defaultCrashLoopWindow }
        return min(max(value, 1), 3_600)
    }
}
