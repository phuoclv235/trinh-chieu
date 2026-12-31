import CoreGraphics
import Foundation
import ScreenCaptureKit
import os

/// Quyền Ghi màn hình, đọc đúng cả khi bạn vừa bật công tắc trong Cài đặt hệ thống lúc app đang chạy.
///
/// `CGPreflightScreenCaptureAccess()` giữ kết quả theo tiến trình: bật quyền khi app đang mở thì nó vẫn trả `false`
/// tới khi app mở lại, nên app cứ nhắc "Chưa có quyền" dù công tắc đã bật (Phuoc báo 30/12). ScreenCaptureKit thì hỏi
/// lại hệ thống mỗi lần gọi: một lần liệt kê nội dung thành công là bằng chứng chắc chắn đã có quyền.
///
/// - ``isGranted``: đọc nhanh, không gọi ScreenCaptureKit (dùng cho giao diện, Kiểm tra trước buổi nhóm).
/// - ``confirm()``: khi preflight còn `false`, thử liệt kê nội dung (có thời hạn, giãn ít nhất ``probeIntervalSeconds``
///   giữa hai lần thử) để nhận quyền mới mà không cần mở lại app.
/// - ``noteSucceeded()``: mọi lời gọi ScreenCaptureKit thành công ở nơi khác báo vào đây.
public enum ScreenCaptureAccess {
    /// Hai lần thử liệt kê khi chưa có quyền cách nhau ít nhất chừng này giây (vòng thử lại của nguồn là 5 giây).
    public static let probeIntervalSeconds = 10.0

    private struct State {
        var confirmed = false
        var lastProbe: Double?
    }

    private static let state = OSAllocatedUnfairLock(initialState: State())
    private static let logger = Logger(.input, "ScreenCaptureAccess")

    /// Đã có quyền: theo macOS, hoặc ScreenCaptureKit đã chạy được trong phiên này.
    public static var isGranted: Bool {
        state.withLock { $0.confirmed } || CGPreflightScreenCaptureAccess()
    }

    /// Một lời gọi ScreenCaptureKit vừa thành công: chắc chắn đã có quyền tới khi app thoát.
    public static func noteSucceeded() {
        let changed = state.withLock { current -> Bool in
            defer { current.confirmed = true }
            return !current.confirmed
        }
        if changed && !CGPreflightScreenCaptureAccess() {
            logger.info("Quyền Ghi màn hình có hiệu lực, preflight của macOS chưa cập nhật")
        }
    }

    /// Đã có quyền chưa, kể cả quyền vừa bật lúc app đang chạy. Không chặn luồng gọi: liệt kê chạy ở nền, hết hạn
    /// 5 giây thì coi như chưa có. `userInitiated`: bạn vừa bấm nút (Nguồn Zoom, Tiếp), thử ngay, không chờ giãn cách
    /// của vòng thử lại nền.
    public static func confirm(userInitiated: Bool = false) async -> Bool {
        if isGranted { return true }
        let now = ProcessInfo.processInfo.systemUptime
        let shouldProbe = state.withLock { current -> Bool in
            if !userInitiated, let last = current.lastProbe, now - last < probeIntervalSeconds { return false }
            current.lastProbe = now
            return true
        }
        guard shouldProbe else { return false }
        do {
            _ = try await ScreenCaptureCall.run(seconds: 5) {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, any Error>) in
                    SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: true) {
                        @Sendable content, error in
                        if content != nil {
                            continuation.resume(returning: true)
                        } else {
                            continuation.resume(throwing: error ?? CancellationError())
                        }
                    }
                }
            }
            noteSucceeded()
            return true
        } catch {
            return false
        }
    }
}
