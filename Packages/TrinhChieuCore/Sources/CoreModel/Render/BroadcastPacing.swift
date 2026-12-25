import Foundation

/// Nhịp vẽ riêng của Cửa sổ phát (TR.7, biện pháp B2): Zoom chia sẻ màn thường không gửi quá 30 khung mỗi giây, nên
/// vẽ Cửa sổ phát 60 khung mỗi giây chỉ thêm việc cho Hệ thống và WindowServer.
///
/// Chế độ tự động: 30 khung mỗi giây khi cảnh có chuyển động (video, nguồn vào, chuyển cảnh), 15 khi chỉ có chữ.
/// Lên nhịp ngay khi có chuyển động; xuống nhịp chỉ sau ``settleDelay`` giây không chuyển động, để cảnh đổi trang
/// liên tục không làm nhịp nhảy qua lại. Nhịp luôn là ước của tần số màn (60, 30, 15 trên màn 60 Hz) nên khoảng cách
/// giữa hai khung luôn đều, không giật.
///
/// Kiểu giá trị, không khoá: mỗi Cửa sổ phát giữ một bản trên luồng vẽ của nó.
public struct BroadcastPacing: Sendable, Equatable {
    /// Thiết lập nhịp (thiết lập ẩn cho tới khi có mẫu giao diện được duyệt).
    public enum Mode: String, Sendable, Hashable, Codable, CaseIterable {
        /// 30 khi có chuyển động, 15 khi chỉ có chữ.
        case automatic
        /// Cố định theo tần số màn (như trước TR.7), để so sánh khi đo.
        case full
        case fixed30
        case fixed15
    }

    /// Nhịp khi có chuyển động.
    public static let motionFramesPerSecond = 30
    /// Nhịp khi chỉ có chữ.
    public static let textFramesPerSecond = 15
    /// Số giây không chuyển động trước khi xuống nhịp.
    public static let settleDelay: TimeInterval = 1

    public var mode: Mode
    /// Lần cuối thấy chuyển động (giây, đồng hồ đơn điệu của bên gọi). `nil`: chưa thấy.
    private var lastMotion: TimeInterval?

    public init(mode: Mode = .automatic) {
        self.mode = mode
    }

    /// Nhịp (khung mỗi giây) cho nhịp vẽ hiện tại. `now` là đồng hồ đơn điệu (giây), `displayHz` là tần số màn chứa
    /// Cửa sổ phát. Kết quả không vượt tần số màn và là ước của nó (làm tròn xuống ước gần nhất).
    public mutating func framesPerSecond(
        reasons: Set<SceneActivity.Reason>, now: TimeInterval, displayHz: Int = 60
    ) -> Int {
        let hz = max(1, displayHz)
        let target: Int
        switch mode {
        case .full:
            target = hz
        case .fixed30:
            target = 30
        case .fixed15:
            target = 15
        case .automatic:
            if SceneActivity.hasMotion(reasons) {
                lastMotion = now
                target = Self.motionFramesPerSecond
            } else if let lastMotion, now - lastMotion < Self.settleDelay, now >= lastMotion {
                target = Self.motionFramesPerSecond
            } else {
                target = Self.textFramesPerSecond
            }
        }
        return hz / Self.vsyncStride(framesPerSecond: target, displayHz: hz)
    }

    /// Vẽ mỗi bao nhiêu nhịp màn để được gần `framesPerSecond` nhất mà không vượt (ít nhất 1).
    public static func vsyncStride(framesPerSecond: Int, displayHz: Int) -> Int {
        let hz = max(1, displayHz)
        let fps = min(hz, max(1, framesPerSecond))
        // Làm tròn lên số nhịp, rồi lên tiếp tới ước của tần số màn: 50 Hz xin 30 thì vẽ mỗi 2 nhịp (25 khung),
        // 144 Hz xin 30 thì mỗi 6 nhịp (24 khung).
        // L20: màn 59, 119, 165 Hz không có ước gần (59 là số nguyên tố, tìm tới cùng ra 1 khung mỗi giây). Chỉ tìm
        // ước trong khoảng gấp rưỡi số nhịp; không có thì giữ số nhịp làm tròn lên (nhịp không đều, vẫn không vượt).
        let base = (hz + fps - 1) / fps
        for step in base...max(base, base + base / 2) where hz % step == 0 {
            return step
        }
        return base
    }
}
