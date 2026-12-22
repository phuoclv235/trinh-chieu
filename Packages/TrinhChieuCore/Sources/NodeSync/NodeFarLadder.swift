import CoreModel
import Foundation

/// Mọi con số tốc độ của hồ sơ đường xa (TM.17) nằm ở đây. **Giả định, Cần xác nhận**: Phuoc chưa cho tốc độ mạng hai
/// đầu; số khung bộ nén của Mac chưa đo (PR 0). Đơn vị bit/giây, giây.
public enum NodeFarAssumptions {
    /// Bậc 0 tới 6 (`NodeFarLadder`), HEVC.
    static let rungs: [NodeFarRung] = [
        NodeFarRung(level: 0, width: 960, height: 540, fps: 15, hevcBitRate: 600_000),
        NodeFarRung(level: 1, width: 960, height: 540, fps: 30, hevcBitRate: 1_000_000),
        NodeFarRung(level: 2, width: 1280, height: 720, fps: 30, hevcBitRate: 1_500_000),
        NodeFarRung(level: 3, width: 1280, height: 720, fps: 30, hevcBitRate: 2_500_000),
        NodeFarRung(level: 4, width: 1920, height: 1080, fps: 30, hevcBitRate: 4_000_000),
        NodeFarRung(level: 5, width: 1920, height: 1080, fps: 30, hevcBitRate: 6_000_000),
        NodeFarRung(level: 6, width: 1920, height: 1080, fps: 30, hevcBitRate: 8_000_000),
    ]
    /// H.264 cần nhiều bit hơn HEVC chừng này lần cho cùng chất lượng.
    public static let h264Factor = 1.5
    /// Tiếng chương trình, luôn trừ trước khỏi trần.
    public static let audioBitRate = 256_000.0
    /// Dư cho cảnh, phụ đề, báo cáo, tính trên phần tiếng (xem ``NodeFarBudget/reserved``).
    public static let overheadShare = 0.15
    /// Trần lúc đầu: đủ nguồn chính bậc 5 và tiếng.
    public static let startLimit = 6_500_000.0
    /// Trần của "Tự động" khi có một nguồn, và khi có từ hai nguồn.
    public static let automaticLimit = 9_000_000.0
    public static let automaticTotalLimit = 12_000_000.0
    /// Trần không giảm quá mức này.
    public static let minimumLimit = 1_000_000.0
    public static let increaseStep = 500_000.0
    public static let decreaseFactor = 0.7
    /// Dấu hiệu cứng: trần mới không quá chừng này phần tốc độ thật gửi được.
    public static let hardDecreaseShare = 0.85
    /// Giả định: sau mỗi lần giảm giữ nguyên chừng này giây.
    public static let decreaseHold = 5.0
    /// Giả định: hàng chờ còn bỏ dữ liệu thì giảm tiếp, cách lần giảm trước chừng này giây.
    public static let hardDecreaseInterval = 2.0
    /// Giả định: leo lại gần mức tốt mà bị giảm sớm thì mức tốt còn chừng này phần.
    public static let goodLimitDecay = 0.85
    /// Trần còn dưới chừng này phần mức tốt gần nhất thì tăng nhanh.
    public static let fastIncreaseShare = 0.85
    /// Nguồn phụ ra "tạm dừng" chỉ khi còn chỗ bằng chừng này lần tốc độ bậc 0 của nó.
    public static let resumeMargin = 1.3
    /// Tải bộ nén: mọi bộ nén do máy con dùng không quá tương đương 3 luồng 1080p30 (điểm ảnh/giây). PR 0 đo.
    public static let maxPixelRate = 3 * 1920 * 1080 * 30
}

/// Một bậc của hồ sơ đường xa.
public struct NodeFarRung: Sendable, Hashable {
    public var level: Int
    /// Khung chứa hình; hình giữ tỉ lệ nguồn, không phóng to.
    public var width: Int
    public var height: Int
    public var fps: Int
    public var hevcBitRate: Int
}

/// Thang bậc của hồ sơ đường xa (TM.17, mục 3.2). Thuần.
public enum NodeFarLadder {
    public static let rungs = NodeFarAssumptions.rungs
    public static let topLevel = rungs.count - 1
    /// Bậc khởi đầu.
    public static let mainStart = 5
    public static let secondaryStart = 3
    /// Bậc cao nhất dưới 1080p.
    public static let highestBelowFullHD = 3

    /// Bậc ngoài thang thì lấy đầu gần nhất.
    public static func rung(_ level: Int) -> NodeFarRung {
        rungs[min(max(level, 0), topLevel)]
    }

    /// Bậc cao nhất không phải phóng to nguồn: nguồn đủ rộng hay đủ cao bằng khung của bậc. Nguồn nhỏ hơn mọi bậc thì bậc
    /// 1 với cỡ của chính nguồn.
    public static func highestLevel(width: Int, height: Int) -> Int {
        rungs.last { width >= $0.width || height >= $0.height }?.level ?? 1
    }

    /// Bậc cao nhất có hình không cao quá `maxHeight` (máy con giải nén kịp); `nil` khi không bậc nào vừa.
    public static func highestLevel(maxHeight: Int) -> Int? {
        rungs.last { $0.height <= maxHeight }?.level
    }

    /// Cỡ nén ở một bậc: vừa khung của bậc, giữ tỉ lệ, không phóng to, số chẵn. `nil` khi cỡ nguồn không hợp lệ.
    public static func size(level: Int, width: Int, height: Int) -> (width: Int, height: Int)? {
        guard (1...16384).contains(width), (1...16384).contains(height) else {
            return nil
        }
        let box = rung(level)
        let scale = min(1, Double(box.width) / Double(width), Double(box.height) / Double(height))
        // Cộng một chút trước khi làm tròn xuống: 1080 × (1920 / 1920) không thành 1079.
        let w = max(2, Int((Double(width) * scale + 1e-6).rounded(.down)) & ~1)
        let h = max(2, Int((Double(height) * scale + 1e-6).rounded(.down)) & ~1)
        return (w, h)
    }

    public static func bitRate(level: Int, codec: NodeInputCodec) -> Int {
        let base = rung(level).hevcBitRate
        return codec == .hevc ? base : Int(Double(base) * NodeFarAssumptions.h264Factor)
    }

    /// Hạ một bậc cỡ hình (vòng dựng hình của máy chủ rớt khung): 1080p thành 720p, 720p thành 540p.
    public static func smallerSize(_ level: Int) -> Int {
        let height = rung(level).height
        return rungs.last { $0.height < height }?.level ?? min(max(level, 0), topLevel)
    }
}

/// Mức "Hình gửi đi" của một máy con đường xa (TM.17, mục 2.1); trần tính cả tiếng.
public enum NodeFarRateSetting: String, Sendable, Hashable, Codable, CaseIterable {
    case automatic
    case max8
    case max6
    case max4
    case max2500
    case max1500

    /// `nil` là Tự động (``NodeFarAssumptions/automaticLimit``).
    public var bitsPerSecond: Double? {
        switch self {
        case .automatic: nil
        case .max8: 8_000_000
        case .max6: 6_000_000
        case .max4: 4_000_000
        case .max2500: 2_500_000
        case .max1500: 1_500_000
        }
    }
}

/// Khung khoá xin thêm của bộ nén `far` (TM.17, mục 3.2): hàng chờ vừa bỏ dữ liệu hay có kết nối mới thì ép ngay ở khung
/// kế, nhưng không quá một lần mỗi ``minInterval`` giây cho một nguồn (khung khoá to, ép dày thì đường càng nghẽn).
public struct NodeFarKeyFrames: Sendable {
    public static let minInterval: TimeInterval = 0.5

    private var requested: Set<InputSourceID> = []
    private var lastForced: [InputSourceID: TimeInterval] = [:]

    public init() {}

    public mutating func request(_ id: InputSourceID) {
        requested.insert(id)
    }

    /// Khung sắp nén của nguồn có phải ép thành khung khoá không.
    public mutating func take(_ id: InputSourceID, now: TimeInterval) -> Bool {
        guard requested.contains(id), lastForced[id].map({ now - $0 >= Self.minInterval || now < $0 }) ?? true else {
            return false
        }
        requested.remove(id)
        lastForced[id] = now
        return true
    }

    public mutating func forget(_ id: InputSourceID) {
        requested.remove(id)
        lastForced[id] = nil
    }
}
