import Foundation

/// Một trang web chạy ngay trong Hệ thống làm Nguồn vào (TH.1 mục 4, ``InputSource/Kind/webPage(_:)``). Đọc khoan dung:
/// thiếu trường hay giá trị lạ thì lấy mặc định, chỉ `url` bắt buộc.
public struct WebPageRef: Sendable, Hashable, Codable {
    public static let defaultViewport = PixelSize(width: 1920, height: 1080)
    /// Cỡ khung chọn sẵn: 1280 × 720, 1920 × 1080, dọc 1080 × 1920.
    public static let viewportChoices = [
        PixelSize(width: 1280, height: 720), defaultViewport, PixelSize(width: 1080, height: 1920),
    ]
    public static let viewportSide = 320.0...3840.0
    public static let pageZoomRange = 0.5...3.0
    public static let maxCustomCSS = 4_096
    public static let maxURLLength = 2_048

    /// Địa chỉ đã qua ``WebPagePolicy`` (đọc từ tệp cũng kiểm lại khi mở trang).
    public var url: String
    /// Cỡ khung trang (điểm CSS); mỗi cạnh kẹp ``viewportSide``.
    public var viewport: PixelSize
    /// Thu phóng chữ trang cho LED, kẹp ``pageZoomRange``.
    public var pageZoom: Double
    /// Nền trong suốt (`drawsBackground` tắt). Giao diện chỉ hiện nếu bản thử PR 0 câu 3 đạt.
    public var transparentBackground: Bool
    /// CSS riêng chèn vào trang (ẩn thanh, nút của trang), tối đa ``maxCustomCSS`` ký tự.
    public var customCSS: String
    /// Tắt tiếng trang.
    public var muted: Bool
    /// "Luôn chạy sẵn": trang chạy cả khi chưa lên màn.
    public var keepAlive: Bool
    /// "Tải lại mỗi lần lên màn" (bảng điểm cần số mới).
    public var reloadOnAir: Bool
    /// "Chỉ video" (TH.2): có khi địa chỉ là video YouTube và người điều khiển để bật. `nil` thì mở trang như thường.
    public var videoOnly: VideoOnlyOptions?

    public init(
        url: String, viewport: PixelSize = WebPageRef.defaultViewport, pageZoom: Double = 1,
        transparentBackground: Bool = false, customCSS: String = "", muted: Bool = false, keepAlive: Bool = false,
        reloadOnAir: Bool = false, videoOnly: VideoOnlyOptions? = nil
    ) {
        self.url = String(url.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxURLLength))
        let side = { (value: Double) -> Double in
            min(max(value.rounded(), Self.viewportSide.lowerBound), Self.viewportSide.upperBound)
        }
        self.viewport =
            viewport.width.isFinite && viewport.height.isFinite
            ? PixelSize(width: side(viewport.width), height: side(viewport.height)) : Self.defaultViewport
        self.pageZoom =
            pageZoom.isFinite
            ? min(max(pageZoom, Self.pageZoomRange.lowerBound), Self.pageZoomRange.upperBound) : 1
        self.transparentBackground = transparentBackground
        self.customCSS = String(customCSS.prefix(Self.maxCustomCSS))
        self.muted = muted
        self.keepAlive = keepAlive
        self.reloadOnAir = reloadOnAir
        self.videoOnly = videoOnly
    }

    /// Link YouTube khi nguồn đang ở chế độ Chỉ video và địa chỉ đúng là video YouTube; `nil` thì mở trang như thường.
    /// Trang chạy cả khi chưa lên màn: "Luôn chạy sẵn", hoặc nguồn Chỉ video (TH.2: phải mồi khung và chờ sẵn, không
    /// thì lên màn là LED đen trong lúc trình phát tải).
    public var runsAhead: Bool { keepAlive || videoOnlyLink != nil }

    public var videoOnlyLink: YouTubeLink? {
        videoOnly == nil ? nil : YouTubeLink.parse(url)
    }

    /// Tên máy chủ của địa chỉ, để hiện ở thẻ và ghi nhật ký (không bao giờ ghi phần sau `?`).
    public var host: String {
        WebPagePolicy.logHost(url)
    }

    private enum CodingKeys: String, CodingKey {
        case url, viewport, pageZoom, transparentBackground, customCSS, muted, keepAlive, reloadOnAir, videoOnly
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func flag(_ key: CodingKeys) -> Bool {
            ((try? container.decodeIfPresent(Bool.self, forKey: key)) ?? nil) ?? false
        }
        self.init(
            url: try container.decode(String.self, forKey: .url),
            viewport: ((try? container.decodeIfPresent(PixelSize.self, forKey: .viewport)) ?? nil)
                ?? Self.defaultViewport,
            pageZoom: ((try? container.decodeIfPresent(Double.self, forKey: .pageZoom)) ?? nil) ?? 1,
            transparentBackground: flag(.transparentBackground),
            customCSS: ((try? container.decodeIfPresent(String.self, forKey: .customCSS)) ?? nil) ?? "",
            muted: flag(.muted), keepAlive: flag(.keepAlive), reloadOnAir: flag(.reloadOnAir),
            videoOnly: (try? container.decodeIfPresent(VideoOnlyOptions.self, forKey: .videoOnly)) ?? nil)
    }

    /// Chỉ ghi trường khác mặc định, để cài đặt gọn.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(url, forKey: .url)
        if viewport != Self.defaultViewport { try container.encode(viewport, forKey: .viewport) }
        if pageZoom != 1 { try container.encode(pageZoom, forKey: .pageZoom) }
        if transparentBackground { try container.encode(true, forKey: .transparentBackground) }
        if !customCSS.isEmpty { try container.encode(customCSS, forKey: .customCSS) }
        if muted { try container.encode(true, forKey: .muted) }
        if keepAlive { try container.encode(true, forKey: .keepAlive) }
        if reloadOnAir { try container.encode(true, forKey: .reloadOnAir) }
        if let videoOnly { try container.encode(videoOnly, forKey: .videoOnly) }
    }
}

/// Luật địa chỉ của Nguồn trang web (TH.1 mục 6): trang là mã lạ chạy trong máy trình chiếu, nên khoá chặt.
///
/// - `https` cho mọi máy chủ; `http` chỉ cho máy này và mạng nội bộ (`localhost`, `127.0.0.0/8`, `10/8`,
///   `172.16/12`, `192.168/16`, `169.254/16`, `.local`, `::1`, `fc00::/7`, `fe80::/10`), để dùng trang của chính Hệ
///   thống và thiết bị trong hội trường.
/// - Cấm `file`, `data`, `javascript`, `blob` và mọi lược đồ khác, ở ô địa chỉ lẫn ở liên kết.
/// - Cấm tên người dùng, mật khẩu trong địa chỉ (`https://a:b@máy`): không lưu bí mật vào cài đặt.
/// - Gõ thiếu lược đồ (`kahoot.it`) thì thêm `https://`.
public enum WebPagePolicy {
    public enum Rejection: Error, Sendable, Hashable {
        case empty
        case tooLong
        case malformed
        /// Lược đồ không được phép (`file`, `javascript`…).
        case scheme(String)
        /// `http` tới máy ngoài mạng nội bộ.
        case insecureRemote
        case credentials

        /// Lời báo ngay dưới ô địa chỉ, không trách người dùng.
        public var message: String {
            switch self {
            case .empty: UIText.t("Nhập địa chỉ trang, ví dụ kahoot.it.")
            case .tooLong: UIText.t("Địa chỉ này dài quá, Hệ thống không mở được.")
            case .malformed:
                UIText.t("Hệ thống chưa đọc được địa chỉ này. Xem lại có gõ thừa khoảng trắng hay ký tự lạ.")
            case .scheme(let scheme):
                UIText.s("Hệ thống chỉ mở trang https, không mở được địa chỉ “%@:”.", "\(scheme)")
            case .insecureRemote:
                UIText.t("Trang ngoài mạng nội bộ cần địa chỉ https. Thử đổi http thành https.")
            case .credentials:
                UIText.t("Địa chỉ có kèm tên đăng nhập, mật khẩu. Bỏ phần đó đi rồi đăng nhập ngay trong trang.")
            }
        }
    }

    /// Kiểm địa chỉ gõ ở ô địa chỉ; trả địa chỉ đã chuẩn hoá (thêm `https://`, hay `http://` cho máy nội bộ; viết thường lược đồ và máy chủ).
    public static func evaluate(_ text: String) -> Result<String, Rejection> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }
        guard trimmed.count <= WebPageRef.maxURLLength else { return .failure(.tooLong) }
        guard
            !trimmed.contains(where: {
                $0.isWhitespace || $0.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
            })
        else { return .failure(.malformed) }
        var candidate = trimmed
        var addedScheme = false
        if let colon = candidate.firstIndex(of: ":") {
            let scheme = String(candidate[..<colon]).lowercased()
            let looksLikeScheme =
                scheme.first?.isLetter == true
                && scheme.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "+-.".contains($0)) }
            // "máy:8080/đường" không phải lược đồ: phần sau dấu `:` là số cổng.
            let afterColon = candidate[candidate.index(after: colon)...]
            let isPort =
                afterColon.prefix { $0 != "/" }.allSatisfy(\.isNumber) && !afterColon.isEmpty
                && !afterColon.hasPrefix("/")
            if looksLikeScheme && !isPort {
                guard scheme == "https" || scheme == "http" else { return .failure(.scheme(scheme)) }
            } else {
                candidate = "https://" + candidate
                addedScheme = true
            }
        } else {
            candidate = "https://" + candidate
            addedScheme = true
        }
        guard var components = URLComponents(string: candidate), var scheme = components.scheme?.lowercased(),
            let host = components.host?.lowercased(), !host.isEmpty, candidate.contains("://")
        else { return .failure(.malformed) }
        guard components.user == nil, components.password == nil else { return .failure(.credentials) }
        // P27: gõ thiếu lược đồ cho máy trong mạng nội bộ thì dùng http (thiết bị nội bộ thường không có https).
        if addedScheme && isLocal(host: host) { scheme = "http" }
        guard scheme == "https" || isLocal(host: host) else { return .failure(.insecureRemote) }
        components.scheme = scheme
        components.host = host
        guard let url = components.string else { return .failure(.malformed) }
        return .success(url)
    }

    /// Trang được đi tới địa chỉ này không (liên kết, chuyển hướng, khung con). Ngoài luật của ``evaluate(_:)`` còn cho
    /// `about:blank` và `about:srcdoc` mà trang tự tạo.
    public static func allowsNavigation(to url: String) -> Bool {
        let lowered = url.lowercased()
        if lowered == "about:blank" || lowered == "about:srcdoc" { return true }
        guard let components = URLComponents(string: url), let scheme = components.scheme?.lowercased(),
            let host = components.host?.lowercased(), !host.isEmpty, components.user == nil, components.password == nil
        else { return false }
        return scheme == "https" || (scheme == "http" && isLocal(host: host))
    }

    /// Máy này hoặc mạng nội bộ.
    public static func isLocal(host: String) -> Bool {
        var host = host.lowercased()
        if host.hasPrefix("[") && host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") { return true }
        if host == "::1" { return true }
        if host.contains(":") {
            // IPv6: fc00::/7 (nội bộ), fe80::/10 (liên kết cục bộ). Nhóm đầu phải có thật (P27: "::fc00:1" không phải
            // fc00::/7).
            guard let first = host.split(separator: ":", omittingEmptySubsequences: false).first, !first.isEmpty,
                first.count <= 4, let value = UInt16(first, radix: 16)
            else {
                return false
            }
            return value & 0xFE00 == 0xFC00 || value & 0xFFC0 == 0xFE80
        }
        // P27: số có số 0 đứng đầu ("010") trình duyệt đọc theo hệ tám: không coi là nội bộ.
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).map {
            $0.count > 1 && $0.hasPrefix("0") ? nil : UInt8($0)
        }
        guard parts.count == 4, parts.allSatisfy({ $0 != nil }) else { return false }
        let octets = parts.compactMap { $0 }
        switch (octets[0], octets[1]) {
        case (127, _), (10, _), (192, 168), (169, 254): return true
        case (172, let second): return (16...31).contains(second)
        default: return false
        }
    }

    /// Tên máy chủ cho nhật ký và thẻ nguồn: không lược đồ, không đường dẫn, không phần sau `?`. Địa chỉ hỏng trả "?".
    public static func logHost(_ url: String) -> String {
        URLComponents(string: url)?.host?.lowercased() ?? "?"
    }

    /// Địa chỉ thuộc Zoom (`zoom.us` và tên miền con): trang mang hình họp, không lên hình gửi Zoom (chặn quay vòng).
    public static func isMeeting(_ url: String) -> Bool {
        let host = logHost(url)
        return ["zoom.us", "zoom.com", "zoomgov.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
