import Foundation

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// Chỗ đỗ cửa sổ trang của Nguồn trang web (TH.1, hướng Phuoc chọn 24/12 "Đỗ trang ngoài màn hình").
///
/// Bản thử PR 0 lượt 4 (đặc tả mục 13): cửa sổ nằm hẳn ngoài mọi màn thì macOS gần như ngừng gửi khung (~2 khung mỗi
/// giây); chạm màn một góc nhỏ thì đủ 60. Nên cửa sổ đỗ **chạm một góc của màn điều khiển** đúng ``overlap`` điểm mỗi
/// chiều, phần còn lại ra ngoài mọi màn. Không bao giờ chạm màn khác (LED, màn nhắc, màn của hình gửi Zoom).
/// Toạ độ theo macOS: gốc dưới trái màn chính, trục y hướng lên.
public enum WebPagePark {
    /// Phần chạm màn mỗi chiều, tính bằng điểm. Lượt 5 (25/12, Mac Studio): chạm 40, 8, 4, 2, 1 điểm đều chụp 58–61
    /// khung mỗi giây; chốt 2 điểm (4 điểm ảnh ở màn Retina) để chừa phần làm tròn. Cửa sổ phải đục (alpha 1): alpha 0
    /// thì không chụp được khung nào.
    public static let overlap = 2.0

    /// Góc của màn điều khiển, theo thứ tự thử: dưới trái trước (Dock của Phuoc ở cạnh trái, góc ít thấy nhất).
    public enum Corner: String, Sendable, CaseIterable {
        case bottomLeft, bottomRight, topLeft, topRight
    }

    /// Khung cửa sổ đỗ cỡ `size` chạm góc `corner` của màn `control`.
    public static func frame(size: CGSize, corner: Corner, control: CGRect, overlap: Double = overlap) -> CGRect {
        let x: Double
        let y: Double
        switch corner {
        case .bottomLeft, .topLeft: x = control.minX - size.width + overlap
        case .bottomRight, .topRight: x = control.maxX - overlap
        }
        switch corner {
        case .bottomLeft, .bottomRight: y = control.minY - size.height + overlap
        case .topLeft, .topRight: y = control.maxY - overlap
        }
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// Khung đỗ cho cửa sổ cỡ `size`: trong các chỗ chỉ chạm màn điều khiển (không chạm màn nào khác trong `screens`),
    /// chọn chỗ lộ ít nhất trên màn điều khiển. Thử bốn góc trước (lộ ``overlap`` × ``overlap``); các màn xếp cạnh nhau
    /// thẳng hàng thì góc nào cũng đụng màn bên cạnh, khi đó trượt dọc cạnh trên hay dưới (lộ một dải cao ``overlap``).
    /// `nil` khi không chỗ nào được, hay cỡ không hợp lệ: khi đó Hệ thống không đỗ được và báo nhẹ.
    public static func place(size: CGSize, control: CGRect, screens: [CGRect], overlap: Double = overlap) -> CGRect? {
        guard size.width > overlap, size.height > overlap, size.width.isFinite, size.height.isFinite,
            control.width > overlap, control.height > overlap, control.width.isFinite, control.height.isFinite
        else { return nil }
        let others = screens.filter { $0 != control }
        func valid(_ rect: CGRect) -> Bool {
            let touch = rect.intersection(control)
            return !touch.isNull && touch.width > 0 && touch.height > 0
                && others.allSatisfy { other in
                    let hit = other.intersection(rect)
                    return hit.isNull || hit.width <= 0 || hit.height <= 0
                }
        }
        for corner in Corner.allCases {
            let candidate = frame(size: size, corner: corner, control: control, overlap: overlap)
            if valid(candidate) { return candidate }
        }
        // Trượt dọc cạnh dưới rồi cạnh trên, mỗi bước 40 điểm (bước dò, không phải mức chạm), cộng các mốc thẳng mép màn khác.
        var xs: [Double] = []
        var x = control.minX - size.width + overlap
        while x <= control.maxX - overlap {
            xs.append(x)
            x += 40
        }
        for other in others { xs += [other.maxX, other.minX - size.width] }
        let rows = [control.minY - size.height + overlap, control.maxY - overlap]
        var best: (rect: CGRect, area: Double)?
        for y in rows {
            for x in xs {
                let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
                guard valid(rect) else { continue }
                let touch = rect.intersection(control)
                let area = Double(touch.width * touch.height)
                if best == nil || area < (best?.area ?? .infinity) { best = (rect, area) }
            }
        }
        return best?.rect
    }

    /// Chỗ của cửa sổ trang và thanh trên khi mở cửa sổ điều khiển trang trên vùng dùng được `visible` của màn điều
    /// khiển. Vừa thì đặt giữa, thanh ngay trên trang. Trang cao hơn chỗ còn lại (trang 1080 trên màn 1080, thử tay
    /// 25/12) thì thanh nằm sát mép trên vùng dùng được, trang treo ngay dưới thanh và phần dưới ra ngoài màn: không
    /// thu nhỏ cửa sổ trang, vì cỡ cửa sổ là cỡ khung chụp. Trang rộng hơn màn thì canh mép trái. Hai khung không bao
    /// giờ chồng nhau, để thanh không bị trang che.
    public static func controlLayout(page: CGSize, barHeight: Double, visible: CGRect) -> (page: CGRect, bar: CGRect) {
        let x = page.width <= visible.width ? visible.midX - page.width / 2 : visible.minX
        let total = page.height + barHeight
        let pageY: Double
        if total <= visible.height {
            pageY = visible.midY - total / 2
        } else {
            pageY = visible.maxY - barHeight - page.height
        }
        let pageFrame = CGRect(x: x, y: pageY, width: page.width, height: page.height)
        // Trang rộng hơn màn: thanh chỉ rộng bằng vùng dùng được, để nút cuối hàng (Giữ hình, thanh tua) không ra ngoài.
        let bar = CGRect(x: x, y: pageFrame.maxY, width: min(page.width, visible.width), height: barHeight)
        return (pageFrame, bar)
    }

    /// Màn điều khiển để đỗ: màn đang chứa cửa sổ chính nếu biết và không phải màn đầu ra; không thì màn đầu tiên
    /// không phải màn đầu ra. `nil` khi mọi màn đều là màn đầu ra.
    public static func controlScreen(screens: [CGRect], main: CGRect?, outputs: [CGRect]) -> CGRect? {
        if let main, screens.contains(main), !outputs.contains(main) { return main }
        return screens.first { !outputs.contains($0) }
    }
}

/// Vòng đời một trang (đặc tả mục 5): tạo khi cần, giải phóng sau 5 phút không cần (trừ "Luôn chạy sẵn"), tải lại theo
/// nhịp 1, 2, 5, 10 giây khi tiến trình nội dung sập, tối đa 5 lần.
public struct WebPageLifecycle: Sendable, Hashable {
    /// Tiếng trang mờ tắt khi không trang nào còn lên màn (đặc tả mục 7), giây.
    public static let audioFade = 0.3

    public static let idleRelease: TimeInterval = 300
    public static let loadTimeout: TimeInterval = 15
    public static let crashBackoff: [TimeInterval] = [1, 2, 5, 10, 10]
    /// Tiến trình nội dung của trang dùng quá mức này thì cảnh báo, không tự tắt khi đang lên màn (đặc tả mục 8).
    public static let memoryLimit: UInt64 = 1_500_000_000
    /// Nhịp đo bộ nhớ trang, giây.
    public static let memoryCheck: TimeInterval = 10

    /// Lần cuối nguồn còn được cần (lên một đầu ra, Xem thử, cửa sổ điều khiển mở).
    public private(set) var lastNeeded: Date?
    public private(set) var crashes = 0

    public init() {}

    public mutating func needed(at now: Date) {
        lastNeeded = now
    }

    /// Có nên giữ trang ở thời điểm `now`.
    public func keeps(at now: Date, needed: Bool, keepAlive: Bool) -> Bool {
        if needed || keepAlive { return true }
        guard let lastNeeded else { return false }
        return now.timeIntervalSince(lastNeeded) < Self.idleRelease
    }

    /// Tiến trình nội dung sập: số giây chờ trước khi tải lại; `nil` khi đã quá 5 lần (dừng và báo).
    public mutating func didCrash() -> TimeInterval? {
        defer { crashes += 1 }
        return crashes < Self.crashBackoff.count ? Self.crashBackoff[crashes] : nil
    }

    /// Tải xong bình thường: xoá đếm sập.
    public mutating func didLoad() {
        crashes = 0
    }
}
