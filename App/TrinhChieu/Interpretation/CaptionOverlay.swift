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
/// - Dòng mới vào từ dưới, đẩy cả khối lên cùng quãng, cùng nhịp (0,65 giây, chậm đầu chậm cuối); dòng rời khung ở
///   trên đi lên cùng khối và mờ hẳn, không đứng lại chồng lên dòng dưới. Tối đa 3 dòng, dòng cũ mờ hơn.
/// - Bộ dịch sửa chữ của dòng đang hiện: các từ khác bị xoá ngược từ phải sang trái rồi chữ mới hiện lại tại chỗ.
/// - Cột của người đang nói rỗng thì các dòng trôi lên và mờ hẳn (0,9 giây).
///
/// Lỗi nào cũng chỉ làm mất lớp phủ, không ảnh hưởng hình trên đầu ra.
@MainActor final class CaptionOverlay {
    static let maxLines = 4
    static let wordDelay: CFTimeInterval = 0.16
    static let wordFade: CFTimeInterval = 0.52
    static let pushDuration: CFTimeInterval = 0.65
    static let driftDuration: CFTimeInterval = 0.9
    /// Bộ dịch sửa chữ: mỗi từ cũ xoá sau từ bên phải nó 0,07 giây, mờ trong 0,16 giây.
    static let eraseDelay: CFTimeInterval = 0.07
    static let eraseFade: CFTimeInterval = 0.16
    static let oldLineOpacity: Float = 0.58
    /// Cỡ chữ theo bề rộng khung vẽ.
    static let fontRatio = 0.0145
    /// Cỡ chữ nhỏ nhất (điểm), để bản xem trước trên màn điều khiển vẫn đọc được.
    static let minimumFontSize: CGFloat = 9
    /// Đoạn nối dài nhất (từ): lời nói không có dấu câu vẫn sang đoạn mới, không dồn mãi một đoạn.
    static let maxSentenceWords = 48
    /// Phần cao của kính ngoài các dòng chữ (lề, nhãn), tính theo cỡ chữ; khớp cách xếp trong `layoutGlass`.
    static let chromeHeightRatio: CGFloat = 0.9 * 0.7 + 0.55 * 1.4 + 0.9 * 0.3 + 0.9 * 0.6

    static func lineHeight(_ fontSize: CGFloat) -> CGFloat {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .regular)
        return ceil(font.ascender - font.descender + font.leading) * 1.18
    }
    static let layerName = "trinhchieu.caption-overlay"

    /// Cỡ chữ để đủ ``maxLines`` dòng và phần kính trong chiều cao `height` (khối đã chỉnh vị trí, TB.8): kéo khối cao
    /// thì chữ to, giữ số dòng. Không dưới ``minimumFontSize``.
    static func blockFontSize(height: CGFloat) -> CGFloat {
        let reference: CGFloat = 100
        let perPoint = (reference * chromeHeightRatio + CGFloat(maxLines) * lineHeight(reference)) / reference
        guard perPoint > 0, height.isFinite else { return minimumFontSize }
        return max(minimumFontSize, (height / perPoint).rounded(.down))
    }

    private struct Column {
        let glass: CALayer
        let lines: CALayer
        var views: [LineView] = []
        /// Kiểu đoạn văn: các câu của đoạn đang hiện, câu của các đoạn đã mờ (để không hiện lại), lớp của đoạn.
        var paragraph: [String] = []
        var retired: [String] = []
        var paragraphView: LineView?
        /// Tăng mỗi lần đoạn có chữ mới; hẹn mờ đoạn chỉ chạy khi số này chưa đổi.
        var idleToken = 0
    }

    private final class LineView {
        let layer = CALayer()
        var text: String
        var words: [CATextLayer] = []
        var height: CGFloat = 0
        /// Cỡ chữ, bề rộng, tỉ lệ điểm ảnh của lần dựng trước: đổi cỡ cửa sổ hay cắm lại LED thì dựng lại (Z15).
        var layoutKey: [CGFloat] = []

        init(text: String) {
            self.text = text
        }
    }

    private final class Host {
        weak var layer: CALayer?
        let key: ObjectIdentifier
        let root = CALayer()
        var columns: [Column] = []

        init(layer: CALayer) {
            self.layer = layer
            self.key = ObjectIdentifier(layer)
        }
    }

    private var hosts: [ObjectIdentifier: Host] = [:]

    /// Vẽ hai cột cho dòng hiện tại. `placement`: vùng phụ đề và khung vẽ của đầu ra; `nil` thì ẩn lớp phủ.
    /// `only`: dịch một chiều thì chỉ một cột ("vi" hoặc "en") rộng hết vùng (Phuoc 2026-12-03: "Cho giao diện dịch 1
    /// ngôn ngữ đồng bộ luôn").
    /// `paragraph`: kiểu đoạn văn (``updateParagraph``); tắt thì về kiểu từng câu.
    /// `followsBlock`: khối phụ đề đã chỉnh vị trí trên LED (TB.8): cỡ chữ theo chiều cao khối, giữ số dòng.
    func update(
        vietnamese: [String], english: [String], only: String? = nil, paragraph: Bool = false,
        placement: (frame: PixelRect, canvas: PixelSize)?, followsBlock: Bool = false, on layers: [CALayer]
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
            render(
                host, vietnamese: vietnamese, english: english, only: only, paragraph: paragraph,
                placement: placement, followsBlock: followsBlock)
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
        _ host: Host, vietnamese: [String], english: [String], only: String?, paragraph: Bool,
        placement: (frame: PixelRect, canvas: PixelSize), followsBlock: Bool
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
        var area = CGRect(
            x: origin.x + placement.frame.x * fit, y: origin.y + placement.frame.y * fit,
            width: placement.frame.width * fit, height: placement.frame.height * fit)
        // Bản xem trước nhỏ: chữ không dưới cỡ đọc được; kính cao thêm (lên phía trên, giữ đáy) cho đủ nhãn và 3 dòng.
        let fontSize: CGFloat =
            followsBlock
            ? Self.blockFontSize(height: area.height)
            : max(Self.minimumFontSize, placement.canvas.width * Self.fontRatio * fit)
        let needed = fontSize * Self.chromeHeightRatio + CGFloat(Self.maxLines) * Self.lineHeight(fontSize)
        // Kiểu đoạn văn giữ đúng số dòng (Phuoc 2026-12-03: "Đoạn dịch giữ 3-4 dòng"): kính cao vừa đủ, giữ đáy.
        if area.height < needed || (paragraph && area.height > needed) {
            let bottom = area.maxY
            area.size.height = min(needed, bottom)
            area.origin.y = bottom - area.height
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host.root.frame = bounds
        host.root.contentsScale = scale
        if host.columns.isEmpty {
            host.columns = [
                makeColumn(title: String(localized: "Tiếng Việt"), in: host.root),
                makeColumn(title: "English", in: host.root),
            ]
        }
        // Một chiều: cột của ngôn ngữ đích rộng hết vùng, cột kia ẩn.
        let shown: [Bool] = only.map { [$0 == "vi", $0 == "en"] } ?? [true, true]
        let gap = fontSize * 1.2
        let width = only == nil ? (area.width - gap) / 2 : area.width
        for index in host.columns.indices {
            let x = only == nil ? area.minX + CGFloat(index) * (width + gap) : area.minX
            let frame = CGRect(x: x, y: area.minY, width: width, height: area.height)
            layoutGlass(host.columns[index], frame: frame, fontSize: fontSize, scale: scale)
        }
        CATransaction.commit()

        // Các phần của cùng một câu (bộ ghép tách theo số ký tự) nối lại thành một đoạn, xuống dòng theo bề rộng thật
        // của cột (Phuoc 2026-12-03: "câu dài mà lại bị cắt ngang xuống dòng").
        let texts = [shown[0] ? Self.sentences(vietnamese) : [], shown[1] ? Self.sentences(english) : []]
        for index in host.columns.indices {
            if paragraph {
                updateParagraph(host, index: index, sentences: texts[index], fontSize: fontSize, scale: scale)
            } else {
                updateLines(&host.columns[index], lines: texts[index], fontSize: fontSize, scale: scale)
            }
        }
        // Hai cột luôn hiện khi lớp phủ chạy (bố cục đứng yên); cột của người đang nói chỉ còn nhãn.
        for (index, column) in host.columns.enumerated() { column.glass.opacity = shown[index] ? 1 : 0 }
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

    /// Dòng cũ thứ `offset + i` ứng với dòng mới thứ `i`: các dòng cũ trước `offset` rời khung ở trên, dòng mới vượt
    /// quá số dòng cũ vào từ dưới, dòng cùng chỗ mà khác chữ là bộ dịch sửa (xoá ngược rồi gõ lại tại chỗ).
    /// Chọn độ lệch khớp nhiều dòng trùng chữ nhất; không dòng nào trùng thì coi cả cột là mới.
    /// Nối các phần liền nhau của cùng một câu: phần trước chưa kết thúc bằng dấu kết câu thì phần sau nối tiếp.
    static func sentences(_ parts: [String]) -> [String] {
        var result: [String] = []
        for part in parts {
            let text = part.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            if let last = result.last, !endsSentence(last), last.split(separator: " ").count < Self.maxSentenceWords {
                result[result.count - 1] = last + " " + text
            } else {
                result.append(text)
            }
        }
        return result
    }

    static func endsSentence(_ text: String) -> Bool {
        let core = text.trimmingCharacters(in: CharacterSet(charactersIn: " \"'”’)»"))
        guard let last = core.last else { return true }
        return ".!?…".contains(last)
    }

    /// Chữ hiện cho chỗ `old` khi bộ ghép đưa `new`; `nil` khi hai bên không cùng một câu.
    /// - Trùng, hay `new` là đuôi của `old` (phần đầu câu đã rời bộ ghép): giữ `old`, câu vẫn hiện đủ.
    /// - `new` nối dài `old`: `new`.
    /// - Đuôi `old` trùng đầu `new` từ 3 từ trở lên (phần đầu rời đi, phần mới vào cùng lúc): `old` nối phần mới.
    static func continuation(old: String, new: String) -> String? {
        if old == new || old.hasSuffix(new) { return old }
        if new.hasPrefix(old) { return new }
        let oldWords = old.split(separator: " ")
        let newWords = new.split(separator: " ")
        let longest = min(oldWords.count, newWords.count)
        guard longest >= 3, oldWords.count < maxSentenceWords else { return nil }
        for count in stride(from: longest, through: 3, by: -1)
        where oldWords.suffix(count).elementsEqual(newWords.prefix(count)) {
            return (oldWords + newWords.dropFirst(count)).joined(separator: " ")
        }
        return nil
    }

    static func alignment(old: [String], new: [String]) -> Int {
        guard !old.isEmpty else { return 0 }
        var best = old.count
        var bestScore = 0
        for offset in 0..<old.count {
            var score = 0
            for (index, text) in new.enumerated()
            where offset + index < old.count && continuation(old: old[offset + index], new: text) != nil {
                score += 1
            }
            if score > bestScore {
                best = offset
                bestScore = score
            }
        }
        return best
    }

    private func updateLines(_ column: inout Column, lines: [String], fontSize: CGFloat, scale: CGFloat) {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .regular)
        let width = column.lines.bounds.width
        let spacing = fontSize * 0.35
        let old = column.views
        let offset = Self.alignment(old: old.map(\.text), new: lines)
        var kept: [LineView] = []
        var entering: [LineView] = []
        for (index, text) in lines.enumerated() {
            let slot = offset + index
            if slot < old.count {
                let view = old[slot]
                let shown = Self.continuation(old: view.text, new: text) ?? text
                if view.text != shown {
                    // Bộ dịch sửa hoặc câu dài thêm: giữ chỗ, xoá ngược phần khác rồi gõ chữ mới.
                    view.text = shown
                    layoutWords(view, font: font, width: width, scale: scale)
                } else if view.layoutKey != Self.layoutKey(font: font, width: width, scale: scale) {
                    // Z15: cùng chữ nhưng khung đổi cỡ: xếp lại tại chỗ, không xoá gõ lại.
                    layoutWords(view, font: font, width: width, scale: scale)
                }
                kept.append(view)
            } else {
                let view = LineView(text: text)
                column.lines.addSublayer(view.layer)
                layoutWords(view, font: font, width: width, scale: scale)
                kept.append(view)
                entering.append(view)
            }
        }
        let leavingTop = Array(old.prefix(min(offset, old.count)))
        let leavingBottom = offset + lines.count < old.count ? Array(old[(offset + lines.count)...]) : []
        // Đoạn cũ chỉ còn một phần trong kính vẫn hiện phần dưới; phần trên trôi ra mép trên (bị cắt, mờ dần theo mặt
        // nạ) từng hàng một khi hàng mới vào (Phuoc 2026-12-03: "chữ dịch trôi từng dòng chứ không biến mất nguyên
        // đoạn vì không đọc kịp"). Chỉ đoạn đã ra hẳn khỏi kính mới mờ hẳn. Vẫn giữ trong danh sách để ghép dòng lần
        // sau không coi là đoạn mới.
        var above = column.lines.bounds.height
        var hidden = 0
        for (index, view) in kept.enumerated().reversed() {
            if above <= 0.5 {
                hidden = index + 1
                break
            }
            above -= view.height + spacing
        }
        column.views = kept

        // Quãng đẩy: chiều cao các dòng mới vào từ dưới. Cả khối (kể cả dòng rời khung) đi lên cùng quãng, cùng nhịp.
        let push = entering.reduce(CGFloat(0)) { $0 + $1.height + spacing }
        var bottom = column.lines.bounds.height
        for (index, view) in kept.enumerated().reversed() {
            let frame = CGRect(x: 0, y: bottom - view.height, width: width, height: view.height)
            let target = CGPoint(x: frame.midX, y: frame.midY)
            let opacity: Float = index < hidden ? 0 : index == kept.count - 1 ? 1 : Self.oldLineOpacity
            let grown = view.layer.bounds.height > 0 ? frame.height - view.layer.bounds.height : 0
            set(view.layer) { $0.bounds = CGRect(origin: .zero, size: frame.size) }
            var start: CGPoint?
            if entering.contains(where: { $0 === view }) {
                // Dòng mới: vào từ dưới cùng nhịp với khối, chữ hiện dần.
                start = CGPoint(x: target.x, y: target.y + push)
            } else if grown != 0 {
                // Câu dài thêm một hàng: bù nửa phần cao mới để chữ đang hiện không giật, rồi cả đoạn trượt lên.
                let now = view.layer.presentation()?.position ?? view.layer.position
                start = CGPoint(x: now.x, y: now.y + grown / 2)
            }
            move(view.layer, from: start, to: target, opacity: opacity)
            bottom -= view.height + spacing
        }
        // Dòng rời khung ở trên: đi lên đúng quãng đẩy của khối và mờ hẳn, không đứng lại chồng lên dòng dưới.
        for view in leavingTop {
            let shift = push > 0 ? push : view.height + spacing
            leave(view.layer, shift: shift, duration: push > 0 ? Self.pushDuration : Self.driftDuration)
        }
        // Dòng bị bỏ ở dưới (cột được thay hẳn): mờ tại chỗ.
        for view in leavingBottom {
            leave(view.layer, shift: 0, duration: Self.wordFade)
        }
    }

    // MARK: - Đoạn văn

    /// Không có chữ mới bao lâu thì cả đoạn mờ đi (giây): đủ cho người đọc chậm đọc hết câu cuối.
    static let paragraphIdle: Double = 7
    static let paragraphFade: CFTimeInterval = 1.4
    /// Đoạn dài nhất (câu); quá thì sang đoạn mới.
    static let maxParagraphSentences = 14
    /// Số câu của các đoạn đã mờ còn nhớ để không hiện lại khi bộ ghép còn giữ chúng.
    static let retiredMemory = 30

    /// Bỏ các câu đầu của `sentences` thuộc các đoạn đã mờ. `present`: bộ ghép còn giữ câu đã mờ (chưa quên được).
    static func strippingRetired(
        _ retired: [String], from sentences: [String]
    ) -> (rest: [String], present: Bool) {
        guard !retired.isEmpty else { return (sentences, false) }
        guard !sentences.isEmpty else { return (sentences, true) }
        let offset = alignment(old: retired, new: sentences)
        guard offset < retired.count else { return (sentences, false) }
        // Chỉ bỏ các câu khớp liên tiếp với câu đã mờ; câu đã mờ khi đang dịch dở mà nay dài thêm thì giữ phần
        // mới (đoạn mờ giữa câu, người nói nói tiếp), không để mất chữ.
        var tails: [String] = []
        var index = 0
        while index < sentences.count, offset + index < retired.count,
            let joined = continuation(old: retired[offset + index], new: sentences[index])
        {
            let old = retired[offset + index]
            if joined.count > old.count, joined.hasPrefix(old) {
                let tail = joined.dropFirst(old.count).trimmingCharacters(in: .whitespaces)
                if !tail.isEmpty { tails.append(tail) }
            }
            index += 1
        }
        return (tails + sentences.dropFirst(index), true)
    }

    /// Ghép câu mới vào đoạn: câu cùng chỗ thì nối dài hoặc thay (bộ dịch sửa), câu mới thì nối tiếp cuối đoạn.
    static func merged(_ paragraph: [String], with sentences: [String]) -> [String] {
        var result = paragraph
        let offset = alignment(old: paragraph, new: sentences)
        for (index, text) in sentences.enumerated() {
            let slot = offset + index
            if slot < result.count {
                result[slot] = continuation(old: result[slot], new: text) ?? text
            } else {
                result.append(text)
            }
        }
        return result
    }

    /// Kiểu đoạn văn (Phuoc 2026-12-03: "hiện text như đoạn văn, trôi lên, viết nối tiếp, tự fade khi hết tiếng, khi
    /// nói lại thì fade in lại qua đoạn văn mới để người đọc đọc chậm vẫn theo kịp"): các câu nối tiếp nhau thành một
    /// đoạn, xuống dòng theo bề rộng, đoạn dài thêm thì cả đoạn trôi lên, hàng trên cùng ra khỏi kính mờ dần theo mặt
    /// nạ. Không có chữ mới ``paragraphIdle`` giây (hay cột bị xoá vì người kia nói) thì cả đoạn mờ đi; câu sau mở
    /// đoạn mới, chữ hiện dần.
    private func updateParagraph(
        _ host: Host, index: Int, sentences: [String], fontSize: CGFloat, scale: CGFloat
    ) {
        guard host.columns.indices.contains(index) else { return }
        var column = host.columns[index]
        defer { host.columns[index] = column }
        let stripped = Self.strippingRetired(column.retired, from: sentences)
        if !stripped.present { column.retired = [] }
        guard !sentences.isEmpty else {
            retireParagraph(&column)
            return
        }
        var next = Self.merged(column.paragraph, with: stripped.rest)
        if next.count > Self.maxParagraphSentences {
            let fresh = next.suffix(next.count - column.paragraph.count)
            retireParagraph(&column)
            next = Array(fresh.isEmpty ? next.suffix(1) : fresh)
        }
        guard !next.isEmpty else { return }
        let changed = next != column.paragraph
        column.paragraph = next
        let font = NSFont.systemFont(ofSize: fontSize, weight: .regular)
        let width = column.lines.bounds.width
        let view: LineView
        let isNew: Bool
        if let existing = column.paragraphView {
            view = existing
            isNew = false
        } else {
            view = LineView(text: "")
            column.lines.addSublayer(view.layer)
            column.paragraphView = view
            isNew = true
        }
        view.text = next.joined(separator: " ")
        layoutWords(view, font: font, width: width, scale: scale)
        let frame = CGRect(x: 0, y: column.lines.bounds.height - view.height, width: width, height: view.height)
        let target = CGPoint(x: frame.midX, y: frame.midY)
        let grown = view.layer.bounds.height > 0 ? frame.height - view.layer.bounds.height : 0
        set(view.layer) { $0.bounds = CGRect(origin: .zero, size: frame.size) }
        if isNew {
            set(view.layer) {
                $0.position = target
                $0.opacity = 1
            }
        } else {
            // Đoạn cao thêm một hàng: bù nửa phần cao mới để chữ đang hiện không giật, rồi cả đoạn trôi lên.
            let now = view.layer.presentation()?.position ?? view.layer.position
            move(view.layer, from: CGPoint(x: now.x, y: now.y + grown / 2), to: target, opacity: 1)
        }
        if changed {
            column.idleToken += 1
            scheduleFade(host.key, index: index, token: column.idleToken)
        }
    }

    /// Đoạn đang hiện mờ đi tại chỗ; câu của nó được nhớ để bộ ghép đưa lại cũng không hiện lại.
    private func retireParagraph(_ column: inout Column) {
        column.idleToken += 1
        guard let view = column.paragraphView else { return }
        column.retired = Array((column.retired + column.paragraph).suffix(Self.retiredMemory))
        column.paragraph = []
        column.paragraphView = nil
        leave(view.layer, shift: 0, duration: Self.paragraphFade)
    }

    private func scheduleFade(_ key: ObjectIdentifier, index: Int, token: Int) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.paragraphIdle))
            guard let self, let host = self.hosts[key], host.columns.indices.contains(index),
                host.columns[index].idleToken == token
            else { return }
            self.retireParagraph(&host.columns[index])
        }
    }

    /// Đặt thuộc tính không kèm hiệu ứng ngầm.
    private func set(_ layer: CALayer, _ change: (CALayer) -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change(layer)
        CATransaction.commit()
    }

    /// Dời lớp tới `target` (chậm đầu chậm cuối, ``pushDuration``), bắt đầu từ chỗ đang hiện trên màn để hiệu ứng
    /// đang chạy dở không bị giật.
    private func move(_ layer: CALayer, from start: CGPoint?, to target: CGPoint, opacity: Float) {
        let from = start ?? layer.presentation()?.position ?? layer.position
        let fromOpacity = layer.presentation()?.opacity ?? layer.opacity
        set(layer) {
            $0.position = target
            $0.opacity = opacity
        }
        let timing = CAMediaTimingFunction(name: .easeInEaseOut)
        if from != target {
            let slide = CABasicAnimation(keyPath: "position")
            slide.fromValue = NSValue(point: from)
            slide.toValue = NSValue(point: target)
            slide.duration = Self.pushDuration
            slide.timingFunction = timing
            layer.add(slide, forKey: "push")
        }
        if fromOpacity != opacity {
            let dim = CABasicAnimation(keyPath: "opacity")
            dim.fromValue = fromOpacity
            dim.toValue = opacity
            dim.duration = Self.pushDuration
            dim.timingFunction = timing
            layer.add(dim, forKey: "dim")
        }
    }

    /// Dòng rời khung: đi lên `shift` và mờ hẳn trong `duration`, xong thì gỡ.
    private func leave(_ layer: CALayer, shift: CGFloat, duration: CFTimeInterval) {
        let from = layer.presentation()?.position ?? layer.position
        let fromOpacity = layer.presentation()?.opacity ?? layer.opacity
        let target = CGPoint(x: from.x, y: from.y - shift)
        CATransaction.begin()
        CATransaction.setCompletionBlock { layer.removeFromSuperlayer() }
        set(layer) {
            $0.position = target
            $0.opacity = 0
        }
        let timing = CAMediaTimingFunction(name: .easeInEaseOut)
        let slide = CABasicAnimation(keyPath: "position")
        slide.fromValue = NSValue(point: from)
        slide.toValue = NSValue(point: target)
        slide.duration = duration
        slide.timingFunction = timing
        layer.add(slide, forKey: "push")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = fromOpacity
        fade.toValue = 0
        fade.duration = duration
        fade.timingFunction = timing
        layer.add(fade, forKey: "dim")
        CATransaction.commit()
    }

    /// Dựng các từ của dòng, xuống dòng theo bề rộng. Từ cũ khác chữ (bộ dịch sửa) bị xoá ngược từ phải sang trái,
    /// xoá xong mới gõ chữ mới từ trái sang phải, không chồng chữ mới lên chữ cũ.
    private static func layoutKey(font: NSFont, width: CGFloat, scale: CGFloat) -> [CGFloat] {
        [font.pointSize, width, scale]
    }

    private func layoutWords(_ view: LineView, font: NSFont, width: CGFloat, scale: CGFloat) {
        view.layoutKey = Self.layoutKey(font: font, width: width, scale: scale)
        let words = view.text.split(whereSeparator: \.isWhitespace).map(String.init)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let space = (" " as NSString).size(withAttributes: attributes).width
        let lineHeight = ceil(font.ascender - font.descender + font.leading) * 1.18
        let reused = min(view.words.count, words.count)
        var firstChanged = reused
        for index in 0..<reused where (view.words[index].string as? String) != words[index] {
            firstChanged = index
            break
        }
        let removed = Array(view.words[firstChanged...])
        view.words.removeLast(view.words.count - firstChanged)
        let now = CACurrentMediaTime()
        var erase: CFTimeInterval = 0
        if !removed.isEmpty {
            CATransaction.begin()
            CATransaction.setCompletionBlock {
                for layer in removed {
                    layer.removeFromSuperlayer()
                }
            }
            for (order, layer) in removed.reversed().enumerated() {
                let fromOpacity = layer.presentation()?.opacity ?? layer.opacity
                set(layer) { $0.opacity = 0 }
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = fromOpacity
                fade.toValue = 0
                fade.beginTime = now + Double(order) * Self.eraseDelay
                fade.duration = Self.eraseFade
                fade.fillMode = .backwards
                fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
                layer.add(fade, forKey: "erase")
            }
            CATransaction.commit()
            erase = Double(removed.count - 1) * Self.eraseDelay + Self.eraseFade
        }

        var x: CGFloat = 0
        var y: CGFloat = 0
        var delayIndex = 0
        for (index, word) in words.enumerated() {
            let size = (word as NSString).size(withAttributes: attributes)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight
            }
            let frame = CGRect(x: x, y: y, width: ceil(size.width) + 1, height: lineHeight)
            if index < view.words.count {
                let reused = view.words[index]
                set(reused) { $0.frame = frame }
                // Z15: từ giữ lại sau khi đổi cỡ cửa sổ hay cắm lại LED phải theo cỡ chữ và độ nét mới.
                if reused.fontSize != font.pointSize || reused.contentsScale != scale {
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    reused.font = font
                    reused.fontSize = font.pointSize
                    reused.contentsScale = scale
                    CATransaction.commit()
                }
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
                fade.beginTime = now + erase + Double(delayIndex) * Self.wordDelay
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
    }
}
