import Foundation

/// Dáng của một lớp ở một thời điểm trong chuyển động riêng (TB.5, ``LayerMotion``): dời, phóng quanh tâm vùng lớp, độ
/// đục và vùng cắt. Phép tính thuần để lõi dựng hình chỉ việc áp, và để kiểm được trên Linux.
public struct LayerMotionPose: Sendable, Equatable {
    /// Lớp đang tới (`incoming`) hay đang đi (`outgoing`) trong một lần đổi.
    public enum Role: Sendable, Equatable {
        case incoming
        case outgoing
    }

    /// Dời theo trục dọc, cùng đơn vị với vùng lớp (dương là xuống).
    public var offsetY: Double
    /// Phóng quanh tâm vùng lớp; 1 là giữ nguyên.
    public var scale: Double
    /// 0...1.
    public var opacity: Double
    /// Cắt trong vùng lớp (Cuộn): số cũ và mới trượt trong khung ô, không tràn ra ngoài.
    public var clipsToBounds: Bool

    public init(offsetY: Double = 0, scale: Double = 1, opacity: Double = 1, clipsToBounds: Bool = false) {
        self.offsetY = offsetY
        self.scale = scale
        self.opacity = opacity
        self.clipsToBounds = clipsToBounds
    }

    public static let identity = LayerMotionPose()

    /// Vùng bao các mục `items` (tâm phóng và khung cắt của chuyển động); `nil` khi không có mục hoặc khung không
    /// phải số.
    public static func bounds(of items: [RenderItem]) -> PixelRect? {
        var minX = Double.infinity
        var minY = Double.infinity
        var maxX = -Double.infinity
        var maxY = -Double.infinity
        for item in items {
            let frame = item.frame
            guard frame.x.isFinite, frame.y.isFinite, frame.width.isFinite, frame.height.isFinite else { continue }
            minX = min(minX, frame.x)
            minY = min(minY, frame.y)
            maxX = max(maxX, frame.x + frame.width)
            maxY = max(maxY, frame.y + frame.height)
        }
        guard minX.isFinite, minY.isFinite, maxX >= minX, maxY >= minY else { return nil }
        return PixelRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Vùng `rect` sau khi áp dáng: phóng quanh tâm của `bounds` (vùng cả lớp) rồi dời dọc. Cùng đơn vị với
    /// `offsetY`.
    public func apply(to rect: PixelRect, in bounds: PixelRect) -> PixelRect {
        let centerX = bounds.x + bounds.width / 2
        let centerY = bounds.y + bounds.height / 2
        return PixelRect(
            x: centerX + (rect.x - centerX) * scale,
            y: centerY + (rect.y - centerY) * scale + offsetY,
            width: rect.width * scale,
            height: rect.height * scale)
    }

    /// Dáng lúc tiến độ `progress` (0...1, chưa qua đường cong) của lớp có chiều cao vùng `height`, theo mẫu
    /// `design/countdown-led.html`: Cuộn trượt 105% chiều cao ô kèm mờ, Nảy từ 150% (số cũ gỡ ngay), Phóng từ 82%, Trồi 18% chiều cao.
    public static func pose(
        _ kind: LayerMotion.Kind, role: Role, progress: Double, height: Double
    ) -> LayerMotionPose {
        let t = ease(progress)
        let h = height.isFinite ? max(0, height) : 0
        switch (kind, role) {
        case (.dissolve, .incoming):
            return LayerMotionPose(opacity: t)
        case (.dissolve, .outgoing):
            return LayerMotionPose(opacity: 1 - t)
        case (.roll, .incoming):
            return LayerMotionPose(offsetY: 1.05 * h * (1 - t), opacity: t, clipsToBounds: true)
        case (.roll, .outgoing):
            return LayerMotionPose(offsetY: -1.05 * h * t, opacity: 1 - t, clipsToBounds: true)
        case (.pop, .incoming):
            return LayerMotionPose(scale: 1.5 - 0.5 * t, opacity: t)
        case (.pop, .outgoing):
            // Mẫu gỡ số cũ ngay khi số mới nảy vào.
            return LayerMotionPose(opacity: 0)
        case (.zoom, .incoming):
            return LayerMotionPose(scale: 0.82 + 0.18 * t, opacity: t)
        case (.zoom, .outgoing):
            return LayerMotionPose(scale: 1 - 0.18 * t, opacity: 1 - t)
        case (.rise, .incoming):
            return LayerMotionPose(offsetY: 0.18 * h * (1 - t), opacity: t)
        case (.rise, .outgoing):
            return LayerMotionPose(offsetY: 0.18 * h * t, opacity: 1 - t)
        }
    }

    /// Đường cong `cubic-bezier(0.2, 0.8, 0.2, 1)` của mẫu: nhanh đầu, êm cuối. Vào ngoài 0...1 thì kẹp; không phải
    /// số thì 1 (về đích).
    public static func ease(_ progress: Double) -> Double {
        guard progress.isFinite else { return 1 }
        let x = min(max(progress, 0), 1)
        if x == 0 || x == 1 { return x }
        // Tìm tham số u với Bx(u) = x bằng chia đôi (đủ chính xác, không phụ thuộc đạo hàm).
        let (x1, y1, x2, y2) = (0.2, 0.8, 0.2, 1.0)
        func bezier(_ u: Double, _ a: Double, _ b: Double) -> Double {
            let v = 1 - u
            return 3 * v * v * u * a + 3 * v * u * u * b + u * u * u
        }
        var low = 0.0
        var high = 1.0
        var u = x
        for _ in 0..<32 {
            u = (low + high) / 2
            if bezier(u, x1, x2) < x {
                low = u
            } else {
                high = u
            }
        }
        return bezier(u, y1, y2)
    }
}
