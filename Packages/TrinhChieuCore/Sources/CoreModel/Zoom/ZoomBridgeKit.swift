import Foundation

/// Gói Cầu nối Zoom tải riêng (TZ.16, `plans/giai-doan-1b/TZ.16-cai-cau-noi-trong-app.md`): quy ước tên trên kho riêng
/// tư, đọc bản phát hành của GitHub, đánh giá gói trên máy và lời báo lỗi khi cài. Phần tải, giải nén, kiểm chữ ký
/// nằm ở ứng dụng (`ZoomBridgeKitInstaller`); phần này chỉ là quy tắc, chạy được và test được trên Linux.
public enum ZoomBridgeKit {
    /// Kho riêng tư mặc định chứa gói (repo ứng dụng để công khai, SDK Zoom không được phát hành công khai).
    public static let defaultRepository = "phuoclv235/trinh-chieu-zoom-kit"

    /// Thẻ bản phát hành của gói phiên bản `version`: mỗi phiên bản Hệ thống cần đúng một thẻ.
    public static func releaseTag(version: String) -> String {
        "kit-\(version)"
    }

    /// Tên tệp nén của gói trong bản phát hành.
    public static func assetName(version: String) -> String {
        "ZoomBridgeKit-\(version).zip"
    }

    /// Dung lượng trống tối thiểu trước khi tải: gói nén (~250 MB), bản giải nén (~650 MB), bản cũ chờ xoá (~650 MB).
    public static let requiredFreeBytes: Int64 = 2_000_000_000

    /// Phiên bản hợp lệ: đúng 12 chữ số thập lục phân thường (`scripts/zoom-kit-version.sh`).
    public static func isValidVersion(_ text: String) -> Bool {
        text.count == 12 && text.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) }
    }

    /// Kho dạng `chủ/tên`; `nil` khi chuỗi không đúng dạng (tránh ghép đường dẫn API lạ).
    public static func normalizedRepository(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard parts.count == 2,
            parts.allSatisfy({
                !$0.isEmpty && $0.unicodeScalars.allSatisfy(allowed.contains) && $0 != "." && $0 != ".."
            })
        else { return nil }
        return trimmed
    }
}

/// Gói Cầu nối đang có trên máy.
public enum ZoomBridgeKitPresence: Sendable, Hashable {
    case missing
    /// `version` là giá trị `TCKitVersion` trong gói; `nil` với gói dựng trước TZ.16.
    case installed(version: String?)
}

/// Gói trên máy so với phiên bản bản Hệ thống này cần.
public enum ZoomBridgeKitStatus: Sendable, Hashable {
    case missing
    case current
    /// Gói dựng trước TZ.16, không ghi phiên bản: vẫn chạy được, nên cập nhật để chắc khớp.
    case legacy
    /// Gói ghi phiên bản khác: dịch vụ Cầu nối từ chối chạy, phải cập nhật.
    case outdated(found: String)

    public static func evaluate(_ presence: ZoomBridgeKitPresence, expected: String) -> ZoomBridgeKitStatus {
        switch presence {
        case .missing: return .missing
        case .installed(nil): return .legacy
        case .installed(let found?): return found == expected ? .current : .outdated(found: found)
        }
    }

    /// Cầu nối không chạy được tới khi cài (thiếu hoặc lệch phiên bản).
    public var blocksBridge: Bool {
        switch self {
        case .missing, .outdated: return true
        case .current, .legacy: return false
        }
    }
}

/// Tệp gói trong một bản phát hành GitHub.
public struct ZoomBridgeKitAsset: Sendable, Hashable {
    /// Đường dẫn API của tệp (`…/releases/assets/<mã>`): tải bằng `Accept: application/octet-stream` kèm mã truy cập.
    public let apiURL: URL
    public let name: String
    public let size: Int64
    /// SHA-256 dạng hex thường, khi GitHub có ghi (`digest: "sha256:…"`).
    public let sha256: String?

    public init(apiURL: URL, name: String, size: Int64, sha256: String?) {
        self.apiURL = apiURL
        self.name = name
        self.size = size
        self.sha256 = sha256
    }

    /// Tìm tệp gói phiên bản `version` trong JSON trả về từ `GET /repos/{kho}/releases/tags/{thẻ}`.
    public static func find(inRelease data: Data, version: String) throws(ZoomBridgeKitFailure) -> ZoomBridgeKitAsset {
        struct Release: Decodable {
            struct Asset: Decodable {
                let url: URL
                let name: String
                let size: Int64?
                let digest: String?
            }
            let assets: [Asset]
        }
        let release: Release
        do {
            release = try JSONDecoder().decode(Release.self, from: data)
        } catch {
            throw .badResponse
        }
        let wanted = ZoomBridgeKit.assetName(version: version)
        guard let asset = release.assets.first(where: { $0.name == wanted }) else {
            throw .notPublished(ZoomBridgeKit.releaseTag(version: version))
        }
        // L24: chỉ tải từ API của GitHub qua https; kho trả đường dẫn lạ thì không đi theo (mã truy cập đi kèm).
        guard asset.url.scheme?.lowercased() == "https", asset.url.host?.lowercased() == "api.github.com" else {
            throw .badResponse
        }
        var hash: String?
        if let digest = asset.digest?.lowercased(), digest.hasPrefix("sha256:") {
            let hex = String(digest.dropFirst("sha256:".count))
            if hex.count == 64, hex.allSatisfy(\.isHexDigit) { hash = hex }
        }
        return ZoomBridgeKitAsset(apiURL: asset.url, name: asset.name, size: asset.size ?? 0, sha256: hash)
    }
}

/// Lỗi khi cài gói. Lời báo không bao giờ chứa mã truy cập.
public enum ZoomBridgeKitFailure: Error, Sendable, Hashable {
    /// Chưa dán mã truy cập kho riêng tư.
    case tokenMissing
    /// Kho từ chối mã truy cập (sai, hết hạn, thiếu quyền đọc).
    case unauthorized
    /// Kho chưa có bản phát hành cho phiên bản này (thẻ).
    case notPublished(String)
    /// Kho trả lời lạ hoặc mã HTTP khác.
    case http(Int)
    case badResponse
    /// Mạng lỗi, mất kết nối, quá hạn.
    case network(String)
    case notEnoughSpace(neededBytes: Int64, availableBytes: Int64)
    /// Tổng SHA-256 của tệp tải về không khớp kho.
    case checksumMismatch
    /// Tệp không giải nén được hoặc không chứa `ZoomBridgeHost.app`.
    case notAKit
    case versionMismatch(found: String?, expected: String)
    case signatureInvalid(String)
    /// Đang ở trong phòng Zoom: không thay gói khi Cầu nối đang chạy.
    case meetingActive
    /// Không đặt được gói vào thư mục Cầu nối.
    case installFailed(String)

    /// Lỗi tương ứng mã HTTP khi hỏi kho; `nil` khi mã là thành công.
    public static func forHTTPStatus(_ code: Int, tag: String) -> ZoomBridgeKitFailure? {
        switch code {
        case 200..<300: return nil
        case 401, 403: return .unauthorized
        case 404: return .notPublished(tag)
        default: return .http(code)
        }
    }

    public var message: String {
        switch self {
        case .tokenMissing:
            return UIText.t("Chưa có mã truy cập kho Cầu nối. Dán mã vào ô bên dưới, hoặc chọn tệp gói có sẵn.")
        case .unauthorized:
            return UIText.t("Kho Cầu nối không nhận mã truy cập (sai, hết hạn hoặc thiếu quyền đọc). Dán mã mới.")
        case .notPublished(let tag):
            return UIText.s(
                "Kho chưa có Cầu nối cho bản Hệ thống này (%@). Đưa gói lên kho trên máy dựng, rồi thử lại.", "\(tag)")
        case .http(let code):
            return UIText.s("Kho Cầu nối trả lỗi %@. Thử lại sau ít phút.", "\(code)")
        case .badResponse:
            return UIText.t("Kho Cầu nối trả lời không đọc được. Thử lại sau ít phút.")
        case .network(let detail):
            return UIText.s("Không tải được Cầu nối: %@. Kiểm lại mạng rồi thử lại.", "\(detail)")
        case .notEnoughSpace(let needed, let available):
            return UIText.s(
                "Ổ đĩa còn %@, cần khoảng %@ để cài Cầu nối.", "\(Self.gigabytes(available))",
                "\(Self.gigabytes(needed))")
        case .checksumMismatch:
            return UIText.t("Tệp tải về bị hỏng (tổng kiểm không khớp). Hệ thống đã xoá tệp, hãy thử lại.")
        case .notAKit:
            return UIText.t("Tệp này không phải gói Cầu nối Zoom (cần tệp .zip chứa ZoomBridgeHost.app).")
        case .versionMismatch(let found, let expected):
            return UIText.s(
                "Gói là bản %@, bản Hệ thống này cần %@.", found ?? UIText.t("cũ, không ghi phiên bản"), "\(expected)")
        case .signatureInvalid(let detail):
            return UIText.s("Gói không có chữ ký hợp lệ của cùng nhà phát triển (%@). Hệ thống không cài.", "\(detail)")
        case .meetingActive:
            return UIText.t("Đang ở trong phòng Zoom. Rời phòng rồi mới cài hoặc cập nhật Cầu nối.")
        case .installFailed(let detail):
            return UIText.s("Không đặt được Cầu nối vào thư mục: %@.", "\(detail)")
        }
    }

    static func gigabytes(_ bytes: Int64) -> String {
        let value = Double(max(0, bytes)) / 1_000_000_000
        return String(format: "%.1f GB", value).replacingOccurrences(of: ".", with: ",")
    }
}
