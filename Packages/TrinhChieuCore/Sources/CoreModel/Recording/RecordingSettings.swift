import Foundation

/// Cài đặt ghi hình (TG.1), lưu trong cài đặt ứng dụng của máy. Giải mã khoan dung: trường thiếu hay lạ về mặc định.
public struct RecordingSettings: Sendable, Hashable, Codable {
    /// Bộ mã hoá hình.
    public enum Codec: String, Sendable, Hashable, Codable, CaseIterable {
        /// H.264 High, mở và dựng được ở mọi máy.
        case h264
        /// HEVC, nhỏ hơn khoảng một phần ba.
        case hevc
    }

    /// Nguồn tiếng của bản ghi.
    public enum AudioSource: Sendable, Hashable, Codable {
        /// Dùng chung bộ thu "Tiếng gửi lên Zoom" (bản trộn của Wing).
        case sameAsZoomSend
        /// Một thiết bị riêng, cặp kênh bắt đầu từ `firstChannel` (1 là kênh đầu).
        case device(uid: String, firstChannel: Int)
        /// Không ghi tiếng.
        case none

        private enum CodingKeys: String, CodingKey {
            case type
            case uid
            case firstChannel
        }

        private enum Tag: String, Codable {
            case sameAsZoomSend
            case device
            case none
        }

        /// Loại lạ hay thiết bị thiếu mã: về ``sameAsZoomSend``. Kênh nhỏ hơn 1 về 1.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            switch try? container.decode(Tag.self, forKey: .type) {
            case .device?:
                guard let uid = try? container.decode(String.self, forKey: .uid), !uid.isEmpty else {
                    self = .sameAsZoomSend
                    return
                }
                let channel = (try? container.decodeIfPresent(Int.self, forKey: .firstChannel)) ?? 1
                self = .device(uid: uid, firstChannel: max(1, channel))
            case .none?:
                self = .none
            default:
                self = .sameAsZoomSend
            }
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .sameAsZoomSend:
                try container.encode(Tag.sameAsZoomSend, forKey: .type)
            case .device(let uid, let firstChannel):
                try container.encode(Tag.device, forKey: .type)
                try container.encode(uid, forKey: .uid)
                try container.encode(firstChannel, forKey: .firstChannel)
            case .none:
                try container.encode(Tag.none, forKey: .type)
            }
        }
    }

    /// Vai đầu ra được ghi: `.broadcast` ("Hình gửi Zoom", mặc định) hoặc `.program` ("Màn LED").
    public var target: OutputTarget
    /// 25 hoặc 30 khung mỗi giây.
    public var frameRate: Int
    public var codec: Codec
    /// Thư mục ghi người dùng chọn; `nil` là thư mục mặc định (`~/Movies/TrinhChieu/`). Đường dẫn của từng máy.
    public var folderPath: String?
    public var audio: AudioSource
    /// Dịch tiếng so với hình, kẹp trong ``audioOffsetRange``.
    public var audioOffsetMilliseconds: Int

    public static let frameRates: Set<Int> = [25, 30]
    public static let defaultFrameRate = 30
    public static let audioOffsetRange = -500...500
    /// Cỡ hình của bản ghi.
    public static let pixelSize = PixelSize(width: 1920, height: 1080)
    public static let audioBitsPerSecond = 192_000
    /// Phần chứa (hộp `.mov`, đoạn phân mảnh) ước thêm 5%.
    public static let containerOverhead = 1.05

    public init(
        target: OutputTarget = .broadcast, frameRate: Int = RecordingSettings.defaultFrameRate,
        codec: Codec = .h264, folderPath: String? = nil, audio: AudioSource = .sameAsZoomSend,
        audioOffsetMilliseconds: Int = 0
    ) {
        self.target = target == .stage ? .broadcast : target
        self.frameRate = Self.frameRates.contains(frameRate) ? frameRate : Self.defaultFrameRate
        self.codec = codec
        let trimmed = folderPath?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.folderPath = trimmed?.isEmpty == false ? trimmed : nil
        self.audio = audio
        self.audioOffsetMilliseconds = min(
            max(audioOffsetMilliseconds, Self.audioOffsetRange.lowerBound), Self.audioOffsetRange.upperBound)
    }

    /// Tốc độ hình: H.264 12 Mbps, HEVC 8 Mbps.
    public var videoBitsPerSecond: Int {
        codec == .hevc ? 8_000_000 : 12_000_000
    }

    /// Byte mỗi giây ước tính: (hình + tiếng) / 8 × phần chứa. Không ghi tiếng thì chỉ hình.
    public var bytesPerSecond: Double {
        let audioBits = audio == .none ? 0 : Self.audioBitsPerSecond
        return Double(videoBitsPerSecond + audioBits) / 8 * Self.containerOverhead
    }

    private enum CodingKeys: String, CodingKey {
        case target
        case frameRate
        case codec
        case folderPath
        case audio
        case audioOffsetMilliseconds
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            target: (try? container.decodeIfPresent(OutputTarget.self, forKey: .target)) ?? .broadcast,
            frameRate: (try? container.decodeIfPresent(Int.self, forKey: .frameRate)) ?? Self.defaultFrameRate,
            codec: (try? container.decodeIfPresent(Codec.self, forKey: .codec)) ?? .h264,
            folderPath: (try? container.decodeIfPresent(String.self, forKey: .folderPath)) ?? nil,
            audio: (try? container.decodeIfPresent(AudioSource.self, forKey: .audio)) ?? .sameAsZoomSend,
            audioOffsetMilliseconds: (try? container.decodeIfPresent(Int.self, forKey: .audioOffsetMilliseconds))
                ?? 0)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(target, forKey: .target)
        try container.encode(frameRate, forKey: .frameRate)
        try container.encode(codec, forKey: .codec)
        try container.encodeIfPresent(folderPath, forKey: .folderPath)
        try container.encode(audio, forKey: .audio)
        try container.encode(audioOffsetMilliseconds, forKey: .audioOffsetMilliseconds)
    }
}
