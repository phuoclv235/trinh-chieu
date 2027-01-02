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
/// Nhưng khi app chưa có quyền, mỗi lời gọi ScreenCaptureKit làm macOS hiện lại hộp "… would like to record this
/// computer's screen and audio". Vòng thử lại nền từng gọi 10 giây một lần nên hộp hiện mãi (Phuoc báo 02/01/2027).
/// Vì vậy chỉ thử ScreenCaptureKit khi bạn vừa bấm, hoặc lần đầu app quay lại sau khi bạn bấm mở Cài đặt hệ thống.
///
/// - ``isGranted``: đọc nhanh, không gọi ScreenCaptureKit, không bao giờ hiện hộp (vòng thử lại nền, giao diện).
/// - ``confirm(userInitiated:)``: `userInitiated` mới thử liệt kê nội dung (có thời hạn) để nhận quyền mới mà không
///   cần mở lại app; không thì chỉ đọc ``isGranted``.
/// - ``expectGrant()`` và ``confirmAfterSettings()``: bạn bấm mở Cài đặt hệ thống, lần đầu app quay lại thì thử một lần.
/// - ``noteSucceeded()``: mọi lời gọi ScreenCaptureKit thành công ở nơi khác báo vào đây.
public enum ScreenCaptureAccess {
    private struct State {
        var confirmed = false
        var awaitingSettings = false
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
            defer {
                current.confirmed = true
                current.awaitingSettings = false
            }
            return !current.confirmed
        }
        if changed && !CGPreflightScreenCaptureAccess() {
            logger.info("Quyền Ghi màn hình có hiệu lực, preflight của macOS chưa cập nhật")
        }
    }

    /// Bạn vừa bấm mở mục Ghi màn hình trong Cài đặt hệ thống: lần đầu app quay lại thì ``confirmAfterSettings()`` thử
    /// một lần.
    public static func expectGrant() {
        state.withLock { $0.awaitingSettings = true }
    }

    /// Gọi khi app vừa được kích hoạt lại. Chỉ thử ScreenCaptureKit nếu trước đó bạn bấm mở Cài đặt hệ thống (một lần
    /// cho mỗi lần bấm), nên bấm qua lại giữa các app không làm hộp của macOS hiện lặp.
    public static func confirmAfterSettings() async -> Bool {
        if isGranted { return true }
        let armed = state.withLock { current -> Bool in
            defer { current.awaitingSettings = false }
            return current.awaitingSettings
        }
        guard armed else { return false }
        return await confirm(userInitiated: true)
    }

    /// Đã có quyền chưa. `userInitiated` (bạn vừa bấm Nguồn Zoom, Tiếp, Kiểm tra): khi preflight còn `false` thì thử
    /// liệt kê nội dung ở nền, hết hạn 5 giây thì coi như chưa có; có thể làm macOS hiện hộp xin quyền một lần, đúng lúc
    /// bạn vừa bấm. Không `userInitiated` (vòng thử lại nền): chỉ đọc ``isGranted``, không bao giờ hiện hộp.
    public static func confirm(userInitiated: Bool = false) async -> Bool {
        if isGranted { return true }
        guard userInitiated else { return false }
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
