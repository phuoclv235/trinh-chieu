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

    /// Ngưỡng hút của khung vẽ, điểm ảnh.
    public static func snapThreshold(canvas: PixelSize) -> Double {
        snapFraction * max(canvas.width, canvas.height)
    }

    /// Hút khi dời vùng `regionID`: vào mép và tâm khung vẽ, mép vùng an toàn 3%, mép và tâm các vùng đang hiện khác.
    public static func snapMove(
        _ rect: PixelRect, in look: OutputLook, moving regionID: UUID
    ) -> (rect: PixelRect, guides: [CanvasGuide]) {
        CanvasSnapping.snapMove(
            rect, canvas: look.canvasSize, others: others(in: look, excluding: regionID),
            threshold: snapThreshold(canvas: look.canvasSize), safeInset: safeInset)
    }

    /// Hút khi đổi cỡ vùng `regionID`: chỉ mép đang kéo.
    public static func snapResize(
        _ rect: PixelRect, handle: ResizeHandle, in look: OutputLook, moving regionID: UUID
    ) -> (rect: PixelRect, guides: [CanvasGuide]) {
        CanvasSnapping.snapResize(
            rect, handle: handle, canvas: look.canvasSize, others: others(in: look, excluding: regionID),
            threshold: snapThreshold(canvas: look.canvasSize), safeInset: safeInset)
    }

    /// Khung mới khi kéo tay nắm: ``CanvasSnapping/resized(_:handle:dx:dy:keepAspect:minSize:)`` với cỡ nhỏ nhất 2%
    /// cạnh ngắn của khung vẽ. ``OutputLook/setPixelFrame(_:of:)`` còn nâng mỗi chiều lên 2% cạnh tương ứng.
    public static func resized(
        _ start: PixelRect, handle: ResizeHandle, dx: Double, dy: Double, keepAspect: Bool, in look: OutputLook
    ) -> PixelRect {
        let side = min(look.canvasSize.width, look.canvasSize.height)
        return CanvasSnapping.resized(
            start, handle: handle, dx: dx, dy: dy, keepAspect: keepAspect, minSize: minimumFraction * side)
    }

    /// Khung điểm ảnh của các vùng đang hiện, trừ `regionID`.
    static func others(in look: OutputLook, excluding regionID: UUID) -> [PixelRect] {
        look.regions.filter { $0.visible && $0.id != regionID }.map { $0.frame.pixelRect(in: look.canvasSize) }
    }

    // MARK: - Kiểm tra bố cục

    /// Các điều đáng chú ý của bố cục: cảnh báo trước, ghi chú sau, trong mỗi nhóm theo thứ tự ``LookIssue/Kind``.
    public static func check(_ look: OutputLook) -> [LookIssue] {
        var issues: [LookIssue] = []
        let slide = look.region(for: .slide)
        let captions = look.region(for: .captions)

        if let captions, captions.visible, let slide, slide.visible {
            let overlap = area(captions.frame.intersection(slide.frame))
            if overlap > 0, area(captions.frame) > 0 {
                issues.append(
                    LookIssue(
                        kind: .captionsOverSlide, severity: .warning, regionIDs: [captions.id, slide.id],
                        share: min(1, overlap / area(captions.frame))))
            }
        }
        for region in look.regions
        where region.visible && region.component != .background && !isFullCanvas(region.frame)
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
            // Chỉ vùng đặc (nền, nguồn vào) mới che; trang chiếu và phụ đề trong suốt ngoài phần chữ.
            let coverers = look.regions[(index + 1)...].filter { $0.visible && isOpaque($0.component) }
            let best = coverers.map { (id: $0.id, share: area(region.frame.intersection($0.frame)) / regionArea) }
                .max { $0.share < $1.share }
            if let best, best.share >= coveredShare {
                issues.append(
                    LookIssue(
                        kind: .coveredRegion, severity: .warning, regionIDs: [region.id, best.id],
                        share: min(1, best.share)))
            }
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

    static func isOpaque(_ component: LookComponent) -> Bool {
        switch component {
        case .background, .input: return true
        case .slide, .captions: return false
        }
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
    /// Khung điểm ảnh của vùng `regionID` trên khung vẽ của bố cục.
    public func pixelFrame(of regionID: UUID) -> PixelRect? {
        regions.first { $0.id == regionID }?.frame.pixelRect(in: canvasSize)
    }

    /// Đặt khung điểm ảnh: làm tròn về điểm ảnh nguyên, cỡ tối thiểu 2% mỗi chiều, kẹp trong khung vẽ. Vùng khoá
    /// hoặc bố cục dựng sẵn thì không đổi.
    public mutating func setPixelFrame(_ frame: PixelRect, of regionID: UUID) {
        guard let index = editableIndex(regionID), !regions[index].locked else { return }
        regions[index].frame = unitFrame(for: frame)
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

    /// Thêm vùng cho `component` với khung mặc định: nền và trang chiếu phủ kín, phụ đề dải dưới, nguồn vào nửa trái.
    /// Vùng mới nằm trên cùng, riêng nền chèn dưới cùng. `nil` khi thành phần đã có vùng hoặc bố cục dựng sẵn.
    @discardableResult
    public mutating func addRegion(_ component: LookComponent) -> UUID? {
        guard !builtIn, region(for: component) == nil else { return nil }
        let region = LookRegion(component: component, frame: Self.defaultFrame(for: component))
        if component == .background {
            regions.insert(region, at: 0)
        } else {
            regions.append(region)
        }
        return region.id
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

    /// Căn vùng trong khung vẽ: sát mép vùng an toàn, giữa, hoặc phủ kín. Vùng khoá thì không đổi.
    public mutating func align(_ regionID: UUID, to edge: LookAlignment, safeInset: Double = LookEditing.safeInset) {
        guard let index = editableIndex(regionID), !regions[index].locked,
            var frame = pixelFrame(of: regionID)
        else { return }
        let width = canvasSize.width
        let height = canvasSize.height
        switch edge {
        case .left: frame.x = width * safeInset
        case .centerX: frame.x = (width - frame.width) / 2
        case .right: frame.x = width * (1 - safeInset) - frame.width
        case .top: frame.y = height * safeInset
        case .centerY: frame.y = (height - frame.height) / 2
        case .bottom: frame.y = height * (1 - safeInset) - frame.height
        case .fill: frame = PixelRect(x: 0, y: 0, width: width, height: height)
        }
        setPixelFrame(frame, of: regionID)
    }

    /// Dời vùng theo phím mũi tên: `dx`, `dy` điểm ảnh (1, giữ ⇧ là 10). Vùng khoá thì không đổi.
    public mutating func nudge(_ regionID: UUID, dx: Double, dy: Double) {
        guard var frame = pixelFrame(of: regionID) else { return }
        frame.x = frame.x.rounded() + dx
        frame.y = frame.y.rounded() + dy
        frame.width = frame.width.rounded()
        frame.height = frame.height.rounded()
        setPixelFrame(frame, of: regionID)
    }

    // MARK: - Nội bộ

    /// Khung mặc định khi thêm vùng (đặc tả TB.2a quy tắc 5).
    static func defaultFrame(for component: LookComponent) -> UnitRect {
        switch component {
        case .background, .slide: return .full
        case .captions: return defaultCaptionFrame
        case .input: return UnitRect(x: 0, y: 0, width: 0.5, height: 1)
        }
    }

    /// Chỉ số của vùng sửa được: bố cục không phải dựng sẵn và có vùng `regionID`.
    func editableIndex(_ regionID: UUID) -> Int? {
        guard !builtIn else { return nil }
        return regions.firstIndex { $0.id == regionID }
    }

    /// Khung điểm ảnh đổi ra tỉ lệ: làm tròn, cỡ tối thiểu, kẹp trong khung vẽ.
    func unitFrame(for frame: PixelRect) -> UnitRect {
        let width = canvasSize.width
        let height = canvasSize.height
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
