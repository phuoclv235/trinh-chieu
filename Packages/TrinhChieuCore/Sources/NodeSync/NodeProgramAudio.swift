import Foundation

// Tệp nguy hiểm: sự kiện `programAudio`, giá trị `audioSource` của `config`, đường `GET /node/program-audio`, trường
// `programAudio` của báo cáo và thân bản ghi tiếng ở đây là hợp đồng giữa máy chủ và máy con (TM.15,
// `plans/giai-doan-2b/`). Thêm vào kiểu tương thích ngược: máy con bản cũ bỏ sự kiện lạ và đọc `audio` như trước, không
// tăng `NodeProtocolVersion.current`. Đổi tên hay nghĩa thì tăng và sửa `docs/giao-thuc-may-con.md`.

/// "Tiếng trên máy con" (TM.15, trường `audioSource` của ``NodeOptions``). Hai lựa chọn có tiếng loại trừ nhau: tiếng
/// clip và nhạc nền đã nằm trong bản trộn chương trình, phát cả hai là nghe hai lần.
public enum NodeAudioSource: String, Sendable, Hashable, Codable, CaseIterable {
    /// Im.
    case off
    /// Máy con tự phát tiếng video, clip và nhạc nền từ tệp đã chép (TM.7, TM.13).
    case local
    /// Tiếng chương trình máy chủ thu từ bàn trộn rồi gửi sang.
    case program
}

/// Sự kiện `programAudio` (TM.15): máy chủ có đang gửi tiếng chương trình không, và định dạng luồng. Trạng thái đầy đủ,
/// thay bản trước. Đọc khoan dung: `on` thiếu hay hỏng là tắt, trường khác về mặc định.
public struct NodeProgramAudio: Sendable, Hashable, Codable {
    /// Đường máy con mở để nhận luồng.
    public static let path = "/node/program-audio"
    public static let aacCodec = "aac"
    public static let defaultDelayMs = 200
    /// Khoảng độ trễ phát máy con chấp nhận (mili giây, mục 4.2).
    public static let delayRangeMs = 80...3000
    public static let off = NodeProgramAudio(on: false)

    public var on: Bool
    public var codec: String
    public var sampleRate: Int
    public var channels: Int
    public var bitrate: Int
    /// Độ trễ phát máy chủ đề nghị. Giữ nguyên số nhận được; bộ phát dùng ``playbackDelay`` (đã kẹp).
    public var delayMs: Int

    public init(
        on: Bool, codec: String = NodeProgramAudio.aacCodec, sampleRate: Int = 48_000, channels: Int = 2,
        bitrate: Int = 256_000, delayMs: Int = NodeProgramAudio.defaultDelayMs
    ) {
        self.on = on
        self.codec = codec
        self.sampleRate = sampleRate
        self.channels = channels
        self.bitrate = bitrate
        self.delayMs = delayMs
    }

    /// Độ trễ phát (giây), kẹp trong ``delayRangeMs``.
    public var playbackDelay: TimeInterval {
        let range = Self.delayRangeMs
        return TimeInterval(min(max(delayMs, range.lowerBound), range.upperBound)) / 1000
    }

    /// Độ trễ phát khi máy con đang có độ trễ chung `playout` (giây, ``NodeClient/playoutDelay(now:)``, TM.16): theo đúng
    /// giá trị đang trượt để tiếng và hình đi cùng nhau. `playout` bằng 0 (mạng nội bộ) thì theo `delayMs`.
    public func playbackDelay(playout: TimeInterval) -> TimeInterval {
        guard playout.isFinite, playout > 0 else {
            return playbackDelay
        }
        let range = Self.delayRangeMs
        return min(max(playout, TimeInterval(range.lowerBound) / 1000), TimeInterval(range.upperBound) / 1000)
    }

    /// Máy con này giải mã được luồng (codec lạ của máy chủ bản sau thì không mở đường).
    public var isPlayable: Bool { on && codec == Self.aacCodec }

    private enum CodingKeys: String, CodingKey {
        case on
        case codec
        case sampleRate
        case channels
        case bitrate
        case delayMs
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys, _ fallback: Int) -> Int {
            ((try? container.decodeIfPresent(Int.self, forKey: key)) ?? nil) ?? fallback
        }
        let on = ((try? container.decodeIfPresent(Bool.self, forKey: .on)) ?? nil) ?? false
        let codec = ((try? container.decodeIfPresent(String.self, forKey: .codec)) ?? nil) ?? Self.aacCodec
        self.init(
            on: on, codec: codec, sampleRate: number(.sampleRate, 48_000), channels: number(.channels, 2),
            bitrate: number(.bitrate, 256_000), delayMs: number(.delayMs, Self.defaultDelayMs))
    }
}

/// Tình trạng phát tiếng chương trình máy con gửi trong báo cáo (trường tuỳ chọn `programAudio` của ``NodeReport``).
public struct NodeProgramAudioReport: Sendable, Hashable, Codable {
    public enum State: String, Sendable, Hashable, Codable, CaseIterable {
        case playing
        /// Đáng lẽ có tiếng mà đang im (chưa nối được, hết đệm).
        case silent
        /// Không ở chế độ nhận tiếng chương trình, hay máy chủ đang tắt gửi.
        case off
        /// Không có thiết bị tiếng ra.
        case noDevice
    }

    public var state: State
    /// Mức đệm hiện tại (mili giây).
    public var bufferMs: Int
    /// Số lần hết đệm trong 60 giây gần nhất.
    public var underruns: Int

    public init(state: State, bufferMs: Int = 0, underruns: Int = 0) {
        self.state = state
        self.bufferMs = max(bufferMs, 0)
        self.underruns = max(underruns, 0)
    }

    private enum CodingKeys: String, CodingKey {
        case state
        case bufferMs
        case underruns
    }

    /// `state` lạ hay thiếu thì hỏng cả trường (``NodeReport`` coi như không có); số hỏng về 0.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            state: try container.decode(State.self, forKey: .state),
            bufferMs: ((try? container.decodeIfPresent(Int.self, forKey: .bufferMs)) ?? nil) ?? 0,
            underruns: ((try? container.decodeIfPresent(Int.self, forKey: .underruns)) ?? nil) ?? 0)
    }
}

// MARK: - Bản ghi

/// Loại bản ghi của luồng `GET /node/program-audio`. Phần đầu 14 byte là của ``NodeInputRecord`` (TM.9); số loại là của
/// riêng luồng này.
public enum NodeProgramAudioRecordType: UInt8, Sendable, Hashable, CaseIterable {
    /// ``NodeProgramAudioConfig``: đứng đầu luồng và mỗi khi bộ nén mở lại (`sampleIndex` đếm lại từ 0).
    case config = 1
    /// ``NodeProgramAudioFrame``.
    case frame = 2
    /// Nhịp: không thân, mỗi 2 giây khi không có khung.
    case heartbeat = 3
    /// Đứt quãng: không thân. Máy chủ vừa bỏ khung hay bộ thu vừa chạy lại: máy con xoá bộ đệm, neo lại mốc.
    case gap = 4
}

/// Thân bản ghi cấu hình: `version` (1 byte) · `sampleRate` (4) · `channels` (1) · `frameSamples` (2) ·
/// `codecDelaySamples` (2) · độ dài (2) + AudioSpecificConfig của AAC. Số nguyên big-endian.
public struct NodeProgramAudioConfig: Sendable, Hashable {
    public static let version: UInt8 = 1
    /// Trễ bộ nén AAC quen dùng (mẫu) khi không đọc được trễ thật.
    public static let defaultCodecDelaySamples = 2112
    /// AudioSpecificConfig của AAC-LC 48 kHz stereo.
    public static let aacLC48kStereo = Data([0x11, 0x90])
    static let headerSize = 12

    public var sampleRate: Int
    public var channels: Int
    public var frameSamples: Int
    public var codecDelaySamples: Int
    public var specificConfig: Data

    public init(
        sampleRate: Int = 48_000, channels: Int = 2, frameSamples: Int = 1024,
        codecDelaySamples: Int = NodeProgramAudioConfig.defaultCodecDelaySamples,
        specificConfig: Data = NodeProgramAudioConfig.aacLC48kStereo
    ) {
        self.sampleRate = sampleRate
        self.channels = channels
        self.frameSamples = frameSamples
        self.codecDelaySamples = codecDelaySamples
        self.specificConfig = specificConfig
    }

    var isValid: Bool {
        (8000...192_000).contains(sampleRate) && (1...8).contains(channels) && (1...8192).contains(frameSamples)
            && (0...0xFFFF).contains(codecDelaySamples) && (1...1024).contains(specificConfig.count)
    }

    /// `nil` khi có số ngoài khoảng hợp lệ.
    public func encoded() -> Data? {
        guard isValid else {
            return nil
        }
        var data = Data([Self.version])
        NodeInputRecordWriter.appendBigEndian(UInt32(sampleRate), to: &data)
        data.append(UInt8(channels))
        NodeInputRecordWriter.appendBigEndian(UInt16(frameSamples), to: &data)
        NodeInputRecordWriter.appendBigEndian(UInt16(codecDelaySamples), to: &data)
        NodeInputRecordWriter.appendBigEndian(UInt16(specificConfig.count), to: &data)
        data.append(specificConfig)
        return data
    }

    /// Đọc thân; cụt, thừa byte, phiên bản lạ hay số ngoài khoảng thì `nil`.
    public init?(payload: Data) {
        let data = Data(payload)
        guard data.count >= Self.headerSize, data[0] == Self.version else {
            return nil
        }
        let length = Int(NodeInputRecordParser.readBigEndian(UInt16.self, data, at: 10))
        guard data.count == Self.headerSize + length else {
            return nil
        }
        self.init(
            sampleRate: Int(NodeInputRecordParser.readBigEndian(UInt32.self, data, at: 1)),
            channels: Int(data[5]),
            frameSamples: Int(NodeInputRecordParser.readBigEndian(UInt16.self, data, at: 6)),
            codecDelaySamples: Int(NodeInputRecordParser.readBigEndian(UInt16.self, data, at: 8)),
            specificConfig: Data(data[Self.headerSize...]))
        guard isValid else {
            return nil
        }
    }
}

/// Một khung tiếng: `sampleIndex` (8 byte, số thứ tự mẫu đầu tiên của khung, đếm liên tục từ lúc bộ nén mở) + một gói
/// AAC thô.
public struct NodeProgramAudioFrame: Sendable, Hashable {
    /// Trần `sampleIndex` (thừa cho nghìn năm), để cộng trừ không tràn số khi gặp dữ liệu hỏng.
    static let maxSampleIndex: Int64 = 1 << 48

    public var sampleIndex: Int64
    /// Giờ máy chủ (mili giây từ 1970) lúc mẫu đầu tiên của khung được thu.
    public var pts: UInt64
    public var packet: Data

    public init(sampleIndex: Int64, pts: UInt64, packet: Data) {
        self.sampleIndex = sampleIndex
        self.pts = pts
        self.packet = packet
    }
}

/// Một bản ghi tiếng đã đọc.
public enum NodeProgramAudioPacket: Sendable, Hashable {
    case config(NodeProgramAudioConfig)
    case frame(NodeProgramAudioFrame)
    case heartbeat
    case gap
}

/// Dựng và đọc bản ghi tiếng trên khuôn ``NodeInputRecord``.
public enum NodeProgramAudioRecord {
    public static let contentType = "application/x-trinhchieu-audio"
    /// Trần thân; quá là luồng hỏng (khung AAC thật dưới 2 KB).
    public static let maxPayload = 64 * 1024
    /// Máy chủ gửi nhịp khi không có khung chừng này giây.
    public static let heartbeatInterval: TimeInterval = 2

    /// Bộ đọc của TM.9 với loại bản ghi và trần thân của luồng tiếng.
    public static func makeParser() -> NodeInputRecordParser {
        NodeInputRecordParser(
            knownTypes: Set(NodeProgramAudioRecordType.allCases.map(\.rawValue)), maxPayload: maxPayload)
    }

    /// `nil` khi cấu hình có số ngoài khoảng hợp lệ.
    public static func config(_ value: NodeProgramAudioConfig, pts: UInt64) -> NodeInputRecord? {
        value.encoded().map {
            NodeInputRecord(rawType: NodeProgramAudioRecordType.config.rawValue, pts: pts, payload: $0)
        }
    }

    /// `nil` khi gói rỗng, quá trần hay `sampleIndex` ngoài khoảng.
    public static func frame(_ value: NodeProgramAudioFrame) -> NodeInputRecord? {
        guard !value.packet.isEmpty, value.packet.count <= maxPayload - 8,
            (0...NodeProgramAudioFrame.maxSampleIndex).contains(value.sampleIndex)
        else {
            return nil
        }
        var payload = Data(capacity: 8 + value.packet.count)
        NodeInputRecordWriter.appendBigEndian(UInt64(value.sampleIndex), to: &payload)
        payload.append(value.packet)
        return NodeInputRecord(rawType: NodeProgramAudioRecordType.frame.rawValue, pts: value.pts, payload: payload)
    }

    public static func heartbeat(pts: UInt64) -> NodeInputRecord {
        NodeInputRecord(rawType: NodeProgramAudioRecordType.heartbeat.rawValue, pts: pts)
    }

    public static func gap(pts: UInt64) -> NodeInputRecord {
        NodeInputRecord(rawType: NodeProgramAudioRecordType.gap.rawValue, pts: pts)
    }

    /// Đọc thân theo loại; loại lạ hay thân hỏng thì `nil`.
    public static func decode(_ record: NodeInputRecord) -> NodeProgramAudioPacket? {
        switch NodeProgramAudioRecordType(rawValue: record.rawType) {
        case .config:
            return NodeProgramAudioConfig(payload: record.payload).map { .config($0) }
        case .frame:
            guard record.payload.count > 8 else {
                return nil
            }
            let payload = Data(record.payload)
            let index = NodeInputRecordParser.readBigEndian(UInt64.self, payload, at: 0)
            guard index <= UInt64(NodeProgramAudioFrame.maxSampleIndex) else {
                return nil
            }
            return .frame(
                NodeProgramAudioFrame(sampleIndex: Int64(index), pts: record.pts, packet: Data(payload[8...])))
        case .heartbeat:
            return .heartbeat
        case .gap:
            return .gap
        case nil:
            return nil
        }
    }
}
