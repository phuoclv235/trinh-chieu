import CoreModel
import Foundation
import LocalWeb

/// Vì sao một dải địa chỉ VPN bị từ chối (TM.14, mục 3).
public enum RemoteRangeError: Error, Sendable, Hashable {
    /// Sai dạng, hay chứa địa chỉ không bao giờ là máy ở xa (loopback, liên kết cục bộ...).
    case invalid
    /// Rộng hơn /16 (IPv4) hay /48 (IPv6).
    case tooWide
    /// Quá ``RemoteAccess/maxRanges`` dải.
    case tooMany

    /// Câu hiện dưới ô "Dải địa chỉ VPN".
    public var message: String {
        switch self {
        case .invalid: UIText.t("Dải không hợp lệ. Ví dụ 10.8.0.0/24")
        case .tooWide: UIText.t("Dải quá rộng. Hãy nhập đúng dải của VPN")
        case .tooMany: UIText.s("Tối đa %@ dải", "\(RemoteAccess.maxRanges)")
        }
    }
}

/// Địa chỉ mạng dạng 128 bit. IPv4 nằm ở phần ánh xạ `::ffff:0:0/96`, nên `10.8.0.12` và `::ffff:10.8.0.12` là một địa
/// chỉ và so dải bằng cùng một phép.
struct NetworkAddress: Sendable, Hashable {
    var high: UInt64
    var low: UInt64

    static let mappedPrefix: UInt64 = 0xffff << 32

    init(high: UInt64, low: UInt64) {
        self.high = high
        self.low = low
    }

    init(ipv4 octets: [Int]) {
        high = 0
        low = octets.reduce(0) { $0 << 8 | UInt64($1 & 0xff) } | Self.mappedPrefix
    }

    /// Địa chỉ máy gọi đã bỏ ngoặc vuông và phần vùng (``PeerPolicy/bareAddress(_:)``); `nil` khi sai dạng.
    init?(_ text: String) {
        if let octets = JoinInfo.ipv4(text) {
            self.init(ipv4: octets)
        } else if let value = Self.ipv6(text) {
            self = value
        } else {
            return nil
        }
    }

    /// Đọc IPv6 chặt: đủ 8 nhóm hoặc đúng một `::`, mỗi nhóm 1 đến 4 số hex, đuôi IPv4 chỉ ở cuối. Không nhận vùng.
    static func ipv6(_ text: String) -> NetworkAddress? {
        guard text.utf8.count <= 45, text.contains(":") else {
            return nil
        }
        let halves = text.components(separatedBy: "::")
        guard halves.count <= 2, let first = halves.first, let last = halves.last,
            let head = groups(first, allowsIPv4: halves.count == 1)
        else {
            return nil
        }
        var all = head
        if halves.count == 2 {
            guard let tail = groups(last, allowsIPv4: true), head.count + tail.count <= 7 else {
                return nil
            }
            all += [UInt64](repeating: 0, count: 8 - head.count - tail.count) + tail
        }
        guard all.count == 8 else {
            return nil
        }
        return NetworkAddress(
            high: all[..<4].reduce(0) { $0 << 16 | $1 }, low: all[4...].reduce(0) { $0 << 16 | $1 })
    }

    private static func groups(_ text: String, allowsIPv4: Bool) -> [UInt64]? {
        guard !text.isEmpty else {
            return []
        }
        let pieces = text.split(separator: ":", omittingEmptySubsequences: false)
        var result: [UInt64] = []
        for (index, piece) in pieces.enumerated() {
            if piece.contains(".") {
                guard allowsIPv4, index == pieces.count - 1, let octets = JoinInfo.ipv4(String(piece)) else {
                    return nil
                }
                let value = NetworkAddress(ipv4: octets).low
                result += [value >> 16 & 0xffff, value & 0xffff]
            } else {
                guard (1...4).contains(piece.count), piece.allSatisfy({ $0.isASCII && $0.isHexDigit }),
                    let value = UInt64(piece, radix: 16)
                else {
                    return nil
                }
                result.append(value)
            }
        }
        return result
    }

    /// Giữ `prefix` bit đầu, còn lại về 0.
    func masked(_ prefix: Int) -> NetworkAddress {
        let highMask: UInt64 = prefix >= 64 ? .max : prefix <= 0 ? 0 : .max << UInt64(64 - prefix)
        let lowMask: UInt64 = prefix <= 64 ? 0 : prefix >= 128 ? .max : .max << UInt64(128 - prefix)
        return NetworkAddress(high: high & highMask, low: low & lowMask)
    }
}

/// Một dải CIDR đã kiểm (TM.14, mục 3): IPv4 tiền tố 16 đến 32, IPv6 tiền tố 48 đến 128. Không bao giờ chứa loopback,
/// địa chỉ liên kết cục bộ, địa chỉ rỗng hay multicast: các địa chỉ đó không đi qua VPN.
public struct RemoteRange: Sendable, Hashable, Codable {
    private let base: NetworkAddress
    /// Số bit tiền tố trong không gian 128 bit (IPv4 cộng 96).
    private let prefix: Int
    private let isIPv4: Bool

    /// Dải không bao giờ được khai (mọi dải chạm vào là sai).
    private static let forbidden: [(NetworkAddress, Int)] = [
        (NetworkAddress(ipv4: [0, 0, 0, 0]), 104), (NetworkAddress(ipv4: [127, 0, 0, 0]), 104),
        (NetworkAddress(ipv4: [169, 254, 0, 0]), 112), (NetworkAddress(ipv4: [224, 0, 0, 0]), 99),
        // `::` và `::1`.
        (NetworkAddress(high: 0, low: 0), 127),
        (NetworkAddress(high: 0xfe80 << 48, low: 0), 10), (NetworkAddress(high: 0xff00 << 48, low: 0), 8),
    ]

    /// `"10.8.0.0/24"`; `nil` khi sai dạng hay quá rộng.
    public init?(_ text: String) {
        guard case .success(let range) = Self.make(text) else {
            return nil
        }
        self = range
    }

    private init(base: NetworkAddress, prefix: Int, isIPv4: Bool) {
        self.base = base.masked(prefix)
        self.prefix = prefix
        self.isIPv4 = isIPv4
    }

    static func make(_ text: String) -> Result<RemoteRange, RemoteRangeError> {
        let parts = text.trimmingCharacters(in: .whitespaces).lowercased()
            .split(separator: "/", omittingEmptySubsequences: false)
        guard text.utf8.count <= PeerPolicy.maxAddressLength, parts.count == 2, let bits = number(parts[1]) else {
            return .failure(.invalid)
        }
        let address = String(parts[0])
        let range: RemoteRange
        if let octets = JoinInfo.ipv4(address) {
            // Số có 0 ở đầu (`010`) có nơi đọc là hệ 8: không đoán.
            guard bits <= 32, address.split(separator: ".").allSatisfy({ number($0) != nil }) else {
                return .failure(.invalid)
            }
            guard bits >= 16 else {
                return .failure(.tooWide)
            }
            range = RemoteRange(base: NetworkAddress(ipv4: octets), prefix: bits + 96, isIPv4: true)
        } else if let value = NetworkAddress.ipv6(address) {
            guard bits <= 128 else {
                return .failure(.invalid)
            }
            guard bits >= 48 else {
                return .failure(.tooWide)
            }
            range = RemoteRange(base: value, prefix: bits, isIPv4: false)
            // IPv4 viết kiểu IPv6 lách được trần /16: phải nhập dạng IPv4.
            guard !range.overlaps(NetworkAddress(high: 0, low: NetworkAddress.mappedPrefix), 96) else {
                return .failure(.invalid)
            }
        } else {
            return .failure(.invalid)
        }
        guard !forbidden.contains(where: { range.overlaps($0.0, $0.1) }) else {
            return .failure(.invalid)
        }
        return .success(range)
    }

    /// Số thập phân 1 đến 3 chữ số ASCII, không dấu, không số 0 thừa ở đầu.
    private static func number(_ text: Substring) -> Int? {
        guard (1...3).contains(text.count), text.allSatisfy({ $0.isASCII && $0.isNumber }),
            text.count == 1 || text.first != "0"
        else {
            return nil
        }
        return Int(text)
    }

    private func overlaps(_ other: NetworkAddress, _ otherPrefix: Int) -> Bool {
        let common = min(prefix, otherPrefix)
        return base.masked(common) == other.masked(common)
    }

    /// Địa chỉ máy gọi nằm trong dải. Ngoặc vuông và phần vùng bị bỏ như ``PeerPolicy/isLocal(_:)``; IPv4 ánh xạ trong
    /// IPv6 so như IPv4. Chuỗi lạ hay quá dài là không.
    public func contains(_ address: String) -> Bool {
        guard address.utf8.count <= PeerPolicy.maxAddressLength,
            let value = NetworkAddress(PeerPolicy.bareAddress(address))
        else {
            return false
        }
        return contains(value)
    }

    func contains(_ address: NetworkAddress) -> Bool {
        address.masked(prefix) == base
    }

    /// Dạng chuẩn hoá: bit ngoài tiền tố về 0, IPv6 viết gọn.
    public var text: String {
        if isIPv4 {
            let octets = stride(from: 24, through: 0, by: -8).map { String(base.low >> UInt64($0) & 0xff) }
            return octets.joined(separator: ".") + "/\(prefix - 96)"
        }
        let groups = [base.high, base.low].flatMap { half in
            stride(from: 48, through: 0, by: -16).map { half >> UInt64($0) & 0xffff }
        }
        // Đoạn số 0 dài nhất (từ hai nhóm) viết thành `::`.
        var best = 0..<0
        var start = 0
        for index in 0...groups.count where index == groups.count || groups[index] != 0 {
            if index - start > max(best.count, 1) {
                best = start..<index
            }
            start = index + 1
        }
        func hex(_ part: ArraySlice<UInt64>) -> String {
            part.map { String($0, radix: 16) }.joined(separator: ":")
        }
        let address =
            best.isEmpty ? hex(groups[...]) : hex(groups[..<best.lowerBound]) + "::" + hex(groups[best.upperBound...])
        return address + "/\(prefix)"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let range = RemoteRange(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "dải địa chỉ không hợp lệ")
        }
        self = range
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}

/// Cài đặt "Cho nối từ xa qua VPN" (TM.14, mục 3): công tắc và các dải được nối vào đường máy con. Mặc định tắt. Đọc
/// khoan dung: dải hỏng thì bỏ dải đó, công tắc hỏng là tắt.
public struct RemoteAccess: Sendable, Hashable, Codable {
    public static let maxRanges = 4
    /// Độ dài tối đa của ô nhập (ký tự).
    static let maxFieldLength = 512

    public var enabled: Bool
    /// Tối đa ``maxRanges`` dải, không trùng.
    public var ranges: [RemoteRange] {
        didSet { ranges = Self.cleaned(ranges) }
    }

    public static let off = RemoteAccess(enabled: false, ranges: [])

    public init(enabled: Bool, ranges: [RemoteRange]) {
        self.enabled = enabled
        self.ranges = Self.cleaned(ranges)
    }

    private static func cleaned(_ ranges: [RemoteRange]) -> [RemoteRange] {
        var result: [RemoteRange] = []
        for range in ranges where result.count < maxRanges && !result.contains(range) {
            result.append(range)
        }
        return result
    }

    /// Đọc ô "Dải địa chỉ VPN": các dải cách nhau dấu phẩy (mục trống bị bỏ, ô trống là không có dải nào). Một dải sai
    /// thì cả ô sai: giao diện giữ giá trị cũ.
    public static func parse(_ field: String) -> Result<[RemoteRange], RemoteRangeError> {
        guard field.utf8.count <= maxFieldLength else {
            return .failure(.invalid)
        }
        var result: [RemoteRange] = []
        for piece in field.split(separator: ",") {
            let text = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                continue
            }
            switch RemoteRange.make(text) {
            case .success(let range):
                if !result.contains(range) {
                    result.append(range)
                }
            case .failure(let error):
                return .failure(error)
            }
        }
        return result.count <= maxRanges ? .success(result) : .failure(.tooMany)
    }

    /// Từ các dải của ô nhập: để trống là tắt.
    public init(field ranges: [RemoteRange]) {
        self.init(enabled: !ranges.isEmpty, ranges: ranges)
    }

    /// Chữ hiện trong ô "Cho nối từ xa qua VPN"; đang tắt thì trống.
    public var fieldText: String {
        enabled ? ranges.map(\.text).joined(separator: ", ") : ""
    }

    /// Đổi sang `next` có bỏ dải nào đang được nối không (máy con ở dải đó sẽ bị ngắt).
    public func losesRange(changingTo next: RemoteAccess) -> Bool {
        enabled && ranges.contains { !next.enabled || !next.ranges.contains($0) }
    }

    private enum CodingKeys: String, CodingKey {
        case enabled
        case ranges
    }

    private struct Lenient: Decodable {
        var value: RemoteRange?

        init(from decoder: any Decoder) throws {
            value = try? RemoteRange(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        let ranges = (try? container?.decodeIfPresent([Lenient].self, forKey: .ranges)) ?? nil
        self.init(
            enabled: ((try? container?.decodeIfPresent(Bool.self, forKey: .enabled)) ?? nil) ?? false,
            ranges: (ranges ?? []).compactMap(\.value))
    }
}

/// Máy gọi từ đâu tới (TM.14, mục 3).
public enum PeerOrigin: Sendable, Hashable {
    /// Mạng nội bộ: mọi đường như trước TM.14.
    case local
    /// Dải VPN đang bật: chỉ các đường `/node/…`.
    case remote
    /// Không được nối.
    case outside
}

extension PeerPolicy {
    /// Chuỗi địa chỉ dài hơn chừng này là máy lạ.
    public static let maxAddressLength = 64

    /// `remote` khi nằm trong dải VPN đang bật (kể cả dải thuộc RFC1918: dải VPN thắng ``isLocal(_:)``, để remote web
    /// không mở cho phòng ở xa); `local` khi ``isLocal(_:)``; còn lại `outside`. Công tắc tắt hay không có dải nào thì chỉ
    /// theo ``isLocal(_:)`` như trước TM.14. Đang bật mà địa chỉ không đọc được chặt thì `outside`: không để một cách viết
    /// lạ của địa chỉ VPN được tính là mạng nội bộ.
    public static func origin(_ address: String, access: RemoteAccess) -> PeerOrigin {
        guard address.utf8.count <= maxAddressLength else {
            return .outside
        }
        if access.enabled, !access.ranges.isEmpty {
            guard let value = NetworkAddress(bareAddress(address)) else {
                return .outside
            }
            if access.ranges.contains(where: { $0.contains(value) }) {
                return .remote
            }
        }
        return isLocal(address) ? .local : .outside
    }
}
