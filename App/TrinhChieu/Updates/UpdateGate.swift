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
        if activity.showingOnProgram { reasons.append("Đầu ra chính đang có nội dung.") }
        if activity.interpreting { reasons.append("Phiên dịch đang bật.") }
        if activity.virtualCameraInUse { reasons.append("Camera ảo đang được phần mềm họp dùng.") }
        return reasons.isEmpty ? .allowed : .blocked(reasons: reasons)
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
