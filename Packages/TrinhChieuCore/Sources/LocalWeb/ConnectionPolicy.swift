import Foundation

/// Các hằng số tầng mạng (`NWListener` ở ứng dụng) áp cho máy chủ web nội bộ: trang phụ đề và remote web. Đặt ở lõi
/// để test và tài liệu dùng chung.
public struct ConnectionPolicy: Sendable, Hashable {
    /// Thời gian tối đa để gửi xong phần đầu yêu cầu.
    public var headerTimeout: TimeInterval = 10
    /// Không ghi được gì trong chừng này giây thì đóng kết nối (người xem rớt mạng).
    public var writeTimeout: TimeInterval = 60
    /// Số kết nối tối đa từ một địa chỉ.
    public var maxConnectionsPerAddress = 8
    /// Cổng mặc định; bận thì thử lần lượt tới cổng cuối.
    public var ports: ClosedRange<Int> = 8_717...8_726

    public init() {}

    public static let standard = ConnectionPolicy()
}

/// Địa chỉ để điện thoại mở trang (in thành mã QR ở PR 2).
public enum JoinInfo {
    /// Chọn địa chỉ IPv4 nội bộ tốt nhất: ưu tiên 192.168.x.x, rồi 10.x.x.x, rồi 172.16 đến 172.31; bỏ 169.254
    /// (tự cấp) và 127 (loopback); địa chỉ IPv4 khác xếp sau cùng. Cùng hạng thì giữ thứ tự đưa vào.
    public static func bestAddress(_ addresses: [String]) -> String? {
        let ranked = addresses.compactMap { address -> (rank: Int, address: String)? in
            guard let octets = ipv4(address) else {
                return nil
            }
            switch (octets[0], octets[1]) {
            case (127, _), (169, 254), (0, _):
                return nil
            case (192, 168):
                return (0, address)
            case (10, _):
                return (1, address)
            case (172, 16...31):
                return (2, address)
            case (224...255, _):
                return nil
            default:
                return (3, address)
            }
        }
        return ranked.enumerated().min { lhs, rhs in
            (lhs.element.rank, lhs.offset) < (rhs.element.rank, rhs.offset)
        }?.element.address
    }

    /// `http://<ip>:<cổng>/`, hoặc `nil` khi không có địa chỉ IPv4 dùng được hay cổng sai.
    public static func url(addresses: [String], port: Int) -> URL? {
        guard (1...65_535).contains(port), let address = bestAddress(addresses) else {
            return nil
        }
        return URL(string: "http://\(address):\(port)/")
    }

    /// Bốn số của địa chỉ IPv4 dạng chấm, hoặc `nil`. Dùng chung với bộ lọc máy gọi của remote web.
    public static func ipv4(_ text: String) -> [Int]? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else {
            return nil
        }
        var octets: [Int] = []
        for part in parts {
            let digits = part.allSatisfy { $0.isASCII && $0.isNumber }
            guard (1...3).contains(part.count), digits, let value = Int(part), (0...255).contains(value) else {
                return nil
            }
            octets.append(value)
        }
        return octets
    }
}
