import CoreModel
import Foundation

/// Một vạch nhịp tim ở cửa sổ máy dự phòng.
public enum StandbyBeatMark: String, Sendable, Hashable {
    case received
    /// Nhịp không tới (vạch rỗng viền đỏ).
    case missed
    /// Nhịp vẫn tới nhưng máy chính báo đang đứng (vạch vàng).
    case stalled
}

/// Dãy vạch nhịp tim: mỗi nhịp tới thêm một vạch, quá ``missAfter`` giây không có nhịp thì mỗi giây thêm một vạch rỗng.
/// Đồng hồ đơn điệu truyền vào; nhịp tới lệch vài trăm mili giây không sinh vạch rỗng nhầm.
public struct StandbyBeatStrip: Sendable, Hashable {
    public static let count = 30
    static let missAfter: TimeInterval = 1.7

    /// Cũ trước, mới nhất ở cuối.
    public private(set) var marks: [StandbyBeatMark] = []
    /// Giờ máy này lúc nhận nhịp cuối.
    public private(set) var lastBeatAt: Date?
    private var markedAt: TimeInterval?

    public init() {}

    public mutating func beat(stalled: Bool, uptime: TimeInterval, at date: Date) {
        push(stalled ? .stalled : .received)
        lastBeatAt = date
        markedAt = uptime
    }

    public mutating func tick(uptime: TimeInterval) {
        guard let last = markedAt else {
            markedAt = uptime
            return
        }
        guard uptime.isFinite, uptime >= last else {
            // Đồng hồ lùi: tính lại từ đây.
            markedAt = uptime
            return
        }
        // Máy ngủ dậy có thể cách hàng giờ: không thêm quá một dãy.
        let missing = min(Int((uptime - last - Self.missAfter + 1).rounded(.down)), Self.count)
        guard missing > 0 else {
            return
        }
        for _ in 0..<missing {
            push(.missed)
        }
        markedAt = missing == Self.count ? uptime - 1 : last + Double(missing)
    }

    /// Số vạch rỗng liền nhau ở cuối, cho VoiceOver.
    public var missed: Int {
        marks.reversed().prefix { $0 == .missed }.count
    }

    private mutating func push(_ mark: StandbyBeatMark) {
        marks.append(mark)
        if marks.count > Self.count {
            marks.removeFirst(marks.count - Self.count)
        }
    }
}

/// Thư mục chứa thư viện bản sao.
public enum StandbyFolder {
    /// Tên thư mục mặc định trong Application Support.
    /// Không dịch (P3): đổi ngôn ngữ giao diện thì thư mục đổi tên và phải đồng bộ lại từ đầu.
    public static let defaultName = "Thư viện dự phòng"
    /// Thư mục con tạo ra khi người trực chọn một thư mục đang chứa thứ khác.
    public static let subfolderName = "TrinhChieu-DuPhong"

    /// Bản sao chuyển mọi tệp không có ở máy chính vào thùng rác, nên không bao giờ dùng thẳng một thư mục đang chứa thứ
    /// khác (Tài liệu, màn hình nền, gốc ổ): dùng thư mục con. Thư mục trống hay đã là thư viện thì dùng chính nó.
    public static func root(chosen: URL, isEmpty: Bool, isLibrary: Bool) -> URL {
        isEmpty || isLibrary ? chosen : chosen.appendingPathComponent(subfolderName, isDirectory: true)
    }
}

/// Dấu nhận quyền ghi ra đĩa ở bước ``TakeoverStep/saveState``: ``TakeoverMarker`` và những gì lần mở sau cần. Không chứa
/// mã thiết bị.
public struct StandbyTakeoverRecord: Sendable, Hashable, Codable {
    /// Mở lại quá chừng này lần mà chưa xong thì bỏ dấu, mở như thường.
    public static let maxAttempts = 2

    public var marker: TakeoverMarker
    public var at: Date
    public var masterID: UUID
    public var masterName: String?
    /// Thư mục thư viện bản sao.
    public var library: String
    /// Số tệp thư viện chưa kịp chép.
    public var missingFiles: Int
    /// Số lần đã mở lại với dấu này.
    public var attempts: Int

    public init(
        marker: TakeoverMarker, at: Date, masterID: UUID, masterName: String?, library: String, missingFiles: Int = 0,
        attempts: Int = 0
    ) {
        self.marker = marker
        self.at = at
        self.masterID = masterID
        self.masterName = masterName
        self.library = library
        self.missingFiles = max(missingFiles, 0)
        self.attempts = max(attempts, 0)
    }

    private enum CodingKeys: String, CodingKey {
        case marker
        case at
        case masterID
        case masterName
        case library
        case missingFiles
        case attempts
    }

    /// Nhiệm kỳ, mã máy chính và thư mục bắt buộc; phần còn lại đọc khoan dung.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let library = try container.decode(String.self, forKey: .library)
        guard library.hasPrefix("/") else {
            throw DecodingError.dataCorruptedError(forKey: .library, in: container, debugDescription: "đường dẫn lạ")
        }
        self.init(
            marker: try container.decode(TakeoverMarker.self, forKey: .marker),
            at: ((try? container.decodeIfPresent(Date.self, forKey: .at)) ?? nil) ?? Date(timeIntervalSince1970: 0),
            masterID: try container.decode(UUID.self, forKey: .masterID),
            masterName: (try? container.decodeIfPresent(String.self, forKey: .masterName)) ?? nil, library: library,
            missingFiles: ((try? container.decodeIfPresent(Int.self, forKey: .missingFiles)) ?? nil) ?? 0,
            attempts: ((try? container.decodeIfPresent(Int.self, forKey: .attempts)) ?? nil) ?? 0)
    }

    public func encoded() -> Data? {
        try? NodeCoding.makeEncoder().encode(self)
    }

    /// `nil` khi không có hay hỏng: ứng dụng mở như sau một lần sập, thư viện bản sao và nhiệm kỳ đã được lưu riêng.
    public static func load(_ data: Data?) -> StandbyTakeoverRecord? {
        data.flatMap { try? NodeCoding.makeDecoder().decode(StandbyTakeoverRecord.self, from: $0) }
    }
}

/// Nhiệm kỳ cao nhất từng thấy của một máy chủ (`NodeClient.highestTerm`), lưu cạnh mã thiết bị. Khác
/// ``StandbyTermRecord``: số kia là nhiệm kỳ máy này tự cầm.
public struct StandbySeenTerm: Sendable, Hashable, Codable {
    public var masterID: UUID
    public var term: Int

    public init(masterID: UUID, term: Int) {
        self.masterID = masterID
        self.term = StandbyTerm.isValid(term) ? term : 0
    }

    /// Số đưa vào `NodeClientEvent.start`: chỉ tính của đúng máy chủ đã ghép; tệp hỏng coi như chưa biết.
    public static func term(from data: Data?, marker: StandbyReturnMarker?, masterID: UUID?) -> Int {
        guard let masterID else {
            return 0
        }
        let saved = data.flatMap { try? NodeCoding.makeDecoder().decode(StandbySeenTerm.self, from: $0) }
        let seen = saved.flatMap { $0.masterID == masterID && StandbyTerm.isValid($0.term) ? $0.term : nil } ?? 0
        let returned = marker.flatMap { $0.masterID == masterID && StandbyTerm.isValid($0.term) ? $0.term : nil } ?? 0
        return max(seen, returned)
    }

    public func encoded() -> Data? {
        try? NodeCoding.makeEncoder().encode(self)
    }
}

extension StandbyRegistry {
    /// Mục của chính máy chính cũ trong danh sách nhận được: ``bundle(_:standby:master:masterName:masterToken:assignment:now:)``
    /// đặt nó ở cuối. So cả tên để một danh sách không có mục đó (mã sai dạng) không bị nhận nhầm.
    public static func master(in archive: NodeRegistryArchive, masterName: String?) -> NodeID? {
        guard let last = archive.nodes.last, let masterName, last.node.name == NodeRegistry.cleanName(masterName) else {
            return nil
        }
        return last.id
    }
}
