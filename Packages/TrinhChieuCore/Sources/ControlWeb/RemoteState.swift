import CoreModel
import Foundation

/// Trạng thái đẩy về remote (giai đoạn 5, mục 2.5), phần nhỏ đổi thường xuyên. Ứng dụng chép từ `ShowState` trên luồng
/// chính (gộp 100 ms) rồi giao cho `RemoteHub`; mọi việc mã hoá chạy ở nền. Không có đường dẫn tệp, tên người dự Zoom,
/// chữ phiên dịch hay khoá: các kiểu ở đây không có chỗ cho chúng.
public struct RemoteStateInput: Sendable, Hashable {
    public var itemID: UUID?
    public var itemTitle: String?
    /// Vị trí trang đang lên, tính từ 0.
    public var slideIndex: Int?
    public var slideCount: Int
    public var slideText: String?
    public var nextText: String?
    /// Lớp đang có gì: tên ngắn (tên bài, tên ảnh), không phải đường dẫn.
    public var layers: [LayerKind: String]
    public var frozen: Bool
    public var locked: Bool
    public var rehearsal: Bool
    public var audio: RemoteAudio?
    public var timers: [RemoteTimer]
    public var autoAdvancePaused: Bool?
    /// Khe Đồng hồ đang có khối đếm ngược trên LED (TB.5); `nil` khi không có.
    public var ledCountdown: Int?
    /// Lớp Zoom đang ở kiểu Dải Zoom dưới LED (TB.6).
    public var zoomRibbon: Bool
    public var activeQuickSlots: [Int]
    public var look: Int?
    public var warnings: Int

    public init(
        itemID: UUID? = nil, itemTitle: String? = nil, slideIndex: Int? = nil, slideCount: Int = 0,
        slideText: String? = nil, nextText: String? = nil, layers: [LayerKind: String] = [:], frozen: Bool = false,
        locked: Bool = false, rehearsal: Bool = false, audio: RemoteAudio? = nil, timers: [RemoteTimer] = [],
        autoAdvancePaused: Bool? = nil, activeQuickSlots: [Int] = [], look: Int? = nil, warnings: Int = 0
    ) {
        self.itemID = itemID
        self.itemTitle = itemTitle
        self.slideIndex = slideIndex
        self.slideCount = slideCount
        self.slideText = slideText
        self.nextText = nextText
        self.layers = layers
        self.frozen = frozen
        self.locked = locked
        self.rehearsal = rehearsal
        self.audio = audio
        self.timers = timers
        self.autoAdvancePaused = autoAdvancePaused
        self.ledCountdown = nil
        self.zoomRibbon = false
        self.activeQuickSlots = activeQuickSlots
        self.look = look
        self.warnings = warnings
    }
}

public struct RemoteAudio: Sendable, Hashable, Codable {
    public var name: String
    public var paused: Bool

    public init(name: String, paused: Bool) {
        self.name = name
        self.paused = paused
    }
}

/// Một khe đồng hồ. `dueAt` là giờ tuyệt đối; trang tự đếm theo `serverTime` của gói trạng thái, không đẩy mỗi giây.
public struct RemoteTimer: Sendable, Hashable, Codable {
    public var slot: Int
    public var label: String
    /// Mốc hết giờ của đồng hồ đếm ngược đang chạy.
    public var dueAt: Date?
    public var running: Bool
    /// Giây còn lại của đồng hồ đếm ngược đang dừng (D8, dò lỗi 25/12): không đổi theo thời gian, nên gói trạng thái không
    /// đổi và không bị đẩy 10 lần mỗi giây như khi tính `dueAt` từ `now`.
    public var remaining: Double?

    public init(slot: Int, label: String, dueAt: Date?, running: Bool, remaining: Double? = nil) {
        self.slot = slot
        self.label = label
        self.dueAt = dueAt
        self.running = running
        self.remaining = remaining
    }
}

/// Nội dung ít đổi (giai đoạn 5, mục 2.5): chương trình, trang của mục đang lên, Bảng bấm nhanh, Cảnh, Thao tác nhanh.
public struct RemoteContentInput: Sendable, Hashable {
    public var planTitle: String?
    public var items: [RemotePlanItem]
    /// Trang của mục đang lên, theo thứ tự hát.
    public var slides: [RemoteSlidePreview]
    public var quickSlots: [RemoteQuickSlot]
    public var looks: [String]
    public var macros: [RemoteMacro]

    public init(
        planTitle: String? = nil, items: [RemotePlanItem] = [], slides: [RemoteSlidePreview] = [],
        quickSlots: [RemoteQuickSlot] = [], looks: [String] = [], macros: [RemoteMacro] = []
    ) {
        self.planTitle = planTitle
        self.items = items
        self.slides = slides
        self.quickSlots = quickSlots
        self.looks = looks
        self.macros = macros
    }
}

public struct RemotePlanItem: Sendable, Hashable, Codable {
    public var id: UUID
    public var title: String
    /// Loại mục (`song`, `scripture`, `media`, `header`...), chỉ để chọn biểu tượng.
    public var kind: String

    public init(id: UUID, title: String, kind: String) {
        self.id = id
        self.title = title
        self.kind = kind
    }
}

public struct RemoteSlidePreview: Sendable, Hashable, Codable {
    /// Nhãn đoạn ("Câu 1", "Điệp khúc"); rỗng khi không có.
    public var label: String
    /// Đầu trang, tối đa `RemoteStateBuilder.previewLength` ký tự.
    public var preview: String

    public init(label: String, preview: String) {
        self.label = label
        self.preview = preview
    }
}

public struct RemoteQuickSlot: Sendable, Hashable, Codable {
    /// Vị trí tuyệt đối trên bảng 4 trang (0 đến 35): trang là `index / 9`, phím `⌃(index % 9 + 1)`.
    public var index: Int
    /// Mã ô: trang bấm gửi `runQuickItem` theo mã này nên không lệch khi màn điều khiển đổi trang. Bản cũ không có.
    public var id: UUID?
    public var title: String
    public var kind: String
    /// Còn đích (bài, trang, tệp) hay không; không thì trang làm mờ ô.
    public var available: Bool

    public init(index: Int, id: UUID? = nil, title: String, kind: String, available: Bool) {
        self.index = index
        self.id = id
        self.title = title
        self.kind = kind
        self.available = available
    }
}

public struct RemoteMacro: Sendable, Hashable, Codable {
    public var id: UUID
    public var name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}
