import Foundation

/// Một link video YouTube nhận ra được trong ô địa chỉ của Nguồn trang web (TH.2 mục 4). Chỉ giữ mã video và giây bắt
/// đầu; mọi phần khác của link (danh sách phát, mã theo dõi) bỏ đi.
public struct YouTubeLink: Sendable, Hashable {
    /// Mã video, đúng 11 ký tự `[A-Za-z0-9_-]` (đã kiểm, nên ghép được vào địa chỉ và trang trình phát).
    public let videoID: String
    /// Giây bắt đầu lấy từ `t=` hay `start=` của link, 0 khi không có.
    public let start: Int

    /// Giây bắt đầu tối đa nhận từ link (12 giờ); lớn hơn thì coi như link lạ và bắt đầu từ đầu.
    public static let maxStart = 12 * 3_600

    init(videoID: String, start: Int) {
        self.videoID = videoID
        self.start = start
    }

    /// Nhận `youtube.com/watch?v=`, `youtu.be/`, `/shorts/`, `/live/`, `/embed/`, `/v/`, tên miền `m.`, `music.`,
    /// `youtube-nocookie.com`. Thiếu lược đồ thì coi là `https`. Không phải link video YouTube thì `nil`.
    public static func parse(_ address: String) -> YouTubeLink? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= WebPageRef.maxURLLength else { return nil }
        if !text.contains("://") { text = "https://" + text }
        guard let components = URLComponents(string: text),
            let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
            components.user == nil, components.password == nil,
            let rawHost = components.host?.lowercased()
        else { return nil }
        let host = rawHost.hasSuffix(".") ? String(rawHost.dropLast()) : rawHost
        let path = components.path.split(separator: "/").map(String.init)
        let query = components.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }

        var id: String?
        if host == "youtu.be" || host == "www.youtu.be" {
            id = path.first
        } else if isYouTubeHost(host) {
            switch path.first {
            case "watch": id = value("v")
            case "shorts", "live", "embed", "v", "e": id = path.count > 1 ? path[1] : nil
            default: id = nil
            }
        }
        guard let videoID = id, isVideoID(videoID) else { return nil }
        let fragmentStart = components.fragment.flatMap { fragment -> String? in
            fragment.hasPrefix("t=") ? String(fragment.dropFirst(2)) : nil
        }
        let start = (value("t") ?? value("start") ?? fragmentStart).flatMap(seconds) ?? 0
        return YouTubeLink(videoID: videoID, start: start <= maxStart ? start : 0)
    }

    /// Đúng 11 ký tự chữ Latin, số, `-`, `_`.
    public static func isVideoID(_ text: String) -> Bool {
        text.utf8.count == 11
            && text.utf8.allSatisfy { byte in
                (byte >= 0x30 && byte <= 0x39) || (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
                    || byte == 0x2D || byte == 0x5F
            }
    }

    /// `90`, `90s`, `1m30s`, `1h2m3s` → giây; dạng lạ thì `nil`.
    static func seconds(_ text: String) -> Int? {
        let trimmed = text.lowercased()
        guard !trimmed.isEmpty, trimmed.count <= 16 else { return nil }
        if let plain = Int(trimmed), plain >= 0 { return plain }
        var total = 0
        var digits = ""
        var lastUnit = 0  // 3 giờ, 2 phút, 1 giây: đơn vị phải giảm dần, mỗi đơn vị một lần.
        for character in trimmed {
            if character.isASCII, character.isNumber {
                digits.append(character)
                continue
            }
            let unit: (rank: Int, factor: Int)
            switch character {
            case "h": unit = (3, 3_600)
            case "m": unit = (2, 60)
            case "s": unit = (1, 1)
            default: return nil
            }
            guard let number = Int(digits), lastUnit == 0 || unit.rank < lastUnit else { return nil }
            total += number * unit.factor
            lastUnit = unit.rank
            digits = ""
        }
        return digits.isEmpty ? total : nil
    }

    private static func isYouTubeHost(_ host: String) -> Bool {
        ["youtube.com", "youtube-nocookie.com"].contains { domain in
            host == domain || host == "www." + domain || host == "m." + domain || host == "music." + domain
        }
    }

    /// Địa chỉ trang xem thường (dùng khi lùi ở TH.2 mục 6).
    public var watchURL: String {
        start > 0
            ? "https://www.youtube.com/watch?v=\(videoID)&t=\(start)s" : "https://www.youtube.com/watch?v=\(videoID)"
    }
}
