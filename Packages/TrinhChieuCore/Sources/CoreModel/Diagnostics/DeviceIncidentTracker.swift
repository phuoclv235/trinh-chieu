import Foundation

/// Theo dõi thiết bị rớt và cắm lại để ghi nhật ký sự cố (TR.6, phần ghi vào nhật ký của TR.4).
///
/// Mỗi lần rớt sinh một bản ghi `deviceLost` chưa có thời lượng; lần cắm lại sinh bản ghi cùng `id` có thời lượng (nhật
/// ký đọc dòng sau thay dòng trước). Khoá thiết bị (`uniqueID` của Core Audio, UUID màn) chỉ giữ trong bộ nhớ, không
/// bao giờ ghi ra tệp. Kiểu thuần, không đọc đồng hồ, không đụng thiết bị: bên gọi đưa giờ và ngữ cảnh vào.
public struct DeviceIncidentTracker: Sendable {
    /// Ngữ cảnh chung ghép vào mỗi bản ghi (chế độ, có đang chiếu, phiên bản...).
    public struct Context: Sendable {
        public var activity: String?
        public var recentCommands: [String]
        public var mode: String?
        public var isShowing: Bool
        public var appVersion: String
        public var osVersion: String

        public init(
            activity: String? = nil, recentCommands: [String] = [], mode: String? = nil, isShowing: Bool = false,
            appVersion: String = "", osVersion: String = ""
        ) {
            self.activity = activity
            self.recentCommands = recentCommands
            self.mode = mode
            self.isShowing = isShowing
            self.appVersion = appVersion
            self.osVersion = osVersion
        }
    }

    private struct Open: Sendable {
        var record: IncidentRecord
    }

    /// Thiết bị đang vắng, theo khoá.
    private var open: [String: Open] = [:]

    public init() {}

    /// Các khoá đang vắng của một vai.
    public func missing(_ role: DeviceRole) -> Set<String> {
        Set(open.filter { $0.value.record.device == role }.keys)
    }

    /// Thiết bị `key` vừa vắng. `nil` khi đã ghi là vắng rồi (báo lặp).
    public mutating func lost(
        _ key: String, role: DeviceRole, at date: Date, context: Context, id: UUID = UUID()
    ) -> IncidentRecord? {
        guard open[key] == nil else { return nil }
        let record = IncidentRecord(
            id: id, kind: .deviceLost, startedAt: date, activity: context.activity,
            recentCommands: context.recentCommands, mode: context.mode, isShowing: context.isShowing,
            appVersion: context.appVersion, osVersion: context.osVersion, device: role)
        open[key] = Open(record: record)
        return record
    }

    /// Thiết bị `key` có lại: bản ghi cùng `id` kèm thời lượng vắng. `nil` khi chưa từng ghi là vắng.
    public mutating func regained(_ key: String, at date: Date) -> IncidentRecord? {
        guard var record = open.removeValue(forKey: key)?.record else { return nil }
        record.duration = max(0, date.timeIntervalSince(record.startedAt))
        return record
    }

    /// Đối chiếu danh sách đang vắng của một vai (ví dụ các màn đã gán mà không cắm): khoá mới vắng thì ghi rớt, khoá
    /// không còn trong danh sách thì ghi có lại. Trả các bản ghi theo thứ tự khoá để test ổn định.
    public mutating func reconcile(
        missing keys: Set<String>, role: DeviceRole, at date: Date, context: Context
    ) -> [IncidentRecord] {
        var output: [IncidentRecord] = []
        for key in missing(role).subtracting(keys).sorted() {
            if let record = regained(key, at: date) { output.append(record) }
        }
        for key in keys.sorted() {
            if let record = lost(key, role: role, at: date, context: context) { output.append(record) }
        }
        return output
    }
}
