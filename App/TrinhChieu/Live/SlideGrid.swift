import AppKit
import CoreImage
import CoreModel
import CoreText
import OSLog
import SwiftUI

/// Lưới trang chiếu (mẫu `design/live.html`, `.grid`): `NSCollectionView` để hàng trăm thẻ vẫn cuộn nhẹ.
///
/// Bấm một thẻ là lên màn (hành vi chuẩn của phần mềm trình chiếu); giữ `⌥` khi bấm là chiếu trần, không chạy hành
/// động theo trang (TD.4). Lưới không nhận phím: phím sang trang do ``LiveKeyMonitor`` xử lý cho cả cửa sổ.
struct SlideGrid: NSViewRepresentable {
    let cards: [SlideCard]
    /// Thẻ đang lên màn (chỉ khi nguồn đang xem là nguồn đang chiếu).
    let liveIndex: Int?
    let nextIndex: Int?
    /// Dò theo lời hát (TA.7 PR 2): thẻ bộ dò đoán ban hát đang hát tới. Chỉ là gợi ý ở màn điều khiển; LED không đổi.
    var hintIndex: Int?
    /// Số cột, 3 đến 8.
    let columns: Int
    let thumbnails: SlideThumbnailCache?
    /// Vòng đếm tự sang trang của thẻ đang lên màn.
    var countdown: SlideCountdown?
    /// Chế độ "Chỉ chữ" (T1.25, `⌘T`): thẻ hiện lời trang chữ rõ trên nền tối, không theo bố cục mẫu.
    var textOnly = false
    /// Đổi giá trị: cuộn thẻ đang lên màn vào vùng nhìn dù thẻ đang chiếu không đổi ("Về đang chiếu", `⌃⌘L`).
    var revealToken = 0
    /// Chữ của mục "Ghim trang vào Bảng bấm nhanh" trong trình đơn chuột phải của thẻ (TD.7); `nil`: không có mục.
    var pinTitle: (@MainActor (Int) -> String?)?
    /// Bấm mục ghim của thẻ thứ `index`.
    var onPin: (@MainActor (Int) -> Void)?
    /// Thả thẻ media, Cảnh, Cảnh đèn lên trang (T1.29): gợi ý khi đang kéo (`nil` là không nhận) và gắn khi thả.
    var dropHint: (@MainActor (Int, String, Bool) -> String?)?
    var onDrop: (@MainActor (Int, String, Bool) -> Bool)?
    /// Mục chuột phải thêm của thẻ: gỡ nền riêng, hành động của trang (T1.29).
    var extraMenu: (@MainActor (Int) -> [SlideCardMenuEntry])?
    /// Mã kéo của thẻ (T1.31): nắm hàng số trang, nhãn dưới hình mà kéo lên nút Cảnh. `nil`: thẻ không kéo được.
    var dragPayload: (@MainActor (Int) -> String?)?
    /// Bài đang hiện (mã bộ trình chiếu). Cùng bài mà thứ tự thẻ đổi (sửa thứ tự hát, bật tắt Chiếu theo thứ tự) thì
    /// thẻ chuyển động về chỗ mới (``SlideGridMotion``); khác bài thì đổi ngay.
    var motionKey: UUID?
    /// Chỉ số thẻ và `bare` (giữ `⌥`: chiếu trần).
    let onActivate: @MainActor (Int, Bool) -> Void

    func makeCoordinator() -> SlideGridController {
        SlideGridController()
    }

    func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.makeScrollView()
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        context.coordinator.update(self)
    }
}

@MainActor final class SlideGridController: NSObject, NSCollectionViewDataSource {
    private static let itemIdentifier = NSUserInterfaceItemIdentifier("SlideCard")

    private let layout = SlideGridLayout()
    private var collectionView: NSCollectionView?
    private var cards: [SlideCard] = []
    private var liveIndex: Int?
    private var nextIndex: Int?
    private var hintIndex: Int?
    private weak var thumbnails: SlideThumbnailCache?
    private var countdown: SlideCountdown?
    private var textOnly = false
    private var revealToken = 0
    private var onActivate: @MainActor (Int, Bool) -> Void = { _, _ in }
    private var pinTitle: (@MainActor (Int) -> String?)?
    private var onPin: (@MainActor (Int) -> Void)?
    private var dropHint: (@MainActor (Int, String, Bool) -> String?)?
    private var onDrop: (@MainActor (Int, String, Bool) -> Bool)?
    private var extraMenu: (@MainActor (Int) -> [SlideCardMenuEntry])?
    private var dragPayload: (@MainActor (Int) -> String?)?
    private var motionKey: UUID?

    func makeScrollView() -> NSScrollView {
        let collection = SlideCollectionView()
        collection.collectionViewLayout = layout
        collection.dataSource = self
        collection.isSelectable = false
        collection.backgroundColors = [NSColor(Palette.bgPanel)]
        collection.register(SlideCardItem.self, forItemWithIdentifier: Self.itemIdentifier)
        collection.setAccessibilityLabel(String(localized: "Slides"))

        collection.autoresizingMask = [.width]
        let scroll = SlideGridScrollView()
        scroll.documentView = collection
        // Khung hẹp lại (thu cửa sổ về 1280, hiện khung Media): tính lại cỡ thẻ theo bề rộng mới. Trước đây lưới giữ
        // cỡ thẻ của bề rộng cũ nên chỉ còn một thẻ mỗi hàng (thử trên Mac 2026-12-03).
        scroll.onWidthChange = { [weak self] in self?.layout.invalidateLayout() }
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        collectionView = collection
        return scroll
    }

    func update(_ grid: SlideGrid) {
        onActivate = grid.onActivate
        pinTitle = grid.pinTitle
        onPin = grid.onPin
        dropHint = grid.dropHint
        onDrop = grid.onDrop
        extraMenu = grid.extraMenu
        dragPayload = grid.dragPayload
        if thumbnails !== grid.thumbnails {
            thumbnails = grid.thumbnails
        }
        grid.thumbnails?.onRendered = { [weak self] key in self?.thumbnailDidRender(key) }
        if layout.columns != grid.columns {
            layout.columns = grid.columns
            layout.invalidateLayout()
        }
        defer { motionKey = grid.motionKey }
        let liveChanged = liveIndex != grid.liveIndex
        let modeChanged = textOnly != grid.textOnly
        textOnly = grid.textOnly
        if cards != grid.cards || modeChanged {
            // Cùng bài, thứ tự trang đổi: chụp thẻ đang thấy để chuyển động về chỗ mới sau khi nạp lại.
            let reordered =
                grid.motionKey != nil && grid.motionKey == motionKey && !modeChanged
                && cards.map(\.slideID) != grid.cards.map(\.slideID) && !SlideGridMotion.reduceMotion
            let snapshot =
                reordered
                ? collectionView.map { SlideGridMotion.capture($0, keys: SlideGridMotion.keys(cards.map(\.slideID))) }
                : nil
            defer {
                if let snapshot, let collectionView {
                    SlideGridMotion.animate(
                        collectionView, keys: SlideGridMotion.keys(cards.map(\.slideID)), from: snapshot)
                }
            }
            cards = grid.cards
            layout.sections = SlideGridSection.runs(labels: grid.cards.map(\.label))
            liveIndex = grid.liveIndex
            nextIndex = grid.nextIndex
            hintIndex = grid.hintIndex
            collectionView?.reloadData()
        } else if liveChanged || nextIndex != grid.nextIndex || hintIndex != grid.hintIndex {
            liveIndex = grid.liveIndex
            nextIndex = grid.nextIndex
            hintIndex = grid.hintIndex
            refreshVisibleStates()
        }
        if countdown != grid.countdown {
            countdown = grid.countdown
            refreshVisibleCountdown()
        }
        if liveChanged, let live = grid.liveIndex {
            reveal(live)
        }
        if revealToken != grid.revealToken {
            revealToken = grid.revealToken
            // Lưới có thể vừa nạp lại thẻ của nguồn đang chiếu: đợi bố cục xong rồi mới cuộn.
            DispatchQueue.main.async { [weak self] in
                guard let self, let live = self.liveIndex else { return }
                self.reveal(live)
            }
        }
    }

    // MARK: - NSCollectionViewDataSource

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        cards.count
    }

    func collectionView(
        _ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath
    ) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: Self.itemIdentifier, for: indexPath)
        if let cardItem = item as? SlideCardItem, cards.indices.contains(indexPath.item) {
            let card = cards[indexPath.item]
            cardItem.cardView.configure(
                card: card, state: state(of: card.index),
                image: textOnly ? nil : thumbnails?.image(for: card.thumbnail), textOnly: textOnly)
            cardItem.cardView.setCountdown(card.index == liveIndex ? countdown : nil)
            cardItem.cardView.onActivate = { [weak self] index, bare in self?.onActivate(index, bare) }
            cardItem.cardView.pinTitle = { [weak self] index in self?.pinTitle?(index) }
            cardItem.cardView.onPin = { [weak self] index in self?.onPin?(index) }
            cardItem.cardView.dropHint = { [weak self] index, payload, option in
                self?.dropHint?(index, payload, option)
            }
            cardItem.cardView.onDrop = { [weak self] index, payload, option in
                self?.onDrop?(index, payload, option) ?? false
            }
            cardItem.cardView.extraMenu = { [weak self] index in self?.extraMenu?(index) ?? [] }
            cardItem.cardView.dragPayload = { [weak self] index in self?.dragPayload?(index) }
        }
        return item
    }

    // MARK: - Cập nhật

    private func state(of index: Int) -> SlideCardView.State {
        if index == liveIndex { return .live }
        if index == hintIndex { return .hint }
        if index == nextIndex { return .next }
        return .normal
    }

    private func refreshVisibleStates() {
        guard let collectionView else { return }
        for indexPath in collectionView.indexPathsForVisibleItems() {
            guard let item = collectionView.item(at: indexPath) as? SlideCardItem else { continue }
            item.cardView.setState(state(of: indexPath.item))
        }
        refreshVisibleCountdown()
    }

    private func refreshVisibleCountdown() {
        guard let collectionView else { return }
        for indexPath in collectionView.indexPathsForVisibleItems() {
            guard let item = collectionView.item(at: indexPath) as? SlideCardItem else { continue }
            item.cardView.setCountdown(indexPath.item == liveIndex ? countdown : nil)
        }
    }

    private func thumbnailDidRender(_ key: ThumbnailKey) {
        guard !textOnly, let collectionView, let image = thumbnails?.image(for: key) else { return }
        for indexPath in collectionView.indexPathsForVisibleItems() {
            guard cards.indices.contains(indexPath.item), cards[indexPath.item].thumbnail == key,
                let item = collectionView.item(at: indexPath) as? SlideCardItem
            else { continue }
            item.cardView.setImage(image)
        }
    }

    /// Cuộn tới thẻ đang lên màn khi nó nằm ngoài vùng đang thấy.
    private func reveal(_ index: Int) {
        guard let collectionView, cards.indices.contains(index) else { return }
        let indexPath = IndexPath(item: index, section: 0)
        guard let attributes = layout.layoutAttributesForItem(at: indexPath) else { return }
        if !collectionView.visibleRect.contains(attributes.frame) {
            collectionView.scrollToItems(at: [indexPath], scrollPosition: .nearestHorizontalEdge)
        }
    }
}

/// Khung cuộn của lưới: giữ lưới rộng đúng bằng vùng nhìn và báo khi bề rộng đổi.
final class SlideGridScrollView: NSScrollView {
    var onWidthChange: (@MainActor () -> Void)?
    private var lastWidth: CGFloat = 0

    override func layout() {
        super.layout()
        let width = contentSize.width
        guard abs(width - lastWidth) > 0.5 else { return }
        lastWidth = width
        if let document = documentView, abs(document.frame.width - width) > 0.5 {
            document.setFrameSize(NSSize(width: width, height: document.frame.height))
        }
        onWidthChange?()
    }
}

/// Lưới không giữ focus bàn phím: phím sang trang thuộc về cả cửa sổ.
final class SlideCollectionView: NSCollectionView {
    override var acceptsFirstResponder: Bool { false }
}

/// Bố cục lưới (Phuoc duyệt 2026-12-30, mẫu `design/slide-section-strip.html`): thẻ cách đều 10 điểm theo hai chiều,
/// đủ cột, thẳng hàng dọc; mỗi thẻ là hình 16:9 cộng dải màu đoạn ở đáy. Phép xếp thuần ở lõi `SlideGridArrangement`.
/// Chữ trên dải (tên đoạn, nhắc tên khi rớt hàng) đi theo thuộc tính bố cục, nên đổi bề rộng khung là dải tự đúng.
final class SlideGridLayout: NSCollectionViewLayout {
    var columns = 5
    /// Đoạn của các thẻ, theo nhãn đoạn liền nhau.
    var sections: [SlideGridSection] = [] {
        didSet { if sections != oldValue { invalidateLayout() } }
    }
    static let inset: CGFloat = 20
    static let gap: CGFloat = 10
    /// Cao dải màu đoạn ở đáy thẻ (Phuoc duyệt 22 điểm).
    static let stripHeight: CGFloat = 22
    private var arrangement: SlideGridArrangement?
    private var preparedWidth: CGFloat = 0

    override class var layoutAttributesClass: AnyClass { SlideGridLayoutAttributes.self }

    override func prepare() {
        super.prepare()
        guard let collectionView else { return }
        let width = collectionView.enclosingScrollView?.contentSize.width ?? collectionView.bounds.width
        preparedWidth = width
        let count = collectionView.numberOfSections > 0 ? collectionView.numberOfItems(inSection: 0) : 0
        arrangement = SlideGridArrangement(
            cardCount: count, sections: sections, width: Double(width), columns: columns, inset: Double(Self.inset),
            gap: Double(Self.gap), stripHeight: Double(Self.stripHeight))
    }

    override var collectionViewContentSize: NSSize {
        NSSize(width: preparedWidth, height: CGFloat(arrangement?.contentHeight ?? 0))
    }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        guard let arrangement else { return [] }
        var result: [NSCollectionViewLayoutAttributes] = []
        for (index, frame) in arrangement.cards.enumerated() where Self.rect(frame).intersects(rect) {
            result.append(itemAttributes(index, arrangement))
        }
        return result
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        guard let arrangement, arrangement.cards.indices.contains(indexPath.item) else { return nil }
        return itemAttributes(indexPath.item, arrangement)
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool {
        abs(newBounds.width - preparedWidth) > 0.5
    }

    private func itemAttributes(_ index: Int, _ arrangement: SlideGridArrangement) -> NSCollectionViewLayoutAttributes {
        let attributes = SlideGridLayoutAttributes(forItemWith: IndexPath(item: index, section: 0))
        attributes.frame = Self.rect(arrangement.cards[index])
        attributes.stripHeight = CGFloat(arrangement.stripHeight)
        attributes.stripLabel = arrangement.stripLabels.indices.contains(index) ? arrangement.stripLabels[index] : .none
        return attributes
    }

    private static func rect(_ frame: SlideGridArrangement.Frame) -> NSRect {
        NSRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
    }
}

/// Thuộc tính bố cục của thẻ: thêm cao dải đáy và chữ tên đoạn trên dải.
/// `nonisolated(unsafe)`: lớp cha bị suy là main actor nên thuộc tính thêm cũng vậy, mà `isEqual`, `hash`, `copy` của
/// NSObject là nonisolated; Xcode 16.4 chặn đọc chéo (CI-74). Thuộc tính chỉ được tạo, chép và so trên luồng chính
/// trong bố cục của `NSCollectionView`; giá trị là kiểu Sendable (`CGFloat`, enum).
final class SlideGridLayoutAttributes: NSCollectionViewLayoutAttributes {
    nonisolated(unsafe) var stripHeight: CGFloat = 22
    nonisolated(unsafe) var stripLabel: SlideGridArrangement.StripLabel = .none

    override func copy(with zone: NSZone? = nil) -> Any {
        let copy = super.copy(with: zone)
        if let copy = copy as? SlideGridLayoutAttributes {
            copy.stripHeight = stripHeight
            copy.stripLabel = stripLabel
        }
        return copy
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? SlideGridLayoutAttributes, other.stripHeight == stripHeight,
            other.stripLabel == stripLabel
        else { return false }
        return super.isEqual(object)
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(super.hash)
        hasher.combine(stripHeight)
        hasher.combine(stripLabel == .name ? 1 : stripLabel == .continuation ? 2 : 0)
        return hasher.finalize()
    }
}

/// Nút đoạn (mẫu `design/slide-pads.html`): cùng chiều cao thẻ, tên đoạn in hoa chạy dọc từ dưới lên.
/// Dải màu đoạn ở đáy thẻ (Phuoc duyệt 2026-12-30): tô đặc màu đoạn, tên đoạn in hoa bên trái (thẻ đầu đoạn rõ, thẻ
/// đầu hàng của đoạn rớt hàng mờ), số trang bên phải. Không thuộc đoạn nào hay đoạn tên riêng: dải xám, chỉ có số.
final class SlideSectionStripView: NSView {
    private var label = ""
    private var labelStyle: SlideGridArrangement.StripLabel = .none
    private var number = ""
    private var color: NSColor?

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    func configure(label: String, style: SlideGridArrangement.StripLabel, number: String, color: NSColor?) {
        guard label != self.label || style != labelStyle || number != self.number || color != self.color else { return }
        self.label = label
        labelStyle = style
        self.number = number
        self.color = color
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed { needsDisplay = true }
    }

    /// Chữ tối trên dải màu, chữ sáng xám trên dải xám.
    static let ink = NSColor(srgbRed: 0.063, green: 0.067, blue: 0.075, alpha: 1)
    static let neutralFill = NSColor(srgbRed: 0.149, green: 0.149, blue: 0.165, alpha: 1)
    static let neutralInk = NSColor(srgbRed: 0.725, green: 0.722, blue: 0.741, alpha: 1)

    override func draw(_ dirtyRect: NSRect) {
        (color ?? Self.neutralFill).setFill()
        bounds.fill()
        guard bounds.width > 12, bounds.height > 8 else { return }
        let ink = color == nil ? Self.neutralInk : Self.ink
        let small = bounds.width < SlideCardView.smallCardWidth
        let inset: CGFloat = small ? 6 : 8
        let size: CGFloat = small ? 9.5 : 10.5
        let numberFont = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .bold)
        let numberAttributes: [NSAttributedString.Key: Any] = [
            .font: numberFont, .foregroundColor: color == nil ? ink : ink.withAlphaComponent(0.72),
        ]
        let numberSize = (number as NSString).size(withAttributes: numberAttributes)
        let numberRect = NSRect(
            x: bounds.width - inset - ceil(numberSize.width), y: (bounds.height - numberSize.height) / 2,
            width: ceil(numberSize.width), height: numberSize.height)
        (number as NSString).draw(in: numberRect, withAttributes: numberAttributes)
        guard labelStyle != .none, !label.isEmpty else { return }
        let text = label.uppercased(with: Locale.current)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let nameFont = NSFont.systemFont(ofSize: size, weight: .heavy)
        let nameAttributes: [NSAttributedString.Key: Any] = [
            .font: nameFont, .foregroundColor: labelStyle == .continuation ? ink.withAlphaComponent(0.5) : ink,
            .kern: 0.6, .paragraphStyle: paragraph,
        ]
        let lineHeight = ceil(nameFont.ascender - nameFont.descender)
        let nameWidth = numberRect.minX - inset - 6
        guard nameWidth > 8 else { return }
        (text as NSString).draw(
            with: NSRect(x: inset, y: (bounds.height - lineHeight) / 2, width: nameWidth, height: lineHeight),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: nameAttributes)
    }
}

/// Chín màu dải đoạn (Phuoc duyệt 2026-12-30, mẫu `design/slide-section-strip.html`): tươi, chữ tối đè lên đạt tương
/// phản 7 đến 14; mọi cặp cách xa nhau (đã đo ΔE OKLab, kiểm cả mù màu đỏ lục), không gần cam "đang lên màn".
enum SectionStripPalette {
    static func color(_ slot: SectionColorSlot) -> NSColor {
        switch slot {
        case .intro: return rgb(0xEEF0F5)
        case .verse1: return rgb(0x7F9ED9)
        case .verse2: return rgb(0xE5B650)
        case .verse3: return rgb(0x3FB785)
        case .verse4: return rgb(0xDCBFFD)
        case .prechorus: return rgb(0x4CCBDF)
        case .chorus: return rgb(0xE08FA8)
        case .bridge: return rgb(0xC9E070)
        case .ending: return rgb(0xB39463)
        }
    }

    private static func rgb(_ hex: Int) -> NSColor {
        NSColor(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension SlideCard {
    /// Màu đoạn: màu đặt riêng trong bộ trình chiếu, không thì theo loại đoạn; `nil` khi đoạn không có màu.
    @MainActor var sectionColor: NSColor? {
        if let custom = groupColor {
            return NSColor(
                srgbRed: CGFloat(custom.red) / 255, green: CGFloat(custom.green) / 255,
                blue: CGFloat(custom.blue) / 255, alpha: CGFloat(custom.alpha) / 255)
        }
        return Self.sectionColor(groupKind, number: groupNumber)
    }

    /// Màu theo loại đoạn (Câu theo số câu); `nil` khi đoạn tên riêng.
    @MainActor static func sectionColor(_ kind: GroupLabelKind?, number: Int? = nil) -> NSColor? {
        SectionColorSlot.slot(kind: kind, number: number).map(SectionStripPalette.color)
    }
}

final class SlideCardItem: NSCollectionViewItem {
    let cardView = SlideCardView()

    override func loadView() {
        view = cardView
    }

    override func apply(_ layoutAttributes: NSCollectionViewLayoutAttributes) {
        super.apply(layoutAttributes)
        if let attributes = layoutAttributes as? SlideGridLayoutAttributes {
            cardView.setStrip(height: attributes.stripHeight, label: attributes.stripLabel)
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cardView.resetForReuse()
    }
}

/// Chữ trang trên nút: màu trầm ấm chuyển sắc nhẹ từ trên xuống (Phuoc 2026-12-30 "Màu text slide đầm hơn để hợp với
/// style hiện tại, có gradient nhẹ"; mẫu `design/slide-text-font.html`). Vẽ một lần vào lớp của view (chữ rồi tô dải
/// màu bằng `sourceIn`), cuộn lưới không vẽ lại. Điểm tối nhất `#B9B4AC` trên nút `#1F1F21` tương phản ~8:1.
final class SlideTextView: NSView {
    var stringValue = "" { didSet { if stringValue != oldValue { needsDisplay = true } } }
    var font = NSFont.systemFont(ofSize: 11) { didSet { needsDisplay = true } }
    var alignment: NSTextAlignment = .center { didSet { needsDisplay = true } }
    static let top = NSColor(srgbRed: 0.925, green: 0.910, blue: 0.882, alpha: 1)
    static let bottom = NSColor(srgbRed: 0.725, green: 0.706, blue: 0.675, alpha: 1)
    private static let gradient = NSGradient(starting: top, ending: bottom)

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !stringValue.isEmpty, bounds.width > 4, let context = NSGraphicsContext.current?.cgContext else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineHeightMultiple = 1.08
        let measure: [NSAttributedString.Key: Any] = [.font: font]
        // Cân dòng bằng hàm thuần ở lõi (dùng chung với mẫu và màn LED): vừa một dòng thì giữ, không thì chia cân,
        // không rớt một chữ. Bớt 2 điểm cho chắc khung chữ không tự ngắt thêm.
        let lines = SlideTextBalance.lines(stringValue, maxWidth: Double(bounds.width - 2)) {
            Double(($0 as NSString).size(withAttributes: measure).width)
        }
        let text = NSAttributedString(
            string: lines.joined(separator: "\n"),
            attributes: [.font: font, .foregroundColor: NSColor.white, .paragraphStyle: paragraph])
        let lineHeight = ceil(NSLayoutManager().defaultLineHeight(for: font) * 1.08)
        guard lineHeight > 0 else { return }
        // Chỉ vẽ số dòng trọn vẹn vừa khung; dòng cuối cắt bằng dấu "…".
        let box = NSRect(x: 0, y: 0, width: bounds.width, height: floor(bounds.height / lineHeight) * lineHeight)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        text.draw(with: box, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        context.setBlendMode(.sourceIn)
        Self.gradient?.draw(in: box, angle: 90)
        context.endTransparencyLayer()
    }
}

/// Phông chữ trên nút trang (Phuoc chọn Inter 2026-12-30, mẫu `design/slide-text-font.html`). Inter (giấy phép OFL,
/// `App/Resources/Fonts/Inter-LICENSE.txt`) nhúng trong gói, đăng ký riêng cho tiến trình ở lần dùng đầu; thiếu tệp hay
/// đăng ký lỗi thì dùng phông hệ thống, không làm hỏng lưới.
private let slideFontLog = Logger(.live, "SlideTextFont")

@MainActor enum SlideTextFont {
    private static let registered: Bool = {
        let bundle = Bundle.main
        let urls = ["Inter-Medium", "Inter-SemiBold"].compactMap {
            bundle.url(forResource: $0, withExtension: "ttf")
                ?? bundle.url(forResource: $0, withExtension: "ttf", subdirectory: "Fonts")
        }
        guard !urls.isEmpty else {
            slideFontLog.error("Thiếu tệp phông Inter trong gói, dùng phông hệ thống")
            return false
        }
        for url in urls {
            var error: Unmanaged<CFError>?
            // Đã đăng ký từ trước (lỗi "đã có") vẫn dùng được: chỉ cần phông tạo ra được ở dưới.
            if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                let why = error?.takeRetainedValue().localizedDescription ?? "?"
                let file = url.lastPathComponent
                slideFontLog.notice("Đăng ký phông \(file, privacy: .public): \(why, privacy: .public)")
            }
        }
        if NSFont(name: "Inter-Medium", size: 13) == nil {
            slideFontLog.error("Không tạo được phông Inter sau khi đăng ký, dùng phông hệ thống")
        }
        return true
    }()

    static func font(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let name = weight == .semibold ? "Inter-SemiBold" : "Inter-Medium"
        if registered, let font = NSFont(name: name, size: size) { return font }
        return NSFont.systemFont(ofSize: size, weight: weight)
    }
}

final class SlideCardView: NSView {
    enum State: Equatable {
        case normal
        case next
        case live
        /// Dò theo lời hát gợi ý trang này (viền `accentLine` mảnh, không phải viền "đang lên màn").
        case hint
    }

    var onActivate: (@MainActor (Int, Bool) -> Void)?
    var pinTitle: (@MainActor (Int) -> String?)?
    var onPin: (@MainActor (Int) -> Void)?
    /// Thả thẻ lên trang (T1.29): dòng gợi ý cho chuỗi kéo (`⌥` đang giữ hay không); `nil` là trang không nhận.
    var dropHint: (@MainActor (Int, String, Bool) -> String?)?
    /// Thả xong: gắn vào trang thứ `index`.
    var onDrop: (@MainActor (Int, String, Bool) -> Bool)?
    /// Mục trình đơn thêm của thẻ (gỡ nền riêng, hành động của trang).
    var extraMenu: (@MainActor (Int) -> [SlideCardMenuEntry])?
    /// Mã kéo của trang (T1.31); `nil` là không kéo được.
    var dragPayload: (@MainActor (Int) -> String?)?
    /// Lần nhấn ở hàng số trang, nhãn đang chờ: kéo thì thành kéo thẻ, nhả tại chỗ thì lên màn như bấm.
    private var pendingPress: (event: NSEvent, payload: String)?

    private let frameView = FlippedView()
    /// Viền cam đứt khi thẻ đang kéo thả được lên trang (mẫu mục 2).
    private let dropBorder = CAShapeLayer()
    private let dropLabel = PaddedLabel()
    private var dropText: String?
    private let imageView = NSView()
    private let fallbackText = SlideTextView()
    private let ring = NSView()
    /// Lớp phủ cam của thẻ đang lên màn (mẫu `design/slide-pads.html`): sáng tối theo nhịp thở.
    private let tint = NSView()
    private let tintGradient = CAGradientLayer()
    private let badge = PaddedLabel()
    /// Tam giác cam bám mép trái thẻ kế tiếp (Phuoc chọn C 2026-12-30, thay nhãn "Kế tiếp"; mẫu
    /// `design/next-slide-arrows.html`). Nằm trên thẻ chứ không trong `frameView` để thò được ra khe bên trái.
    private let nextArrows = NextSlideTabView()
    /// Thẻ hẹp hơn mức này dùng nhãn trạng thái nhỏ.
    static let smallCardWidth: CGFloat = 130
    /// Dấu số hành động theo trang ở góc trên trái (`.act-badge`).
    private let actionMark = ActionMark()
    /// Vòng đếm tự sang trang (`.ring`), dưới nhãn "Trên màn".
    private let countdownRing = CountdownRing()
    /// Dải màu đoạn ở đáy thẻ: tên đoạn, số trang; cũng là chỗ nắm để kéo thẻ (T1.31).
    private let strip = SlideSectionStripView()
    private var stripHeight: CGFloat = SlideGridLayout.stripHeight
    private var stripLabel: SlideGridArrangement.StripLabel = .none

    private var card: SlideCard?
    /// Ảnh thu nhỏ đang hiện, cho hình đi theo con trỏ khi kéo thẻ.
    private var shownImage: CGImage?
    private var isTextOnly = false
    private var state: State = .normal
    private var isHovered = false
    private var tracking: NSTrackingArea?
    private static let breathKey = "breath"
    private static let bumpKey = "bump"
    /// Bo góc nút trang và nút đoạn (Phuoc 2026-12-29 "ít bo góc hơn").
    static let radius: CGFloat = 4
    /// Nền xám phẳng của nút trang (`#1f1f21`), di chuột sáng lên một chút.
    static let padColor = NSColor(srgbRed: 0.122, green: 0.122, blue: 0.129, alpha: 1)
    private static let padHoverColor = NSColor(srgbRed: 0.149, green: 0.149, blue: 0.161, alpha: 1)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false

        ring.wantsLayer = true
        frameView.wantsLayer = true
        frameView.layer?.cornerRadius = Self.radius
        frameView.layer?.masksToBounds = true
        frameView.layer?.backgroundColor = Self.padColor.cgColor
        imageView.wantsLayer = true
        imageView.layer?.contentsGravity = .resizeAspectFill
        tint.wantsLayer = true
        tintGradient.colors = [
            NSColor(srgbRed: 0.99, green: 0.66, blue: 0.45, alpha: 0.30).cgColor,
            NSColor(srgbRed: 0.80, green: 0.36, blue: 0.14, alpha: 0.42).cgColor,
        ]
        tintGradient.startPoint = CGPoint(x: 0, y: 0)
        tintGradient.endPoint = CGPoint(x: 1, y: 1)
        tint.layer?.addSublayer(tintGradient)
        tint.isHidden = true
        // Quầng cam thở quanh thẻ đang lên màn: bóng của lớp thẻ, không cần lớp riêng.
        layer?.shadowColor = NSColor(Palette.accent).cgColor
        layer?.shadowOffset = .zero
        layer?.shadowRadius = 13
        layer?.shadowOpacity = 0

        fallbackText.font = SlideTextFont.font(size: 11, weight: .semibold)
        fallbackText.alignment = .center

        badge.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        badge.isHidden = true

        addSubview(frameView)
        frameView.addSubview(imageView)
        frameView.addSubview(fallbackText)
        frameView.addSubview(tint)
        frameView.addSubview(strip)
        frameView.addSubview(badge)
        frameView.addSubview(actionMark)
        frameView.addSubview(countdownRing)
        actionMark.isHidden = true
        countdownRing.isHidden = true
        addSubview(ring)
        addSubview(nextArrows)
        nextArrows.isHidden = true
        dropBorder.fillColor = nil
        dropBorder.lineWidth = 2
        dropBorder.lineDashPattern = [5, 3]
        dropBorder.isHidden = true
        layer?.addSublayer(dropBorder)
        dropLabel.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        dropLabel.isHidden = true
        frameView.addSubview(dropLabel)
        registerForDraggedTypes([.string])

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    override var isFlipped: Bool { true }

    func configure(card: SlideCard, state: State, image: CGImage?, textOnly: Bool = false) {
        self.card = card
        applyTextMode(textOnly)
        self.state = state
        applyStrip()
        fallbackText.stringValue = card.text
        setImage(image)
        let disabled = card.enabled ? 1.0 : 0.3
        imageView.alphaValue = disabled
        fallbackText.alphaValue = disabled
        strip.alphaValue = card.enabled ? 1 : 0.5
        let label = String(format: String(localized: "Slide %@, %@"), card.number, card.label)
        setAccessibilityLabel(card.enabled ? label : label + ", " + String(localized: "disabled"))
        actionMark.configure(
            count: card.actionCount, missing: card.actionsMissing, muted: card.actionsMuted,
            background: card.hasOwnBackground)
        setAccessibilityHelp(Self.markTooltip(card))
        applyAppearance()
        needsLayout = true
    }

    /// Cao dải và chữ tên đoạn theo chỗ của thẻ trong lưới (đầu đoạn, đầu hàng).
    func setStrip(height: CGFloat, label: SlideGridArrangement.StripLabel) {
        guard height != stripHeight || label != stripLabel else { return }
        stripHeight = height
        stripLabel = label
        applyStrip()
        needsLayout = true
    }

    private func applyStrip() {
        guard let card else { return }
        strip.configure(
            label: card.label, style: card.label.isEmpty ? .none : stripLabel, number: card.number,
            color: card.label.isEmpty ? nil : card.sectionColor)
    }

    func setState(_ state: State) {
        guard state != self.state else { return }
        self.state = state
        applyAppearance()
        if state == .live { bump() }
    }

    /// Nhún thu nhỏ thật nhẹ khi thẻ vừa lên màn (Phuoc 2026-12-29): 0,975 rồi bật về, ~0,5 giây. Giảm chuyển động
    /// thì bỏ.
    private func bump() {
        guard let layer, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, bounds.width > 0 else { return }
        // Lớp của NSView neo ở góc (0, 0): co quanh tâm bằng dời, co, dời ngược.
        let center = CATransform3DMakeTranslation(bounds.midX, bounds.midY, 0)
        let back = CATransform3DMakeTranslation(-bounds.midX, -bounds.midY, 0)
        let squeezed = CATransform3DConcat(CATransform3DConcat(back, CATransform3DMakeScale(0.975, 0.975, 1)), center)
        let animation = CAKeyframeAnimation(keyPath: "transform")
        animation.values = [CATransform3DIdentity, squeezed, CATransform3DIdentity].map { NSValue(caTransform3D: $0) }
        animation.keyTimes = [0, 0.3, 1]
        animation.duration = 0.5
        animation.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(controlPoints: 0.34, 1.45, 0.55, 1),
        ]
        layer.add(animation, forKey: Self.bumpKey)
    }

    /// Vòng đếm chỉ hiện trên thẻ đang lên màn có hẹn giờ tự sang trang.
    func setCountdown(_ countdown: SlideCountdown?) {
        countdownRing.countdown = countdown
        countdownRing.isHidden = countdown == nil
    }

    /// "Chỉ chữ": lời trang cỡ 13, canh giữa, cân dòng (Phuoc 2026-12-30), trên nút xám; thường thì chữ dự phòng
    /// căn giữa khi chưa có ảnh.
    private func applyTextMode(_ textOnly: Bool) {
        guard textOnly != isTextOnly else { return }
        isTextOnly = textOnly
        fallbackText.font = SlideTextFont.font(size: textOnly ? 13 : 11, weight: textOnly ? .medium : .semibold)
        needsLayout = true
    }

    func setImage(_ image: CGImage?) {
        shownImage = image
        imageView.layer?.contents = image
        fallbackText.isHidden = image != nil
    }

    // MARK: - Bố cục

    override func layout() {
        super.layout()
        // Hình 16:9 ở trên, dải đoạn ở đáy; cả thẻ bo góc chung (frameView cắt theo góc bo).
        let band = min(stripHeight, max(0, bounds.height - 20))
        let frameHeight = bounds.height - band
        let frameRect = bounds
        let imageRect = NSRect(x: 0, y: 0, width: bounds.width, height: frameHeight)
        frameView.frame = frameRect
        imageView.frame = imageRect
        tint.frame = imageRect
        // Nửa trong nửa ngoài mép trái, giữa chiều cao hình (khe giữa thẻ 10, lề lưới 20 nên không chạm thẻ bên trái).
        let tabSize = bounds.width < Self.smallCardWidth ? NSSize(width: 14, height: 20) : NSSize(width: 18, height: 26)
        nextArrows.frame = NSRect(
            x: -tabSize.width / 2, y: ((frameHeight - tabSize.height) / 2).rounded(), width: tabSize.width,
            height: tabSize.height)
        strip.frame = NSRect(x: 0, y: frameHeight, width: bounds.width, height: band)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tintGradient.frame = tint.bounds
        layer?.shadowPath = CGPath(
            roundedRect: frameRect, cornerWidth: Self.radius, cornerHeight: Self.radius, transform: nil)
        CATransaction.commit()
        fallbackText.frame = imageRect.insetBy(dx: isTextOnly ? 12 : 10, dy: isTextOnly ? 8 : 10)
        // Thẻ nhỏ (khung Trang chiếu hẹp, nhiều cột): nhãn "Trên màn" nhỏ lại và không rộng quá nửa thẻ, để không che
        // hết chữ trên hình (Phuoc 2026-12-28 "Giao diện bị cắt, bể, chồng lấn").
        let isSmallCard = bounds.width < Self.smallCardWidth
        let badgeFont = NSFont.systemFont(ofSize: isSmallCard ? 9.5 : 11, weight: .semibold)
        if badge.font != badgeFont { badge.font = badgeFont }
        let badgeWidth = min(badge.fittingWidth, isSmallCard ? (bounds.width * 0.6).rounded() : bounds.width)
        badge.frame = NSRect(
            x: bounds.width - badgeWidth, y: 0, width: badgeWidth, height: isSmallCard ? 16 : 20)
        let markWidth = actionMark.fittingWidth
        actionMark.frame = NSRect(x: 6, y: 6, width: markWidth, height: 18)
        // Thẻ nhỏ (8 cột): vòng đếm thu lại để không che hết hình.
        let ringSide: CGFloat = frameHeight < 90 ? 24 : 30
        countdownRing.frame = NSRect(x: bounds.width - ringSide - 6, y: 26, width: ringSide, height: ringSide)
        // Câu đọc bằng lời hiện khi di chuột lên dấu (cả thẻ là một nút nên dùng vùng gợi ý thay cho `toolTip`).
        removeAllToolTips()
        if let card, let tooltip = Self.markTooltip(card) {
            addToolTip(actionMark.frame, owner: tooltip as NSString, userData: nil)
        }
        // Tên đoạn dài bị cắt "…" trên dải: di chuột lên dải xem đủ.
        if let card, !card.label.isEmpty {
            addToolTip(strip.frame, owner: card.label as NSString, userData: nil)
        }
        ring.frame = frameRect.insetBy(dx: -1.5, dy: -1.5)
        dropBorder.frame = bounds
        dropBorder.path = CGPath(
            roundedRect: frameRect.insetBy(dx: -1, dy: -1), cornerWidth: Self.radius + 1,
            cornerHeight: Self.radius + 1, transform: nil)
        let hintWidth = min(dropLabel.fittingWidth, bounds.width)
        dropLabel.frame = NSRect(x: 0, y: max(0, frameHeight - 22), width: hintWidth, height: 22)
    }

    // MARK: - Màu và trạng thái

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyAppearance()
    }

    private func applyAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            applyColors()
        }
        updateBreathing()
    }

    /// Kiểu nút trang (mẫu `design/slide-pads.html`, Phuoc duyệt 2026-12-29): nút xám phẳng không viền; đang lên màn
    /// phủ cam thở + viền cam 1,5; kế tiếp không viền, không thở, chỉ có nhãn.
    private func applyColors() {
        guard let ringLayer = ring.layer, let frameLayer = frameView.layer else { return }
        ringLayer.cornerRadius = Self.radius + 1.5
        frameLayer.borderWidth = 0
        frameLayer.backgroundColor = (isHovered && state != .live ? Self.padHoverColor : Self.padColor).cgColor
        switch state {
        case .live:
            ringLayer.borderWidth = 1.5
            ringLayer.borderColor = NSColor(Palette.accent).cgColor
        case .hint:
            ringLayer.borderWidth = 1.5
            ringLayer.borderColor = NSColor(Palette.accentLine).cgColor
        case .next, .normal:
            ringLayer.borderWidth = 0
        }
        tint.isHidden = state != .live

        switch state {
        case .live:
            // Phuoc 2026-12-30 "Bỏ label Trên màn": nhận ra thẻ đang chiếu bằng phủ cam thở; VoiceOver vẫn đọc.
            badge.isHidden = true
        case .next:
            // Phuoc 2026-12-30: bỏ nhãn chữ, nhận ra thẻ kế bằng tam giác cam ở mép trái; VoiceOver vẫn đọc "Kế tiếp".
            badge.isHidden = true
        case .hint:
            badge.stringValue = String(localized: "Đang hát tới đây")
            badge.textColor = .white
            badge.fill = NSColor.black.withAlphaComponent(0.65).cgColor
            badge.isHidden = false
        case .normal:
            badge.isHidden = true
        }
        nextArrows.isHidden = state != .next
        setAccessibilityValue(
            state == .live ? String(localized: "On screen") : state == .next ? String(localized: "Up next") : nil)
    }

    /// Thẻ đang lên màn thở 2,6 giây (Phuoc 2026-12-29 "thở ok"): lớp phủ cam mờ rõ 0,35 ↔ 1 và quầng cam lan ra theo
    /// cùng nhịp. Giảm chuyển động: phủ và quầng đứng yên.
    private func updateBreathing() {
        nextArrows.setRunning(state == .next && window != nil)
        guard let layer, let tintLayer = tint.layer else { return }
        tintLayer.removeAnimation(forKey: Self.breathKey)
        layer.removeAnimation(forKey: Self.breathKey)
        guard state == .live else {
            layer.shadowOpacity = 0
            tintLayer.opacity = 1
            return
        }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            tintLayer.opacity = 0.8
            layer.shadowOpacity = 0.4
            return
        }
        tintLayer.opacity = 1
        layer.shadowOpacity = 0.6
        tintLayer.add(Self.breath(keyPath: "opacity", low: 0.35, high: 1), forKey: Self.breathKey)
        let glow = CAAnimationGroup()
        glow.animations = [
            Self.breath(keyPath: "shadowOpacity", low: 0.15, high: 0.6),
            Self.breath(keyPath: "shadowRadius", low: 6, high: 18),
        ]
        glow.duration = Motion.breath
        glow.repeatCount = .infinity
        layer.add(glow, forKey: Self.breathKey)
    }

    private static func breath(keyPath: String, low: Double, high: Double) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = [low, high, low]
        animation.keyTimes = [0, 0.5, 1]
        animation.duration = Motion.breath
        animation.repeatCount = .infinity
        animation.timingFunctions = [
            CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeInEaseOut),
        ]
        return animation
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        nextArrows.setRunning(state == .next && window != nil)
    }

    // MARK: - Chuột

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking {
            removeTrackingArea(tracking)
        }
        let area = NSTrackingArea(
            rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        applyAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        applyAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        // T1.31: bấm hình là lên màn ngay lúc nhấn, không chờ xem có kéo không (độ trễ bấm thẻ). Muốn kéo trang lên
        // nút Cảnh thì nắm số trang ở góc dưới trái nút: chỗ này chờ nhả chuột mới lên màn.
        if let card, isHandle(convert(event.locationInWindow, from: nil)), let payload = dragPayload?(card.index) {
            pendingPress = (event, payload)
            return
        }
        // Giữ ⌥: chiếu trần, không chạy hành động theo trang (TD.4).
        activate(bare: event.modifierFlags.contains(.option))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let press = pendingPress else { return }
        let start = press.event.locationInWindow
        let moved = hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y)
        guard moved >= Self.dragThreshold else { return }
        pendingPress = nil
        let item = NSDraggingItem(pasteboardWriter: press.payload as NSString)
        item.setDraggingFrame(frameView.frame, contents: dragImage())
        beginDraggingSession(with: [item], event: press.event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        guard pendingPress != nil else { return }
        pendingPress = nil
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        activate(bare: event.modifierFlags.contains(.option))
    }

    private static let dragThreshold: CGFloat = 4

    /// Chỗ nắm để kéo thẻ: cả dải đoạn ở đáy (trước là số trang ở góc dưới trái).
    private func isHandle(_ point: NSPoint) -> Bool {
        point.y > bounds.height - max(stripHeight, 16)
    }

    /// Hình trang mờ đi theo con trỏ; chưa có ảnh thu nhỏ thì là ô xám.
    private func dragImage() -> NSImage {
        let size = frameView.frame.size
        guard size.width > 0, size.height > 0 else { return NSImage() }
        let picture = shownImage.map { NSImage(cgImage: $0, size: size) }
        let image = NSImage(size: size)
        image.lockFocus()
        let rect = NSRect(origin: .zero, size: size)
        if let picture {
            picture.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 0.8)
        } else {
            NSColor.darkGray.withAlphaComponent(0.8).setFill()
            rect.fill()
        }
        image.unlockFocus()
        return image
    }

    override func accessibilityPerformPress() -> Bool {
        activate(bare: false)
        return true
    }

    /// Thẻ cũ được dùng lại cho trang khác.
    func resetForReuse() {
        isHovered = false
        pendingPress = nil
        setDropText(nil)
        setImage(nil)
        setCountdown(nil)
    }

    /// Cả thẻ là một nút: bấm vào hình, viền hay nhãn đều lên màn.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) != nil ? self : nil
    }

    /// Câu của dấu góc trên trái: nền riêng (cách gỡ) rồi các hành động; `nil` khi không có dấu.
    static func markTooltip(_ card: SlideCard) -> String? {
        var lines: [String] = []
        if card.hasOwnBackground {
            lines.append(String(localized: "Có nền riêng. Chuột phải › Gỡ nền riêng để về nền mẫu"))
        }
        if card.actionCount > 0 {
            lines.append(card.actionTooltip)
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private func activate(bare: Bool) {
        guard let card else { return }
        onActivate?(card.index, bare)
    }

    /// Trình đơn chuột phải: ghim hoặc gỡ trang khỏi Bảng bấm nhanh (TD.7); gỡ nền riêng, hành động của trang (T1.29).
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let card else { return nil }
        let menu = NSMenu()
        if let title = pinTitle?(card.index) {
            let item = NSMenuItem(title: title, action: #selector(pinFromMenu), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        let extra = extraMenu?(card.index) ?? []
        if !extra.isEmpty {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            for entry in extra {
                if entry.separatorBefore { menu.addItem(.separator()) }
                menu.addItem(Self.menuItem(entry))
            }
        }
        return menu.items.isEmpty ? nil : menu
    }

    private static func menuItem(_ entry: SlideCardMenuEntry) -> NSMenuItem {
        let item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
        item.state = entry.isChecked ? .on : .off
        if let dot = entry.dot {
            item.image = dotImage(dot)
        }
        if entry.isCaption {
            item.isEnabled = false
            return item
        }
        if entry.children.isEmpty {
            let target = SlideCardMenuTarget(entry.action)
            item.action = #selector(SlideCardMenuTarget.run)
            item.target = target
            item.representedObject = target
            item.isEnabled = entry.action != nil
        } else {
            let submenu = NSMenu()
            for child in entry.children {
                if child.separatorBefore { submenu.addItem(.separator()) }
                submenu.addItem(menuItem(child))
            }
            item.submenu = submenu
        }
        return item
    }

    /// Chấm tròn 8 pt màu đoạn cho mục trình đơn.
    private static func dotImage(_ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    @objc private func pinFromMenu() {
        guard let card else { return }
        onPin?(card.index)
    }

    // MARK: - Thả thẻ lên trang (T1.29)

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        dropOperation(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        dropOperation(sender)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        setDropText(nil)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        setDropText(nil)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        defer { setDropText(nil) }
        guard let card, let payload = sender.draggingPasteboard.string(forType: .string) else { return false }
        return onDrop?(card.index, payload, NSEvent.modifierFlags.contains(.option)) ?? false
    }

    private func dropOperation(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard let card, let dropHint, let payload = sender.draggingPasteboard.string(forType: .string),
            let text = dropHint(card.index, payload, NSEvent.modifierFlags.contains(.option))
        else {
            setDropText(nil)
            return []
        }
        setDropText(text)
        return .copy
    }

    private func setDropText(_ text: String?) {
        guard text != dropText else { return }
        dropText = text
        dropBorder.strokeColor = NSColor(Palette.accent).cgColor
        dropBorder.isHidden = text == nil
        dropLabel.stringValue = text ?? ""
        dropLabel.textColor = NSColor(Palette.onAccent)
        dropLabel.fill = NSColor(Palette.accent).cgColor
        dropLabel.isHidden = text == nil
        needsLayout = true
    }
}

/// Thẻ trang là nguồn kéo (T1.31): chỉ trong ứng dụng, luôn là bản chép (trang không rời khỏi bài).
extension SlideCardView: NSDraggingSource {
    func draggingSession(
        _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        context == .withinApplication ? .copy : []
    }
}

/// Một mục trình đơn chuột phải của thẻ trang: có `action` là mục bấm được, có `children` là mục con.
struct SlideCardMenuEntry {
    var title: String
    var action: (@MainActor () -> Void)?
    var children: [SlideCardMenuEntry] = []
    /// Dấu ✓ (đoạn hiện tại của trang ở mục Đoạn).
    var isChecked = false
    /// Chấm màu trước chữ (màu đoạn).
    var dot: NSColor?
    /// Dòng chú thích mờ, không bấm được.
    var isCaption = false
    /// Vạch ngăn đứng trước mục.
    var separatorBefore = false
}

/// Đích của mục trình đơn thẻ trang, giữ sống theo mục (`representedObject`).
@MainActor final class SlideCardMenuTarget: NSObject {
    private let action: (@MainActor () -> Void)?

    init(_ action: (@MainActor () -> Void)?) {
        self.action = action
    }

    @objc func run() {
        action?()
    }
}

/// Dấu số hành động theo trang (`.act-badge`): nền đen 66 %, biểu tượng danh sách và số. Có hành động trỏ tới thứ
/// không còn: chữ màu trễ (cam). Công tắc tổng tắt: mờ đi. Trang có nền riêng: thêm biểu tượng ảnh ở đầu dấu
/// (2026-12-30), trang chỉ có nền riêng thì dấu chỉ có biểu tượng ảnh.
final class ActionMark: NSView {
    private let backgroundIcon = NSImageView()
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var showsBackground = false
    private var showsActions = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 3
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.66).cgColor
        icon.image = NSImage(systemSymbolName: "list.bullet", accessibilityDescription: nil)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
        backgroundIcon.image = NSImage(systemSymbolName: "photo", accessibilityDescription: nil)
        backgroundIcon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
        backgroundIcon.contentTintColor = .white
        label.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        addSubview(backgroundIcon)
        addSubview(icon)
        addSubview(label)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    private var backgroundWidth: CGFloat { showsBackground ? 11 + (showsActions ? 4 : 0) : 0 }

    var fittingWidth: CGFloat {
        let actions = showsActions ? 11 + 3 + label.intrinsicContentSize.width.rounded(.up) : 0
        return 5 + backgroundWidth + actions + 5
    }

    func configure(count: Int, missing: Bool, muted: Bool, background: Bool = false) {
        showsBackground = background
        showsActions = count > 0
        isHidden = count == 0 && !background
        backgroundIcon.isHidden = !background
        icon.isHidden = count == 0
        label.isHidden = count == 0
        label.stringValue = "\(count)"
        let color = missing ? NSColor(Palette.late) : NSColor.white
        label.textColor = color
        icon.contentTintColor = color
        alphaValue = muted ? 0.4 : 1
        needsLayout = true
    }

    override func layout() {
        super.layout()
        backgroundIcon.frame = NSRect(x: 5, y: (bounds.height - 11) / 2, width: 11, height: 11)
        let start = 5 + backgroundWidth
        icon.frame = NSRect(x: start, y: (bounds.height - 11) / 2, width: 11, height: 11)
        let size = label.intrinsicContentSize
        label.frame = NSRect(
            x: start + 14, y: ((bounds.height - size.height) / 2).rounded(), width: size.width.rounded(.up),
            height: size.height)
    }
}

/// Vòng đếm tự sang trang (`.ring`): vòng nền mờ, cung trắng ngắn dần, số giây ở giữa. Chỉ chạy đồng hồ 4 Hz khi
/// thẻ đang hiện và hẹn giờ đang chạy; tạm dừng thì vòng đứng yên và số giây có dấu "‖".
final class CountdownRing: NSView {
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()
    private let label = NSTextField(labelWithString: "")
    private var timer: Timer?

    var countdown: SlideCountdown? {
        didSet {
            guard countdown != oldValue else { return }
            refresh()
            updateTimer()
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        track.fillColor = nil
        track.strokeColor = NSColor.white.withAlphaComponent(0.22).cgColor
        track.lineWidth = 2.5
        arc.fillColor = nil
        arc.strokeColor = NSColor.white.cgColor
        arc.lineWidth = 2.5
        arc.lineCap = .round
        layer?.addSublayer(track)
        layer?.addSublayer(arc)
        label.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        label.textColor = .white
        label.alignment = .center
        addSubview(label)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    override func layout() {
        super.layout()
        let rect = bounds.insetBy(dx: 2, dy: 2)
        let path = CGPath(ellipseIn: rect, transform: nil)
        track.frame = bounds
        track.path = path
        // Cung bắt đầu ở đỉnh, chạy theo chiều kim đồng hồ.
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let arcPath = CGMutablePath()
        arcPath.addArc(
            center: center, radius: rect.width / 2, startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi, clockwise: true)
        arc.frame = bounds
        arc.path = arcPath
        let size = label.intrinsicContentSize
        label.frame = NSRect(
            x: 0, y: ((bounds.height - size.height) / 2).rounded(), width: bounds.width, height: size.height)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateTimer()
    }

    override var isHidden: Bool {
        didSet { updateTimer() }
    }

    /// Giây còn lại lúc `now`.
    static func remaining(_ countdown: SlideCountdown, now: Date) -> Double {
        guard let dueAt = countdown.dueAt else { return max(0, countdown.remaining) }
        return max(0, dueAt.timeIntervalSince(now))
    }

    private func refresh() {
        guard let countdown else { return }
        let left = Self.remaining(countdown, now: Date())
        let fraction = countdown.total > 0 ? min(1, left / countdown.total) : 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arc.strokeEnd = fraction
        CATransaction.commit()
        let seconds = Int(left.rounded(.up))
        label.stringValue = countdown.dueAt == nil ? "‖\(seconds)" : "\(seconds)"
        needsLayout = true
    }

    private func updateTimer() {
        let running = countdown?.dueAt != nil && window != nil && !isHidden
        if running, timer == nil {
            let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else if !running {
            timer?.invalidate()
            timer = nil
        }
    }
}

/// Hẹn giờ tự sang trang của trang đang lên màn, rút từ `ShowState.autoAdvance` (TD.4).
struct SlideCountdown: Equatable {
    /// Lúc tới hạn; `nil` khi đang tạm dừng.
    var dueAt: Date?
    /// Giây còn lại lúc tạm dừng.
    var remaining: Double
    /// Tổng giây đặt trên trang, để vẽ cung.
    var total: Double
}

/// Nhãn nhỏ có nền và lề (`.pill`), bo góc dưới trái như `.slide-card__tag`.
final class PaddedLabel: NSView {
    private let label = NSTextField(labelWithString: "")

    var stringValue: String {
        get { label.stringValue }
        set {
            label.stringValue = newValue
            needsLayout = true
        }
    }

    var textColor: NSColor? {
        get { label.textColor }
        set { label.textColor = newValue }
    }

    var font: NSFont? {
        get { label.font }
        set { label.font = newValue }
    }

    var fill: CGColor? {
        didSet { layer?.backgroundColor = fill }
    }

    /// Bề ngang vừa chữ cộng lề 8 px mỗi bên.
    var fittingWidth: CGFloat {
        label.intrinsicContentSize.width.rounded(.up) + 16
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = Metrics.radius
        layer?.maskedCorners = [.layerMinXMinYCorner]
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    override func layout() {
        super.layout()
        let size = label.intrinsicContentSize
        // Nhãn bị ép hẹp hơn chữ thì rút "…", không tràn ra ngoài nền.
        let width = min(size.width.rounded(.up), max(0, bounds.width - 8))
        label.frame = NSRect(
            x: ((bounds.width - width) / 2).rounded(), y: ((bounds.height - size.height) / 2).rounded(),
            width: width, height: size.height)
    }
}

/// Khung có gốc toạ độ ở góc trên trái, cho bố cục từ trên xuống.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Tam giác cam bám mép trái thẻ kế tiếp (Phuoc 2026-12-30 "thay nhãn Kế tiếp bằng mảng mũi tên ở bên trái slide", chọn
/// phương án C ở mẫu `design/next-slide-arrows.html`): tam giác cam viền tối, bóng nhẹ, nhích sang phải theo nhịp 1,6 giây.
/// Giảm chuyển động: đứng yên. Chỉ lớp Core Animation, không vẽ lại mỗi khung.
final class NextSlideTabView: NSView {
    static let animationKey = "next-tab"
    static let period: CFTimeInterval = 1.6

    private let shape = CAShapeLayer()
    private var isRunning = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        shape.fillColor = NSColor(Palette.accent).cgColor
        shape.strokeColor = NSColor(srgbRed: 0.102, green: 0.059, blue: 0.031, alpha: 1).cgColor
        shape.lineWidth = 1.5
        shape.lineJoin = .round
        shape.shadowColor = NSColor.black.cgColor
        shape.shadowOpacity = 0.6
        shape.shadowRadius = 3
        shape.shadowOffset = CGSize(width: 0, height: -1)
        layer?.addSublayer(shape)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.frame = bounds
        // Tam giác chỉ sang phải, chừa 2 pt cho viền; đối xứng trên dưới nên không phụ thuộc trục lật.
        let rect = bounds.insetBy(dx: 1.5, dy: 1.5)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        shape.path = path
        shape.shadowPath = path
        CATransaction.commit()
    }

    /// Chạy hay dừng nhịp nhích; gọi lại được nhiều lần (thẻ dùng lại khi cuộn, đổi trạng thái).
    func setRunning(_ running: Bool) {
        let animate = running && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animate == isRunning, !animate || shape.animation(forKey: Self.animationKey) != nil { return }
        isRunning = animate
        shape.removeAnimation(forKey: Self.animationKey)
        shape.opacity = 1
        guard animate else { return }
        let shift = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shift.values = [-2, 1.5, -2]
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0.7, 1, 0.7]
        for animation in [shift, fade] {
            animation.keyTimes = [0, 0.5, 1]
            animation.duration = Self.period
            animation.timingFunctions = [
                CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeInEaseOut),
            ]
        }
        let group = CAAnimationGroup()
        group.animations = [shift, fade]
        group.duration = Self.period
        group.repeatCount = .infinity
        shape.add(group, forKey: Self.animationKey)
    }
}
