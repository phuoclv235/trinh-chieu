import Foundation

/// Cờ "đang dưới tải họp" (TR.7, biện pháp B6): Hệ thống đang ở trong phòng Zoom qua Cầu nối, **hoặc** phần mềm họp
/// đang chạy và hình của Hệ thống đang được đưa sang nó (Cửa sổ phát đang mở hoặc camera ảo đang có ứng dụng dùng). Khi cờ bật, việc nền của Hệ thống (ảnh thu nhỏ, lập
/// chỉ mục, dịch sẵn) tự hạ ưu tiên để nhường máy cho vòng dựng hình, WindowServer và phần mềm họp.
///
/// Thuần: bên gọi (ứng dụng Mac) đưa vào danh sách mã gói đang chạy (`NSWorkspace.runningApplications`) và trạng thái
/// đầu ra; ở đây chỉ quyết định.
public struct MeetingLoad: Sendable, Hashable {
    /// Mã gói của các phần mềm họp đã biết. Họp trong trình duyệt (Google Meet) không nhận ra được theo cách này.
    public static let meetingBundleIDs: Set<String> = [
        "us.zoom.xos",
        "com.microsoft.teams2",
        "com.microsoft.teams",
        "com.cisco.webexmeetingsapp",
        "Cisco-Systems.Spark",
        "com.skype.skype",
    ]

    /// Phần mềm họp nào đang chạy (để ghi vào nhật ký đo), rỗng khi không có.
    public var meetingApps: Set<String>
    /// Cửa sổ phát đang mở.
    public var broadcastWindowOpen: Bool
    /// Camera ảo (TZ.2) đang có ứng dụng dùng.
    public var virtualCameraInUse: Bool
    /// Hệ thống đang ở trong phòng Zoom qua Cầu nối (SDK chạy trong tiến trình riêng, nhận và gửi hình): app Zoom
    /// không cần chạy nên `meetingApps` có thể rỗng.
    public var inAppMeeting: Bool

    /// Nghỉ giữa hai việc nền (ảnh thu nhỏ, chỉ mục) khi cờ bật, để hàng đợi nền không chiếm liền một nhân máy.
    public static let backgroundPause: Duration = .milliseconds(40)

    public init(
        meetingApps: Set<String> = [], broadcastWindowOpen: Bool = false, virtualCameraInUse: Bool = false,
        inAppMeeting: Bool = false
    ) {
        self.meetingApps = meetingApps
        self.broadcastWindowOpen = broadcastWindowOpen
        self.virtualCameraInUse = virtualCameraInUse
        self.inAppMeeting = inAppMeeting
    }

    /// Dựng từ danh sách mã gói đang chạy; mã `nil` (tiến trình không có gói) bỏ qua.
    public init(
        runningBundleIDs: some Sequence<String?>, broadcastWindowOpen: Bool, virtualCameraInUse: Bool,
        inAppMeeting: Bool = false
    ) {
        var found: Set<String> = []
        for case let id? in runningBundleIDs where Self.meetingBundleIDs.contains(id) {
            found.insert(id)
        }
        self.init(
            meetingApps: found, broadcastWindowOpen: broadcastWindowOpen, virtualCameraInUse: virtualCameraInUse,
            inAppMeeting: inAppMeeting)
    }

    /// Có cuộc họp nào đó trên máy (phần mềm họp đang chạy hoặc Hệ thống đang trong phòng), dù hình có đi sang hay
    /// không. Việc nền tốn nhiều (dựng chỉ mục) dùng cờ rộng này.
    public var hasMeeting: Bool {
        inAppMeeting || !meetingApps.isEmpty
    }

    /// Đang dưới tải họp: Hệ thống trong phòng Zoom, hoặc có phần mềm họp và hình của Hệ thống đang đi sang nó.
    public var isActive: Bool {
        inAppMeeting || (!meetingApps.isEmpty && (broadcastWindowOpen || virtualCameraInUse))
    }
}
