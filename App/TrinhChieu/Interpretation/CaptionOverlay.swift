import AppKit
import CoreModel
import QuartzCore
import RenderEngine

/// Lớp hiệu ứng phụ đề Hai cột trên cửa sổ đầu ra chính (LED), kiểu ``CaptionStyle/overlay`` (Phuoc chọn phương án A
/// 2026-12-02, mẫu `design/captions-two-way.html`).
///
/// Vẽ bằng Core Animation phủ trên lớp Metal của cửa sổ đầu ra: macOS ghép lớp, vòng vẽ Metal không phải vẽ thêm gì,
/// và hiệu ứng chạy trong tiến trình vẽ của hệ điều hành. Chỉ dựng lại khi dòng phụ đề đổi.
///
/// - Hai cột kính (Việt trái, Anh phải), nền tối trong mờ có vệt sáng trên, viền mảnh, bo góc.
/// - Chữ của bản dịch hiện dần từng từ (mỗi từ chậm hơn từ trước 0,16 giây, mỗi từ rõ trong 0,52 giây).
/// - Dòng mới đẩy dòng cũ lên mượt (0,65 giây, chậm đầu chậm cuối); tối đa 3 dòng, dòng cũ mờ hơn.
/// - Cột của người đang nói rỗng thì các dòng trôi lên và mờ hẳn (0,9 giây).
///
/// Lỗi nào cũng chỉ làm mất lớp phủ, không ảnh hưởng hình trên đầu ra.
@MainActor final class CaptionOverlay {
    static let maxLines = 3
    static let wordDelay: CFTimeInterval = 0.16
    static let wordFade: CFTimeInterval = 0.52
    static let pushDuration: CFTimeInterval = 0.65
    static let driftDuration: CFTimeInterval = 0.9
    static let oldLineOpacity: Float = 0.58
    /// Cỡ chữ theo bề rộng khung vẽ.
    static let fontRatio = 0.0145
    static let layerName = "trinhchieu.caption-overlay"

    private struct Column {
        let glass: CALayer
        let lines: CALayer
        var views: [LineView] = []
    }

    private final class LineView {
        let layer = CALayer()
        var text: String
        var words: [CATextLayer] = []
        var height: CGFloat = 0

        init(text: String) {
            self.text = text
        }
    }

    private final class Host {
        weak var layer: CALayer?
        let root = CALayer()
        var columns: [Column] = []

        init(layer: CALayer) {
            self.layer = layer
        }
    }

    private var hosts: [ObjectIdentifier: Host] = [:]

    /// Vẽ hai cột cho dòng hiện tại. `placement`: vùng phụ đề và khung vẽ của đầu ra; `nil` thì ẩn lớp phủ.
    func update(
        vietnamese: [String], english: [String], placement: (frame: PixelRect, canvas: PixelSize)?, on layers: [CALayer]
    ) {
        let alive = Set(layers.map(ObjectIdentifier.init))
        for (key, host) in hosts where !alive.contains(key) || host.layer == nil {
            host.root.removeFromSuperlayer()
            hosts[key] = nil
        }
        guard let placement, placement.canvas.width > 0, placement.canvas.height > 0 else {
            clear()
            return
        }
        for layer in layers {
            let host = hosts[ObjectIdentifier(layer)] ?? attach(to: layer)
            render(host, vietnamese: vietnamese, english: english, placement: placement)
        }
    }

    /// Bỏ hết lớp phủ (tắt phiên dịch, đổi kiểu phụ đề).
    func clear() {
        for host in hosts.values { host.root.removeFromSuperlayer() }
        hosts = [:]
    }

    // MARK: - Dựng

    private func attach(to layer: CALayer) -> Host {
        for stale in layer.sublayers ?? [] where stale.name == Self.layerName {
            stale.removeFromSuperlayer()
        }
        let host = Host(layer: layer)
        host.root.name = Self.layerName
        host.root.isGeometryFlipped = true
        host.root.zPosition = 100
        layer.addSublayer(host.root)
        hosts[ObjectIdentifier(layer)] = host
        return host
    }

    private func render(
        _ host: Host, vietnamese: [String], english: [String], placement: (frame: PixelRect, canvas: PixelSize)
    ) {
        guard let layer = host.layer else { return }
        let bounds = layer.bounds
        guard bounds.width > 1, bounds.height > 1 else { return }
        let scale = layer.contentsScale > 0 ? layer.contentsScale : 2
        // Khung vẽ đặt vừa cửa sổ, giữ tỉ lệ.
        let fit = min(bounds.width / placement.canvas.width, bounds.height / placement.canvas.height)
        let origin = CGPoint(
            x: (bounds.width - placement.canvas.width * fit) / 2,
            y: (bounds.height - placement.canvas.height * fit) / 2)
        let area = CGRect(
            x: origin.x + placement.frame.x * fit, y: origin.y + placement.frame.y * fit,
            width: placement.frame.width * fit, height: placement.frame.height * fit)
        let fontSize: CGFloat = max(10, placement.canvas.width * Self.fontRatio * fit)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host.root.frame = bounds
        host.root.contentsScale = scale
        if host.columns.isEmpty {
            host.columns = [
                makeColumn(title: "Tiếng Việt", in: host.root), makeColumn(title: "English", in: host.root),
            ]
        }
        let gap = fontSize * 1.2
        let width = (area.width - gap) / 2
        for index in host.columns.indices {
            let x = area.minX + CGFloat(index) * (width + gap)
            let frame = CGRect(x: x, y: area.minY, width: width, height: area.height)
            layoutGlass(host.columns[index], frame: frame, fontSize: fontSize, scale: scale)
        }
        CATransaction.commit()

        updateLines(&host.columns[0], lines: Array(vietnamese.suffix(Self.maxLines)), fontSize: fontSize, scale: scale)
        updateLines(&host.columns[1], lines: Array(english.suffix(Self.maxLines)), fontSize: fontSize, scale: scale)
        // Hai cột luôn hiện khi lớp phủ chạy (bố cục đứng yên); cột của người đang nói chỉ còn nhãn.
        for column in host.columns { column.glass.opacity = 1 }
    }

    private func makeColumn(title: String, in root: CALayer) -> Column {
        let glass = CALayer()
        glass.backgroundColor = NSColor(white: 0.04, alpha: 0.46).cgColor
        glass.borderColor = NSColor(white: 1, alpha: 0.14).cgColor
        glass.borderWidth = 1
        glass.masksToBounds = true
        glass.opacity = 0
        let highlight = CAGradientLayer()
        highlight.name = "highlight"
        highlight.colors = [NSColor(white: 1, alpha: 0.10).cgColor, NSColor(white: 1, alpha: 0).cgColor]
        highlight.startPoint = CGPoint(x: 0.5, y: 0)
        highlight.endPoint = CGPoint(x: 0.5, y: 1)
        glass.addSublayer(highlight)
        let header = CATextLayer()
        header.name = "header"
        header.string = title.uppercased()
        header.foregroundColor = NSColor(white: 1, alpha: 0.62).cgColor
        glass.addSublayer(header)
        let dot = CALayer()
        dot.name = "dot"
        dot.backgroundColor = NSColor(calibratedRed: 0.94, green: 0.51, blue: 0.29, alpha: 1).cgColor
        glass.addSublayer(dot)
        let lines = CALayer()
        lines.masksToBounds = true
        let fade = CAGradientLayer()
        fade.colors = [NSColor(white: 0, alpha: 0).cgColor, NSColor(white: 0, alpha: 1).cgColor]
        fade.locations = [0, 0.22]
        lines.mask = fade
        glass.addSublayer(lines)
        root.addSublayer(glass)
        return Column(glass: glass, lines: lines)
    }

    private func layoutGlass(_ column: Column, frame: CGRect, fontSize: CGFloat, scale: CGFloat) {
        column.glass.frame = frame
        column.glass.cornerRadius = fontSize * 0.7
        let padding = fontSize * 0.9
        let headerSize = fontSize * 0.55
        for sublayer in column.glass.sublayers ?? [] {
            switch sublayer.name {
            case "highlight":
                sublayer.frame = CGRect(x: 0, y: 0, width: frame.width, height: frame.height * 0.45)
            case "header":
                if let header = sublayer as? CATextLayer {
                    header.font = NSFont.systemFont(ofSize: headerSize, weight: .semibold)
                    header.fontSize = headerSize
                    header.contentsScale = scale
                    header.frame = CGRect(
                        x: padding + headerSize * 1.2, y: padding * 0.7, width: frame.width - padding * 2,
                        height: headerSize * 1.4)
                }
            case "dot":
                sublayer.frame = CGRect(
                    x: padding, y: padding * 0.7 + headerSize * 0.35, width: headerSize * 0.6, height: headerSize * 0.6)
                sublayer.cornerRadius = headerSize * 0.3
            default:
                break
            }
        }
        let top = padding * 0.7 + headerSize * 1.4 + padding * 0.3
        column.lines.frame = CGRect(
            x: padding, y: top, width: max(1, frame.width - padding * 2),
            height: max(1, frame.height - top - padding * 0.6))
        column.lines.mask?.frame = column.lines.bounds
    }

    // MARK: - Dòng

    private func updateLines(_ column: inout Column, lines: [String], fontSize: CGFloat, scale: CGFloat) {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .regular)
        let width = column.lines.bounds.width
        var kept: [LineView] = []
        var old = column.views
        for text in lines {
            if let index = old.firstIndex(where: { $0.text == text }) {
                kept.append(old.remove(at: index))
            } else if let index = old.firstIndex(where: { text.hasPrefix($0.text) && !$0.text.isEmpty }) {
                // Dòng đang dài thêm: giữ các từ đã hiện, chỉ thêm từ mới.
                let view = old.remove(at: index)
                view.text = text
                layoutWords(view, font: font, width: width, scale: scale)
                kept.append(view)
            } else {
                let view = LineView(text: text)
                view.layer.opacity = 1
                column.lines.addSublayer(view.layer)
                layoutWords(view, font: font, width: width, scale: scale)
                kept.append(view)
            }
        }
        // Dòng không còn: trôi lên và mờ hẳn.
        for view in old { drift(view.layer) }
        column.views = kept

        // Xếp từ đáy lên; dòng mới ở đáy.
        let spacing = fontSize * 0.35
        var bottom = column.lines.bounds.height
        CATransaction.begin()
        CATransaction.setAnimationDuration(Self.pushDuration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        for (index, view) in kept.enumerated().reversed() {
            let frame = CGRect(x: 0, y: bottom - view.height, width: width, height: view.height)
            if view.layer.bounds.isEmpty {
                // Dòng mới: đặt ngay đúng chỗ, chữ tự hiện dần.
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                view.layer.frame = frame
                CATransaction.commit()
            } else {
                view.layer.frame = frame
            }
            view.layer.opacity = index == kept.count - 1 ? 1 : Self.oldLineOpacity
            bottom -= view.height + spacing
        }
        CATransaction.commit()
    }

    /// Dựng các từ của dòng, xuống dòng theo bề rộng; từ mới hiện dần theo thứ tự.
    private func layoutWords(_ view: LineView, font: NSFont, width: CGFloat, scale: CGFloat) {
        let words = view.text.split(whereSeparator: \.isWhitespace).map(String.init)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let space = (" " as NSString).size(withAttributes: attributes).width
        let lineHeight = ceil(font.ascender - font.descender + font.leading) * 1.18
        let reused = min(view.words.count, words.count)
        // Từ cũ khác chữ (bộ dịch sửa giữa chừng): dựng lại từ chỗ khác.
        var firstChanged = reused
        for index in 0..<reused where (view.words[index].string as? String) != words[index] {
            firstChanged = index
            break
        }
        for layer in view.words[firstChanged...] { layer.removeFromSuperlayer() }
        view.words.removeLast(view.words.count - firstChanged)

        var x: CGFloat = 0
        var y: CGFloat = 0
        var delayIndex = 0
        let now = CACurrentMediaTime()
        for (index, word) in words.enumerated() {
            let size = (word as NSString).size(withAttributes: attributes)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight
            }
            let frame = CGRect(x: x, y: y, width: ceil(size.width) + 1, height: lineHeight)
            if index < view.words.count {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                view.words[index].frame = frame
                CATransaction.commit()
            } else {
                let layer = CATextLayer()
                layer.string = word
                layer.font = font
                layer.fontSize = font.pointSize
                layer.foregroundColor = NSColor(white: 1, alpha: 0.96).cgColor
                layer.contentsScale = scale
                layer.actions = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull()]
                layer.frame = frame
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0
                fade.toValue = 1
                fade.beginTime = now + Double(delayIndex) * Self.wordDelay
                fade.duration = Self.wordFade
                fade.fillMode = .backwards
                fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                layer.add(fade, forKey: "reveal")
                view.layer.addSublayer(layer)
                view.words.append(layer)
                delayIndex += 1
            }
            x += size.width + space
        }
        view.height = y + lineHeight
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer.bounds.size.width = width
        CATransaction.commit()
    }

    private func drift(_ layer: CALayer) {
        let shift = max(8, layer.bounds.height * 0.6)
        CATransaction.begin()
        CATransaction.setAnimationDuration(Self.driftDuration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        CATransaction.setCompletionBlock { layer.removeFromSuperlayer() }
        layer.position.y -= shift
        layer.opacity = 0
        CATransaction.commit()
    }
}
