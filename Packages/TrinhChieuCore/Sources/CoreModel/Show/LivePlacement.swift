import Foundation

// Vị trí trực tiếp (Phuoc chọn phương án A 2026-12-24, mẫu `design/layer-placement.html`): cỡ và chỗ của khối Zoom
// (nguồn ở lớp Zoom, thường là Sân khấu) và khối phụ đề, kéo ngay trên khung xem trước LED. Nhớ theo từng Cảnh đầu ra,
// lưu ở thiết lập máy (``ShowSettings/livePlacements``), không sửa tệp Cảnh. Bộ dựng cảnh áp vị trí lên Cảnh đang dùng
// (``OutputLook/applying(_:zoomInput:)``) nên mọi đường vẽ (một lớp, nhiều lớp, phụ đề kính mờ, Cửa sổ phát dùng chung
// Cảnh, máy con) đi theo cùng một chỗ.

/// Khối chỉnh được bằng Vị trí trực tiếp. Giá trị chuỗi là hợp đồng JSON, không đổi.
public enum PlacedLayer: String, Sendable, Hashable, Codable, CaseIterable {
    /// Nguồn đang ở lớp Zoom (Sân khấu Zoom, người đang nói, cửa sổ Zoom, camera ghim).
    case zoom
    /// Phụ đề phiên dịch.
    case captions
    /// Dải Zoom (TB.6) khi lớp Zoom đang ở kiểu Dải (Phuoc 2026-12-31 chọn A "Luôn đè"). Không thuộc Cảnh nên không
    /// "Lưu vào Cảnh…" được; ``OutputLook/applying(_:zoomInput:)`` bỏ qua khối này.
    case ribbon
}

/// Cỡ và chỗ của một khối, toạ độ đơn vị theo vùng xem chính của Cảnh (như ``LookRegion/frame``).
public struct LivePlacement: Sendable, Hashable, Codable {
    /// Khung đã kẹp (``LivePlacement/clamped(_:)``).
    public private(set) var frame: UnitRect
    /// "Cho tràn xuống phần khuất": khối chạm đáy vùng xem chính thì kéo tới đáy màn (``LookRegion/bleed``). Phụ đề
    /// không bao giờ tràn.
    public var bleed: Bool

    /// Rộng, cao tối thiểu của khối: nhỏ hơn thì không còn đọc hay nhận mặt được trên LED.
    public static let minimumSide = 0.05

    public init(frame: UnitRect, bleed: Bool = false) {
        self.frame = Self.clamped(frame)
        self.bleed = bleed
    }

    /// Kẹp trong vùng, rộng và cao ít nhất ``minimumSide``; giá trị không phải số thành 0.
    public static func clamped(_ frame: UnitRect) -> UnitRect {
        let side = minimumSide
        func finite(_ value: Double) -> Double { value.isFinite ? value : 0 }
        let width = min(max(finite(frame.width), side), 1)
        let height = min(max(finite(frame.height), side), 1)
        let x = min(max(finite(frame.x), 0), 1 - width)
        let y = min(max(finite(frame.y), 0), 1 - height)
        return UnitRect(x: x, y: y, width: width, height: height)
    }

    private enum CodingKeys: String, CodingKey {
        case frame
        case bleed
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let frame = try container.decode(UnitRect.self, forKey: .frame)
        let bleed = (try? container.decodeIfPresent(Bool.self, forKey: .bleed)) ?? false
        self.init(frame: frame, bleed: bleed)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(frame, forKey: .frame)
        if bleed {
            try container.encode(bleed, forKey: .bleed)
        }
    }
}

/// Vị trí trực tiếp của mọi Cảnh: mã Cảnh → khối → vị trí. Đọc kiểu bỏ phần hỏng: một Cảnh, một khối hay một mã hỏng
/// chỉ mất phần đó.
public struct LivePlacements: Sendable, Equatable, Codable {
    public private(set) var byLook: [UUID: [PlacedLayer: LivePlacement]]

    public init(_ byLook: [UUID: [PlacedLayer: LivePlacement]] = [:]) {
        self.byLook = byLook.filter { !$0.value.isEmpty }
    }

    public var isEmpty: Bool { byLook.isEmpty }

    /// Vị trí của `layer` trong Cảnh `look`, chưa chỉnh thì `nil` (theo Cảnh).
    public func placement(look: UUID, layer: PlacedLayer) -> LivePlacement? {
        byLook[look]?[layer]
    }

    /// Mọi khối đã chỉnh của Cảnh `look`.
    public func placements(look: UUID) -> [PlacedLayer: LivePlacement] {
        byLook[look] ?? [:]
    }

    /// Đặt (hoặc bỏ, khi `placement` là `nil`: "Đặt lại theo Cảnh") vị trí của một khối.
    public mutating func set(_ placement: LivePlacement?, look: UUID, layer: PlacedLayer) {
        var layers = byLook[look] ?? [:]
        layers[layer] = placement
        byLook[look] = layers.isEmpty ? nil : layers
    }

    /// Bỏ vị trí của các Cảnh không còn (Cảnh bị xoá).
    public mutating func prune(keeping looks: Set<UUID>) {
        byLook = byLook.filter { looks.contains($0.key) }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        // P34: một Cảnh mang mục sai kiểu chỉ mất riêng Cảnh đó.
        let raw = ((try? container.decode([String: LossyLayers].self)) ?? [:]).mapValues(\.entries)
        var result: [UUID: [PlacedLayer: LivePlacement]] = [:]
        for (key, layers) in raw {
            guard let look = UUID(uuidString: key) else { continue }
            var parsed: [PlacedLayer: LivePlacement] = [:]
            for (name, entry) in layers {
                if let layer = PlacedLayer(rawValue: name), let value = entry.value {
                    parsed[layer] = value
                }
            }
            if !parsed.isEmpty {
                result[look] = parsed
            }
        }
        byLook = result
    }

    public func encode(to encoder: any Encoder) throws {
        var raw: [String: [String: LivePlacement]] = [:]
        for (look, layers) in byLook {
            raw[look.uuidString] = Dictionary(
                layers.map { ($0.key.rawValue, $0.value) }, uniquingKeysWith: { first, _ in first })
        }
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }

    private struct LossyLayers: Decodable {
        var entries: [String: LossyPlacement]

        init(from decoder: any Decoder) throws {
            entries = (try? decoder.singleValueContainer().decode([String: LossyPlacement].self)) ?? [:]
        }
    }

    private struct LossyPlacement: Decodable {
        var value: LivePlacement?

        init(from decoder: any Decoder) throws {
            value = try? LivePlacement(from: decoder)
        }
    }
}

extension OutputLook {
    /// Vùng này chỉ cho biết chỗ của nguồn đang ghim ở lớp Zoom, không phải vùng camera luôn bật của Cảnh (TV.2): camera
    /// vẫn đi đường nguồn ghim, nên hình gửi Zoom theo đúng công tắc "Gửi cả nguồn vào lên Zoom".
    public static func isZoomPlacementRegion(_ region: LookRegion) -> Bool {
        region.id == livePlacementRegionID(.zoom)
    }

    /// Mã vùng thêm vào Cảnh khi Cảnh chưa có vùng cho khối được chỉnh.
    static func livePlacementRegionID(_ layer: PlacedLayer) -> UUID {
        UUID(hashing: "look:live-placement:" + layer.rawValue)
    }

    /// Cảnh này sau khi áp Vị trí trực tiếp. `zoomInput` là nguồn đang ở lớp Zoom: khối Zoom chỉnh vùng đầu tiên của
    /// nguồn đó (Cảnh chưa có thì thêm một vùng ngay trên vùng chữ cuối cùng, dưới Clip và Lớp phủ). Khối phụ đề chỉnh
    /// vùng phụ đề (chưa có thì thêm ở cuối); vùng đang ẩn vẫn ẩn. Mã Cảnh giữ nguyên: lớp không hoà tan, chỉ dời chỗ.
    public func applying(_ placements: [PlacedLayer: LivePlacement], zoomInput: InputSourceID?) -> OutputLook {
        var look = retargetingZoomPlacement(to: zoomInput)
        guard !placements.isEmpty else {
            return look
        }
        if let placement = placements[.zoom], let id = zoomInput {
            look.place(.input(id), placement: placement, layer: .zoom)
        }
        if let placement = placements[.captions] {
            look.place(.captions, placement: placement, layer: .captions)
        }
        return look
    }

    /// Vùng của Cảnh giữ chỗ cho nguồn đang ở lớp Zoom khi Cảnh không có vùng đúng mã nguồn đó. Thứ tự chọn, khi Cảnh có
    /// nhiều vùng: (1) vùng đúng mã nguồn (không đổi gì); (2) vùng "chỗ lớp Zoom" (mã ``livePlacementRegionID(_:)``, có
    /// sau khi "Lưu vào Cảnh…" thêm), giữ chỗ cho mọi nguồn; (3) nguồn đang lên là nguồn Zoom thì vùng đầu tiên (tầng
    /// dưới cùng) mang một nguồn Zoom khác, ví dụ Cảnh soạn với "Nguồn Zoom" (cửa sổ Zoom) mà lớp Zoom đang là Sân khấu
    /// qua Cầu nối (Phuoc 2026-12-28: "Trong cảnh đã có nguồn Zoom nhưng khi lưu bố cục này lại bị báo lỗi đó").
    public func zoomPlacementIndex(for zoomInput: InputSourceID) -> Int? {
        if let exact = regions.firstIndex(where: { $0.component == .input(zoomInput) }) {
            return exact
        }
        if let slot = regions.firstIndex(where: Self.isZoomPlacementRegion) {
            return slot
        }
        guard zoomInput.isZoom else { return nil }
        return regions.firstIndex { region in
            if case .input(let id) = region.component { return id.isZoom }
            return false
        }
    }

    /// Cảnh để ghi vào tệp khi bấm "Lưu vào Cảnh…": như ``applying(_:zoomInput:)`` nhưng vùng sẵn có giữ nguyên nguồn
    /// đã soạn (vùng "Nguồn Zoom" vẫn là "Nguồn Zoom" dù lúc lưu lớp Zoom đang là Sân khấu), chỉ đổi chỗ. Cảnh chưa có
    /// vùng nào giữ chỗ cho lớp Zoom thì thêm vùng "chỗ lớp Zoom" (mã cố định, không tự vẽ nguồn).
    public func savingLivePlacements(_ placements: [PlacedLayer: LivePlacement], zoomInput: InputSourceID?)
        -> OutputLook
    {
        var look = applying(placements, zoomInput: zoomInput)
        for index in look.regions.indices {
            if let original = regions.first(where: { $0.id == look.regions[index].id }) {
                look.regions[index].component = original.component
            }
        }
        return look
    }

    /// Cảnh này với vùng giữ chỗ cho lớp Zoom (``zoomPlacementIndex(for:)``) mang mã của nguồn đang ở lớp Zoom, để mọi
    /// đường vẽ tìm vùng theo mã nguồn đều thấy. Vùng nguồn Zoom hay "chỗ lớp Zoom" không bao giờ tự vẽ nguồn
    /// (chỉ camera vẽ theo vùng, ``isZoomPlacementRegion(_:)``): lớp Zoom chưa bật thì không có gì hiện.
    public func retargetingZoomPlacement(to zoomInput: InputSourceID?) -> OutputLook {
        guard let zoomInput, let index = zoomPlacementIndex(for: zoomInput),
            regions[index].component != .input(zoomInput)
        else {
            return self
        }
        var look = self
        look.regions[index].component = .input(zoomInput)
        return look
    }

    private mutating func place(_ component: LookComponent, placement: LivePlacement, layer: PlacedLayer) {
        let bleed: Bool? = component.allowsBleed ? placement.bleed : nil
        if let index = regions.firstIndex(where: { $0.component == component }) {
            regions[index].frame = placement.frame
            regions[index].bleed = bleed
            return
        }
        let region = LookRegion(
            id: Self.livePlacementRegionID(layer), component: component, frame: placement.frame, bleed: bleed)
        guard layer == .zoom else {
            regions.append(region)
            return
        }
        // Lớp Zoom: trên chữ (T1.25), dưới Clip và Lớp phủ; không có vùng chữ thì trên nền.
        let anchor =
            regions.lastIndex { $0.component == .slide } ?? regions.lastIndex { $0.component == .background }
        if let anchor {
            regions.insert(region, at: anchor + 1)
        } else {
            regions.insert(region, at: 0)
        }
    }
}

/// Những gì chế độ Chỉnh vị trí cần để vẽ và kéo một khối trên khung xem trước LED.
public struct LivePlacementGeometry: Sendable, Equatable {
    /// Cảnh đang dùng: vị trí chỉnh được lưu theo mã này.
    public var lookID: UUID
    /// Cảnh là Cảnh dựng sẵn hay Toàn màn: không ghi được vào tệp Cảnh ("Lưu vào Cảnh…" tắt).
    public var isBuiltIn: Bool
    /// Khung vẽ của đầu ra.
    public var canvas: PixelSize
    /// Vùng xem chính mà toạ độ của khối tính theo (điểm ảnh khung vẽ).
    public var area: PixelRect
    /// Khung hiện tại của khối, toạ độ đơn vị theo `area`: vị trí đã chỉnh, không có thì theo Cảnh.
    public var frame: UnitRect
    /// "Cho tràn xuống phần khuất" đang có hiệu lực.
    public var bleed: Bool
    /// Khối đã có Vị trí trực tiếp (bấm "Đặt lại theo Cảnh" mới có nghĩa).
    public var isPlaced: Bool

    /// Khung của khối theo điểm ảnh khung vẽ.
    public var pixelFrame: PixelRect {
        var rect = frame.pixelRect(in: PixelSize(width: area.width, height: area.height))
        rect.x += area.x
        rect.y += area.y
        return rect
    }

    /// Đổi khung điểm ảnh khung vẽ thành toạ độ đơn vị theo `area` (giao diện kéo xong thì lưu giá trị này).
    public func unitFrame(_ pixels: PixelRect) -> UnitRect {
        guard area.width > 0, area.height > 0 else { return frame }
        return UnitRect(
            x: (pixels.x - area.x) / area.width, y: (pixels.y - area.y) / area.height,
            width: pixels.width / area.width, height: pixels.height / area.height)
    }
}

extension SceneResolver {
    /// Khối `layer` trên Màn LED lúc này. `nil` khi không chỉnh được: lớp Zoom không có nguồn hay đang ở kiểu Dải Zoom
    /// (khi đó chỉnh khối ``PlacedLayer/ribbon``), Cảnh ẩn vùng của khối, Dải Zoom chưa lên.
    public func livePlacementGeometry(
        _ layer: PlacedLayer, state: ShowState, provider: any ShowContentProvider
    ) -> LivePlacementGeometry? {
        let target = OutputTarget.program
        let live = LiveContext(state: state, provider: provider)
        let theme = provider.theme(live.sequence?.themeID)
        let stored = storedLook(for: target, state: state, provider: provider, theme: theme)
        let look = Self.applyingLivePlacements(to: stored, state: state)
        let placed = state.settings.livePlacements.placement(look: stored.id, layer: layer)
        let canvas = look.canvasSize
        switch layer {
        case .zoom:
            guard !state.zoomRibbon, case .input(let ref)? = state.layers[.zoom] else { return nil }
            let region = look.region(for: .input(ref.id))
            if region?.visible == false { return nil }
            let area = look.effectiveArea(provider.viewingArea(for: target)).rect(in: canvas)
            return LivePlacementGeometry(
                lookID: stored.id, isBuiltIn: provider.look(stored.id) == nil, canvas: canvas, area: area,
                frame: region?.frame ?? .full, bleed: region?.bleeds ?? false, isPlaced: placed != nil)
        case .captions:
            let region = look.region(for: .captions)
            if region?.visible == false { return nil }
            let area = look.effectiveArea(effectiveArea(for: target, look: look, state: state, provider: provider))
                .rect(in: canvas)
            return LivePlacementGeometry(
                lookID: stored.id, isBuiltIn: provider.look(stored.id) == nil, canvas: canvas, area: area,
                frame: region?.frame ?? OutputLook.defaultCaptionFrame, bleed: false, isPlaced: placed != nil)
        case .ribbon:
            let viewing = provider.viewingArea(for: target)
            guard let ribbon = Self.ribbonPlacement(state: state, canvas: canvas, area: viewing, look: stored.id)
            else { return nil }
            let area = viewing.rect(in: canvas)
            var geometry = LivePlacementGeometry(
                lookID: stored.id, isBuiltIn: provider.look(stored.id) == nil, canvas: canvas, area: area,
                frame: .full, bleed: placed?.bleed ?? state.settings.zoomRibbonStyle.entersBlindZone,
                isPlaced: placed != nil)
            // Khung theo dải thật (đã kẹp cỡ khung người dự), không theo số đã lưu: khối vẽ đúng chỗ dải trên LED.
            var frame = geometry.unitFrame(ribbon.band)
            // Dải tràn xuống phần khuất: khối vẫn nằm trong vùng xem chính, mép dưới ở đáy vùng (như khối Zoom cho tràn),
            // để kéo góc trên giữ mép dưới đứng yên và khối không rơi hẳn ra dưới đáy (thử tay PR 700).
            if frame.y + frame.height > 1 {
                frame.height = min(frame.height, 1)
                frame.y = max(1 - frame.height, 0)
            }
            geometry.frame = frame
            return geometry
        }
    }
}

/// Dóng khối khi kéo ở chế độ Chỉnh vị trí: mép hay tâm khối sát mép, tâm vùng xem chính hay khối kia (dưới
/// ``threshold``) thì hút vào. Toạ độ đơn vị theo vùng xem chính.
public enum LivePlacementSnap {
    /// Khoảng hút, theo phần của vùng xem chính (1,2%).
    public static let threshold = 0.012

    /// Mép đang kéo. Dời cả khối là `.move`.
    public struct Edges: OptionSet, Sendable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let left = Edges(rawValue: 1)
        public static let right = Edges(rawValue: 2)
        public static let top = Edges(rawValue: 4)
        public static let bottom = Edges(rawValue: 8)
        public static let move: Edges = [.left, .right, .top, .bottom]
    }

    /// Kết quả dóng: khung sau khi hút và các đường dóng đang dùng (để vẽ vạch).
    public struct Result: Sendable, Equatable {
        public var frame: UnitRect
        public var verticalGuides: [Double]
        public var horizontalGuides: [Double]
    }

    /// Hút `frame` vào mép, tâm vùng xem chính và mép, tâm của các khối `others`.
    public static func snap(_ frame: UnitRect, edges: Edges, others: [UnitRect] = []) -> Result {
        var xs: [Double] = [0, 0.5, 1]
        var ys: [Double] = [0, 0.5, 1]
        for other in others {
            xs += [other.x, other.x + other.width / 2, other.x + other.width]
            ys += [other.y, other.y + other.height / 2, other.y + other.height]
        }
        var result = frame
        var vertical: [Double] = []
        var horizontal: [Double] = []
        if edges == .move {
            if let (delta, line) = nearest([frame.x, frame.x + frame.width / 2, frame.x + frame.width], xs) {
                result.x += delta
                vertical.append(line)
            }
            if let (delta, line) = nearest([frame.y, frame.y + frame.height / 2, frame.y + frame.height], ys) {
                result.y += delta
                horizontal.append(line)
            }
            return Result(frame: result, verticalGuides: vertical, horizontalGuides: horizontal)
        }
        if edges.contains(.left), let (delta, line) = nearest([frame.x], xs) {
            result.x += delta
            result.width -= delta
            vertical.append(line)
        } else if edges.contains(.right), let (delta, line) = nearest([frame.x + frame.width], xs) {
            result.width += delta
            vertical.append(line)
        }
        if edges.contains(.top), let (delta, line) = nearest([frame.y], ys) {
            result.y += delta
            result.height -= delta
            horizontal.append(line)
        } else if edges.contains(.bottom), let (delta, line) = nearest([frame.y + frame.height], ys) {
            result.height += delta
            horizontal.append(line)
        }
        return Result(frame: result, verticalGuides: vertical, horizontalGuides: horizontal)
    }

    /// Độ dời nhỏ nhất (dưới ``threshold``) đưa một trong `values` về một đường trong `lines`.
    private static func nearest(_ values: [Double], _ lines: [Double]) -> (Double, Double)? {
        var best: (Double, Double)?
        for value in values {
            for line in lines {
                let delta = line - value
                if abs(delta) <= threshold, abs(delta) < abs(best?.0 ?? .infinity) {
                    best = (delta, line)
                }
            }
        }
        return best
    }
}
