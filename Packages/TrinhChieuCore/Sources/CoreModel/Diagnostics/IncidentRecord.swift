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
    /// Một vai thiết bị chập chờn (TR.9 mục 4.2): rớt từ 3 lần trong 60 giây. Một bản ghi gộp cho cả đợt, thay cho
    /// từng cặp rớt và có lại; `count` là số lần rớt, `duration` là độ dài đợt (ghi lúc đợt kết thúc). Có `device`.
    case deviceFlapping

    /// Sự cố đáng báo cho người trực lúc mở lần sau. `hitch` thì không; `deviceLost` cũng không vì lúc xảy ra thanh
    /// cảnh báo đã báo, và rút màn, rút loa sau buổi nhóm là việc bình thường. Cả hai vẫn nằm trong gói chẩn đoán.
    public var isSerious: Bool {
        self != .hitch && self != .deviceLost && self != .deviceFlapping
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
    /// Nguồn tiếng vào (phiên dịch, tiếng gửi Zoom) (TR.9).
    case audioInput
    /// Ổ thư viện, ổ ghi hình, NAS (TR.9).
    case libraryDrive
    /// Mạng của máy (remote web, trang hội chúng, phụ đề, phiên dịch, Kết nối Claude) (TR.9).
    case network
    /// Cầu nối Zoom (TR.9).
    case zoomBridge
    /// Điều khiển ngoài: bàn MIDI, OSC, Stream Deck (TR.9).
    case controlSurface
    /// Dây USB-DMX của mảng Đèn (TR.9).
    case dmxCable
    /// Máy con, máy dự phòng (TR.9).
    case node

    /// Tên tiếng Việt cho lời báo.
    public var localizedName: String {
        switch self {
        case .audioOutput: return UIText.t("thiết bị âm thanh đã chọn")
        case .display: return UIText.t("màn của một đầu ra")
        case .camera: return "camera"
        case .audioInput: return UIText.t("nguồn tiếng vào")
        case .libraryDrive: return UIText.t("ổ thư viện")
        case .network: return UIText.t("mạng")
        case .zoomBridge: return UIText.t("Cầu nối Zoom")
        case .controlSurface: return UIText.t("bàn điều khiển ngoài")
        case .dmxCable: return UIText.t("dây USB-DMX")
        case .node: return UIText.t("máy con")
        }
    }

    /// Module lo thiết bị của vai này (`docs/ban-do-ma.md` mục 3).
    public var module: LogModule {
        switch self {
        case .audioOutput, .audioInput: return .audio
        case .display: return .output
        case .camera: return .input
        case .libraryDrive: return .lib
        case .network: return .app
        case .zoomBridge: return .zoom
        case .controlSurface: return .remote
        case .dmxCable: return .light
        case .node: return .node
        }
    }

    /// Mã sự kiện khi vai rớt, có lại, chập chờn (TR.9, ``EventCatalog``).
    public var lostCode: EventCode {
        switch self {
        case .audioOutput: return .audioOutputLost
        case .display: return .outputDisplayLost
        case .camera: return .inputCameraLost
        case .audioInput: return .audioInputLost
        case .libraryDrive: return .libDriveMissing
        case .network: return .appNetworkLost
        case .zoomBridge: return .zoomBridgeLost
        case .controlSurface: return .remoteMIDILost
        case .dmxCable: return .lightCableLost
        case .node: return .nodeLost
        }
    }

    public var backCode: EventCode {
        switch self {
        case .audioOutput: return .audioOutputBack
        case .display: return .outputDisplayBack
        case .camera: return .inputCameraBack
        case .audioInput: return .audioInputBack
        case .libraryDrive: return .libDriveBack
        case .network: return .appNetworkBack
        case .zoomBridge: return .zoomBridgeRestarted
        case .controlSurface: return .remoteMIDIBack
        case .dmxCable: return .lightCableBack
        case .node: return .nodeBack
        }
    }

    public var flappingCode: EventCode {
        switch self {
        case .audioOutput: return .audioOutputFlapping
        case .display: return .outputDisplayFlapping
        case .camera: return .inputCameraFlapping
        case .audioInput: return .audioInputFlapping
        case .libraryDrive: return .libDriveFlapping
        case .network: return .appNetworkFlapping
        case .zoomBridge: return .zoomBridgeFlapping
        case .controlSurface: return .remoteMIDIFlapping
        case .dmxCable: return .lightCableFlapping
        case .node: return .nodeFlapping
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
        case .deviceLost, .deviceFlapping: return device?.module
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

    /// Loại nghiêm trọng luôn đứng trên `hitch`; cùng nhóm thì dài hơn là nặng hơn. Sự cố nghiêm trọng không có thời
    /// lượng (treo hẳn, không chạy lại được) nặng hơn mọi lần đã tự hồi phục (dò lỗi 25/12, R11).
    private static func rank(_ record: IncidentRecord) -> Double {
        let open = record.kind.isSerious ? 500_000.0 : 0
        return (record.kind.isSerious ? 1_000_000 : 0) + (record.duration.map { min($0, 499_999) } ?? open)
    }
}
