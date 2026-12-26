import Foundation
import Security

/// Kiểm `ZoomBridgeHost.app` (thành phần tải riêng mang ZoomSDK) trước khi chuyển tiến trình sang nó.
///
/// Quy tắc: bundle phải ký hợp lệ, cùng Team ID với chính dịch vụ này. Dịch vụ không có Team ID (bản dựng cục bộ ký
/// ad hoc) thì chỉ đòi chữ ký hợp lệ, vì khi đó không bật hardened runtime và mọi bản dựng đều là của máy này.
/// Dùng chung cho dịch vụ XPC (trước khi chuyển tiến trình) và bộ cài trong ứng dụng (TZ.16, trước khi đặt gói mới).
enum KitLoader {
    enum Failure: Error, Equatable {
        /// Chưa tải thành phần Cầu nối.
        case missing
        /// Có nhưng chữ ký sai hoặc khác Team ID.
        case invalid(String)
        /// Gói ghi phiên bản khác ``ZoomBridgeKitVersion/expected`` (giao thức với Hệ thống có thể đã đổi).
        case outdated(found: String)
    }

    /// Thành phần có, đúng phiên bản và chữ ký đạt (kiểm 600 MB mất vài giây). Gói dựng trước TZ.16 không ghi phiên
    /// bản thì vẫn cho chạy (bộ cài nhắc cập nhật), để bản Hệ thống mới không làm hỏng máy đang có gói cũ chạy tốt.
    static func verify(_ url: URL) -> Failure? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .missing
        }
        if let found = ZoomBridgeKitVersion.installedVersion(of: url), found != ZoomBridgeKitVersion.expected {
            return .outdated(found: found)
        }
        if let problem = signatureProblem(at: url) {
            return .invalid(problem)
        }
        return nil
    }

    /// `nil` khi chữ ký đạt.
    static func signatureProblem(at url: URL) -> String? {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess, let code = staticCode else {
            return "không đọc được chữ ký"
        }
        var requirement: SecRequirement?
        if let text = teamRequirement() {
            guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess else {
                return "không dựng được yêu cầu chữ ký"
            }
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        let status = SecStaticCodeCheckValidity(code, flags, requirement)
        return status == errSecSuccess ? nil : "chữ ký không đạt (\(status))"
    }

    /// Yêu cầu chữ ký "cùng Team ID với tiến trình này"; `nil` khi tiến trình ký ad hoc (bản dựng cục bộ).
    static func teamRequirement() -> String? {
        guard let team = ownTeamID() else { return nil }
        return "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
    }

    /// Z21: dịch vụ kiểm chữ ký gói rồi mới `execv` theo đường dẫn trong thư mục ghi được, nên tệp có thể bị thay giữa
    /// hai bước. Hệ thống đặt yêu cầu chữ ký lên chính kết nối XPC: macOS kiểm tiến trình đang chạy ở đầu kia (sau khi
    /// đã chuyển sang gói), không kiểm tệp trên ổ, nên tệp bị thay thì kết nối bị huỷ thay vì nói chuyện với mã lạ.
    static func protect(_ connection: NSXPCConnection) {
        guard let requirement = teamRequirement() else { return }
        connection.setCodeSigningRequirement(requirement)
    }

    /// Team ID của chính dịch vụ; `nil` khi ký ad hoc.
    static func ownTeamID() -> String? {
        var selfCode: SecCode?
        guard SecCodeCopySelf([], &selfCode) == errSecSuccess, let code = selfCode else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let s = staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(s, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
            let dict = info as? [String: Any]
        else { return nil }
        return dict[kSecCodeInfoTeamIdentifier as String] as? String
    }
}
