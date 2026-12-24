import CoreModel
import Foundation

/// Lỗi của phụ đề gốc Zoom. Không mang địa chỉ hay mã API: mô tả lỗi an toàn để hiện và ghi nhật ký.
public enum ZoomCaptionError: Error, Sendable, Hashable, CustomStringConvertible {
    /// Địa chỉ dán vào không phải địa chỉ phụ đề của Zoom (không `https`, máy chủ lạ).
    case notAZoomAddress
    /// Địa chỉ hỏng: rỗng, quá dài, có khoảng trắng, thiếu tham số `id`.
    case malformed
    /// Zoom từ chối liên tục (401, 403, 405): mã sai, hết hạn, hay chủ phòng đã đổi mã.
    case rejected(status: Int)
    /// Zoom không còn nhận địa chỉ này (404, 410): cuộc họp đã kết thúc.
    case meetingEnded
    /// Mất mạng, không tới được Zoom.
    case network

    public var description: String {
        switch self {
        case .notAZoomAddress:
            UIText.t("Địa chỉ này không phải mã API phụ đề của Zoom (cần https://….zoom.us/…).")
        case .malformed:
            UIText.t("Mã API phụ đề không đúng dạng. Bạn sao chép lại mã trong mục Phụ đề của Zoom.")
        case .rejected(let status):
            UIText.s("Zoom từ chối mã API phụ đề (mã %@). Bạn sao chép mã mới trong mục Phụ đề của Zoom.", "\(status)")
        case .meetingEnded:
            UIText.t("Cuộc họp Zoom đã kết thúc hoặc mã đã hết hạn.")
        case .network:
            UIText.t("Không kết nối được tới Zoom.")
        }
    }
}

/// Địa chỉ nhận phụ đề của một cuộc họp Zoom (chủ phòng bấm "Sao chép mã API" trong mục Phụ đề của Zoom).
///
/// Địa chỉ chứa chữ ký cho phép gửi phụ đề vào cuộc họp: là bí mật. Chỉ giữ trong bộ nhớ; ``description`` chỉ có tên
/// máy chủ nên nội suy vào chuỗi, nhật ký không làm lộ mã.
public struct ZoomCaptionEndpoint: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible {
    /// Địa chỉ dán vào quá dài thì coi là hỏng (mã thật khoảng 200 đến 400 ký tự).
    public static let maxLength = 4_096
    static let allowedDomains = ["zoom.us", "zoomgov.com"]

    private let components: URLComponents
    /// Tên máy chủ, để hiển thị và ghi nhật ký.
    public let host: String

    /// Kiểm địa chỉ dán vào: `https`, máy chủ là `zoom.us`, `zoomgov.com` hoặc tên con của chúng, có tham số `id`.
    public init(pasted: String) throws(ZoomCaptionError) {
        let text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= Self.maxLength,
            !text.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) })
        else { throw .malformed }
        guard let components = URLComponents(string: text), let scheme = components.scheme?.lowercased(),
            let rawHost = components.host, !rawHost.isEmpty
        else { throw .malformed }
        let host = rawHost.lowercased()
        guard scheme == "https", components.user == nil, components.password == nil,
            Self.allowedDomains.contains(where: { host == $0 || host.hasSuffix("." + $0) })
        else { throw .notAZoomAddress }
        let id = components.queryItems?.first { $0.name == "id" }?.value ?? ""
        guard !id.isEmpty else { throw .malformed }
        var cleaned = components
        cleaned.fragment = nil
        self.components = cleaned
        self.host = host
    }

    public var description: String { "ZoomCaptionEndpoint(\(host))" }
    public var debugDescription: String { description }

    /// Địa chỉ gửi một dòng: địa chỉ đã dán, thay `seq` và `lang` cũ (nếu có) bằng giá trị mới.
    func postURL(seq: Int, languageTag: String?) -> URL? {
        var result = components
        var items = (components.queryItems ?? []).filter { $0.name != "seq" && $0.name != "lang" }
        items.append(URLQueryItem(name: "seq", value: String(seq)))
        if let languageTag { items.append(URLQueryItem(name: "lang", value: languageTag)) }
        result.queryItems = items
        return result.url
    }

    /// Địa chỉ hỏi số thứ tự cuối Zoom đã nhận: thêm `/seq` vào đường dẫn, giữ các tham số xác thực.
    func seqURL() -> URL? {
        var result = components
        let path = components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path
        result.path = path + "/seq"
        let items = (components.queryItems ?? []).filter { $0.name != "seq" && $0.name != "lang" }
        result.queryItems = items.isEmpty ? nil : items
        return result.url
    }

    /// Mã ngôn ngữ Zoom nhận; ngôn ngữ không có trong bảng thì không gửi tham số `lang`.
    static func languageTag(for language: CaptionLanguage) -> String? {
        switch language {
        case .vietnamese: "vi-VN"
        case .english: "en-US"
        default: nil
        }
    }
}
