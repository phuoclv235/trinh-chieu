import Foundation

/// Kiểu nối VISCA qua mạng (TV.4 mục 2).
public enum VISCATransport: String, Sendable, Hashable, Codable, CaseIterable {
    case udp, tcp
}

/// Kiểu khung tin VISCA qua mạng (TV.4 mục 2): có đầu 8 byte kiểu Sony (Sony, OBSBOT) hay lệnh VISCA thô
/// (PTZOptics và các máy cùng nền).
public enum VISCAFraming: String, Sendable, Hashable, Codable, CaseIterable {
    case sonyHeader, raw
}

/// Ba cấu hình chọn sẵn theo hãng ở Cài đặt › Thiết bị (TV.4 mục 4); "Tự nhập" là chọn riêng từng ô.
public enum VISCAProfile: String, Sendable, Hashable, CaseIterable, Identifiable {
    /// Sony, OBSBOT: UDP 52381, khung có đầu 8 byte.
    case sony
    /// PTZOptics qua TCP 5678, khung thô.
    case ptzOpticsTCP
    /// PTZOptics qua UDP 1259, khung thô.
    case ptzOpticsUDP

    public var id: String { rawValue }

    public var port: UInt16 {
        switch self {
        case .sony: ExternalDevice.defaultVISCAPort
        case .ptzOpticsTCP: 5678
        case .ptzOpticsUDP: 1259
        }
    }

    public var transport: VISCATransport {
        switch self {
        case .sony, .ptzOpticsUDP: .udp
        case .ptzOpticsTCP: .tcp
        }
    }

    public var framing: VISCAFraming {
        switch self {
        case .sony: .sonyHeader
        case .ptzOpticsTCP, .ptzOpticsUDP: .raw
        }
    }

    /// Đường nối tới `host` theo cấu hình này.
    public func link(host: String) -> ExternalDevice.Link {
        .visca(host: host, port: port, transport: transport, framing: framing)
    }

    /// Cấu hình khớp đúng cổng, kiểu nối, kiểu khung; `nil` là "Tự nhập".
    public static func matching(port: UInt16, transport: VISCATransport, framing: VISCAFraming) -> VISCAProfile? {
        allCases.first { $0.port == port && $0.transport == transport && $0.framing == framing }
    }
}

/// Lệnh camera PTZ (TV.4 mục 4). Số vị trí nhớ kẹp 0...127; tốc độ có dấu, 0 là dừng trục đó. Mã hoá thành byte ở
/// `ControlLink/VISCACodec`.
public enum VISCACommand: Sendable, Hashable, Codable {
    /// Gọi vị trí nhớ (`81 01 04 3F 02 pp FF`).
    case recallPreset(Int)
    /// Lưu vị trí hiện tại vào vị trí nhớ (`81 01 04 3F 01 pp FF`). Chỉ làm ở máy điều khiển (TV.4 mục 6).
    case savePreset(Int)
    /// Về giữa (`81 01 06 04 FF`).
    case home
    /// Quay (âm là sang trái), ngẩng (âm là cúi xuống). Độ lớn kẹp ``maxPanSpeed``, ``maxTiltSpeed``.
    case move(pan: Int, tilt: Int)
    /// Phóng (dương, tele) hay thu (âm, wide), độ lớn kẹp ``maxZoomSpeed``; 0 là dừng phóng.
    case zoom(speed: Int)
    /// Dừng quay, ngẩng và phóng.
    case stop

    public static let presetRange = 0...127
    public static let maxPanSpeed = 24
    public static let maxTiltSpeed = 20
    public static let maxZoomSpeed = 8

    /// Bản đã kẹp số vào khoảng hợp lệ (không bao giờ hỏng: VISCA không có lệnh "sai" từ phía Hệ thống).
    public var validated: VISCACommand {
        func clamp(_ value: Int, _ limit: Int) -> Int { min(max(value, -limit), limit) }
        switch self {
        case .recallPreset(let number):
            return .recallPreset(min(max(number, Self.presetRange.lowerBound), Self.presetRange.upperBound))
        case .savePreset(let number):
            return .savePreset(min(max(number, Self.presetRange.lowerBound), Self.presetRange.upperBound))
        case .move(let pan, let tilt):
            return .move(pan: clamp(pan, Self.maxPanSpeed), tilt: clamp(tilt, Self.maxTiltSpeed))
        case .zoom(let speed):
            return .zoom(speed: clamp(speed, Self.maxZoomSpeed))
        case .home, .stop:
            return self
        }
    }

    /// Lệnh an toàn cho remote web, OSC, Kết nối Claude (như chuyển trang): chỉ gọi vị trí nhớ và về giữa. Lưu vị trí
    /// nhớ, quay tay chỉ làm ở máy điều khiển (TV.4 mục 6).
    public var isRemoteSafe: Bool {
        switch self {
        case .recallPreset, .home: true
        case .savePreset, .move, .zoom, .stop: false
        }
    }

    /// Câu ngắn sau "Camera: ": "gọi vị trí nhớ 3", "về giữa".
    public var summary: String {
        switch validated {
        case .recallPreset(let number): return UIText.s("gọi vị trí nhớ %@", "\(number)")
        case .savePreset(let number): return UIText.s("lưu vị trí nhớ %@", "\(number)")
        case .home: return UIText.t("về giữa")
        case .move(let pan, let tilt):
            if pan == 0, tilt == 0 { return UIText.t("dừng") }
            return UIText.s("quay %@, ngẩng %@", "\(pan)", "\(tilt)")
        case .zoom(let speed):
            if speed == 0 { return UIText.t("dừng phóng") }
            return speed > 0 ? UIText.s("phóng tốc độ %@", "\(speed)") : UIText.s("thu tốc độ %@", "\(-speed)")
        case .stop: return UIText.t("dừng")
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type, number, pan, tilt, speed
    }

    private enum Kind: String, Codable {
        case recallPreset, savePreset, home, move, zoom, stop
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys) -> Int { ((try? container.decodeIfPresent(Int.self, forKey: key)) ?? nil) ?? 0 }
        switch try container.decode(Kind.self, forKey: .type) {
        case .recallPreset: self = .recallPreset(number(.number))
        case .savePreset: self = .savePreset(number(.number))
        case .home: self = .home
        case .move: self = .move(pan: number(.pan), tilt: number(.tilt))
        case .zoom: self = .zoom(speed: number(.speed))
        case .stop: self = .stop
        }
        self = validated
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch validated {
        case .recallPreset(let number):
            try container.encode(Kind.recallPreset, forKey: .type)
            try container.encode(number, forKey: .number)
        case .savePreset(let number):
            try container.encode(Kind.savePreset, forKey: .type)
            try container.encode(number, forKey: .number)
        case .home: try container.encode(Kind.home, forKey: .type)
        case .move(let pan, let tilt):
            try container.encode(Kind.move, forKey: .type)
            try container.encode(pan, forKey: .pan)
            try container.encode(tilt, forKey: .tilt)
        case .zoom(let speed):
            try container.encode(Kind.zoom, forKey: .type)
            try container.encode(speed, forKey: .speed)
        case .stop: try container.encode(Kind.stop, forKey: .type)
        }
    }
}

/// Một Vị trí nhớ đã đặt tên của camera PTZ (TV.4 mục 4): "Bục giảng", "Toàn cảnh". Lưu theo thiết bị trong cài đặt
/// ứng dụng; hình thu nhỏ là tên tệp ảnh trong thư mục dữ liệu của app (chụp lúc lưu, không tự cập nhật).
public struct PTZPreset: Sendable, Hashable, Codable, Identifiable {
    public static let maxNameLength = 40
    public static let maxCount = 128

    public var number: Int
    public var name: String
    /// Tên tệp (không có thư mục) của hình thu nhỏ; `nil` khi chưa chụp.
    public var thumbnail: String?

    public var id: Int { number }

    public init(number: Int, name: String, thumbnail: String? = nil) {
        self.number = min(max(number, VISCACommand.presetRange.lowerBound), VISCACommand.presetRange.upperBound)
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNameLength))
        self.name = trimmed.isEmpty ? UIText.s("Vị trí %@", "\(self.number)") : trimmed
        self.thumbnail = Self.safeFileName(thumbnail)
    }

    /// Chỉ nhận tên tệp trơn: bỏ thư mục, `..`, ký tự điều khiển (tệp cài đặt bị sửa tay không trỏ ra ngoài được).
    static func safeFileName(_ name: String?) -> String? {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty, name.count <= 120,
            !name.contains("/"), !name.contains("\\"), name != ".", name != "..", !name.hasPrefix("."),
            !name.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
        else { return nil }
        return name
    }

    private enum CodingKeys: String, CodingKey {
        case number, name, thumbnail
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            number: try container.decode(Int.self, forKey: .number),
            name: ((try? container.decodeIfPresent(String.self, forKey: .name)) ?? nil) ?? "",
            thumbnail: (try? container.decodeIfPresent(String.self, forKey: .thumbnail)) ?? nil)
    }

    /// Xếp theo số, trùng số giữ mục sau cùng (lưu đè), cắt còn ``maxCount``.
    public static func normalized(_ presets: [PTZPreset]) -> [PTZPreset] {
        var byNumber: [Int: PTZPreset] = [:]
        for preset in presets { byNumber[preset.number] = preset }
        return Array(byNumber.values.sorted { $0.number < $1.number }.prefix(maxCount))
    }

    /// Đọc danh sách khoan dung: mục hỏng bị bỏ riêng.
    static func decodeList<Key: CodingKey>(_ container: KeyedDecodingContainer<Key>, forKey key: Key) -> [PTZPreset] {
        let raw = ((try? container.decodeIfPresent([LossyPTZPreset].self, forKey: key)) ?? nil) ?? []
        return raw.compactMap(\.value)
    }
}

private struct LossyPTZPreset: Decodable {
    var value: PTZPreset?
    init(from decoder: any Decoder) throws { value = try? PTZPreset(from: decoder) }
}

extension PTZPreset {
    /// Lưu góc hiện tại với tên `name` (bảng Điều khiển camera, "Lưu vào vị trí…"): trùng tên (không phân biệt hoa
    /// thường) thì dùng lại số cũ và ghi đè, không thì lấy số trống nhỏ nhất. `nil` khi đã đủ ``maxCount`` vị trí.
    public static func saving(name: String, thumbnail: String?, into presets: [PTZPreset]) -> (
        preset: PTZPreset, list: [PTZPreset], replaced: Bool
    )? {
        let draft = PTZPreset(number: 0, name: name, thumbnail: thumbnail)
        let existing = presets.first { $0.name.compare(draft.name, options: .caseInsensitive) == .orderedSame }
        let number: Int
        if let existing {
            number = existing.number
        } else {
            let used = Set(presets.map(\.number))
            guard let free = VISCACommand.presetRange.first(where: { !used.contains($0) }), presets.count < maxCount
            else { return nil }
            number = free
        }
        let preset = PTZPreset(number: number, name: draft.name, thumbnail: thumbnail)
        let list = normalized(presets.filter { $0.number != number } + [preset])
        return (preset, list, existing != nil)
    }

    /// Tên tệp hình thu nhỏ của vị trí `number` thuộc camera `device` (trong thư mục dữ liệu của ứng dụng).
    public static func thumbnailFileName(device: UUID, number: Int) -> String {
        "ptz-\(device.uuidString.lowercased())-\(number).jpg"
    }
}
