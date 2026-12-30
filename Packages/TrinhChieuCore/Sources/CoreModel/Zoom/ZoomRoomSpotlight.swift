import Foundation

/// Tiêu điểm phòng Zoom (TZ.20): người được đặt lên khung lớn cho mọi người trong phòng Zoom ("Spotlight for
/// everyone"), tách khỏi Tiêu điểm của Sân khấu trên LED. Thuần, tất định: chọn thao tác từ một lần bấm, kiểm điều kiện
/// của Zoom trước khi gửi, đọc kết quả Cầu nối báo về.
///
/// Điều kiện của Zoom (Meeting SDK `ZoomSDKSpotlightResult`): Cầu nối là chủ phòng hoặc đồng chủ trì, phòng có ít nhất
/// 3 người bật camera, người được chọn đang bật camera, tối đa 9 người cùng lúc.
public enum ZoomRoomSpotlight {
    /// Zoom cho tối đa 9 người được tiêu điểm cùng lúc.
    public static let maxPeople = 9
    /// Zoom chỉ cho đặt tiêu điểm khi phòng có ít nhất 3 người bật camera.
    public static let minCameras = 3
    /// Chờ Cầu nối báo kết quả quá hạn này thì thôi chờ, báo nhẹ.
    public static let replyTimeout: Duration = .seconds(3)

    /// Vai của Cầu nối trong phòng (tin `role` của Cầu nối). Cầu nối cũ không báo: `nil` ở phía Hệ thống.
    public enum Role: String, Sendable, Equatable, CaseIterable {
        case host, cohost, attendee

        /// Zoom chỉ cho chủ phòng và đồng chủ trì đặt tiêu điểm cả phòng.
        public var canSpotlight: Bool { self != .attendee }
    }

    /// Thao tác gửi Cầu nối (`cmd: roomSpotlight`, khoá `op`).
    public enum Operation: Sendable, Equatable {
        /// Bỏ hết tiêu điểm cũ, chỉ đặt người này.
        case replace(UInt32)
        /// Thêm người này, giữ những người đang có.
        case add(UInt32)
        /// Bỏ riêng người này.
        case remove(UInt32)
        /// Bỏ hết.
        case clear

        /// Giá trị khoá `op` trên đường truyền.
        public var wireName: String {
            switch self {
            case .replace: return "set"
            case .add: return "add"
            case .remove: return "remove"
            case .clear: return "clear"
            }
        }

        public var personID: UInt32? {
            switch self {
            case .replace(let id), .add(let id), .remove(let id): return id
            case .clear: return nil
            }
        }
    }

    /// Lý do không gửi được (kiểm trước) hoặc Zoom từ chối (Cầu nối báo về).
    public enum Failure: String, Sendable, Equatable, CaseIterable {
        /// Cầu nối cũ không biết lệnh này (không báo vai).
        case bridgeOutdated
        /// Cầu nối chưa trong phòng.
        case notInMeeting
        /// Cầu nối không phải chủ phòng hay đồng chủ trì (`Fail_NoPrivilegeToSpotlight`).
        case noPrivilege
        /// Phòng chưa đủ 3 người bật camera (`Fail_NotEnoughUsers`).
        case notEnoughCameras
        /// Đã đủ 9 người (`Fail_ToMuchSpotlightedUsers`).
        case full
        /// Người này đang tắt camera (`Fail_UserWithoutVideo`).
        case cameraOff
        /// Zoom không cho đặt người này (`Fail_UserCannotBeSpotlighted`): người đã rời, màn chia sẻ…
        case notAllowed
        /// Bỏ người không được tiêu điểm (`Fail_UserNotSpotlighted`): danh sách đã đổi, coi như xong.
        case notSpotlighted
        /// Cầu nối không trả lời kịp.
        case timeout
        /// Lỗi khác của SDK.
        case sdk

        /// Đọc khoá `failure` của tin `roomSpotlight`; lạ thì `.sdk`.
        public init(wire: String?) {
            self = wire.flatMap(Failure.init(rawValue:)) ?? .sdk
        }

        /// Lỗi chỉ cho biết danh sách đã khác lúc bấm, không cần báo người trực.
        public var isBenign: Bool { self == .notSpotlighted }
    }

    /// Bấm nút hồng của một người: đang được tiêu điểm thì bỏ; giữ ⌥ thì thêm; còn lại thay hết bằng người này.
    public static func operation(tapping id: UInt32, current: [UInt32], additive: Bool) -> Operation {
        if current.contains(id) { return .remove(id) }
        return additive ? .add(id) : .replace(id)
    }

    /// Kiểm điều kiện của Zoom trước khi gửi, để nút mờ ngay và lời báo nói đúng lý do. `nil`: gửi được.
    ///
    /// - `role`: vai Cầu nối báo; `nil` là Cầu nối cũ.
    /// - `roster`: người dự (tính cả Cầu nối, vì Zoom đếm mọi người bật camera).
    public static func blocker(
        for operation: Operation, role: Role?, inMeeting: Bool, roster: ZoomRoster, current: [UInt32]
    ) -> Failure? {
        guard inMeeting else { return .notInMeeting }
        guard let role else { return .bridgeOutdated }
        guard role.canSpotlight else { return .noPrivilege }
        switch operation {
        case .remove, .clear:
            return nil
        case .replace(let id), .add(let id):
            guard let person = roster.participants.first(where: { $0.id == id }) else { return .notAllowed }
            guard person.hasVideo else { return .cameraOff }
            if cameraCount(roster) < minCameras { return .notEnoughCameras }
            if case .add = operation, current.count >= maxPeople { return .full }
            return nil
        }
    }

    /// Lý do chung làm mờ mọi nút hồng (không theo từng người). `nil`: bấm được.
    public static func globalBlocker(role: Role?, inMeeting: Bool) -> Failure? {
        guard inMeeting else { return .notInMeeting }
        guard let role else { return .bridgeOutdated }
        return role.canSpotlight ? nil : .noPrivilege
    }

    /// Số người bật camera trong phòng.
    public static func cameraCount(_ roster: ZoomRoster) -> Int {
        roster.participants.filter(\.hasVideo).count
    }

    /// Danh sách sau khi thao tác thành công (để dải trên đầu cột đổi ngay khi Cầu nối báo xong, trước tin `spotlight`).
    public static func applying(_ operation: Operation, to current: [UInt32]) -> [UInt32] {
        switch operation {
        case .replace(let id): return [id]
        case .add(let id): return current.contains(id) ? current : Array((current + [id]).prefix(maxPeople))
        case .remove(let id): return current.filter { $0 != id }
        case .clear: return []
        }
    }
}
