import Foundation

// Tệp nguy hiểm: định dạng bản ghi của `GET /node/input/<InputSourceID>` (TM.9) là hợp đồng giữa máy chủ và máy con
// (hai máy có thể khác bản). Đổi nghĩa một trường thì tăng `NodeProtocolVersion.current` và sửa
// `docs/giao-thuc-may-con.md` mục "Chuyển tiếp Nguồn vào"; thêm loại bản ghi mới thì không cần (bên nhận bỏ loại lạ).

/// Loại bản ghi của luồng Nguồn vào (TM.9).
public enum NodeInputRecordType: UInt8, Sendable, Hashable {
    /// Bộ tham số H.264 (SPS, PPS) kèm rộng, cao (``NodeInputConfig``). Luôn đứng trước khung khoá đầu tiên và mỗi khi
    /// cỡ hình đổi.
    case config = 1
    /// Một đơn vị truy cập H.264 dạng AVCC (mỗi NAL có tiền tố độ dài 4 byte).
    case frame = 2
    /// Nhịp: không thân, mỗi 2 giây khi nguồn đứng hình, để máy con biết đường còn sống.
    case heartbeat = 3
}

/// Một bản ghi của luồng `application/x-trinhchieu-input` (TM.9). Trên dây (số nguyên big-endian): `type` (1 byte),
/// `flags` (1 byte, bit 0 là khung khoá), `pts` (8 byte, mili giây theo đồng hồ máy chủ), `length` (4 byte), `payload`.
public struct NodeInputRecord: Sendable, Hashable {
    /// Số byte phần đầu.
    public static let headerSize = 14
    /// Thân lớn nhất hợp lệ; quá thì luồng coi là hỏng (đóng và nối lại).
    public static let maxPayload = 4 * 1024 * 1024
    /// Bit 0 của `flags`.
    public static let keyFrameFlag: UInt8 = 0x01
    /// Loại bản ghi cấu hình HEVC của hồ sơ `far` (TM.17): thân như ``NodeInputConfig`` với đúng ba bộ tham số VPS, SPS,
    /// PPS. Là hằng số chứ chưa là một `case` của ``NodeInputRecordType``: `NodeInputDecoder` của ứng dụng xét đủ các
    /// `case`, thêm vào thì ứng dụng không dựng được trước khi PR 2 dạy nó giải nén HEVC.
    public static let configHEVCType: UInt8 = 5
    /// Kiểu nội dung của luồng.
    public static let contentType = "application/x-trinhchieu-input"

    /// Giá trị thô: bên đọc giữ cả loại lạ để test, ``NodeInputRecordParser`` thì bỏ qua chúng.
    public var rawType: UInt8
    public var flags: UInt8
    /// Mili giây theo đồng hồ máy chủ.
    public var pts: UInt64
    public var payload: Data

    public init(rawType: UInt8, flags: UInt8 = 0, pts: UInt64, payload: Data = Data()) {
        self.rawType = rawType
        self.flags = flags
        self.pts = pts
        self.payload = payload
    }

    public init(type: NodeInputRecordType, isKeyFrame: Bool = false, pts: UInt64, payload: Data = Data()) {
        self.init(rawType: type.rawValue, flags: isKeyFrame ? Self.keyFrameFlag : 0, pts: pts, payload: payload)
    }

    public var type: NodeInputRecordType? { NodeInputRecordType(rawValue: rawType) }
    public var isKeyFrame: Bool { flags & Self.keyFrameFlag != 0 }
    /// Bản ghi cấu hình, H.264 hay HEVC.
    public var isConfig: Bool { type == .config || rawType == Self.configHEVCType }

    /// Bản ghi cấu hình.
    public static func config(_ value: NodeInputConfig, pts: UInt64) -> NodeInputRecord? {
        guard let payload = value.encoded() else {
            return nil
        }
        return NodeInputRecord(type: .config, pts: pts, payload: payload)
    }

    /// Bản ghi cấu hình HEVC (TM.17); `nil` khi không đúng ba bộ tham số VPS, SPS, PPS hay cỡ ngoài khoảng.
    public static func configHEVC(_ value: NodeInputConfig, pts: UInt64) -> NodeInputRecord? {
        guard value.isHEVC, let payload = value.encoded() else {
            return nil
        }
        return NodeInputRecord(rawType: configHEVCType, pts: pts, payload: payload)
    }

    public static func heartbeat(pts: UInt64) -> NodeInputRecord {
        NodeInputRecord(type: .heartbeat, pts: pts)
    }
}

/// Ghi bản ghi ra byte.
public enum NodeInputRecordWriter {
    /// `nil` khi thân quá ``NodeInputRecord/maxPayload`` (bên đọc sẽ coi là hỏng, nên không gửi).
    public static func encode(_ record: NodeInputRecord) -> Data? {
        guard record.payload.count <= NodeInputRecord.maxPayload else {
            return nil
        }
        var data = Data(capacity: NodeInputRecord.headerSize + record.payload.count)
        data.append(record.rawType)
        data.append(record.flags)
        appendBigEndian(record.pts, to: &data)
        appendBigEndian(UInt32(record.payload.count), to: &data)
        data.append(record.payload)
        return data
    }

    static func appendBigEndian<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) }
    }
}

/// Đọc luồng bản ghi cắt ở bất kỳ đâu. Loại lạ bị bỏ qua theo `length` (không giữ thân trong bộ nhớ); `length` quá
/// ``NodeInputRecord/maxPayload`` thì bộ đọc hỏng hẳn (``isBroken``): bên gọi đóng luồng và nối lại. Không ném lỗi.
public struct NodeInputRecordParser: Sendable {
    private var buffer = Data()
    /// Số byte thân của một bản ghi loại lạ còn phải bỏ.
    private var skipping = 0
    public private(set) var isBroken = false
    /// Số bản ghi loại lạ đã bỏ.
    public private(set) var skippedRecords = 0
    private let knownTypes: Set<UInt8>
    private let maxPayload: Int

    /// Luồng Nguồn vào (TM.9).
    public init() {
        self.init(
            knownTypes: Set([NodeInputRecordType.config, .frame, .heartbeat].map(\.rawValue)),
            maxPayload: NodeInputRecord.maxPayload)
    }

    /// Luồng Nguồn vào theo hồ sơ (TM.17): chỉ hồ sơ `far` biết cấu hình HEVC, hồ sơ `lan` bỏ loại đó như loại lạ.
    public init(profile: NodeInputProfile) {
        var types = Set([NodeInputRecordType.config, .frame, .heartbeat].map(\.rawValue))
        if profile == .far {
            types.insert(NodeInputRecord.configHEVCType)
        }
        self.init(knownTypes: types, maxPayload: NodeInputRecord.maxPayload)
    }

    /// Luồng khác dùng chung phần đầu bản ghi (tiếng chương trình, TM.15): loại đã biết và trần thân riêng.
    init(knownTypes: Set<UInt8>, maxPayload: Int) {
        self.knownTypes = knownTypes
        self.maxPayload = maxPayload
    }

    /// Byte đang giữ chờ đủ một bản ghi.
    public var bufferedBytes: Int { buffer.count }

    /// Đưa thêm byte; trả các bản ghi đủ (loại đã biết), theo thứ tự.
    public mutating func feed(_ bytes: Data) -> [NodeInputRecord] {
        guard !isBroken else {
            return []
        }
        var input = bytes[...]
        if skipping > 0 {
            let dropped = min(skipping, input.count)
            skipping -= dropped
            input = input.dropFirst(dropped)
        }
        buffer.append(contentsOf: input)
        var records: [NodeInputRecord] = []
        var offset = 0
        let count = buffer.count
        while count - offset >= NodeInputRecord.headerSize {
            let base = buffer.startIndex + offset
            let rawType = buffer[base]
            let flags = buffer[base + 1]
            let pts = Self.readBigEndian(UInt64.self, buffer, at: base + 2)
            let length = Int(Self.readBigEndian(UInt32.self, buffer, at: base + 10))
            guard length <= maxPayload else {
                isBroken = true
                buffer = Data()
                return records
            }
            let bodyStart = offset + NodeInputRecord.headerSize
            guard knownTypes.contains(rawType) else {
                // Loại lạ (máy chủ mới hơn): bỏ thân, kể cả phần chưa tới.
                skippedRecords += 1
                let available = count - bodyStart
                if available >= length {
                    offset = bodyStart + length
                    continue
                }
                skipping = length - available
                offset = count
                break
            }
            guard count - bodyStart >= length else {
                break
            }
            let start = buffer.startIndex + bodyStart
            let payload = Data(buffer[start..<(start + length)])
            records.append(NodeInputRecord(rawType: rawType, flags: flags, pts: pts, payload: payload))
            offset = bodyStart + length
        }
        if offset > 0 {
            buffer = Data(buffer.dropFirst(offset))
        }
        return records
    }

    static func readBigEndian<T: FixedWidthInteger>(_ type: T.Type, _ data: Data, at index: Data.Index) -> T {
        var value: T = 0
        for position in 0..<MemoryLayout<T>.size {
            value = (value << 8) | T(data[index + position])
        }
        return value
    }
}

/// Thân bản ghi cấu hình: rộng (2 byte), cao (2 byte), số bộ tham số (1 byte), rồi từng bộ tham số dạng độ dài 2 byte
/// + dữ liệu (SPS trước, PPS sau, đúng thứ tự `CMVideoFormatDescriptionGetH264ParameterSetAtIndex`).
public struct NodeInputConfig: Sendable, Hashable {
    /// Số bộ tham số tối đa (H.264 thường 2: SPS, PPS).
    public static let maxParameterSets = 8

    public var width: Int
    public var height: Int
    public var parameterSets: [Data]

    public init(width: Int, height: Int, parameterSets: [Data]) {
        self.width = width
        self.height = height
        self.parameterSets = parameterSets
    }

    /// `nil` khi cỡ ngoài 1...65535, không có hay quá nhiều bộ tham số, hay một bộ rỗng hay quá 65535 byte.
    public func encoded() -> Data? {
        guard (1...0xFFFF).contains(width), (1...0xFFFF).contains(height), !parameterSets.isEmpty,
            parameterSets.count <= Self.maxParameterSets,
            parameterSets.allSatisfy({ !$0.isEmpty && $0.count <= 0xFFFF })
        else {
            return nil
        }
        var data = Data()
        NodeInputRecordWriter.appendBigEndian(UInt16(width), to: &data)
        NodeInputRecordWriter.appendBigEndian(UInt16(height), to: &data)
        data.append(UInt8(parameterSets.count))
        for set in parameterSets {
            NodeInputRecordWriter.appendBigEndian(UInt16(set.count), to: &data)
            data.append(set)
        }
        return data
    }

    /// Đọc thân; hỏng (cụt, thừa byte, cỡ 0, bộ rỗng) thì `nil`.
    public init?(payload: Data) {
        let data = Data(payload)
        guard data.count >= 5 else {
            return nil
        }
        let width = Int(NodeInputRecordParser.readBigEndian(UInt16.self, data, at: 0))
        let height = Int(NodeInputRecordParser.readBigEndian(UInt16.self, data, at: 2))
        let count = Int(data[4])
        guard width > 0, height > 0, count > 0, count <= Self.maxParameterSets else {
            return nil
        }
        var offset = 5
        var sets: [Data] = []
        for _ in 0..<count {
            guard data.count - offset >= 2 else {
                return nil
            }
            let length = Int(NodeInputRecordParser.readBigEndian(UInt16.self, data, at: offset))
            offset += 2
            guard length > 0, data.count - offset >= length else {
                return nil
            }
            sets.append(Data(data[offset..<(offset + length)]))
            offset += length
        }
        guard offset == data.count else {
            return nil
        }
        self.init(width: width, height: height, parameterSets: sets)
    }

    /// Đọc thân bản ghi ``NodeInputRecord/configHEVCType`` (TM.17); `nil` khi hỏng như ``init(payload:)``, không đúng ba bộ
    /// VPS, SPS, PPS theo thứ tự, hay cỡ hình ngoài khoảng máy con chịu được.
    public init?(hevcPayload: Data) {
        self.init(payload: hevcPayload)
        guard isHEVC else {
            return nil
        }
    }

    /// Ba bộ tham số HEVC đúng loại NAL (6 bit sau bit đầu) và thứ tự, cỡ hình trong 16...4096.
    var isHEVC: Bool {
        let types = parameterSets.map { ($0.first ?? 0) >> 1 & 0x3F }
        return types == [32, 33, 34] && NodeUplinkBudget.dimensions.contains(width)
            && NodeUplinkBudget.dimensions.contains(height)
    }
}

/// Hàm thuần cho H.264: đổi tiền tố độ dài NAL về 4 byte (VideoToolbox có thể ra 1, 2 hay 4), đổi Annex B sang AVCC,
/// tách NAL để soát.
public enum NodeH264 {
    /// Loại NAL của lát IDR (khung khoá).
    public static let idrNALType: UInt8 = 5

    /// Tách các NAL của một đơn vị truy cập có tiền tố độ dài `headerLength` byte (1, 2 hay 4). `nil` khi cụt, NAL
    /// rỗng hay độ dài tiền tố lạ.
    public static func nalUnits(_ data: Data, headerLength: Int = 4) -> [Data]? {
        guard [1, 2, 4].contains(headerLength) else {
            return nil
        }
        let bytes = Data(data)
        var units: [Data] = []
        var offset = 0
        while offset < bytes.count {
            guard bytes.count - offset >= headerLength else {
                return nil
            }
            var length = 0
            for position in 0..<headerLength {
                length = (length << 8) | Int(bytes[offset + position])
            }
            offset += headerLength
            guard length > 0, bytes.count - offset >= length else {
                return nil
            }
            units.append(Data(bytes[offset..<(offset + length)]))
            offset += length
        }
        return units
    }

    /// Ghép các NAL thành AVCC tiền tố 4 byte.
    public static func avcc(_ units: [Data]) -> Data {
        var data = Data()
        for unit in units where !unit.isEmpty {
            NodeInputRecordWriter.appendBigEndian(UInt32(unit.count), to: &data)
            data.append(unit)
        }
        return data
    }

    /// Đổi tiền tố `headerLength` byte thành 4 byte; đã là 4 thì soát và trả nguyên. `nil` khi hỏng.
    public static func normalized(_ data: Data, headerLength: Int) -> Data? {
        guard let units = nalUnits(data, headerLength: headerLength), !units.isEmpty else {
            return nil
        }
        return headerLength == 4 ? Data(data) : avcc(units)
    }

    /// Tách Annex B (mã bắt đầu `00 00 01` hay `00 00 00 01`) thành NAL. Byte trước mã bắt đầu đầu tiên bị bỏ.
    public static func annexBUnits(_ data: Data) -> [Data] {
        let bytes = [UInt8](data)
        var starts: [(index: Int, codeLength: Int)] = []
        var index = 0
        while index + 2 < bytes.count {
            if bytes[index] == 0, bytes[index + 1] == 0, bytes[index + 2] == 1 {
                let longCode = index > 0 && bytes[index - 1] == 0
                starts.append((longCode ? index - 1 : index, longCode ? 4 : 3))
                index += 3
            } else {
                index += 1
            }
        }
        var units: [Data] = []
        for (position, start) in starts.enumerated() {
            let from = start.index + start.codeLength
            let to = position + 1 < starts.count ? starts[position + 1].index : bytes.count
            if to > from {
                units.append(Data(bytes[from..<to]))
            }
        }
        return units
    }

    /// Annex B sang AVCC tiền tố 4 byte.
    public static func annexBToAVCC(_ data: Data) -> Data {
        avcc(annexBUnits(data))
    }

    /// Đơn vị truy cập AVCC (tiền tố 4 byte) có lát IDR.
    public static func containsIDR(_ data: Data) -> Bool {
        nalUnits(data)?.contains { ($0.first ?? 0) & 0x1F == idrNALType } ?? false
    }
}
