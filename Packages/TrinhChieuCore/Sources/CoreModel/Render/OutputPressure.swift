/// Áp lực lên màn LED (TV.5 mục 3.6, TZ.18 mục 3.5): đo bằng số khung đầu ra chính bị rớt. Dùng chung để tách nền
/// người và luồng gửi Zoom phụ nhường LED theo một thước đo, đúng thứ tự đã hứa với Phuoc: màn LED, hình gửi chính,
/// bản ghi, luồng gửi phụ, tách nền.
public enum OutputPressure: Int, Sendable, Comparable, Codable {
    case normal
    case strained
    case overloaded

    public static func < (lhs: OutputPressure, rhs: OutputPressure) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Đếm khung LED rớt trong một cửa sổ trượt và suy ra ``OutputPressure``. Thuần: thời điểm do bên gọi đưa vào.
public struct OutputPressureMeter: Sendable {
    public struct Thresholds: Sendable, Equatable {
        /// Cửa sổ đếm khung rớt.
        public var window: Duration
        /// Từ ngần này khung rớt trong cửa sổ là `strained`.
        public var strainedDrops: Int
        /// Từ ngần này khung rớt trong cửa sổ là `overloaded`.
        public var overloadedDrops: Int
        /// Không rớt khung nào ngần này thì về `normal`.
        public var calm: Duration

        public init(
            window: Duration = .seconds(2), strainedDrops: Int = 2, overloadedDrops: Int = 10,
            calm: Duration = .seconds(5)
        ) {
            self.window = window
            self.strainedDrops = max(1, strainedDrops)
            self.overloadedDrops = max(self.strainedDrops, overloadedDrops)
            self.calm = calm
        }

        public static let standard = Thresholds()
    }

    public let thresholds: Thresholds
    public private(set) var pressure: OutputPressure = .normal
    private var drops: [(at: Duration, count: Int)] = []
    private var lastDrop: Duration?
    private var lastNow: Duration?

    public init(thresholds: Thresholds = .standard) {
        self.thresholds = thresholds
    }

    /// `droppedProgramFrames`: số khung LED rớt từ lần gọi trước. Số âm coi là 0; thời điểm đi lùi thì bắt đầu đếm lại.
    public mutating func observe(droppedProgramFrames: Int, now: Duration) {
        if let lastNow, now < lastNow {
            drops = []
            lastDrop = nil
        }
        lastNow = now
        let count = max(0, droppedProgramFrames)
        if count > 0 {
            drops.append((now, count))
            lastDrop = now
        }
        drops.removeAll { now - $0.at >= thresholds.window }
        let recent = drops.reduce(0) { $0 + $1.count }
        if recent >= thresholds.overloadedDrops {
            pressure = .overloaded
        } else if recent >= thresholds.strainedDrops {
            pressure = .strained
        } else if let lastDrop, now - lastDrop < thresholds.calm {
            // Còn trong thời gian chờ yên: giữ mức cũ, nhưng không còn ở mức quá tải khi cửa sổ đã thưa.
            pressure = min(pressure, .strained)
        } else {
            pressure = .normal
        }
    }
}
