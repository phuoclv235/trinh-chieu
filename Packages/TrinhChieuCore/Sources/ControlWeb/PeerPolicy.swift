import Foundation
import LocalWeb

/// Giữ remote trong mạng nội bộ (giai đoạn 5, mục 2.3 bước 5). Thuần, không đụng mạng: tầng mạng đưa địa chỉ máy gọi
/// và tiêu đề vào, nhận về có cho đi tiếp không.
public enum PeerPolicy {
    /// Địa chỉ máy gọi thuộc mạng nội bộ: IPv4 10/8, 172.16/12, 192.168/16, 169.254/16, 127/8; IPv6 `::1`, fe80::/10,
    /// fc00::/7 và IPv4 ánh xạ (`::ffff:a.b.c.d`). Phần vùng (`%en0`) bị bỏ qua. Địa chỉ khác, hoặc chuỗi lạ, là không.
    public static func isLocal(_ address: String) -> Bool {
        let text = bareAddress(address)
        if let octets = JoinInfo.ipv4(text) {
            return isLocalIPv4(octets)
        }
        return isLocalIPv6(text)
    }

    /// Địa chỉ viết thường, bỏ khoảng trắng hai đầu, ngoặc vuông và phần vùng (`%en0`).
    static func bareAddress(_ address: String) -> String {
        var text = address.trimmingCharacters(in: .whitespaces).lowercased()
        if text.hasPrefix("["), text.hasSuffix("]") {
            text = String(text.dropFirst().dropLast())
        }
        if let zone = text.firstIndex(of: "%") {
            text = String(text[..<zone])
        }
        return text
    }

    static func isLocalIPv4(_ octets: [Int]) -> Bool {
        switch (octets[0], octets[1]) {
        case (10, _), (127, _), (192, 168), (169, 254):
            return true
        case (172, let second):
            return (16...31).contains(second)
        default:
            return false
        }
    }

    static func isLocalIPv6(_ text: String) -> Bool {
        guard text.contains(":"), text.allSatisfy({ $0.isHexDigit || $0 == ":" || $0 == "." }) else {
            return false
        }
        if text == "::1" {
            return true
        }
        if text.hasPrefix("::ffff:") {
            let mapped = String(text.dropFirst("::ffff:".count))
            guard let octets = JoinInfo.ipv4(mapped) else {
                return false
            }
            return isLocalIPv4(octets)
        }
        let first = text.split(separator: ":", omittingEmptySubsequences: false).first ?? ""
        guard (1...4).contains(first.count), let value = Int(first, radix: 16) else {
            return false
        }
        return value & 0xffc0 == 0xfe80 || value & 0xfe00 == 0xfc00
    }

    /// Tiêu đề `Host` là một địa chỉ của chính máy hoặc `<tên máy>.local` (chống DNS rebinding). Cổng bị bỏ qua;
    /// so không phân biệt hoa thường. Thiếu `Host` là không.
    public static func isAllowedHost(_ host: String?, localAddresses: [String], hostName: String?) -> Bool {
        guard let host, let name = hostWithoutPort(host) else {
            return false
        }
        if let hostName, !hostName.isEmpty {
            let local =
                hostName.lowercased().hasSuffix(".local") ? hostName.lowercased() : hostName.lowercased() + ".local"
            if name == local {
                return true
            }
        }
        return localAddresses.contains { hostWithoutPort($0) == name }
    }

    /// `Origin` của yêu cầu `POST` phải trùng `Host` (cùng `http://`, cùng tên, cùng cổng). Thiếu `Origin` là không:
    /// trình duyệt luôn gửi nó với `fetch` kiểu `POST`.
    public static func isAllowedOrigin(_ origin: String?, host: String?) -> Bool {
        guard let origin, let host, !host.isEmpty else {
            return false
        }
        return origin.lowercased() == "http://" + host.lowercased()
    }

    /// Bỏ cổng và ngoặc vuông của IPv6; viết thường. `nil` khi rỗng.
    static func hostWithoutPort(_ host: String) -> String? {
        let text = host.trimmingCharacters(in: .whitespaces).lowercased()
        guard !text.isEmpty else {
            return nil
        }
        if text.hasPrefix("[") {
            guard let close = text.firstIndex(of: "]") else {
                return nil
            }
            return String(text[text.index(after: text.startIndex)..<close])
        }
        let colons = text.filter { $0 == ":" }.count
        if colons == 1, let colon = text.firstIndex(of: ":") {
            return String(text[..<colon])
        }
        // Không cổng, hoặc IPv6 trần không ngoặc (nhiều dấu hai chấm).
        return text
    }
}
