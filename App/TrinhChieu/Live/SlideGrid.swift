import AppKit
import CoreModel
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

    func makeScrollView() -> NSScrollView {
        let collection = SlideCollectionView()
        collection.collectionViewLayout = layout
        collection.dataSource = self
        collection.isSelectable = false
        collection.backgroundColors = [NSColor(Palette.bgStage)]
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
        let liveChanged = liveIndex != grid.liveIndex
        let modeChanged = textOnly != grid.textOnly
        textOnly = grid.textOnly
        if cards != grid.cards || modeChanged {
            cards = grid.cards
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

/// Bố cục lưới: chia đều bề ngang theo số cột, thẻ 16:9 kèm dòng số và nhãn đoạn.
final class SlideGridLayout: NSCollectionViewFlowLayout {
    var columns = 5
    static let inset: CGFloat = 20
    static let columnGap: CGFloat = 12
    static let rowGap: CGFloat = 20
    /// Khoảng giữa hình và dòng nhãn, và chiều cao dòng nhãn.
    static let metaGap: CGFloat = 6
    static let metaHeight: CGFloat = 16
    private var preparedWidth: CGFloat = 0

    override func prepare() {
        if let collectionView {
            let width = collectionView.enclosingScrollView?.contentSize.width ?? collectionView.bounds.width
            preparedWidth = width
            let count = CGFloat(max(1, columns))
            let available = width - Self.inset * 2 - Self.columnGap * (count - 1)
            let cardWidth = max(80, (available / count).rounded(.down))
            itemSize = NSSize(width: cardWidth, height: (cardWidth * 9 / 16).rounded() + Self.metaGap + Self.metaHeight)
            sectionInset = NSEdgeInsets(top: Self.inset, left: Self.inset, bottom: Self.inset, right: Self.inset)
            minimumInteritemSpacing = Self.columnGap
            minimumLineSpacing = Self.rowGap
        }
        super.prepare()
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool {
        abs(newBounds.width - preparedWidth) > 0.5
    }
}

final class SlideCardItem: NSCollectionViewItem {
    let cardView = SlideCardView()

    override func loadView() {
        view = cardView
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cardView.resetForReuse()
    }
}

/// Một thẻ trang chiếu (`.slide-card`): hình 16:9 bo 6 px, vạch màu đoạn ở đáy hình, nhãn "Trên màn"/"Kế tiếp",
/// dòng số thứ tự và nhãn đoạn.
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
    private let fallbackText = NSTextField(wrappingLabelWithString: "")
    private let groupBar = NSView()
    private let ring = NSView()
    private let glow = NSView()
    private let badge = PaddedLabel()
    /// Thẻ hẹp hơn mức này dùng nhãn trạng thái nhỏ.
    static let smallCardWidth: CGFloat = 130
    /// Dấu số hành động theo trang ở góc trên trái (`.act-badge`).
    private let actionMark = ActionMark()
    /// Vòng đếm tự sang trang (`.ring`), dưới nhãn "Trên màn".
    private let countdownRing = CountdownRing()
    private let numberLabel = NSTextField(labelWithString: "")
    private let groupLabel = NSTextField(labelWithString: "")

    private var card: SlideCard?
    /// Ảnh thu nhỏ đang hiện, cho hình đi theo con trỏ khi kéo thẻ.
    private var shownImage: CGImage?
    private var isTextOnly = false
    private var state: State = .normal
    private var isHovered = false
    private var tracking: NSTrackingArea?
    private static let breathKey = "breath"

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false

        glow.wantsLayer = true
        ring.wantsLayer = true
        frameView.wantsLayer = true
        frameView.layer?.cornerRadius = Metrics.radius
        frameView.layer?.masksToBounds = true
        frameView.layer?.backgroundColor = NSColor.black.cgColor
        imageView.wantsLayer = true
        imageView.layer?.contentsGravity = .resizeAspectFill
        groupBar.wantsLayer = true
        groupBar.layer?.cornerRadius = 1

        fallbackText.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        fallbackText.textColor = NSColor.white.withAlphaComponent(0.85)
        fallbackText.alignment = .center
        fallbackText.maximumNumberOfLines = 4
        fallbackText.lineBreakMode = .byTruncatingTail

        badge.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        badge.isHidden = true

        numberLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        groupLabel.font = NSFont.systemFont(ofSize: 12)
        groupLabel.lineBreakMode = .byTruncatingTail
        groupLabel.cell?.truncatesLastVisibleLine = true

        addSubview(glow)
        addSubview(frameView)
        frameView.addSubview(imageView)
        frameView.addSubview(fallbackText)
        frameView.addSubview(groupBar)
        frameView.addSubview(badge)
        frameView.addSubview(actionMark)
        frameView.addSubview(countdownRing)
        actionMark.isHidden = true
        countdownRing.isHidden = true
        addSubview(ring)
        addSubview(numberLabel)
        addSubview(groupLabel)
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
        numberLabel.stringValue = card.number
        groupLabel.stringValue = card.label
        groupLabel.toolTip = card.label.isEmpty ? nil : card.label
        fallbackText.stringValue = card.text
        setImage(image)
        let disabled = card.enabled ? 1.0 : 0.3
        imageView.alphaValue = disabled
        fallbackText.alphaValue = disabled
        let label = String(format: String(localized: "Slide %@, %@"), card.number, card.label)
        setAccessibilityLabel(card.enabled ? label : label + ", " + String(localized: "disabled"))
        actionMark.configure(count: card.actionCount, missing: card.actionsMissing, muted: card.actionsMuted)
        setAccessibilityHelp(card.actionCount > 0 ? card.actionTooltip : nil)
        applyAppearance()
        needsLayout = true
    }

    func setState(_ state: State) {
        guard state != self.state else { return }
        self.state = state
        applyAppearance()
    }

    /// Vòng đếm chỉ hiện trên thẻ đang lên màn có hẹn giờ tự sang trang.
    func setCountdown(_ countdown: SlideCountdown?) {
        countdownRing.countdown = countdown
        countdownRing.isHidden = countdown == nil
    }

    /// "Chỉ chữ": lời trang cỡ 13, căn trái, nhiều dòng, trên nền than chì; thường thì chữ dự phòng căn giữa khi chưa
    /// có ảnh.
    private func applyTextMode(_ textOnly: Bool) {
        guard textOnly != isTextOnly else { return }
        isTextOnly = textOnly
        fallbackText.font = NSFont.systemFont(ofSize: textOnly ? 13 : 11, weight: textOnly ? .medium : .semibold)
        fallbackText.alignment = textOnly ? .left : .center
        fallbackText.maximumNumberOfLines = textOnly ? 8 : 4
        fallbackText.textColor = NSColor.white.withAlphaComponent(textOnly ? 0.95 : 0.85)
        frameView.layer?.backgroundColor =
            textOnly ? NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1).cgColor : NSColor.black.cgColor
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
        let frameHeight = max(0, bounds.height - SlideGridLayout.metaGap - SlideGridLayout.metaHeight)
        let frameRect = NSRect(x: 0, y: 0, width: bounds.width, height: frameHeight)
        frameView.frame = frameRect
        imageView.frame = frameView.bounds
        fallbackText.frame = frameView.bounds.insetBy(dx: isTextOnly ? 12 : 10, dy: 10)
        groupBar.frame = NSRect(x: 8, y: frameHeight - 8, width: max(0, bounds.width - 16), height: 2)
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
        if let card, card.actionCount > 0 {
            addToolTip(actionMark.frame, owner: card.actionTooltip as NSString, userData: nil)
        }
        ring.frame = frameRect.insetBy(dx: -2, dy: -2)
        glow.frame = frameRect.insetBy(dx: -5, dy: -5)
        dropBorder.frame = bounds
        dropBorder.path = CGPath(
            roundedRect: frameRect.insetBy(dx: -1, dy: -1), cornerWidth: Metrics.radius + 1,
            cornerHeight: Metrics.radius + 1, transform: nil)
        let hintWidth = min(dropLabel.fittingWidth, bounds.width)
        dropLabel.frame = NSRect(x: 0, y: max(0, frameHeight - 22), width: hintWidth, height: 22)
        let metaY = frameHeight + SlideGridLayout.metaGap
        numberLabel.sizeToFit()
        numberLabel.frame = NSRect(x: 0, y: metaY, width: numberLabel.frame.width, height: SlideGridLayout.metaHeight)
        let labelX = numberLabel.frame.maxX + 8
        groupLabel.frame = NSRect(
            x: labelX, y: metaY, width: max(0, bounds.width - labelX), height: SlideGridLayout.metaHeight)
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

    private func applyColors() {
        let accent = NSColor(Palette.accent).cgColor
        guard let ringLayer = ring.layer, let glowLayer = glow.layer, let frameLayer = frameView.layer else { return }
        ringLayer.cornerRadius = Metrics.radius + 2
        glowLayer.cornerRadius = Metrics.radius + 5
        glowLayer.borderWidth = 0
        frameLayer.borderWidth = 0
        switch state {
        case .live:
            ringLayer.borderWidth = 2
            ringLayer.borderColor = accent
            glowLayer.borderWidth = 3
            glowLayer.borderColor = NSColor(Palette.glow).cgColor
        case .next:
            ringLayer.borderWidth = 0
            frameLayer.borderWidth = 1
            frameLayer.borderColor = accent
        case .hint:
            ringLayer.borderWidth = 2
            ringLayer.borderColor = NSColor(Palette.accentLine).cgColor
            frameLayer.borderWidth = 1
            frameLayer.borderColor = accent
        case .normal:
            ringLayer.borderWidth = 0
            frameLayer.borderWidth = 1
            frameLayer.borderColor = NSColor(isHovered ? Palette.accentLine : Palette.lineStrong).cgColor
        }
        if state == .next && isHovered {
            frameLayer.borderColor = accent
        }

        switch state {
        case .live:
            badge.stringValue = String(localized: "On screen")
            badge.textColor = NSColor(Palette.onAccent)
            badge.fill = NSColor(Palette.accent).cgColor
            badge.isHidden = false
        case .next:
            badge.stringValue = String(localized: "Up next")
            badge.textColor = .white
            badge.fill = NSColor.black.withAlphaComponent(0.65).cgColor
            badge.isHidden = false
        case .hint:
            badge.stringValue = String(localized: "Đang hát tới đây")
            badge.textColor = .white
            badge.fill = NSColor.black.withAlphaComponent(0.65).cgColor
            badge.isHidden = false
        case .normal:
            badge.isHidden = true
        }
        groupBar.layer?.backgroundColor = groupColor()?.cgColor ?? NSColor.clear.cgColor
        numberLabel.textColor = NSColor(state == .live ? Palette.accent : Palette.text3)
        groupLabel.textColor = NSColor(state == .live ? Palette.accent : Palette.text2)
        needsLayout = true
    }

    private func groupColor() -> NSColor? {
        guard let card else { return nil }
        if let custom = card.groupColor {
            return NSColor(
                srgbRed: CGFloat(custom.red) / 255, green: CGFloat(custom.green) / 255,
                blue: CGFloat(custom.blue) / 255, alpha: CGFloat(custom.alpha) / 255)
        }
        switch card.groupKind {
        case .verse: return NSColor(Palette.groupVerse)
        case .chorus, .prechorus: return NSColor(Palette.groupChorus)
        case .bridge: return NSColor(Palette.groupBridge)
        case .ending, .tag: return NSColor(Palette.groupEnding)
        case .intro: return NSColor(Palette.groupIntro)
        case .custom, nil: return nil
        }
    }

    /// Quầng thở 2,6 giây quanh thẻ đang lên màn, chạy bằng Core Animation. Giảm chuyển động: quầng tĩnh.
    private func updateBreathing() {
        guard let glowLayer = glow.layer else { return }
        glowLayer.removeAnimation(forKey: Self.breathKey)
        guard state == .live else {
            glowLayer.opacity = 0
            return
        }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            glowLayer.opacity = 0.8
            return
        }
        glowLayer.opacity = 1
        let animation = CAKeyframeAnimation(keyPath: "opacity")
        animation.values = [0.35, 1, 0.35]
        animation.keyTimes = [0, 0.5, 1]
        animation.duration = Motion.breath
        animation.repeatCount = .infinity
        animation.timingFunctions = [
            CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeInEaseOut),
        ]
        glowLayer.add(animation, forKey: Self.breathKey)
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
        // nút Cảnh thì nắm hàng số trang, nhãn dưới hình: chỗ này chờ nhả chuột mới lên màn.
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

    /// Hàng số trang, nhãn dưới hình.
    private func isHandle(_ point: NSPoint) -> Bool {
        point.y > frameView.frame.maxY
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
                menu.addItem(Self.menuItem(entry))
            }
        }
        return menu.items.isEmpty ? nil : menu
    }

    private static func menuItem(_ entry: SlideCardMenuEntry) -> NSMenuItem {
        let item = NSMenuItem(title: entry.title, action: nil, keyEquivalent: "")
        if entry.children.isEmpty {
            let target = SlideCardMenuTarget(entry.action)
            item.action = #selector(SlideCardMenuTarget.run)
            item.target = target
            item.representedObject = target
            item.isEnabled = entry.action != nil
        } else {
            let submenu = NSMenu()
            for child in entry.children {
                submenu.addItem(menuItem(child))
            }
            item.submenu = submenu
        }
        return item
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
/// không còn: chữ màu trễ (cam). Công tắc tổng tắt: mờ đi.
final class ActionMark: NSView {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 3
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.66).cgColor
        icon.image = NSImage(systemSymbolName: "list.bullet", accessibilityDescription: nil)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 9, weight: .semibold)
        label.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold)
        addSubview(icon)
        addSubview(label)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    var fittingWidth: CGFloat {
        5 + 11 + 3 + label.intrinsicContentSize.width.rounded(.up) + 5
    }

    func configure(count: Int, missing: Bool, muted: Bool) {
        isHidden = count == 0
        label.stringValue = "\(count)"
        let color = missing ? NSColor(Palette.late) : NSColor.white
        label.textColor = color
        icon.contentTintColor = color
        alphaValue = muted ? 0.4 : 1
        needsLayout = true
    }

    override func layout() {
        super.layout()
        icon.frame = NSRect(x: 5, y: (bounds.height - 11) / 2, width: 11, height: 11)
        let size = label.intrinsicContentSize
        label.frame = NSRect(
            x: 19, y: ((bounds.height - size.height) / 2).rounded(), width: size.width.rounded(.up),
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
