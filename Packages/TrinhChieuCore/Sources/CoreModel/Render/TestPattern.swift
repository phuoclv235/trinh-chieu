import Foundation

/// Ảnh thử cho một đầu ra (N6, chặng K2): dùng khi lắp đặt, chỉnh bộ xử lý LED, máy chiếu, kiểm khung hình bị cắt hay
/// méo. Dựng hoàn toàn từ ô màu và chữ có sẵn trong ``RenderScene``, nên lõi dựng hình không cần đường vẽ mới và ảnh thử
/// trên bản xem trước giống hệt trên đầu ra.
///
/// Thuần: bên gọi chọn kiểu, đưa cỡ khung vẽ của đầu ra, tên đầu ra và vùng xem chính (``ViewingArea``) nếu có.
public enum TestPattern: String, Sendable, Hashable, Codable, CaseIterable {
    /// Lưới ô vuông, đường giữa, nhãn cỡ: kiểm méo, lệch tâm, tỉ lệ khung, ghép module LED.
    case grid
    /// Tám dải màu 75% và thang xám 11 bậc: kiểm màu, độ sáng, dải tối bị nuốt.
    case colorBars
    /// Viền 1 điểm ảnh bốn màu và vạch đo ở mép: kiểm khung bị cắt (overscan) hay lệch.
    case border
    /// Toàn trắng: tìm điểm chết, module LED lệch màu.
    case white

    /// Tên trên giao diện.
    public var title: String {
        switch self {
        case .grid: UIText.t("Lưới")
        case .colorBars: UIText.t("Dải màu")
        case .border: UIText.t("Viền khung")
        case .white: UIText.t("Toàn trắng")
        }
    }

    /// Mã nội dung cố định theo kiểu, để đổi kiểu thì bộ trộn coi là nội dung mới.
    public var contentID: UUID {
        let index = Self.allCases.firstIndex(of: self).map { $0 + 1 } ?? 0
        let digits = String(index)
        let tail = String(repeating: "0", count: max(0, 12 - digits.count)) + digits
        return UUID(uuidString: "7E570000-0000-4000-8000-" + tail) ?? RenderScene.emptyContentID
    }

    /// Độ dày đường kẻ theo cỡ khung vẽ: 2 điểm ảnh ở 1080, 4 ở 2160, ít nhất 1.
    public static func lineWidth(for canvas: PixelSize) -> Double {
        max(1, (min(canvas.width, canvas.height) / 540).rounded())
    }

    /// Cảnh ảnh thử cho khung vẽ `canvas`. `label`: tên đầu ra hiện ở giữa (rỗng thì chỉ hiện cỡ). `viewingArea`:
    /// vùng xem chính của màn LED; phần đáy dễ bị khuất được tô sọc đỏ nhạt và ghi chú (trừ kiểu ``white``).
    public func scene(canvas: PixelSize, label: String = "", viewingArea: ViewingArea = .full) -> RenderScene {
        let width = max(1, canvas.width)
        let height = max(1, canvas.height)
        let size = PixelSize(width: width, height: height)
        var items: [RenderItem]
        switch self {
        case .grid: items = Self.grid(size)
        case .colorBars: items = Self.colorBars(size)
        case .border: items = Self.border(size)
        case .white: items = [.color(.white, frame: PixelRect(size: size))]
        }
        if self != .white {
            items += Self.hiddenBand(size, viewingArea: viewingArea)
            items.append(Self.caption(size, label: label, pattern: self))
        }
        let layer = RenderLayer(kind: .background, contentID: contentID, items: items)
        return RenderScene(canvasSize: size, layers: [layer])
    }

    // MARK: - Các kiểu

    static let gray = RGBA(red: 128, green: 128, blue: 128)
    static let dark = RGBA(red: 24, green: 24, blue: 24)

    private static func grid(_ size: PixelSize) -> [RenderItem] {
        let line = lineWidth(for: size)
        // Ô vuông: chia chiều cao làm 9 (16 cột ở khung 16:9); chiều rộng lấy cùng bước, căn giữa.
        let step = size.height / 9
        var items: [RenderItem] = [.color(dark, frame: PixelRect(size: size))]
        let center = PixelPoint(x: size.width / 2, y: size.height / 2)
        var x = center.x.truncatingRemainder(dividingBy: step)
        while x < size.width {
            let left = max(0, x - line / 2)
            items.append(.color(gray, frame: PixelRect(x: left, y: 0, width: line, height: size.height)))
            x += step
        }
        var y = center.y.truncatingRemainder(dividingBy: step)
        while y < size.height {
            let top = max(0, y - line / 2)
            items.append(.color(gray, frame: PixelRect(x: 0, y: top, width: size.width, height: line)))
            y += step
        }
        // Đường giữa đậm gấp đôi, màu vàng để thấy ngay tâm.
        let axis = RGBA(red: 255, green: 214, blue: 0)
        items.append(.color(axis, frame: PixelRect(x: center.x - line, y: 0, width: line * 2, height: size.height)))
        items.append(.color(axis, frame: PixelRect(x: 0, y: center.y - line, width: size.width, height: line * 2)))
        items += border(size, background: false)
        return items
    }

    /// Tám dải 75% theo thứ tự quen thuộc (trắng, vàng, lục lam, lục, tím, đỏ, lam, đen) ở 2/3 trên, thang xám 11 bậc
    /// (0%, 10%, ..., 100%) ở 1/3 dưới.
    static let barColors: [RGBA] = [
        RGBA(red: 191, green: 191, blue: 191),
        RGBA(red: 191, green: 191, blue: 0),
        RGBA(red: 0, green: 191, blue: 191),
        RGBA(red: 0, green: 191, blue: 0),
        RGBA(red: 191, green: 0, blue: 191),
        RGBA(red: 191, green: 0, blue: 0),
        RGBA(red: 0, green: 0, blue: 191),
        RGBA(red: 0, green: 0, blue: 0),
    ]

    static let grayStepCount = 11

    private static func colorBars(_ size: PixelSize) -> [RenderItem] {
        var items: [RenderItem] = []
        let barHeight = (size.height * 2 / 3).rounded()
        let barWidth = size.width / Double(barColors.count)
        for (index, color) in barColors.enumerated() {
            let x0 = (Double(index) * barWidth).rounded()
            let x1 = (Double(index + 1) * barWidth).rounded()
            items.append(.color(color, frame: PixelRect(x: x0, y: 0, width: x1 - x0, height: barHeight)))
        }
        let stepWidth = size.width / Double(grayStepCount)
        for index in 0..<grayStepCount {
            let level = UInt8((Double(index) * 255 / Double(grayStepCount - 1)).rounded())
            let x0 = (Double(index) * stepWidth).rounded()
            let x1 = (Double(index + 1) * stepWidth).rounded()
            items.append(
                .color(
                    RGBA(red: level, green: level, blue: level),
                    frame: PixelRect(x: x0, y: barHeight, width: x1 - x0, height: size.height - barHeight)))
        }
        return items
    }

    /// Viền 1 điểm ảnh: trên đỏ, phải lục, dưới lam, trái trắng; trong viền là vạch mỗi 1% cạnh (vạch 5% dài hơn) để
    /// đọc được bị cắt bao nhiêu.
    private static func border(_ size: PixelSize) -> [RenderItem] {
        [.color(dark, frame: PixelRect(size: size))] + border(size, background: true)
    }

    private static func border(_ size: PixelSize, background: Bool) -> [RenderItem] {
        let red = RGBA(red: 255, green: 0, blue: 0)
        let green = RGBA(red: 0, green: 255, blue: 0)
        let blue = RGBA(red: 0, green: 96, blue: 255)
        var items: [RenderItem] = [
            .color(red, frame: PixelRect(x: 0, y: 0, width: size.width, height: 1)),
            .color(green, frame: PixelRect(x: size.width - 1, y: 0, width: 1, height: size.height)),
            .color(blue, frame: PixelRect(x: 0, y: size.height - 1, width: size.width, height: 1)),
            .color(.white, frame: PixelRect(x: 0, y: 0, width: 1, height: size.height)),
        ]
        guard background else { return items }
        let line = lineWidth(for: size)
        for percent in 1..<100 {
            let long = percent % 5 == 0
            let reach = (min(size.width, size.height) * (long ? 0.03 : 0.012)).rounded()
            let x = (size.width * Double(percent) / 100).rounded()
            let y = (size.height * Double(percent) / 100).rounded()
            items.append(.color(gray, frame: PixelRect(x: x, y: 1, width: line, height: reach)))
            items.append(.color(gray, frame: PixelRect(x: x, y: size.height - 1 - reach, width: line, height: reach)))
            items.append(.color(gray, frame: PixelRect(x: 1, y: y, width: reach, height: line)))
            items.append(.color(gray, frame: PixelRect(x: size.width - 1 - reach, y: y, width: reach, height: line)))
        }
        return items
    }

    /// Phần đáy ngoài vùng xem chính (màn LED cao, hàng ghế đầu che): dải đỏ nhạt có viền trên và chú thích.
    private static func hiddenBand(_ size: PixelSize, viewingArea: ViewingArea) -> [RenderItem] {
        guard !viewingArea.isFull else { return [] }
        let visible = viewingArea.rect(in: size)
        let top = visible.y + visible.height
        guard top < size.height else { return [] }
        let band = PixelRect(x: 0, y: top, width: size.width, height: size.height - top)
        let line = lineWidth(for: size)
        var style = TextStyle(fontWeight: 600, fontSize: (band.height * 0.28).rounded(), color: .white)
        style.verticalAlignment = .middle
        let edge = PixelRect(x: 0, y: top, width: size.width, height: line)
        return [
            .color(RGBA(red: 255, green: 40, blue: 40, alpha: 90), frame: band),
            .color(RGBA(red: 255, green: 60, blue: 60), frame: edge),
            .text(
                TextBlock(
                    string: UIText.t("Vùng dễ bị khuất"), style: ResolvedTextStyle(style), autoFit: .none, maxLines: 1),
                frame: band),
        ]
    }

    /// Chữ giữa màn: tên đầu ra, cỡ khung vẽ, tên ảnh thử. Nền tối để đọc được trên mọi kiểu.
    private static func caption(_ size: PixelSize, label: String, pattern: TestPattern) -> RenderItem {
        let dimensions = "\(Int(size.width.rounded()))×\(Int(size.height.rounded()))"
        let lines = [label.trimmingCharacters(in: .whitespacesAndNewlines), dimensions, pattern.title]
            .filter { !$0.isEmpty }
        let fontSize = (size.height / 24).rounded()
        let padding = (fontSize * 0.6).rounded()
        let style = TextStyle(
            fontWeight: 600, fontSize: fontSize, color: .white, lineHeight: 1.25,
            box: TextBox(
                color: RGBA(red: 0, green: 0, blue: 0, alpha: 200),
                padding: EdgeInsets(top: padding, right: padding, bottom: padding, left: padding),
                cornerRadius: padding / 2))
        let frameHeight = fontSize * 1.25 * Double(lines.count) + padding * 2
        let frameWidth = size.width * 0.5
        let frame = PixelRect(
            x: ((size.width - frameWidth) / 2).rounded(), y: ((size.height - frameHeight) / 2).rounded(),
            width: frameWidth.rounded(), height: frameHeight.rounded())
        return .text(
            TextBlock(
                string: lines.joined(separator: "\n"), style: ResolvedTextStyle(style), autoFit: .none,
                maxLines: lines.count),
            frame: frame)
    }
}
