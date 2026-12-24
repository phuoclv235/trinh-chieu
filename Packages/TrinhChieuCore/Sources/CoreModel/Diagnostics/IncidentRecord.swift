import Foundation

/// Loại sự cố trong nhật ký sự cố cục bộ (TR.4, `plans/do-ben/TR.4-giam-sat-treo-va-nhat-ky-su-co.md`).
public enum IncidentKind: String, Sendable, Hashable, Codable, CaseIterable {
    /// Luồng chính nghẽn từ 100 ms tới dưới 2 giây.
    case hitch
    /// Luồng chính nghẽn từ 2 giây.
    case stall
    /// Một đầu ra không ra khung mới quá 500 ms khi đang cần vẽ.
    case renderStall
    /// Lần chạy trước không thoát sạch (crash, buộc thoát, mất điện).
    case uncleanExit
    /// MetricKit báo crash.
    case crashReport
    /// MetricKit báo treo.
    case hangReport
    /// Thiết bị đang mang một vai (loa đã chọn, màn của một đầu ra) bị rút hoặc rớt (TR.6). Bản ghi có `device`; dòng
    /// ghi lúc rớt chưa có thời lượng, dòng ghi lúc cắm lại cùng `id` có thời lượng (như `stall`).
    case deviceLost

    /// Sự cố đáng báo cho người trực lúc mở lần sau. `hitch` thì không; `deviceLost` cũng không vì lúc xảy ra thanh
    /// cảnh báo đã báo, và rút màn, rút loa sau buổi nhóm là việc bình thường. Cả hai vẫn nằm trong gói chẩn đoán.
    public var isSerious: Bool {
        self != .hitch && self != .deviceLost
    }
}

/// Vai của thiết bị trong bản ghi `deviceLost`. Không ghi tên hay mã thiết bị (riêng tư).
public enum DeviceRole: String, Sendable, Hashable, Codable, CaseIterable {
    /// Thiết bị âm thanh đã chọn trong Cài đặt (ví dụ bàn trộn qua USB).
    case audioOutput
    /// Màn đang mang một vai đầu ra (LED, màn hình nhắc...).
    case display
    /// Camera làm Nguồn vào (TV.1): rút cáp, tắt máy, bị ứng dụng khác chiếm.
    case camera

    /// Tên tiếng Việt cho lời báo.
    public var localizedName: String {
        switch self {
        case .audioOutput: return UIText.t("thiết bị âm thanh đã chọn")
        case .display: return UIText.t("màn của một đầu ra")
        case .camera: return "camera"
        }
    }

    /// Module lo thiết bị của vai này (`docs/ban-do-ma.md` mục 3).
    public var module: LogModule {
        switch self {
        case .audioOutput: return .audio
        case .display: return .output
        case .camera: return .input
        }
    }
}

/// Một dòng của nhật ký sự cố.
///
/// **Riêng tư:** bản ghi không chứa lời bài hát, câu Kinh Thánh, tên bài, tên tệp, đường dẫn, tên Hội Thánh hay lời
/// phiên dịch. `activity` chỉ nhận nhãn hằng (``ActivityMarker`` nhận `StaticString`), `recentCommands` chỉ là tên loại
/// lệnh không kèm tham số (``CommandBreadcrumbs``).
public struct IncidentRecord: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var kind: IncidentKind
    public var startedAt: Date
    /// Giây. `nil` khi chưa biết (sự cố đang diễn ra, hoặc báo cáo không có thời lượng).
    public var duration: Double?
    /// Nhãn việc đang mở lúc sự cố; `nil` là không rõ.
    public var activity: String?
    /// Tối đa 20 tên loại lệnh, mới nhất ở cuối.
    public var recentCommands: [String]
    /// `live`, `editor`, `rehearsal`.
    public var mode: String?
    /// Có đầu ra đang chiếu nội dung.
    public var isShowing: Bool
    public var appVersion: String
    public var osVersion: String
    /// Tên tệp MetricKit kèm theo, nếu có.
    public var attachment: String?
    /// Số lần đã gộp vào bản ghi này (giới hạn tần suất).
    public var count: Int
    /// Vai của thiết bị, chỉ có ở `deviceLost`.
    public var device: DeviceRole?
    /// Module nên mở trước khi tìm nguyên nhân (`docs/ban-do-ma.md` mục 3): module của nhãn việc đang mở, hoặc suy từ
    /// loại sự cố (`renderStall` là `render`, `deviceLost` theo vai thiết bị). `nil` là không rõ.
    public var module: LogModule?

    public init(
        id: UUID = UUID(), kind: IncidentKind, startedAt: Date, duration: Double? = nil, activity: String? = nil,
        recentCommands: [String] = [], mode: String? = nil, isShowing: Bool = false, appVersion: String = "",
        osVersion: String = "", attachment: String? = nil, count: Int = 1, device: DeviceRole? = nil,
        module: LogModule? = nil
    ) {
        self.id = id
        self.kind = kind
        self.startedAt = startedAt
        self.duration = duration
        self.activity = activity
        self.recentCommands = recentCommands
        self.mode = mode
        self.isShowing = isShowing
        self.appVersion = appVersion
        self.osVersion = osVersion
        self.attachment = attachment
        self.count = count
        self.device = device
        self.module = module ?? Self.inferredModule(kind: kind, device: device)
    }

    /// Module suy từ loại sự cố khi không có nhãn việc mang module.
    static func inferredModule(kind: IncidentKind, device: DeviceRole?) -> LogModule? {
        switch kind {
        case .renderStall: return .render
        case .deviceLost: return device?.module
        case .hitch, .stall, .uncleanExit, .crashReport, .hangReport: return nil
        }
    }

    /// Bản ghi đọc từ tệp có trường thiếu thì lấy mặc định, không coi là hỏng (đọc khoan dung).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try container.decode(IncidentKind.self, forKey: .kind)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        duration = try container.decodeIfPresent(Double.self, forKey: .duration)
        activity = try container.decodeIfPresent(String.self, forKey: .activity)
        recentCommands = try container.decodeIfPresent([String].self, forKey: .recentCommands) ?? []
        mode = try container.decodeIfPresent(String.self, forKey: .mode)
        isShowing = try container.decodeIfPresent(Bool.self, forKey: .isShowing) ?? false
        appVersion = try container.decodeIfPresent(String.self, forKey: .appVersion) ?? ""
        osVersion = try container.decodeIfPresent(String.self, forKey: .osVersion) ?? ""
        attachment = try container.decodeIfPresent(String.self, forKey: .attachment)
        count = max(1, try container.decodeIfPresent(Int.self, forKey: .count) ?? 1)
        // Vai lạ (bản mới hơn ghi) thì bỏ trường, không bỏ cả dòng.
        device = (try? container.decodeIfPresent(DeviceRole.self, forKey: .device)) ?? nil
        // Bản ghi cũ chưa có trường này thì suy lại; mã lạ (bản mới hơn ghi) thì bỏ trường, không bỏ cả dòng.
        let decodedModule = (try? container.decodeIfPresent(LogModule.self, forKey: .module)) ?? nil
        module = decodedModule ?? Self.inferredModule(kind: kind, device: device)
    }
}

/// Tóm tắt nhật ký cho thông báo lúc mở (TR.4 mục 3).
public struct IncidentSummary: Sendable, Hashable {
    /// Số sự cố theo loại (tính cả số lần đã gộp).
    public var counts: [IncidentKind: Int]
    /// Sự cố nặng nhất: loại nghiêm trọng trước, rồi thời lượng dài nhất.
    public var worst: IncidentRecord?
    /// Nhãn việc hay gặp nhất trong các sự cố có nhãn.
    public var commonActivity: String?

    public init(counts: [IncidentKind: Int] = [:], worst: IncidentRecord? = nil, commonActivity: String? = nil) {
        self.counts = counts
        self.worst = worst
        self.commonActivity = commonActivity
    }

    /// Có sự cố nghiêm trọng (không chỉ `hitch`).
    public var hasSerious: Bool {
        counts.contains { $0.key.isSerious && $0.value > 0 }
    }

    /// Tóm tắt một dãy bản ghi.
    public init(records: some Sequence<IncidentRecord>) {
        var counts: [IncidentKind: Int] = [:]
        var worst: IncidentRecord?
        var activities: [String: Int] = [:]
        for record in records {
            counts[record.kind, default: 0] += record.count
            if let activity = record.activity {
                activities[activity, default: 0] += record.count
            }
            if let current = worst {
                if Self.rank(record) > Self.rank(current) { worst = record }
            } else {
                worst = record
            }
        }
        let common = activities.max { lhs, rhs in
            lhs.value == rhs.value ? lhs.key > rhs.key : lhs.value < rhs.value
        }
        self.init(counts: counts, worst: worst, commonActivity: common?.key)
    }

    /// Loại nghiêm trọng luôn đứng trên `hitch`; cùng nhóm thì dài hơn là nặng hơn.
    private static func rank(_ record: IncidentRecord) -> Double {
        (record.kind.isSerious ? 1_000_000 : 0) + (record.duration ?? 0)
    }
}
