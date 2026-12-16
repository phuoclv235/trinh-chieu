import AppKit
import CoreModel
import os

/// Hỏi "đang dưới tải họp" (TR.7, biện pháp B6) đúng lúc cần, không chạy đồng hồ nền (giữ CPU lúc đứng yên thấp,
/// T1.16). Các hàng đợi nền (ảnh thu nhỏ media, ảnh thu nhỏ trang, chỉ mục dò câu) hỏi trước mỗi việc; khi cờ bật thì
/// nghỉ ``MeetingLoad/backgroundPause`` giữa hai việc để nhường máy cho vòng dựng hình, Cầu nối Zoom và WindowServer.
///
/// `AppEnvironment` gắn ba nguồn lúc khởi động; trước đó (và trong test) mọi nguồn trả `false`.
@MainActor final class MeetingLoadProbe {
    static let shared = MeetingLoadProbe()

    /// Hệ thống đang trong phòng Zoom qua Cầu nối.
    var inAppMeeting: () -> Bool = { false }
    /// Cửa sổ phát đang bật.
    var broadcastWindowOpen: () -> Bool = { false }
    /// Camera ảo đang có ứng dụng dùng.
    var virtualCameraInUse: () -> Bool = { false }

    private var lastActive = false

    func current() -> MeetingLoad {
        let load = MeetingLoad(
            runningBundleIDs: NSWorkspace.shared.runningApplications.map(\.bundleIdentifier),
            broadcastWindowOpen: broadcastWindowOpen(),
            virtualCameraInUse: virtualCameraInUse(),
            inAppMeeting: inAppMeeting())
        if load.isActive != lastActive {
            lastActive = load.isActive
            let apps = load.meetingApps.sorted().joined(separator: ",")
            logger.notice(
                "Dưới tải họp: \(load.isActive, privacy: .public) (phòng trong app \(load.inAppMeeting, privacy: .public), phần mềm họp [\(apps, privacy: .public)])"
            )
        }
        return load
    }

    /// Gọi giữa hai việc nền: đang dưới tải họp thì nghỉ một chút, không thì trả ngay.
    func pauseIfUnderLoad() async {
        guard current().isActive else { return }
        try? await Task.sleep(for: MeetingLoad.backgroundPause)
    }
}

private let logger = Logger(.diag, "MeetingLoad")
