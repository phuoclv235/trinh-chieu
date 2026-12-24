import CoreModel
import Foundation

// Tệp nguy hiểm: tên sự kiện `inputs` và tên trường JSON ở đây là hợp đồng giữa máy chủ và máy con (TM.9). Đổi thì tăng
// `NodeProtocolVersion.current` và sửa `docs/giao-thuc-may-con.md`.

/// Một Nguồn vào máy chủ đang sẵn sàng chuyển tiếp (một mục của sự kiện `inputs`, TM.9).
public struct NodeInputItem: Sendable, Hashable, Codable {
    /// Độ dài mã nguồn tối đa.
    public static let maxIDLength = 128

    public var id: InputSourceID
    /// Cỡ hình đã nén (điểm ảnh).
    public var width: Int
    public var height: Int
    public var fps: Int
    /// Chỉnh hình nguồn (N3a) của máy chủ: lõi dựng hình áp lúc vẽ chứ không nướng vào khung, nên máy con cần cùng
    /// giá trị để giống màn LED. `nil`: không chỉnh. Hỏng thì đọc thành `nil`.
    public var adjust: SourceAdjust?
    /// Bù riêng của nguồn (mili giây, TM.16): máy con có độ trễ phát cộng vào `pts`. Thiếu hay hỏng là 0.
    public var offsetMs: Int
    /// Hồ sơ đường xa của nguồn (TM.17); `nil` khi không có, hay hỏng.
    public var far: NodeInputFar?
    /// Khoá màu (TV.7) của máy chủ: như ``adjust``, lõi dựng hình khoá lúc vẽ nên máy con khoá từ cùng tham số. `nil`:
    /// không khoá. Hỏng thì đọc thành `nil`; bản trước TV.7 bỏ qua trường lạ.
    public var chroma: ChromaKey?

    /// Trần độ lớn của ``offsetMs``.
    public static let maxOffsetMs = 1000

    public init(
        id: InputSourceID, width: Int, height: Int, fps: Int, adjust: SourceAdjust? = nil, offsetMs: Int = 0,
        far: NodeInputFar? = nil, chroma: ChromaKey? = nil
    ) {
        self.id = id
        self.width = width
        self.height = height
        self.fps = fps
        self.adjust = adjust
        self.offsetMs = min(max(offsetMs, -Self.maxOffsetMs), Self.maxOffsetMs)
        self.far = far
        self.chroma = chroma
    }

    private enum CodingKeys: String, CodingKey {
        case id, width, height, fps, adjust, offsetMs, far, chroma
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(InputSourceID.self, forKey: .id)
        width = try container.decode(Int.self, forKey: .width)
        height = try container.decode(Int.self, forKey: .height)
        fps = (try? container.decodeIfPresent(Int.self, forKey: .fps)) ?? NodeInputBudget.fullFrameRate
        adjust = (try? container.decodeIfPresent(SourceAdjust.self, forKey: .adjust)) ?? nil
        let offset = ((try? container.decodeIfPresent(Int.self, forKey: .offsetMs)) ?? nil) ?? 0
        offsetMs = min(max(offset, -Self.maxOffsetMs), Self.maxOffsetMs)
        far = (try? container.decodeIfPresent(NodeInputFar.self, forKey: .far)) ?? nil
        chroma = (try? container.decodeIfPresent(ChromaKey.self, forKey: .chroma)) ?? nil
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(width, forKey: .width)
        try container.encode(height, forKey: .height)
        try container.encode(fps, forKey: .fps)
        try container.encodeIfPresent(adjust, forKey: .adjust)
        // Không bù thì không ghi: JSON giống từng byte bản trước TM.16.
        if offsetMs != 0 {
            try container.encode(offsetMs, forKey: .offsetMs)
        }
        try container.encodeIfPresent(far, forKey: .far)
        try container.encodeIfPresent(chroma, forKey: .chroma)
    }

    /// Mã nguồn dùng được trên đường dẫn: không rỗng, không quá trần, không `/`, `\`, không ký tự điều khiển, không
    /// phải `.` hay `..`.
    public static func isValidID(_ raw: String) -> Bool {
        !raw.isEmpty && raw.count <= maxIDLength && !raw.contains("/") && !raw.contains("\\") && raw != "."
            && raw != ".." && !raw.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
    }

    var isValid: Bool {
        Self.isValidID(id.rawValue) && (1...8192).contains(width) && (1...8192).contains(height)
            && (1...120).contains(fps)
    }
}

/// Thân sự kiện `inputs` (TM.9): các Nguồn vào máy chủ đang sẵn sàng chuyển tiếp. Thay cả danh sách, không cộng dồn;
/// rỗng là không còn nguồn nào. Giải mã khoan dung: mục hỏng (mã rỗng, có `/`, cỡ ngoài 1...8192) bị bỏ riêng mục đó,
/// trùng mã giữ mục đầu, tối đa ``maxItems`` mục.
public struct NodeInputs: Sendable, Hashable, Codable {
    public static let maxItems = 16
    public static let none = NodeInputs(items: [])

    public var items: [NodeInputItem]

    public init(items: [NodeInputItem]) {
        self.items = Self.cleaned(items)
    }

    public var ids: Set<InputSourceID> { Set(items.map(\.id)) }

    public func item(_ id: InputSourceID) -> NodeInputItem? {
        items.first { $0.id == id }
    }

    private enum CodingKeys: String, CodingKey {
        case items
    }

    private struct Lenient: Decodable {
        var value: NodeInputItem?

        init(from decoder: any Decoder) throws {
            value = try? NodeInputItem(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? container.decodeIfPresent([Lenient].self, forKey: .items)) ?? nil
        items = Self.cleaned((raw ?? []).compactMap(\.value))
    }

    static func cleaned(_ items: [NodeInputItem]) -> [NodeInputItem] {
        var seen = Set<InputSourceID>()
        var result: [NodeInputItem] = []
        for var item in items where item.isValid && !seen.contains(item.id) {
            seen.insert(item.id)
            if item.far?.isValid == false {
                item.far = nil
            }
            result.append(item)
            if result.count == maxItems {
                break
            }
        }
        return result
    }
}

/// Ngân sách chuyển tiếp (đặc tả TM.9 mục 3.1).
public enum NodeInputBudget {
    /// Số nguồn chuyển tiếp cùng lúc tối đa.
    public static let maxSources = 4
    public static let maxWidth = 1280
    public static let maxHeight = 720
    public static let fullFrameRate = 30
    /// Khi vòng dựng hình của máy chủ rớt khung (mục 4).
    public static let reducedFrameRate = 15
    /// Khung khoá ít nhất mỗi chừng này giây.
    public static let keyFrameInterval: TimeInterval = 2
    public static let bitRate = 4_000_000
    /// Sân khấu Zoom ghép sẵn nhiều người: nhiều chi tiết hơn.
    public static let stageBitRate = 6_000_000
    /// Nhịp gửi bản ghi `heartbeat` khi nguồn đứng hình.
    public static let heartbeatInterval: TimeInterval = 2

    /// Cỡ nén cho một khung nguồn: giữ tỉ lệ, không phóng to, vừa trong 1280×720, số chẵn (bộ nén H.264 cần). `nil` khi
    /// cỡ nguồn không hợp lệ.
    public static func targetSize(width: Int, height: Int) -> (width: Int, height: Int)? {
        guard width > 0, height > 0, width <= 16384, height <= 16384 else {
            return nil
        }
        let scale = min(1, Double(maxWidth) / Double(width), Double(maxHeight) / Double(height))
        let w = max(2, Int((Double(width) * scale).rounded(.down)) & ~1)
        let h = max(2, Int((Double(height) * scale).rounded(.down)) & ~1)
        return (w, h)
    }

    /// Tốc độ bit đích theo nguồn.
    public static func bitRate(for id: InputSourceID) -> Int {
        id.rawValue == "zoom-stage" ? stageBitRate : bitRate
    }
}

/// Kế hoạch chuyển tiếp: nguồn được chọn (theo thứ tự ưu tiên) và nguồn bị bỏ vì quá ngân sách.
public struct NodeInputPlan: Sendable, Hashable {
    public var selected: [InputSourceID]
    /// Nguồn có trên cảnh của máy con mà không được chuyển tiếp (quá ``NodeInputBudget/maxSources``): máy con giữ khung
    /// cuối của lớp, máy chủ báo một cảnh báo nhẹ.
    public var dropped: [InputSourceID]

    public init(selected: [InputSourceID] = [], dropped: [InputSourceID] = []) {
        self.selected = selected
        self.dropped = dropped
    }

    /// Phần kế hoạch của một máy con (TM.9, dòng "Nguồn vào" ở Cài đặt › Máy con): nguồn trên cảnh của nó được chuyển
    /// tiếp (theo thứ tự kế hoạch) và nguồn trên cảnh của nó bị bỏ vì quá ngân sách.
    public func split(for scenes: [RenderScene]) -> (received: [InputSourceID], held: [InputSourceID]) {
        let present = NodeInputPlanner.areas(in: scenes)
        return (selected.filter { present[$0] != nil }, dropped.filter { present[$0] != nil })
    }
}

/// Chọn nguồn cần chuyển tiếp từ các cảnh đang gửi cho máy con đang nối (mục 3.1): chỉ nguồn nằm trong cảnh của Đầu
/// ra đích mà ít nhất một máy con đang nối được gán; xếp theo diện tích lớn nhất trên cảnh, cắt ở ngân sách. Ổn định:
/// nguồn đang được chọn giữ chỗ trừ khi nguồn mới lớn hơn rõ (10%); hoà thì theo thứ tự cũ rồi theo mã. Thuần.
public enum NodeInputPlanner {
    /// Nguồn đang chọn được cộng chừng này phần diện tích khi so (chống đổi qua lại khi hai ô gần bằng nhau).
    public static let stickiness = 0.10

    /// Diện tích lớn nhất (điểm ảnh của khung vẽ, đã cắt theo khung vẽ và vùng `clip` của lớp) của mỗi nguồn vào.
    public static func areas(in scenes: [RenderScene]) -> [InputSourceID: Double] {
        var result: [InputSourceID: Double] = [:]
        for scene in scenes {
            let canvas = PixelRect(x: 0, y: 0, width: scene.canvasSize.width, height: scene.canvasSize.height)
            for layer in scene.layers {
                if let opacity = layer.effects?.opacity, opacity <= 0 {
                    continue
                }
                let bound = layer.effects?.clip.map { intersection($0, canvas) } ?? canvas
                for item in layer.items {
                    guard case .input(let input, let frame, _) = item else {
                        continue
                    }
                    let visible = intersection(frame, bound)
                    let area = max(visible.width, 0) * max(visible.height, 0)
                    result[input.id] = max(result[input.id] ?? 0, area.isFinite ? area : 0)
                }
            }
        }
        return result
    }

    public static func plan(
        scenes: [RenderScene], previous: [InputSourceID] = [], budget: Int = NodeInputBudget.maxSources
    ) -> NodeInputPlan {
        let table = areas(in: scenes)
        let order = Dictionary(previous.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let ranked = table.keys.sorted { lhs, rhs in
            let left = (table[lhs] ?? 0) * (order[lhs] != nil ? 1 + stickiness : 1)
            let right = (table[rhs] ?? 0) * (order[rhs] != nil ? 1 + stickiness : 1)
            if left != right {
                return left > right
            }
            let leftOrder = order[lhs] ?? Int.max
            let rightOrder = order[rhs] ?? Int.max
            if leftOrder != rightOrder {
                return leftOrder < rightOrder
            }
            return lhs < rhs
        }
        let limit = max(budget, 0)
        return NodeInputPlan(selected: Array(ranked.prefix(limit)), dropped: Array(ranked.dropFirst(limit)))
    }

    static func intersection(_ a: PixelRect, _ b: PixelRect) -> PixelRect {
        let x0 = max(a.x, b.x)
        let y0 = max(a.y, b.y)
        let x1 = min(a.x + a.width, b.x + b.width)
        let y1 = min(a.y + a.height, b.y + b.height)
        return PixelRect(x: x0, y: y0, width: max(x1 - x0, 0), height: max(y1 - y0, 0))
    }
}

/// Phía máy con (mục 3.2): mở đường `/node/input/<id>` cho nguồn vừa có trong cảnh đang chiếu vừa có trong `inputs`;
/// cảnh hết dùng nguồn thì đóng sau ``closeDelay`` giây (chuyển cảnh qua lại không mở đóng liên tục); nguồn không còn
/// trong `inputs` thì đóng ngay (máy chủ đã thôi). Thuần, đồng hồ truyền vào.
public struct NodeInputSubscriptions: Sendable {
    /// Dài hơn độ trễ phát lớn nhất (``NodePlayout/range``): cảnh mới nhận thôi dùng nguồn thì cảnh cũ còn trên màn thêm
    /// chừng độ trễ đó mà nguồn vẫn mở.
    public static let closeDelay: TimeInterval = 5

    public struct Changes: Sendable, Hashable {
        public var open: [InputSourceID]
        public var close: [InputSourceID]
        /// Nguồn vừa có lại trong `inputs` khi còn đang mở (chỉ khi có độ trễ phát): đường có thể đang chờ sau `404`,
        /// thử nối ngay.
        public var retry: [InputSourceID]

        public init(open: [InputSourceID] = [], close: [InputSourceID] = [], retry: [InputSourceID] = []) {
            self.open = open
            self.close = close
            self.retry = retry
        }

        public var isEmpty: Bool { open.isEmpty && close.isEmpty && retry.isEmpty }
    }

    private struct Entry: Sendable {
        /// Lúc cảnh thôi dùng; `nil` khi cảnh còn dùng.
        var unusedSince: TimeInterval?
        /// Lúc máy chủ thôi chuyển tiếp mà khung đã nhận còn chờ tới mốc (TM.16).
        var withdrawnSince: TimeInterval?
    }

    /// Nguồn đang mở.
    private var opened: [InputSourceID: Entry] = [:]

    public init() {}

    public var openSources: Set<InputSourceID> { Set(opened.keys) }

    /// Lúc sớm nhất cần gọi lại ``update(wanted:available:now:delay:)`` để đóng nguồn cảnh thôi dùng; `nil` khi không có.
    public var nextDeadline: TimeInterval? {
        opened.values.compactMap { $0.unusedSince.map { $0 + Self.closeDelay } }.min()
    }

    /// `wanted`: nguồn trong cảnh mới nhất của máy con; `available`: mã trong `inputs` mới nhất; `delay`: độ trễ phát
    /// đang áp (giây, TM.16). Máy chủ thôi chuyển tiếp thì đóng ngay; có độ trễ thì để khung đã nhận trình nốt rồi mới
    /// đóng.
    public mutating func update(
        wanted: Set<InputSourceID>, available: Set<InputSourceID>, now: TimeInterval, delay: TimeInterval = 0
    ) -> Changes {
        var changes = Changes()
        for id in opened.keys.sorted() {
            guard var entry = opened[id] else {
                continue
            }
            if !available.contains(id) {
                let since = entry.withdrawnSince ?? now
                guard delay > 0, now - since < delay else {
                    opened[id] = nil
                    changes.close.append(id)
                    continue
                }
                entry.withdrawnSince = since
            } else if entry.withdrawnSince != nil {
                entry.withdrawnSince = nil
                changes.retry.append(id)
            }
            if wanted.contains(id) {
                entry.unusedSince = nil
            } else if let since = entry.unusedSince {
                if now - since >= Self.closeDelay {
                    opened[id] = nil
                    changes.retry.removeAll { $0 == id }
                    changes.close.append(id)
                    continue
                }
            } else {
                entry.unusedSince = now
            }
            opened[id] = entry
        }
        for id in wanted.intersection(available).sorted() where opened[id] == nil {
            opened[id] = Entry()
            changes.open.append(id)
        }
        return changes
    }

    /// Đóng hết (mất máy chủ, rời máy chủ, máy chủ mở lại).
    public mutating func closeAll() -> [InputSourceID] {
        let all = opened.keys.sorted()
        opened = [:]
        return all
    }
}

/// Tự hạ nhịp chuyển tiếp xuống 15 khung/giây khi vòng dựng hình của máy chủ rớt khung, về 30 khi đã ``recoverAfter``
/// giây liền không rớt (mục 4). Gọi mỗi giây với số khung rớt của giây đó. Thuần.
public struct NodeInputRateGovernor: Sendable {
    public static let recoverAfter = 5

    public private(set) var frameRate = NodeInputBudget.fullFrameRate
    private var cleanSeconds = 0

    public init() {}

    @discardableResult
    public mutating func record(droppedFrames: Int) -> Int {
        if droppedFrames > 0 {
            frameRate = NodeInputBudget.reducedFrameRate
            cleanSeconds = 0
        } else if frameRate != NodeInputBudget.fullFrameRate {
            cleanSeconds += 1
            if cleanSeconds >= Self.recoverAfter {
                frameRate = NodeInputBudget.fullFrameRate
                cleanSeconds = 0
            }
        }
        return frameRate
    }
}

/// Phía máy con: luồng hỏng khi giải nén lỗi ``maxDecodeFailures`` khung liền, hay im (không khung, không nhịp) quá
/// ``silenceLimit`` giây (mục 3.4). Thuần.
public struct NodeInputStreamHealth: Sendable {
    public static let maxDecodeFailures = 3
    public static let silenceLimit: TimeInterval = 10

    private var failures = 0
    public private(set) var lastHeard: TimeInterval

    public init(now: TimeInterval) {
        lastHeard = now
    }

    public mutating func heard(now: TimeInterval) {
        lastHeard = now
    }

    /// `true` khi đã đủ lỗi liền để đóng luồng.
    public mutating func decoded(ok: Bool) -> Bool {
        failures = ok ? 0 : failures + 1
        return failures >= Self.maxDecodeFailures
    }

    public func isSilent(now: TimeInterval) -> Bool {
        now - lastHeard > Self.silenceLimit
    }
}
