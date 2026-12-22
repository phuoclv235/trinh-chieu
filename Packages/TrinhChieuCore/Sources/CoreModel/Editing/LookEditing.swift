import Foundation

/// Cách căn một vùng trong khung vẽ của Cảnh đầu ra (bảng thuộc tính của trình soạn).
public enum LookAlignment: String, Sendable, CaseIterable {
    /// Sát mép trái vùng an toàn.
    case left
    /// Giữa ngang khung vẽ.
    case centerX
    /// Sát mép phải vùng an toàn.
    case right
    /// Sát mép trên vùng an toàn.
    case top
    /// Giữa dọc khung vẽ.
    case centerY
    /// Sát mép dưới vùng an toàn.
    case bottom
    /// Phủ kín khung vẽ.
    case fill
}

/// Một điều đáng chú ý của bố cục, cho mục "Kiểm tra bố cục" của trình soạn. Chữ hiển thị do giao diện viết.
public struct LookIssue: Sendable, Hashable, Identifiable {
    /// Thứ tự khai báo là thứ tự hiện trong mỗi nhóm mức độ.
    public enum Kind: String, Sendable, CaseIterable {
        /// Phụ đề đang hiện đè lên vùng trang chiếu đang hiện.
        case captionsOverSlide
        /// Vùng đang hiện có mép ra ngoài vùng an toàn.
        case outsideSafeArea
        /// Có vùng trang chiếu nhưng đang ẩn.
        case hiddenSlide
        /// Bố cục không có vùng trang chiếu.
        case noSlide
        /// Vùng đang hiện bị một vùng đặc nằm trên che gần hết.
        case coveredRegion
        /// Hơn ``LookEditing/maximumBlurredRegions`` vùng đang làm mờ (tệp sửa tay; trình soạn không cho thêm).
        case tooManyBlurs
        /// Ảnh của lớp ảnh không còn trong thư viện: đầu ra bỏ lớp này.
        case missingMedia
        /// Vùng đang hiện mà không thấy gì: độ mờ 0 hoặc cắt hết.
        case invisibleLayer
        /// Người đã tách nền (TV.5) đứng đè lên vùng trang chiếu đang hiện: có thể che chữ của trang.
        case personOverSlide
    }

    public enum Severity: String, Sendable {
        case warning
        case note
    }

    /// Ổn định giữa các lần kiểm: loại và mã vùng.
    public var id: String
    public var kind: Kind
    public var severity: Severity
    public var regionIDs: [UUID]
    /// 0...1: phần diện tích phụ đề nằm trên trang chiếu, hoặc phần diện tích vùng bị che.
    public var share: Double?

    public init(kind: Kind, severity: Severity, regionIDs: [UUID], share: Double? = nil) {
        self.id = ([kind.rawValue] + regionIDs.map(\.uuidString)).joined(separator: ":")
        self.kind = kind
        self.severity = severity
        self.regionIDs = regionIDs
        self.share = share
    }
}

/// Phép tính của trình soạn Cảnh đầu ra (đặc tả TB.2a): hút, đổi cỡ, kiểm tra bố cục. Trình soạn làm việc bằng điểm
/// ảnh của khung vẽ; bố cục lưu khung theo tỉ lệ (`UnitRect`).
public enum LookEditing {
    /// Vùng an toàn của trình soạn: 3% mỗi cạnh.
    public static let safeInset = 0.03
    /// Ngưỡng hút: 1% cạnh dài của khung vẽ.
    public static let snapFraction = 0.01
    /// Cỡ nhỏ nhất của một vùng: 2% mỗi chiều của khung vẽ (bằng ``UnitRect/minimumSide``).
    public static let minimumFraction = UnitRect.minimumSide
    /// Một vùng bị che từ phần này diện tích trở lên thì báo ``LookIssue/Kind/coveredRegion``.
    public static let coveredShare = 0.95
    /// Số vùng tối đa của một bố cục (ngân sách GPU dưới 3 ms mỗi khung ở 4K khi Zoom chạy, TB.3).
    public static let maximumRegions = 16
    /// Số vùng làm mờ tối đa của một bố cục, tính cả vùng đang ẩn (TB.3).
    public static let maximumBlurredRegions = 2
    /// Độ dời của bản nhân bản: 2% khung vẽ sang phải và xuống dưới.
    public static let duplicateOffset = 0.02

    /// Ngưỡng hút của khung vẽ, điểm ảnh.
    public static func snapThreshold(canvas: PixelSize) -> Double {
        snapFraction * max(canvas.width, canvas.height)
    }

    /// Hút khi dời vùng `regionID`: vào mép và tâm khung soạn, mép vùng an toàn 3%, mép và tâm các vùng đang hiện
    /// khác. Khung soạn là vùng xem chính `area` (TB.4, ``OutputLook/editingCanvas(area:)``); toạ độ điểm ảnh tính
    /// trong khung soạn.
    public static func snapMove(
        _ rect: PixelRect, in look: OutputLook, moving regionID: UUID, area: ViewingArea = .full
    ) -> (rect: PixelRect, guides: [CanvasGuide]) {
        let canvas = look.editingCanvas(area: area)
        return CanvasSnapping.snapMove(
            rect, canvas: canvas, others: others(in: look, excluding: regionID, area: area),
            threshold: snapThreshold(canvas: canvas), safeInset: safeInset)
    }

    /// Hút khi đổi cỡ vùng `regionID`: chỉ mép đang kéo. Khung soạn như ``snapMove(_:in:moving:area:)``.
    public static func snapResize(
        _ rect: PixelRect, handle: ResizeHandle, in look: OutputLook, moving regionID: UUID, area: ViewingArea = .full
    ) -> (rect: PixelRect, guides: [CanvasGuide]) {
        let canvas = look.editingCanvas(area: area)
        return CanvasSnapping.snapResize(
            rect, handle: handle, canvas: canvas, others: others(in: look, excluding: regionID, area: area),
            threshold: snapThreshold(canvas: canvas), safeInset: safeInset)
    }

    /// Khung mới khi kéo tay nắm: ``CanvasSnapping/resized(_:handle:dx:dy:keepAspect:minSize:)`` với cỡ nhỏ nhất 2%
    /// cạnh ngắn của khung soạn. ``OutputLook/setPixelFrame(_:of:area:)`` còn nâng mỗi chiều lên 2% cạnh tương ứng.
    public static func resized(
        _ start: PixelRect, handle: ResizeHandle, dx: Double, dy: Double, keepAspect: Bool, in look: OutputLook,
        area: ViewingArea = .full
    ) -> PixelRect {
        let canvas = look.editingCanvas(area: area)
        let side = min(canvas.width, canvas.height)
        return CanvasSnapping.resized(
            start, handle: handle, dx: dx, dy: dy, keepAspect: keepAspect, minSize: minimumFraction * side)
    }

    /// Cắt khi giữ ⌥ kéo tay nắm (TB.3, mẫu `design/looks.html` trạng thái "l3-crop"): khung vùng đứng yên, cạnh của
    /// tay nắm ăn vào hình theo quãng kéo, tính theo tỉ lệ cỡ khung lúc bắt đầu kéo. Kéo vào trong là cắt thêm, kéo ra
    /// là bớt cắt; mỗi cạnh kẹp trong `0...LookFilters.maximumCrop`.
    public static func cropped(
        _ start: EdgeInsets, handle: ResizeHandle, dx: Double, dy: Double, frame: PixelRect
    ) -> EdgeInsets {
        func clamp(_ value: Double) -> Double { min(max(value, 0), LookFilters.maximumCrop) }
        var crop = start
        let width = max(frame.width, 1)
        let height = max(frame.height, 1)
        if handle.contains(.left) { crop.left = clamp(start.left + dx / width) }
        if handle.contains(.right) { crop.right = clamp(start.right - dx / width) }
        if handle.contains(.top) { crop.top = clamp(start.top + dy / height) }
        if handle.contains(.bottom) { crop.bottom = clamp(start.bottom - dy / height) }
        return crop
    }

    /// Khung điểm ảnh (trong khung soạn) của các vùng đang hiện, trừ `regionID`.
    static func others(in look: OutputLook, excluding regionID: UUID, area: ViewingArea = .full) -> [PixelRect] {
        let canvas = look.editingCanvas(area: area)
        return look.regions.filter { $0.visible && $0.id != regionID }.map { $0.frame.pixelRect(in: canvas) }
    }

    // MARK: - Kiểm tra bố cục

    /// Các điều đáng chú ý của bố cục: cảnh báo trước, ghi chú sau, trong mỗi nhóm theo thứ tự ``LookIssue/Kind``.
    /// `mediaExists` trả `false` khi ảnh của một lớp ảnh không còn trong thư viện.
    public static func check(
        _ look: OutputLook, mediaExists: (MediaID) -> Bool = { _ in true }
    ) -> [LookIssue] {
        var issues: [LookIssue] = []
        let slide = look.region(for: .slide)
        let captions = look.region(for: .captions)

        if let captions, captions.visible, let slide, slide.visible {
            let overlap = area(captions.frame.intersection(slide.frame))
            if overlap > tolerance * tolerance, area(captions.frame) > 0 {
                issues.append(
                    LookIssue(
                        kind: .captionsOverSlide, severity: .warning, regionIDs: [captions.id, slide.id],
                        share: min(1, overlap / area(captions.frame))))
            }
        }
        for region in look.regions
        where region.visible && !isBackdrop(region.component) && !isFullCanvas(region.frame)
            && !isInsideSafeArea(region.frame)
        {
            issues.append(LookIssue(kind: .outsideSafeArea, severity: .note, regionIDs: [region.id]))
        }
        if let slide {
            if !slide.visible {
                issues.append(LookIssue(kind: .hiddenSlide, severity: .note, regionIDs: [slide.id]))
            }
        } else {
            issues.append(LookIssue(kind: .noSlide, severity: .warning, regionIDs: []))
        }
        for (index, region) in look.regions.enumerated() where region.visible && region.component != .background {
            let regionArea = area(region.frame)
            guard regionArea > 0 else { continue }
            // Chỉ vùng đặc mới che; trang chiếu, phụ đề, lớp phủ trong suốt ngoài phần nội dung.
            let coverers = look.regions[(index + 1)...].filter { $0.visible && isOpaque($0) }
            let best = coverers.map { (id: $0.id, share: area(region.frame.intersection($0.frame)) / regionArea) }
                .max { $0.share < $1.share }
            if let best, best.share >= coveredShare {
                issues.append(
                    LookIssue(
                        kind: .coveredRegion, severity: .warning, regionIDs: [region.id, best.id],
                        share: min(1, best.share)))
            }
        }
        if let slide, slide.visible {
            for region in look.regions where region.visible && region.isCameraCutout && region.cutout == .person {
                let overlap = area(region.frame.intersection(slide.frame))
                if overlap > tolerance * tolerance {
                    issues.append(
                        LookIssue(
                            kind: .personOverSlide, severity: .warning, regionIDs: [region.id, slide.id],
                            share: area(slide.frame) > 0 ? min(1, overlap / area(slide.frame)) : 1))
                }
            }
        }
        let blurred = look.regions.filter { $0.filters.blurs }
        if blurred.count > maximumBlurredRegions {
            issues.append(LookIssue(kind: .tooManyBlurs, severity: .warning, regionIDs: blurred.map(\.id)))
        }
        for region in look.regions {
            if case .image(let media) = region.component, !mediaExists(media) {
                issues.append(LookIssue(kind: .missingMedia, severity: .warning, regionIDs: [region.id]))
            }
        }
        for region in look.regions where region.visible && isInvisible(region) {
            issues.append(LookIssue(kind: .invisibleLayer, severity: .note, regionIDs: [region.id]))
        }
        let kinds = LookIssue.Kind.allCases
        return issues.enumerated().sorted { left, right in
            let a = left.element
            let b = right.element
            if a.severity != b.severity { return a.severity == .warning }
            let ka = kinds.firstIndex(of: a.kind) ?? 0
            let kb = kinds.firstIndex(of: b.kind) ?? 0
            return ka != kb ? ka < kb : left.offset < right.offset
        }.map(\.element)
    }

    /// Vùng đặc che được vùng bên dưới: nền, nguồn vào, ảnh, mảng màu không trong suốt; độ mờ 1, không bo góc.
    static func isOpaque(_ region: LookRegion) -> Bool {
        // Người đã tách nền (TV.5) để lộ phần bên dưới: nền vẫn phải được vẽ. Mờ phông (TV.6) vẫn đục.
        guard region.opacity >= 1, region.filters.cornerRadius <= 0, region.cutout != .person else { return false }
        switch region.component {
        case .background, .input, .image: return true
        case .color(let color): return color.alpha == 255
        case .slide, .captions, .foreground, .clip: return false
        }
    }

    /// Lớp trang trí được phép tràn mép: nền, mảng màu (không báo ra ngoài vùng an toàn).
    static func isBackdrop(_ component: LookComponent) -> Bool {
        switch component {
        case .background, .color: return true
        case .slide, .captions, .input, .foreground, .clip, .image: return false
        }
    }

    /// Vùng không thấy gì: độ mờ 0, hoặc phần cắt hai cạnh đối nhau phủ hết nội dung.
    static func isInvisible(_ region: LookRegion) -> Bool {
        let crop = region.filters.crop
        return region.opacity <= 0 || crop.left + crop.right >= 1 || crop.top + crop.bottom >= 1
    }

    static let tolerance = 1e-6

    static func isFullCanvas(_ frame: UnitRect) -> Bool {
        frame.width >= 1 - tolerance && frame.height >= 1 - tolerance
    }

    static func isInsideSafeArea(_ frame: UnitRect) -> Bool {
        frame.x >= safeInset - tolerance && frame.y >= safeInset - tolerance
            && frame.x + frame.width <= 1 - safeInset + tolerance
            && frame.y + frame.height <= 1 - safeInset + tolerance
    }

    static func area(_ frame: UnitRect?) -> Double {
        guard let frame else { return 0 }
        return max(0, frame.width) * max(0, frame.height)
    }
}

extension LookFilters {
    /// Số nhóm bộ lọc đang khác mặc định, cho dòng "n đang bật" của mục Bộ lọc: cắt (bốn cạnh tính một), độ sáng,
    /// tương phản, bão hoà, làm mờ, bo góc, lật ngang, viền, đổ bóng.
    public var activeCount: Int {
        let base = LookFilters.none
        let flags = [
            crop != base.crop, brightness != base.brightness, contrast != base.contrast,
            saturation != base.saturation, blurs, cornerRadius > 0, flipHorizontal, borderWidth > 0, shadowRadius > 0,
        ]
        return flags.count { $0 }
    }
}

extension UnitRect {
    /// Phần chung của hai vùng, hoặc `nil` khi không có diện tích chung.
    func intersection(_ other: UnitRect) -> UnitRect? {
        let left = max(x, other.x)
        let top = max(y, other.y)
        let right = min(x + width, other.x + other.width)
        let bottom = min(y + height, other.y + other.height)
        guard right > left, bottom > top else { return nil }
        return UnitRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}

// MARK: - Thao tác soạn

extension OutputLook {
    /// Khung soạn của trình soạn Cảnh đầu ra (TB.4): kích thước vùng xem chính `area` trên khung vẽ của cảnh (cảnh
    /// dùng cả phần khuất thì cả khung vẽ). Toạ độ đơn vị của vùng tính theo khung này; không có phần khuất thì bằng
    /// `canvasSize`.
    public func editingCanvas(area: ViewingArea) -> PixelSize {
        guard !effectiveArea(area).isFull else {
            return canvasSize
        }
        let view = effectiveArea(area).rect(in: canvasSize)
        return PixelSize(width: view.width, height: view.height)
    }

    /// Khung điểm ảnh của vùng `regionID` trong khung soạn (``editingCanvas(area:)``).
    public func pixelFrame(of regionID: UUID, area: ViewingArea = .full) -> PixelRect? {
        regions.first { $0.id == regionID }?.frame.pixelRect(in: editingCanvas(area: area))
    }

    /// Đặt khung điểm ảnh (trong khung soạn): làm tròn về điểm ảnh nguyên, cỡ tối thiểu 2% mỗi chiều, kẹp trong khung
    /// soạn. Vùng khoá hoặc bố cục dựng sẵn thì không đổi.
    public mutating func setPixelFrame(_ frame: PixelRect, of regionID: UUID, area: ViewingArea = .full) {
        guard let index = editableIndex(regionID), !regions[index].locked else { return }
        regions[index].frame = unitFrame(for: frame, canvas: editingCanvas(area: area))
    }

    public mutating func setVisible(_ visible: Bool, of regionID: UUID) {
        guard let index = editableIndex(regionID) else { return }
        regions[index].visible = visible
    }

    public mutating func setLocked(_ locked: Bool, of regionID: UUID) {
        guard let index = editableIndex(regionID) else { return }
        regions[index].locked = locked
    }

    /// Đổi cách đặt nội dung. Trang chiếu luôn vừa khung (`.fill` làm mất chữ): bỏ qua `.fill` với vùng trang chiếu.
    public mutating func setFit(_ fit: ContentFit, of regionID: UUID) {
        guard let index = editableIndex(regionID) else { return }
        if regions[index].component == .slide && fit == .fill { return }
        regions[index].fit = fit
    }

    /// Đưa vùng lên trên một lớp.
    public mutating func bringForward(_ regionID: UUID) {
        guard let index = editableIndex(regionID), index + 1 < regions.count else { return }
        regions.swapAt(index, index + 1)
    }

    /// Đưa vùng xuống dưới một lớp.
    public mutating func sendBackward(_ regionID: UUID) {
        guard let index = editableIndex(regionID), index > 0 else { return }
        regions.swapAt(index, index - 1)
    }

    /// Kéo thả trong danh sách thành phần: vùng ở `source` chuyển tới `destination` (chỉ số theo thứ tự vẽ, sau khi
    /// đã lấy vùng ra). Chỉ số ngoài phạm vi thì không đổi.
    public mutating func move(regionAt source: Int, to destination: Int) {
        guard !builtIn, regions.indices.contains(source), regions.indices.contains(destination),
            source != destination
        else { return }
        let region = regions.remove(at: source)
        regions.insert(region, at: destination)
    }

    /// Thêm vùng cho `component` với khung mặc định (``defaultFrame(for:canvas:aspect:)``). Vùng mới nằm trên cùng;
    /// riêng nền chèn dưới cùng, lớp phủ chèn ngay dưới phụ đề. Ảnh, mảng màu, nguồn vào thêm được nhiều lần; nền,
    /// trang chiếu, phụ đề, lớp phủ chỉ một. `nil` khi vai đã có vùng, đã đủ ``LookEditing/maximumRegions`` vùng,
    /// hoặc bố cục dựng sẵn. `aspect`: tỉ lệ rộng trên cao của ảnh khi biết.
    @discardableResult
    public mutating func addRegion(_ component: LookComponent, aspect: Double? = nil) -> UUID? {
        guard !builtIn, regions.count < LookEditing.maximumRegions else { return nil }
        if component.isSingleRole && region(for: component) != nil { return nil }
        let region = LookRegion(
            component: component, frame: Self.defaultFrame(for: component, canvas: canvasSize, aspect: aspect))
        switch component {
        case .background:
            regions.insert(region, at: 0)
        case .foreground:
            let below = regions.firstIndex { $0.component == .captions } ?? regions.endIndex
            regions.insert(region, at: below)
        case .clip:
            // Ngay trên trang chiếu, dưới lớp phủ và phụ đề.
            let above = regions.lastIndex { $0.component == .slide }.map { $0 + 1 }
            let below = regions.firstIndex { $0.component == .foreground || $0.component == .captions }
            regions.insert(region, at: above ?? below ?? regions.endIndex)
        case .slide, .captions, .input, .image, .color:
            regions.append(region)
        }
        return region.id
    }

    /// Nhân bản vùng: cùng thành phần, bộ lọc và tên, dời ``LookEditing/duplicateOffset`` sang phải dưới, nằm ngay trên
    /// vùng gốc. Nền nhân bản được (``LookComponent/allowsCopies``). `nil` với trang chiếu, phụ đề, lớp phủ, khi đã
    /// đủ vùng, hoặc bố cục dựng sẵn. Bản sao bỏ làm mờ khi đã đủ số vùng
    /// làm mờ.
    @discardableResult
    public mutating func duplicateRegion(_ regionID: UUID) -> UUID? {
        guard let index = editableIndex(regionID), regions.count < LookEditing.maximumRegions else { return nil }
        let original = regions[index]
        guard original.component.allowsCopies else { return nil }
        var copy = original
        copy.id = UUID()
        copy.locked = false
        let offset = LookEditing.duplicateOffset
        let source = original.frame
        let moved = UnitRect(x: source.x + offset, y: source.y + offset, width: source.width, height: source.height)
        copy.frame = moved.clamped
        if copy.filters.blurs && blurredCount >= LookEditing.maximumBlurredRegions {
            copy.filters.blurRadius = 0
        }
        regions.insert(copy, at: index + 1)
        return copy.id
    }

    /// Đặt tên vùng. Chuỗi rỗng hoặc chỉ khoảng trắng thì bỏ tên (giao diện dùng tên theo loại).
    public mutating func rename(_ regionID: UUID, to name: String?) {
        guard let index = editableIndex(regionID) else { return }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        regions[index].name = trimmed.isEmpty ? nil : trimmed
    }

    /// Đặt bộ lọc: kẹp theo ``LookFilters/clamped(for:)`` (trang chiếu và phụ đề không làm mờ, không lật). Đã đủ
    /// ``LookEditing/maximumBlurredRegions`` vùng làm mờ khác thì giữ bán kính làm mờ cũ của vùng này; dùng
    /// ``canBlur(_:)`` để giao diện báo trước.
    public mutating func setFilters(_ filters: LookFilters, of regionID: UUID) {
        guard let index = editableIndex(regionID) else { return }
        var clamped = filters.clamped(for: regions[index].component)
        if clamped.blurs && !canBlur(regionID) {
            clamped.blurRadius = regions[index].filters.blurRadius
        }
        regions[index].filters = clamped
    }

    public mutating func resetFilters(of regionID: UUID) {
        guard let index = editableIndex(regionID) else { return }
        regions[index].filters = .none
    }

    /// Phông camera của vùng (TV.5, TV.6): `nil` giữ nguyên khung, `.person` bỏ phông, `.blur` mờ phông ở mức `level`
    /// (`nil` là Vừa). Vùng không phải camera, bố cục dựng sẵn thì không đổi.
    public mutating func setBackdrop(_ cutout: InputCutout?, level: BackdropBlur? = nil, of regionID: UUID) {
        guard let index = editableIndex(regionID), case .input(let id) = regions[index].component, id.isCamera else {
            return
        }
        regions[index].cutout = cutout
        regions[index].backdropBlur = cutout == .blur ? level : nil
    }

    /// Đặt độ mờ, kẹp trong 0...1; giá trị không phải số thì không đổi.
    public mutating func setOpacity(_ opacity: Double, of regionID: UUID) {
        guard let index = editableIndex(regionID), opacity.isFinite else { return }
        regions[index].opacity = min(max(opacity, 0), 1)
    }

    /// `true` khi vùng `regionID` làm mờ được: vai nhận làm mờ, và vùng đã đang mờ hoặc còn chỗ trong giới hạn.
    public func canBlur(_ regionID: UUID) -> Bool {
        guard let region = regions.first(where: { $0.id == regionID }), !region.component.carriesText else {
            return false
        }
        return region.filters.blurs || blurredCount < LookEditing.maximumBlurredRegions
    }

    /// Số vùng đang làm mờ, kể cả vùng đang ẩn.
    var blurredCount: Int {
        regions.filter { $0.filters.blurs }.count
    }

    /// Các vùng đang làm mờ, theo thứ tự dưới lên: trình soạn nêu tên khi đã đủ giới hạn (mẫu TB.3, "Đã có 2 lớp đang
    /// làm mờ").
    public var blurredRegions: [LookRegion] {
        regions.filter { $0.filters.blurs }
    }

    /// Còn thêm được vùng: không phải bố cục dựng sẵn và chưa đủ ``LookEditing/maximumRegions``.
    public var canAddRegion: Bool {
        !builtIn && regions.count < LookEditing.maximumRegions
    }

    public mutating func removeRegion(_ regionID: UUID) {
        guard editableIndex(regionID) != nil else { return }
        regions.removeAll { $0.id == regionID }
    }

    /// Đổi khung vẽ; vùng giữ nguyên tỉ lệ (`UnitRect` không đổi). Cỡ không hợp lệ (nhỏ hơn
    /// ``minimumCanvasSide``, không phải số) thì không đổi.
    public mutating func setCanvasSize(_ size: PixelSize) {
        let side = Self.minimumCanvasSide
        guard !builtIn, size.width.isFinite, size.height.isFinite, size.width >= side, size.height >= side else {
            return
        }
        canvasSize = size
    }

    /// Bản sao để sửa: tên mới, không phải dựng sẵn, mã vùng mới (suy ra tất định từ `id`).
    public func duplicated(name: String, id: UUID = UUID()) -> OutputLook {
        var copy = self
        copy.schemaVersion = DocumentMigration.currentSchemaVersion
        copy.id = id
        copy.name = name
        copy.builtIn = false
        for index in copy.regions.indices {
            copy.regions[index].id = UUID(hashing: "look:\(id.uuidString):region:\(index)")
        }
        return copy
    }

    /// Căn vùng trong khung soạn: sát mép vùng an toàn, giữa, hoặc phủ kín. Vùng khoá thì không đổi.
    public mutating func align(
        _ regionID: UUID, to edge: LookAlignment, safeInset: Double = LookEditing.safeInset, area: ViewingArea = .full
    ) {
        guard let index = editableIndex(regionID), !regions[index].locked,
            var frame = pixelFrame(of: regionID, area: area)
        else { return }
        let canvas = editingCanvas(area: area)
        let width = canvas.width
        let height = canvas.height
        switch edge {
        case .left: frame.x = width * safeInset
        case .centerX: frame.x = (width - frame.width) / 2
        case .right: frame.x = width * (1 - safeInset) - frame.width
        case .top: frame.y = height * safeInset
        case .centerY: frame.y = (height - frame.height) / 2
        case .bottom: frame.y = height * (1 - safeInset) - frame.height
        case .fill: frame = PixelRect(x: 0, y: 0, width: width, height: height)
        }
        setPixelFrame(frame, of: regionID, area: area)
    }

    /// Dời vùng theo phím mũi tên: `dx`, `dy` điểm ảnh của khung soạn (1, giữ ⇧ là 10). Vùng khoá thì không đổi.
    public mutating func nudge(_ regionID: UUID, dx: Double, dy: Double, area: ViewingArea = .full) {
        guard var frame = pixelFrame(of: regionID, area: area) else { return }
        frame.x = frame.x.rounded() + dx
        frame.y = frame.y.rounded() + dy
        frame.width = frame.width.rounded()
        frame.height = frame.height.rounded()
        setPixelFrame(frame, of: regionID, area: area)
    }

    /// Sửa nhanh cảnh báo "phụ đề đè chữ": đặt phụ đề ngay dưới mép dưới trang chiếu, giữ cao phụ đề. Không đủ chỗ
    /// trong vùng an toàn thì thu chiều cao trang chiếu (nếu trang chiếu không khoá) để phụ đề nằm sát mép dưới vùng
    /// an toàn. Phụ đề khoá, thiếu vùng, hoặc bố cục dựng sẵn thì không đổi.
    public mutating func moveCaptionsBelowSlide(area: ViewingArea = .full) {
        guard let slide = region(for: .slide), let captions = region(for: .captions),
            let captionIndex = editableIndex(captions.id), !regions[captionIndex].locked,
            var slideFrame = pixelFrame(of: slide.id, area: area),
            var captionFrame = pixelFrame(of: captions.id, area: area)
        else { return }
        let height = editingCanvas(area: area).height
        let bottom = (height * (1 - LookEditing.safeInset)).rounded(.down)
        let captionHeight = captionFrame.height.rounded()
        var slideBottom = (slideFrame.y + slideFrame.height).rounded()
        if slideBottom + captionHeight > bottom, !slide.locked {
            let minimum = (LookEditing.minimumFraction * height).rounded(.up)
            slideFrame.height = max(minimum, bottom - captionHeight - slideFrame.y.rounded())
            setPixelFrame(slideFrame, of: slide.id, area: area)
            if let updated = pixelFrame(of: slide.id, area: area) {
                slideBottom = (updated.y + updated.height).rounded()
            }
        }
        captionFrame.y = min(slideBottom, height - captionHeight)
        setPixelFrame(captionFrame, of: captions.id, area: area)
    }

    // MARK: - Nội bộ

    /// Khung mặc định khi thêm vùng (đặc tả TB.2a quy tắc 5, TB.3 mục 2.2): nền, trang chiếu, lớp phủ phủ kín; phụ đề
    /// dải dưới; nguồn vào nửa trái; ảnh là ô rộng 20% ở góc trên phải trong vùng an toàn (vuông, hoặc theo tỉ lệ
    /// `aspect` của ảnh); mảng màu là dải dưới cùng cao 20%.
    static func defaultFrame(for component: LookComponent, canvas: PixelSize, aspect: Double? = nil) -> UnitRect {
        switch component {
        case .background, .slide, .foreground, .clip:
            return .full
        case .captions:
            return defaultCaptionFrame
        case .input:
            return UnitRect(x: 0, y: 0, width: 0.5, height: 1)
        case .image:
            let inset = LookEditing.safeInset
            let width = 0.2
            let ratio = aspect.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1
            let canvasRatio = canvas.height > 0 ? canvas.width / canvas.height : 16 / 9
            let height = min(width * canvasRatio / ratio, 1 - 2 * inset)
            return UnitRect(x: 1 - inset - width, y: inset, width: width, height: height).clamped
        case .color:
            return UnitRect(x: 0, y: 0.8, width: 1, height: 0.2)
        }
    }

    /// Chỉ số của vùng sửa được: bố cục không phải dựng sẵn và có vùng `regionID`.
    func editableIndex(_ regionID: UUID) -> Int? {
        guard !builtIn else { return nil }
        return regions.firstIndex { $0.id == regionID }
    }

    /// Khung điểm ảnh đổi ra tỉ lệ: làm tròn, cỡ tối thiểu, kẹp trong khung soạn `canvas` (mặc định khung vẽ).
    func unitFrame(for frame: PixelRect, canvas: PixelSize? = nil) -> UnitRect {
        let width = (canvas ?? canvasSize).width
        let height = (canvas ?? canvasSize).height
        func finite(_ value: Double) -> Double { value.isFinite ? value : 0 }
        func side(_ value: Double, canvas: Double) -> Double {
            // Cỡ tối thiểu làm tròn lên để tỉ lệ không dưới 2%.
            let minimum = min((LookEditing.minimumFraction * canvas - 1e-9).rounded(.up), canvas.rounded(.down))
            return min(max(finite(value).rounded(), minimum), canvas.rounded(.down))
        }
        let w = side(frame.width, canvas: width)
        let h = side(frame.height, canvas: height)
        let x = min(max(finite(frame.x).rounded(), 0), width.rounded(.down) - w)
        let y = min(max(finite(frame.y).rounded(), 0), height.rounded(.down) - h)
        return UnitRect(x: x / width, y: y / height, width: w / width, height: h / height).clamped
    }
}
