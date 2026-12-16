import Foundation

/// Nhịp chụp khung cho Màn chắn (TR.3 mục 1.3), gọi ở mỗi nhịp vẽ của một đầu ra.
///
/// - Cảnh đứng yên (`settled`): chụp đúng một lần cho mỗi lần đổi cảnh, không chờ nhịp: vẽ theo yêu cầu có thể
///   không còn nhịp nào sau khung đứng yên.
/// - Đang chuyển động (hoà tan, video, Nguồn vào): tối đa một lần mỗi `animatedInterval`.
/// - Lần chụp trước chưa chép xong (`busy`): bỏ lần này, không xếp hàng.
public struct CurtainCapturePacer: Sendable {
    public static let animatedInterval: TimeInterval = 0.2

    private var capturedThisStill = false
    private var lastCapture: TimeInterval?

    public init() {}

    /// Cảnh đổi mà không qua khung chuyển động nào (cắt thẳng giữa hai cảnh đứng yên).
    public mutating func sceneChanged() {
        capturedThisStill = false
    }

    public mutating func shouldCapture(settled: Bool, busy: Bool, now: TimeInterval) -> Bool {
        if !settled { capturedThisStill = false }
        guard !busy else { return false }
        if settled {
            guard !capturedThisStill else { return false }
            capturedThisStill = true
            lastCapture = now
            return true
        }
        // Đồng hồ lùi (không nên xảy ra) thì coi như đã đủ khoảng.
        if let last = lastCapture, now >= last, now - last < Self.animatedInterval { return false }
        lastCapture = now
        return true
    }
}
