import Foundation

/// Độ rõ hình của từng khung Sân khấu Zoom qua các lần dựng (Phuoc 2026-12-31: "người tham gia tắt cam thì hiện ra thẻ
/// tên nhưng mà mặt của người đó ở trên thẻ tên 1-2s rồi mới chuyển thành tên, tôi muốn chuyển liền").
///
/// Trước đây bộ dựng vẽ hình hễ còn khung cuối (``ZoomStreamWatch/holdLastFrame`` giữ 5 giây để chống nháy khi mạng
/// chập chờn), không biết người đó đã tắt camera, nên mặt còn nằm trên thẻ tên tới khi khung cuối hết hạn. Giờ tách hai
/// việc: Cầu nối báo tắt camera (`hasVideo` của danh sách người dự) thì hình mờ hẳn trong ``StageVideoFade/cameraOffSeconds``
/// dù còn khung cuối; chỉ rớt khung vì mạng (vẫn báo bật camera) thì giữ khung cuối như cũ, không nháy. Bật camera lại thì
/// thẻ tên đứng chờ, khung hình đầu tiên tới là hình rõ dần trong ``StageVideoFade/firstFrameSeconds``.
///
/// Hàm thuần của thời gian (giây, đồng hồ của hàng đợi dựng), kiểm được trên Linux. Một bộ dựng giữ một giá trị, chỉ
/// gọi từ hàng đợi dựng của nó.
public struct StageVideoLevels: Sendable, Equatable {
    private var levels: [StageTileID: Double] = [:]
    private var lastTime: Double?

    public init() {}

    /// Số khung đang theo dõi (cho test).
    public var count: Int { levels.count }

    /// Độ rõ hình (0: chỉ thẻ tên, 1: chỉ hình) của các khung `tiles` lúc `now`. `wantsVideo`: người dự còn bật camera
    /// (màn chia sẻ luôn `true`); `hasFrame`: đang có khung hình để vẽ. Khung không còn trong `tiles` thì quên.
    ///
    /// Khung mới xuất hiện (lướt trang, đổi bố cục) mà đã có hình thì hiện hình ngay: khung đó tự mờ rõ theo lần chuyển.
    public mutating func advance(
        _ tiles: [(id: StageTileID, wantsVideo: Bool, hasFrame: Bool)], now: Double
    ) -> [StageTileID: Double] {
        let elapsed = lastTime.map { now - $0 }.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 0
        lastTime = now.isFinite ? now : lastTime
        var next: [StageTileID: Double] = [:]
        for tile in tiles {
            let target: Double = tile.wantsVideo && tile.hasFrame ? 1 : 0
            let level: Double
            if let current = levels[tile.id] {
                level = Self.step(current, toward: target, elapsed: elapsed)
            } else {
                level = target
            }
            // Không còn khung để vẽ thì không có gì để mờ dần: về thẻ tên ngay.
            next[tile.id] = tile.hasFrame ? level : 0
        }
        levels = next
        return next
    }

    /// Một bước tới đích: lên theo ``StageVideoFade/firstFrameSeconds``, xuống theo ``StageVideoFade/cameraOffSeconds``.
    static func step(_ current: Double, toward target: Double, elapsed: Double) -> Double {
        guard current.isFinite else { return target }
        if target > current {
            let rate = StageVideoFade.firstFrameSeconds > 0 ? elapsed / StageVideoFade.firstFrameSeconds : 1
            return min(target, current + rate)
        }
        if target < current {
            let rate = StageVideoFade.cameraOffSeconds > 0 ? elapsed / StageVideoFade.cameraOffSeconds : 1
            return max(target, current - rate)
        }
        return current
    }

    /// Còn khung đang đổi độ rõ (bộ dựng cần vẽ tiếp dù không có gì khác đổi).
    public var isFading: Bool {
        levels.values.contains { $0 > 0.001 && $0 < 0.999 }
    }
}
