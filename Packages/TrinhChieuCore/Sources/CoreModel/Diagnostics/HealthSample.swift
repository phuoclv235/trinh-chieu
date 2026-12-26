import Foundation

/// Trạng thái nhiệt của máy, theo `ProcessInfo.ThermalState` của macOS.
public enum ThermalLevel: String, Sendable, Hashable, Codable, CaseIterable, Comparable {
    case nominal
    case fair
    case serious
    case critical

    private var rank: Int {
        switch self {
        case .nominal: return 0
        case .fair: return 1
        case .serious: return 2
        case .critical: return 3
        }
    }

    public static func < (lhs: ThermalLevel, rhs: ThermalLevel) -> Bool { lhs.rank < rhs.rank }

    public var vietnameseName: String {
        switch self {
        case .nominal: return UIText.t("bình thường")
        case .fair: return UIText.t("hơi ấm")
        case .serious: return UIText.t("nóng, đang hạ tốc độ")
        case .critical: return UIText.t("rất nóng")
        }
    }
}

/// Một số đo của bộ đo sức khoẻ (TR.9 mục 3.4), mỗi 10 giây, một dòng của `suc-khoe.jsonl`.
///
/// Chỉ có số, không có tên thiết bị hay đường dẫn: khung rớt ghi theo vai đầu ra (`led`, `stage`...), không theo tên
/// màn.
public struct HealthSample: Sendable, Hashable, Codable {
    public var at: Date
    /// Bộ nhớ của tiến trình (`phys_footprint`), MB.
    public var footprintMB: Double
    /// CPU của tiến trình trong 10 giây vừa qua, phần trăm một nhân (có thể quá 100).
    public var cpuPercent: Double?
    public var thermal: ThermalLevel?
    /// GB còn trống của ổ chứa thư viện.
    public var diskFreeGB: Double?
    /// Khung rớt trong 10 giây vừa qua, theo vai đầu ra.
    public var droppedFrames: [String: Int]?

    public init(
        at: Date, footprintMB: Double, cpuPercent: Double? = nil, thermal: ThermalLevel? = nil,
        diskFreeGB: Double? = nil, droppedFrames: [String: Int]? = nil
    ) {
        self.at = at
        self.footprintMB = footprintMB.isFinite ? max(0, footprintMB) : 0
        self.cpuPercent = cpuPercent.flatMap { $0.isFinite ? max(0, $0) : nil }
        self.thermal = thermal
        self.diskFreeGB = diskFreeGB.flatMap { $0.isFinite ? max(0, $0) : nil }
        self.droppedFrames = droppedFrames.flatMap { $0.isEmpty ? nil : $0 }
    }

    private enum CodingKeys: String, CodingKey {
        case at
        case footprintMB = "mem"
        case cpuPercent = "cpu"
        case thermal
        case diskFreeGB = "disk"
        case droppedFrames = "drop"
    }

    /// Đọc khoan dung: chỉ thiếu giờ hay bộ nhớ mới bỏ dòng.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            at: try container.decode(Date.self, forKey: .at),
            footprintMB: try container.decode(Double.self, forKey: .footprintMB),
            cpuPercent: (try? container.decodeIfPresent(Double.self, forKey: .cpuPercent)) ?? nil,
            thermal: (try? container.decodeIfPresent(ThermalLevel.self, forKey: .thermal)) ?? nil,
            diskFreeGB: (try? container.decodeIfPresent(Double.self, forKey: .diskFreeGB)) ?? nil,
            droppedFrames: (try? container.decodeIfPresent([String: Int].self, forKey: .droppedFrames)) ?? nil)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(at, forKey: .at)
        try container.encode((footprintMB * 10).rounded() / 10, forKey: .footprintMB)
        try container.encodeIfPresent(cpuPercent.map { ($0 * 10).rounded() / 10 }, forKey: .cpuPercent)
        try container.encodeIfPresent(thermal, forKey: .thermal)
        try container.encodeIfPresent(diskFreeGB.map { ($0 * 10).rounded() / 10 }, forKey: .diskFreeGB)
        try container.encodeIfPresent(droppedFrames, forKey: .droppedFrames)
    }
}

/// Đọc ghi `suc-khoe` theo dòng JSON, khoan dung như ``EventJournalCodec``.
public enum HealthSampleCodec {
    /// Thư mục con trong thư mục chẩn đoán; mỗi ngày một tệp, giữ ``keepDays`` ngày.
    public static let directoryName = "suc-khoe"
    public static let keepDays = 7

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    public static func line(_ sample: HealthSample) -> Data? {
        guard var data = try? encoder.encode(sample) else { return nil }
        data.append(0x0A)
        return data
    }

    /// Các mẫu đọc được và số dòng hỏng bị bỏ.
    public static func decode(_ data: Data) -> (samples: [HealthSample], skipped: Int) {
        var samples: [HealthSample] = []
        var skipped = 0
        for line in data.split(separator: 0x0A, omittingEmptySubsequences: true) {
            if let sample = try? decoder.decode(HealthSample.self, from: Data(line)) {
                samples.append(sample)
            } else {
                skipped += 1
            }
        }
        return (samples, skipped)
    }
}

/// Luật của bộ đo sức khoẻ (TR.9 mục 3.4), thuần: nhận từng mẫu, trả sự kiện cần ghi. Mỗi đợt chỉ báo một lần.
///
/// - Bộ nhớ: ``MemoryTrendDetector`` (tăng đều, gần hết bộ nhớ máy).
/// - Ổ: dưới ``diskLowGB`` thì báo `diag-022`; chỉ báo lại sau khi trống lại quá ``diskClearGB``.
/// - Nhiệt: từ `serious` thì báo `diag-023`; báo lại sau khi về `nominal` hay `fair`.
public struct HealthWatch: Sendable {
    public static let diskLowGB = 5.0
    public static let diskClearGB = 8.0

    public private(set) var memory: MemoryTrendDetector
    private var diskWarned = false
    private var thermalWarned = false

    public init(physicalMemory: UInt64, limits: MemoryTrendDetector.Limits = .standard) {
        memory = MemoryTrendDetector(physicalMemory: physicalMemory, limits: limits)
    }

    public mutating func observe(_ sample: HealthSample) -> [DiagnosticEvent] {
        let bytes = UInt64(max(0, min(sample.footprintMB, 1e12)) * 1_048_576)
        var events = memory.observe(footprint: bytes, at: sample.at).map { $0.event(at: sample.at) }
        if let free = sample.diskFreeGB {
            if free < Self.diskLowGB, !diskWarned {
                diskWarned = true
                events.append(DiagnosticEvent(at: sample.at, code: .diagDiskLow, value: (free * 10).rounded() / 10))
            } else if free > Self.diskClearGB {
                diskWarned = false
            }
        }
        if let thermal = sample.thermal {
            if thermal >= .serious, !thermalWarned {
                thermalWarned = true
                events.append(
                    DiagnosticEvent(
                        at: sample.at, code: .diagThermal, severity: thermal == .critical ? .error : nil))
            } else if thermal < .serious {
                thermalWarned = false
            }
        }
        return events
    }
}
