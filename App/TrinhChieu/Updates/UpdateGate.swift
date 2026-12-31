import Foundation

/// Khi nào Hệ thống được kiểm, tải và cài bản mới (TU.1). Hàm thuần, không đụng Sparkle, để test được.
///
/// Quy tắc: **không bao giờ cập nhật lúc đang trình chiếu.** Đang trình chiếu là đầu ra chính có nội dung, phiên dịch
/// đang bật, hoặc có phần mềm (như Zoom) đang mở camera ảo.
enum UpdateGate {
    /// Những gì đang chạy lúc hỏi.
    struct Activity: Equatable, Sendable {
        var showingOnProgram = false
        var interpreting = false
        var virtualCameraInUse = false
        /// Đang ghi hình (TG.1): khởi động lại sẽ cắt ngang tệp ghi (dò lỗi 25/12, R1).
        var recording = false

        static let idle = Activity()
    }

    enum Verdict: Equatable, Sendable {
        case allowed
        /// Bị chặn; `reasons` là các lý do, câu tiếng Việt cho người dùng.
        case blocked(reasons: [String])

        var isAllowed: Bool { self == .allowed }
    }

    static func verdict(_ activity: Activity) -> Verdict {
        var reasons: [String] = []
        if activity.showingOnProgram { reasons.append(String(localized: "Đầu ra chính đang có nội dung.")) }
        if activity.interpreting { reasons.append(String(localized: "Phiên dịch đang bật.")) }
        if activity.virtualCameraInUse { reasons.append(String(localized: "Camera ảo đang được phần mềm họp dùng.")) }
        if activity.recording { reasons.append(String(localized: "Đang ghi hình.")) }
        return reasons.isEmpty ? .allowed : .blocked(reasons: reasons)
    }

    /// Thời gian phải yên liên tục (không trình chiếu, không phiên dịch, camera ảo không dùng) trước khi khởi động lại
    /// để cài bản mới đã hoãn. LED trống giữa hai bài hay lúc chuyển tiết mục không đủ (dò lỗi 25/12, R1: bản đã bấm
    /// cài tự cài và mở lại app ngay lúc LED vừa trống giữa buổi nhóm).
    static let relaunchQuietPeriod: Duration = .seconds(600)

    /// Chờ bao lâu sau khi cửa sổ chính hiện thì kiểm bản mới (mỗi lần mở app, Phuoc 28/12).
    static let launchCheckDelay: Duration = .seconds(5)

    /// Lượt kiểm khi mở app được chạy chưa. Lần nhìn đầu (`firstLook`, ngay sau `launchCheckDelay`) mà đang yên thì
    /// kiểm ngay. Lúc mở app đang trình chiếu (Zoom đã mở camera ảo, LED có nội dung…) thì không bỏ lượt như trước
    /// (Phuoc 30/12: mở app không thấy báo), mà chờ yên liên tục `relaunchQuietPeriod` rồi kiểm, để hộp hỏi không bật
    /// lên lúc LED vừa trống giữa hai bài.
    static func mayRunLaunchCheck(
        firstLook: Bool, quietSince: ContinuousClock.Instant?, now: ContinuousClock.Instant
    ) -> Bool {
        guard let quietSince else { return false }
        return firstLook || mayRelaunch(quietSince: quietSince, now: now)
    }

    /// Hệ thống tự đưa hộp "Có bản mới" lên ngay thay vì để Sparkle hoãn. Sparkle chỉ coi là "vừa mở app" trong 3 giây
    /// sau khi bộ cập nhật khởi động; lượt kiểm khi mở app chạy sau 5 giây cộng thời gian tải appcast, nên với app
    /// thường đang ở trước Sparkle hoãn hộp tới lần bạn rời app rồi quay lại: mở app không thấy báo (Phuoc 30/12).
    /// Chỉ áp cho lượt kiểm khi mở app và khi app đang ở trước; lượt 6 giờ giữ cách hoãn của Sparkle, app ở sau thì
    /// Sparkle hiện hộp lúc bạn quay lại app.
    static func showsLaunchUpdateItself(immediateFocus: Bool, fromLaunchCheck: Bool, appActive: Bool) -> Bool {
        !immediateFocus && fromLaunchCheck && appActive
    }

    /// Đã yên đủ lâu để khởi động lại cài bản mới chưa. `quietSince` là lúc bắt đầu chuỗi yên hiện tại, `nil` khi
    /// đang bận.
    static func mayRelaunch(quietSince: ContinuousClock.Instant?, now: ContinuousClock.Instant) -> Bool {
        guard let quietSince else { return false }
        return now - quietSince >= relaunchQuietPeriod
    }

    /// Kênh cập nhật ghi trong Info.plist (`TCUpdateChannel`). Chỉ bản dựng của CI (`release`) mới tự cập nhật; bản
    /// dựng tại máy (`local`) cập nhật bằng `scripts/cai-app.sh`, để không lẫn hai đường cài.
    enum Availability: Equatable, Sendable {
        case enabled
        case disabled(reason: String)
    }

    static func availability(channel: String?, publicKey: String?, feedURL: String?) -> Availability {
        guard channel == "release" else {
            return .disabled(reason: String(localized: "Bản dựng tại máy: cập nhật bằng scripts/cai-app.sh."))
        }
        guard let publicKey, !publicKey.trimmingCharacters(in: .whitespaces).isEmpty else {
            return .disabled(reason: String(localized: "Bản này chưa có khoá ký cập nhật."))
        }
        guard let feedURL, URL(string: feedURL)?.scheme == "https" else {
            return .disabled(reason: String(localized: "Bản này chưa có địa chỉ nhận bản mới."))
        }
        return .enabled
    }
}
