import Foundation

/// Gói sACN (ANSI E1.31-2018, "Lightweight streaming protocol for transport of DMX512 using ACN").
///
/// Ba tầng: gốc (Root Layer, mục 5), khung (Framing Layer, mục 6), DMP (mục 7). Độ dài gói = 126 + số kênh.
public enum SACNPacket {
    /// Cổng UDP của E1.31 (mục 9.3.1).
    public static let port: UInt16 = 5568
    /// Mức ưu tiên mặc định (mục 6.2.3).
    public static let defaultPriority: UInt8 = 100
    /// Tầng gốc: định danh gói ACN (mục 5.3).
    static let packetIdentifier: [UInt8] = [0x41, 0x53, 0x43, 0x2D, 0x45, 0x31, 0x2E, 0x31, 0x37, 0x00, 0x00, 0x00]
    /// VECTOR_ROOT_E131_DATA (mục 5.5, bảng 4-1).
    static let rootVector: UInt32 = 0x0000_0004
    /// VECTOR_E131_DATA_PACKET (mục 6.2.1).
    static let framingVector: UInt32 = 0x0000_0002
    /// VECTOR_DMP_SET_PROPERTY (mục 7.2).
    static let dmpVector: UInt8 = 0x02
    /// Kiểu địa chỉ và dữ liệu (mục 7.3).
    static let addressType: UInt8 = 0xA1
    /// Cờ "luồng kết thúc" trong Options (mục 6.2.6).
    public static let streamTerminatedFlag: UInt8 = 0x40

    /// Địa chỉ multicast của một đường: 239.255.<byte cao>.<byte thấp> (mục 9.3.1).
    public static func multicastAddress(universe: Int) -> String {
        let value = min(max(universe, 1), 63_999)
        return "239.255.\(value >> 8).\(value & 0xFF)"
    }

    /// Gói dữ liệu DMX.
    /// - Parameters:
    ///   - universe: 1...63999 (kẹp).
    ///   - cid: 16 byte định danh nguồn, cố định theo máy.
    ///   - sourceName: tên nguồn, cắt còn 63 byte UTF-8 (byte cuối là 0).
    ///   - slots: tới 512 kênh (thừa bị cắt).
    public static func data(
        universe: Int, sequence: UInt8, priority: UInt8 = defaultPriority, cid: [UInt8], sourceName: String,
        slots: [UInt8], terminated: Bool = false
    ) -> [UInt8] {
        let count = min(slots.count, 512)
        let total = 126 + count
        var packet = [UInt8]()
        packet.reserveCapacity(total)
        // Tầng gốc (mục 5).
        packet += be16(0x0010)  // Preamble Size
        packet += be16(0x0000)  // Post-amble Size
        packet += packetIdentifier
        packet += flagsAndLength(total - 16)
        packet += be32(rootVector)
        packet += fixed(cid, length: 16)
        // Tầng khung (mục 6).
        packet += flagsAndLength(total - 38)
        packet += be32(framingVector)
        packet += fixed(Array(sourceName.utf8.prefix(63)), length: 64)
        packet.append(min(priority, 200))
        packet += be16(0)  // Synchronization Address: không đồng bộ
        packet.append(sequence)
        packet.append(terminated ? streamTerminatedFlag : 0)
        packet += be16(UInt16(min(max(universe, 1), 63_999)))
        // Tầng DMP (mục 7).
        packet += flagsAndLength(total - 115)
        packet.append(dmpVector)
        packet.append(addressType)
        packet += be16(0x0000)  // First Property Address
        packet += be16(0x0001)  // Address Increment
        packet += be16(UInt16(count + 1))  // Property value count: mã bắt đầu + kênh
        packet.append(0x00)  // Mã bắt đầu DMX
        packet += slots.prefix(count)
        return packet
    }

    /// Số thứ tự kế tiếp: quay vòng 0...255 (mục 6.7.2).
    public static func nextSequence(_ value: UInt8) -> UInt8 { value &+ 1 }

    private static func flagsAndLength(_ length: Int) -> [UInt8] {
        be16(0x7000 | UInt16(length & 0x0FFF))
    }
}

/// Thông tin một bộ chuyển trả lời ArtPoll.
public struct ArtNetNodeInfo: Sendable, Hashable {
    public var ip: String
    public var shortName: String
    public var longName: String
    /// Port-Address (15 bit) của các cổng ra DMX.
    public var outputPortAddresses: [Int]
}

/// Gói Art-Net 4 (Artistic Licence, "Art-Net 4 Specification", bản 1.4).
public enum ArtNetPacket {
    /// Cổng UDP 0x1936.
    public static let port: UInt16 = 6454
    static let id: [UInt8] = Array("Art-Net".utf8) + [0]
    /// OpDmx 0x5000, OpPoll 0x2000, OpPollReply 0x2100 (bảng 1, ghi little-endian).
    static let opDmx: UInt16 = 0x5000
    static let opPoll: UInt16 = 0x2000
    static let opPollReply: UInt16 = 0x2100
    /// ProtVer 14.
    static let protocolVersion: UInt8 = 14
    /// Độ dài tối thiểu của ArtPollReply tới hết SwOut (mục ArtPollReply: SwOut ở byte 190...193).
    static let pollReplyMinimum = 194

    /// ArtDmx (mục ArtDmx). Độ dài dữ liệu chẵn, 2...512.
    /// - Parameter universe: Port-Address 15 bit 0...32767 (kẹp): Net bit 14...8, Sub-Net và Universe bit 7...0.
    public static func dmx(universe: Int, sequence: UInt8, physical: UInt8 = 0, slots: [UInt8]) -> [UInt8] {
        let portAddress = min(max(universe, 0), 32_767)
        var length = min(max(slots.count, 2), 512)
        if length % 2 == 1 { length += 1 }
        var packet = id
        packet += le16(opDmx)
        packet += [0, protocolVersion]  // ProtVerHi, ProtVerLo
        packet.append(sequence)
        packet.append(physical)
        packet.append(UInt8(portAddress & 0xFF))  // SubUni
        packet.append(UInt8((portAddress >> 8) & 0x7F))  // Net
        packet += be16(UInt16(length))  // LengthHi, Length
        packet += fixed(Array(slots.prefix(length)), length: length)
        return packet
    }

    /// ArtPoll tối thiểu (14 byte): bộ chuyển trả lời bằng ArtPollReply.
    public static func poll() -> [UInt8] {
        id + le16(opPoll) + [0, protocolVersion, 0x00, 0x00]  // Flags, DiagPriority
    }

    /// Số thứ tự kế tiếp: 1...255, bỏ 0 (0 nghĩa là tắt sắp thứ tự).
    public static func nextSequence(_ value: UInt8) -> UInt8 { value >= 255 ? 1 : value + 1 }

    /// Đọc ArtPollReply. Gói hỏng, cụt, sai mã, tên không kết thúc bằng 0 thì trả `nil`.
    public static func parsePollReply(_ bytes: [UInt8]) -> ArtNetNodeInfo? {
        guard bytes.count >= pollReplyMinimum, Array(bytes[0..<8]) == id,
            UInt16(bytes[8]) | UInt16(bytes[9]) << 8 == opPollReply
        else { return nil }
        guard let shortName = cString(bytes, from: 26, length: 18),
            let longName = cString(bytes, from: 44, length: 64)
        else { return nil }
        let ip = "\(bytes[10]).\(bytes[11]).\(bytes[12]).\(bytes[13])"
        let net = Int(bytes[18] & 0x7F)
        let sub = Int(bytes[19] & 0x0F)
        let ports = min(Int(bytes[173]), 4)
        var outputs: [Int] = []
        for index in 0..<ports where bytes[174 + index] & 0x80 != 0 {  // PortTypes bit 7: có cổng ra
            outputs.append(net << 8 | sub << 4 | Int(bytes[190 + index] & 0x0F))
        }
        return ArtNetNodeInfo(ip: ip, shortName: shortName, longName: longName, outputPortAddresses: outputs)
    }

    private static func cString(_ bytes: [UInt8], from start: Int, length: Int) -> String? {
        let field = bytes[start..<(start + length)]
        guard let end = field.firstIndex(of: 0) else { return nil }
        return String(decoding: bytes[start..<end], as: UTF8.self)
    }
}

/// Khung của ENTTEC DMX USB Pro ("DMX USB Pro Widget API Specification" 1.44).
public enum EnttecProPacket {
    static let start: UInt8 = 0x7E
    static let end: UInt8 = 0xE7
    /// Nhãn 6: "Output Only Send DMX Packet Request".
    static let sendDMXLabel: UInt8 = 6
    /// Thiết bị đòi ít nhất 24 kênh dữ liệu.
    public static let minimumSlots = 24

    /// Gói gửi DMX: 0x7E, nhãn, độ dài (LSB, MSB) gồm mã bắt đầu và kênh, mã bắt đầu 0, kênh, 0xE7.
    public static func sendDMX(slots: [UInt8]) -> [UInt8] {
        let count = min(max(slots.count, minimumSlots), 512)
        let length = count + 1
        var packet: [UInt8] = [start, sendDMXLabel, UInt8(length & 0xFF), UInt8(length >> 8), 0x00]
        packet += fixed(Array(slots.prefix(count)), length: count)
        packet.append(end)
        return packet
    }

    /// Nhãn 10: "Get Widget Serial Number Request" (không dữ liệu); dây trả lời cùng nhãn, 4 byte số máy dạng BCD, byte
    /// thấp trước. Dây đời cũ chưa ghi số máy trả `0x0FFFFFFF`.
    static let serialNumberLabel: UInt8 = 10
    static let unprogrammedSerial: [UInt8] = [0xFF, 0xFF, 0xFF, 0x0F]

    /// Gói hỏi số máy: 0x7E, nhãn 10, độ dài 0, 0xE7.
    public static func serialRequest() -> [UInt8] { [start, serialNumberLabel, 0, 0, end] }

    /// Tìm trong `bytes` gói trả lời số máy đầu tiên hợp lệ. Trả số máy (chữ số thập phân, bỏ số 0 đầu); dây chưa ghi
    /// số máy thì trả chuỗi rỗng (vẫn là dây ENTTEC). Cụt, rác, sai nhãn: `nil`.
    public static func parseSerialReply(_ bytes: [UInt8]) -> String? {
        var index = 0
        while index + 9 <= bytes.count {
            guard bytes[index] == start, bytes[index + 1] == serialNumberLabel, bytes[index + 2] == 4,
                bytes[index + 3] == 0, bytes[index + 8] == end
            else {
                index += 1
                continue
            }
            let data = Array(bytes[(index + 4)..<(index + 8)])
            if data == unprogrammedSerial { return "" }
            var digits = ""
            var valid = true
            for byte in data.reversed() {
                let high = byte >> 4
                let low = byte & 0x0F
                if high > 9 || low > 9 { valid = false }
                digits += "\(high)\(low)"
            }
            if valid {
                let trimmed = digits.drop { $0 == "0" }
                return trimmed.isEmpty ? "0" : String(trimmed)
            }
            index += 1
        }
        return nil
    }
}

@inline(__always) func be16(_ value: UInt16) -> [UInt8] { [UInt8(value >> 8), UInt8(value & 0xFF)] }
@inline(__always) func le16(_ value: UInt16) -> [UInt8] { [UInt8(value & 0xFF), UInt8(value >> 8)] }
@inline(__always) func be32(_ value: UInt32) -> [UInt8] {
    [UInt8(value >> 24), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
}

/// Cắt hoặc đệm 0 cho đúng `length` byte.
func fixed(_ bytes: [UInt8], length: Int) -> [UInt8] {
    if bytes.count >= length { return Array(bytes.prefix(length)) }
    return bytes + [UInt8](repeating: 0, count: length - bytes.count)
}
