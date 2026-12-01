import Foundation

// Tệp nguy hiểm: định dạng tệp `looks/<uuid>.json` (docs/dinh-dang-tep.md mục 10).

/// Thành phần đặt được vào một vùng của Cảnh đầu ra. Mã hoá JSON với khoá phân biệt `"type"`.
public enum LookComponent: Sendable, Hashable, Codable {
    /// Nền của trang đang chiếu (màu, ảnh, video).
    case background
    /// Chữ và phần tử của trang đang chiếu.
    case slide
    /// Phụ đề phiên dịch trực tiếp (TP.1 PR 2).
    case captions
    /// Nguồn vào trực tiếp (TZ.3).
    case input(InputSourceID)

    /// Cách đặt mặc định: trang chiếu nằm trọn trong vùng, nền và nguồn vào phủ kín vùng.
    public var defaultFit: ContentFit {
        switch self {
        case .slide, .captions:
            return .fit
        case .background, .input:
            return .fill
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case source
    }

    private enum Kind: String, Codable {
        case background
        case slide
        case captions
        case input
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .background:
            self = .background
        case .slide:
            self = .slide
        case .captions:
            self = .captions
        case .input:
            self = .input(try container.decode(InputSourceID.self, forKey: .source))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .background:
            try container.encode(Kind.background, forKey: .type)
        case .slide:
            try container.encode(Kind.slide, forKey: .type)
        case .captions:
            try container.encode(Kind.captions, forKey: .type)
        case .input(let source):
            try container.encode(Kind.input, forKey: .type)
            try container.encode(source, forKey: .source)
        }
    }
}

/// Một vùng của Cảnh đầu ra dành cho một thành phần.
public struct LookRegion: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var component: LookComponent
    /// Theo tỉ lệ khung vẽ của Cảnh đầu ra.
    public var frame: UnitRect
    public var visible: Bool
    /// Chỉ có nghĩa với trình soạn Cảnh đầu ra.
    public var locked: Bool
    /// Trang chiếu: `.fit` (trình soạn không cho `.fill`). Nền, nguồn vào: `.fill`.
    public var fit: ContentFit
    /// 0...1. Bản này chỉ lưu, chưa vẽ.
    public var opacity: Double

    public init(
        id: UUID = UUID(), component: LookComponent, frame: UnitRect = .full, visible: Bool = true,
        locked: Bool = false, fit: ContentFit? = nil, opacity: Double = 1
    ) {
        self.id = id
        self.component = component
        self.frame = frame
        self.visible = visible
        self.locked = locked
        self.fit = fit ?? component.defaultFit
        self.opacity = opacity
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case component
        case frame
        case visible
        case locked
        case fit
        case opacity
    }

    /// Trường tuỳ chọn thiếu thì lấy mặc định, để tệp viết tay ngắn gọn vẫn đọc được.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let component = try container.decode(LookComponent.self, forKey: .component)
        self.init(
            id: try container.decode(UUID.self, forKey: .id), component: component,
            frame: try container.decode(UnitRect.self, forKey: .frame),
            visible: try container.decodeIfPresent(Bool.self, forKey: .visible) ?? true,
            locked: try container.decodeIfPresent(Bool.self, forKey: .locked) ?? false,
            fit: try container.decodeIfPresent(ContentFit.self, forKey: .fit),
            opacity: try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 1)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(component, forKey: .component)
        try container.encode(frame, forKey: .frame)
        try container.encode(visible, forKey: .visible)
        try container.encode(locked, forKey: .locked)
        try container.encode(fit, forKey: .fit)
        try container.encode(opacity, forKey: .opacity)
    }
}

/// Cảnh đầu ra: thành phần nào hiện ở đâu, lớn bao nhiêu, trên dưới thế nào trên một đầu ra.
public struct OutputLook: Sendable, Hashable, Codable, Identifiable {
    public var schemaVersion: Int
    public var id: UUID
    public var name: String
    /// Điểm ảnh thật của đầu ra, ví dụ 1920x1080, 3840x2160 (màn LED của hội trường), 3840x1152.
    public var canvasSize: PixelSize
    /// Thứ tự mảng là thứ tự vẽ, dưới lên trên.
    public var regions: [LookRegion]
    /// Bố cục dựng sẵn: không sửa, không xoá, chỉ nhân bản. Không ghi ra đĩa.
    public var builtIn: Bool

    public init(
        schemaVersion: Int = DocumentMigration.currentSchemaVersion, id: UUID = UUID(), name: String,
        canvasSize: PixelSize, regions: [LookRegion], builtIn: Bool = false
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.canvasSize = canvasSize
        self.regions = regions
        self.builtIn = builtIn
    }

    /// Vùng đầu tiên của thành phần, kể cả vùng đang ẩn.
    public func region(for component: LookComponent) -> LookRegion? {
        regions.first { $0.component == component }
    }

    /// Khung điểm ảnh của vùng phụ đề trong `canvas`. Bố cục không có vùng phụ đề thì dải dưới mặc định của TP.1:
    /// ngang cách mép 5%, đáy cách mép dưới 5%, cao 18%.
    public func captionFrame(canvas: PixelSize) -> PixelRect {
        (region(for: .captions)?.frame ?? Self.defaultCaptionFrame).pixelRect(in: canvas)
    }

    /// Khung điểm ảnh của vùng nguồn vào `id` trong `canvas`. Không có vùng thì phủ kín khung (mặc định của TZ.3).
    public func inputFrame(for id: InputSourceID, canvas: PixelSize) -> PixelRect {
        (region(for: .input(id))?.frame ?? .full).pixelRect(in: canvas)
    }

    /// Dải phụ đề mặc định (TP.1).
    public static let defaultCaptionFrame = UnitRect(x: 0.05, y: 0.77, width: 0.9, height: 0.18)

    // MARK: - Sửa khi đọc

    /// Kích thước khung vẽ nhỏ nhất nhận được mỗi chiều.
    public static let minimumCanvasSide: Double = 16

    /// Bản đã sửa cho đúng ràng buộc, cùng danh sách điều đã sửa (tiếng Việt, để ghi log). Không từ chối tệp:
    /// - khung vẽ không hợp lệ (nhỏ hơn 16 điểm ảnh, không phải số) thành 1920x1080;
    /// - mỗi thành phần tối đa một vùng (nguồn vào khác mã thì được), vùng trùng sau bị bỏ;
    /// - mã vùng trùng thì cấp mã mới tất định;
    /// - khung vùng kẹp trong 0...1, rộng và cao tối thiểu 0,02; độ mờ kẹp trong 0...1.
    public func repaired() -> (look: OutputLook, fixes: [String]) {
        var look = self
        var fixes: [String] = []
        let side = Self.minimumCanvasSide
        let width = canvasSize.width
        let height = canvasSize.height
        if !(width.isFinite && height.isFinite && width >= side && height >= side) {
            look.canvasSize = .fullHD
            fixes.append("Khung vẽ \(width)x\(height) không hợp lệ, dùng 1920x1080.")
        }
        var seenComponents: Set<LookComponent> = []
        var seenIDs: Set<UUID> = []
        var kept: [LookRegion] = []
        for (index, original) in regions.enumerated() {
            var region = original
            guard seenComponents.insert(region.component).inserted else {
                fixes.append("Bỏ vùng thứ \(index + 1): thành phần đã có vùng khác.")
                continue
            }
            if !seenIDs.insert(region.id).inserted {
                region.id = UUID(hashing: "look:\(id.uuidString):region:\(index)")
                seenIDs.insert(region.id)
                fixes.append("Vùng thứ \(index + 1) trùng mã, đã cấp mã mới.")
            }
            if !region.frame.isClamped {
                region.frame = region.frame.clamped
                fixes.append("Vùng thứ \(index + 1) ra ngoài khung hoặc quá nhỏ, đã kẹp lại.")
            }
            let opacity = region.opacity.isFinite ? min(max(region.opacity, 0), 1) : 1
            if opacity != region.opacity {
                region.opacity = opacity
                fixes.append("Độ mờ của vùng thứ \(index + 1) ngoài 0...1, đã kẹp lại.")
            }
            kept.append(region)
        }
        look.regions = kept
        return (look, fixes)
    }
}

// MARK: - Bố cục dựng sẵn

extension OutputLook {
    /// Bốn bố cục dựng sẵn, mã cố định trên mọi máy.
    public enum BuiltIn: String, Sendable, CaseIterable {
        /// Nền và trang phủ kín, phụ đề dải dưới, nguồn vào phủ kín nằm giữa nền và trang.
        case fullScreen = "full-screen"
        /// Nguồn vào 62% bên trái, trang ở cột phải, phụ đề dưới vùng nguồn.
        case sourceLeft = "source-left"
        /// Nguồn vào phủ kín, trang ở dải dưới, phụ đề ngay trên dải trang.
        case sourceFull = "source-full"
        /// Trang ở phần trên 78%, phụ đề phần dưới (không bao giờ đè chữ bài).
        case textCaptions = "text-captions"

        public var id: UUID {
            UUID(hashing: "look:builtin:" + rawValue)
        }

        public var name: String {
            switch self {
            case .fullScreen:
                return "Toàn màn"
            case .sourceLeft:
                return "Nguồn bên trái, chữ bên phải"
            case .sourceFull:
                return "Nguồn toàn màn, chữ dải dưới"
            case .textCaptions:
                return "Chữ toàn màn, phụ đề dải dưới"
            }
        }

        /// Vùng theo thứ tự vẽ, cùng số liệu với mẫu `design/looks.html`.
        var layout: [(LookComponent, UnitRect)] {
            let zoom = LookComponent.input(.zoomWindow)
            switch self {
            case .fullScreen:
                return [
                    (.background, .full), (zoom, .full), (.slide, .full),
                    (.captions, OutputLook.defaultCaptionFrame),
                ]
            case .sourceLeft:
                return [
                    (.background, .full), (zoom, UnitRect(x: 0.03, y: 0.03, width: 0.62, height: 0.62)),
                    (.slide, UnitRect(x: 0.66, y: 0.03, width: 0.32, height: 0.62)),
                    (.captions, UnitRect(x: 0.03, y: 0.68, width: 0.62, height: 0.18)),
                ]
            case .sourceFull:
                return [
                    (zoom, .full), (.slide, UnitRect(x: 0, y: 0.72, width: 1, height: 0.28)),
                    (.captions, UnitRect(x: 0.05, y: 0.56, width: 0.9, height: 0.15)),
                ]
            case .textCaptions:
                return [
                    (.background, .full), (.slide, UnitRect(x: 0, y: 0, width: 1, height: 0.78)),
                    (.captions, UnitRect(x: 0.05, y: 0.79, width: 0.9, height: 0.18)),
                ]
            }
        }

        public func look(canvas: PixelSize) -> OutputLook {
            let regions = layout.enumerated().map { index, entry in
                LookRegion(id: UUID(hashing: "look:builtin:\(rawValue):\(index)"), component: entry.0, frame: entry.1)
            }
            return OutputLook(id: id, name: name, canvasSize: canvas, regions: regions, builtIn: true)
        }
    }

    /// Mã của bố cục "Toàn màn", dùng khi đầu ra chưa chọn bố cục.
    public static var fullScreenID: UUID {
        BuiltIn.fullScreen.id
    }

    /// Bố cục "Toàn màn" trên khung vẽ `canvas`.
    public static func fullScreen(canvas: PixelSize) -> OutputLook {
        BuiltIn.fullScreen.look(canvas: canvas)
    }

    /// Bốn bố cục dựng sẵn sinh theo khung vẽ.
    public static func builtIns(canvas: PixelSize) -> [OutputLook] {
        BuiltIn.allCases.map { $0.look(canvas: canvas) }
    }

    /// Bố cục dựng sẵn có mã `id`, hoặc `nil`.
    public static func builtIn(id: UUID, canvas: PixelSize) -> OutputLook? {
        BuiltIn.allCases.first { $0.id == id }?.look(canvas: canvas)
    }
}
