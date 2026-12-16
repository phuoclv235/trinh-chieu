import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// Địa chỉ của chính máy (giai đoạn 5, X3): để kiểm tiêu đề `Host` (chống DNS rebinding) và chọn địa chỉ cho mã QR.
public enum LocalAddresses {
    /// Mọi địa chỉ IPv4 và IPv6 của các giao diện mạng đang bật, kể cả loopback; phần vùng (`%en0`) bị bỏ. Không đọc
    /// được thì trả mảng rỗng (máy chủ khi đó chỉ nhận `Host` là `localhost` hay tên máy).
    public static func current() -> [String] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else {
            return []
        }
        defer { freeifaddrs(head) }
        var result: [String] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            cursor = entry.pointee.ifa_next
            guard let address = entry.pointee.ifa_addr else {
                continue
            }
            let family = Int32(address.pointee.sa_family)
            guard family == AF_INET || family == AF_INET6 else {
                continue
            }
            let length =
                family == AF_INET
                ? socklen_t(MemoryLayout<sockaddr_in>.size) : socklen_t(MemoryLayout<sockaddr_in6>.size)
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, length, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else {
                continue
            }
            let text = normalize(String(cString: host))
            if !text.isEmpty, !result.contains(text) {
                result.append(text)
            }
        }
        return result
    }

    /// Bỏ phần vùng (`fe80::1%en0` thành `fe80::1`) và dấu ngoặc vuông của IPv6; IPv4 ánh xạ (`::ffff:a.b.c.d`)
    /// thành IPv4. Dùng cho cả địa chỉ máy gọi do tầng mạng đưa.
    public static func normalize(_ address: String) -> String {
        var text = address.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("["), text.hasSuffix("]") {
            text = String(text.dropFirst().dropLast())
        }
        if let zone = text.firstIndex(of: "%") {
            text = String(text[..<zone])
        }
        let lower = text.lowercased()
        if lower.hasPrefix("::ffff:"), JoinInfo.ipv4(String(text.dropFirst(7))) != nil {
            return String(text.dropFirst(7))
        }
        return lower
    }
}
