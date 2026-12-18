import CoreModel
import Foundation
import LocalWeb

// Tệp nguy hiểm: tên sự kiện và tên trường JSON ở đây là hợp đồng giữa máy chủ và máy con (giai đoạn 2b,
// `plans/giai-doan-2b/README.md` mục 4). Đổi tên một trường là hai máy khác bản không hiểu nhau: tăng
// `NodeProtocolVersion.current` và ghi lại ở `docs/giao-thuc-may-con.md` (TM.2).

/// Phiên bản giao thức máy con. Hai máy khác phiên bản thì máy con giữ hình, báo "khác phiên bản".
public enum NodeProtocolVersion {
    public static let current = 1

    /// Đợt đầu chỉ nhận đúng cùng phiên bản.
    public static func isCompatible(_ other: Int) -> Bool {
        other == current
    }
}

/// Cách mã hoá chung cho mọi tin của giao thức: ngày là số mili giây từ 1970, khoá xếp theo thứ tự, JSON một dòng.
///
/// Trả hàm dựng chứ không giữ một bộ mã hoá dùng chung, để không chia sẻ đối tượng lớp giữa các luồng.
public enum NodeCoding {
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        // Không `.prettyPrinted`: một tin là một dòng `data:` của SSE.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }

    /// JSON một dòng; `nil` khi không mã hoá được (ví dụ số không hữu hạn).
    public static func encodeLine<T: Encodable>(_ value: T) -> String? {
        guard let data = try? makeEncoder().encode(value) else {
            return nil
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Giải mã; `nil` khi hỏng, không ném lỗi.
    public static func decode<T: Decodable>(_ type: T.Type, from text: String) -> T? {
        try? makeDecoder().decode(type, from: Data(text.utf8))
    }
}

/// Tên sự kiện trên luồng SSE `/node/events`.
public enum NodeEventName {
    /// `NodeHello`: máy chủ chào, mang `epoch`.
    public static let hello = "hello"
    /// `NodeAssignment`: vai của từng màn của máy con.
    public static let assign = "assign"
    /// `NodeSceneEnvelope`: cảnh của một Đầu ra đích.
    public static let scene = "scene"
    /// Danh sách cần có đã đổi (TM.3).
    public static let manifest = "manifest"
    /// Luồng bị cắt vì máy con chậm hoặc nối lại quá cũ: lấy lại cảnh bằng `GET /node/scene`.
    public static let resync = SSEMessage.resyncEvent
    /// Máy con bị gỡ ở máy chủ; luồng đóng sau sự kiện này.
    public static let revoked = "revoked"
    /// Máy chủ thoát có chủ ý.
    public static let bye = "bye"
    /// `NodeOptions`: tuỳ chọn máy chủ đặt cho máy con (TM.7). Máy con bản cũ bỏ qua.
    public static let config = "config"
    /// `NodeTestPattern`: các màn đang hiện Ảnh thử (TM.7). Máy con bản cũ bỏ qua.
    public static let testPattern = "testPattern"
    /// `NodeVideoClock`: vị trí thật các video đang lên màn ở máy chủ (TM.7). Máy con bản cũ bỏ qua.
    public static let videoClock = "videoClock"
    /// `NodeCaptions`: phụ đề lớp hiệu ứng của Đầu ra chính (TM.10). Máy con bản cũ bỏ qua.
    public static let captions = "captions"
    /// `NodeInputs`: các Nguồn vào máy chủ đang sẵn sàng chuyển tiếp (TM.9). Máy con bản cũ bỏ qua.
    public static let inputs = "inputs"

    public static let all: [String] = [
        hello, assign, scene, manifest, resync, revoked, bye, config, testPattern, videoClock, captions, inputs,
    ]
}

/// Mã của một máy con, sinh một lần khi cài. Mã hoá JSON thành chuỗi UUID.
public struct NodeID: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    public var rawValue: UUID

    public init(_ rawValue: UUID) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue.uuidString }

    public static func < (lhs: NodeID, rhs: NodeID) -> Bool {
        lhs.rawValue.uuidString < rhs.rawValue.uuidString
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        rawValue = try container.decode(UUID.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Một màn đang cắm vào máy con.
public struct NodeDisplay: Sendable, Hashable, Codable {
    /// UUID màn (`CGDisplayCreateUUIDFromDisplayID`), giữ vai khi rút cắm lại.
    public var id: String
    public var name: String
    public var pixelSize: PixelSize
    /// Tần số quét (Hz); `nil` khi không biết. Số không hữu hạn hay không dương thành `nil`.
    public var refreshRate: Double?

    public init(id: String, name: String, pixelSize: PixelSize, refreshRate: Double? = nil) {
        self.id = id
        self.name = name
        self.pixelSize = pixelSize
        self.refreshRate = refreshRate.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }
}

/// Bản Hệ thống đang chạy trên một máy.
public struct NodeAppInfo: Sendable, Hashable, Codable {
    public var version: String
    public var build: String
    /// Phiên bản giao thức (`NodeProtocolVersion.current` của máy đó).
    public var proto: Int

    public init(version: String, build: String, proto: Int = NodeProtocolVersion.current) {
        self.version = version
        self.build = build
        self.proto = proto
    }
}

/// Vai của từng màn của máy con (sự kiện `assign`). Màn không có khoá là Không dùng.
///
/// Giải mã khoan dung: một giá trị Đầu ra đích lạ (máy chủ bản mới hơn) chỉ bỏ mục đó, không làm hỏng cả tin.
public struct NodeAssignment: Sendable, Hashable, Codable {
    /// Khoá là `NodeDisplay.id`.
    public var displays: [String: OutputTarget]

    public init(displays: [String: OutputTarget] = [:]) {
        self.displays = displays
    }

    /// Các Đầu ra đích máy con cần nhận cảnh.
    public var targets: Set<OutputTarget> {
        Set(displays.values)
    }

    private enum CodingKeys: String, CodingKey {
        case displays
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let entries = try container.nestedContainer(keyedBy: NodeAnyKey.self, forKey: .displays)
        var displays: [String: OutputTarget] = [:]
        for key in entries.allKeys {
            if let target = try? entries.decode(OutputTarget.self, forKey: key) {
                displays[key.stringValue] = target
            }
        }
        self.displays = displays
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(displays, forKey: .displays)
    }
}

/// Sự kiện `hello`: máy chủ chào máy con vừa nối.
public struct NodeHello: Sendable, Hashable, Codable {
    public var masterID: UUID
    public var masterName: String
    /// UUID mới mỗi lần máy chủ khởi động.
    public var epoch: UUID
    public var proto: Int
    /// Giờ máy chủ lúc gửi.
    public var now: Date

    public init(masterID: UUID, masterName: String, epoch: UUID, proto: Int = NodeProtocolVersion.current, now: Date) {
        self.masterID = masterID
        self.masterName = masterName
        self.epoch = epoch
        self.proto = proto
        self.now = now
    }
}

/// Sự kiện `scene`: cảnh đầy đủ của một Đầu ra đích (không gửi phần chênh).
public struct NodeSceneEnvelope: Sendable, Equatable, Codable {
    public var epoch: UUID
    public var target: OutputTarget
    public var scene: RenderScene
    /// Giờ máy chủ lúc gửi.
    public var sentAt: Date
    /// Giờ máy chủ cần áp ("Đổi đồng khung", TM.7). `nil`: áp ngay khi nhận; không ghi ra JSON.
    public var applyAt: Date?

    public init(epoch: UUID, target: OutputTarget, scene: RenderScene, sentAt: Date, applyAt: Date? = nil) {
        self.epoch = epoch
        self.target = target
        self.scene = scene
        self.sentAt = sentAt
        self.applyAt = applyAt
    }

    private enum CodingKeys: String, CodingKey {
        case epoch
        case target
        case scene
        case sentAt
        case applyAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        epoch = try container.decode(UUID.self, forKey: .epoch)
        target = try container.decode(OutputTarget.self, forKey: .target)
        scene = try container.decode(RenderScene.self, forKey: .scene)
        sentAt = try container.decode(Date.self, forKey: .sentAt)
        applyAt = try container.decodeIfPresent(Date.self, forKey: .applyAt)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(epoch, forKey: .epoch)
        try container.encode(target, forKey: .target)
        try container.encode(scene, forKey: .scene)
        try container.encode(sentAt, forKey: .sentAt)
        try container.encodeIfPresent(applyAt, forKey: .applyAt)
    }
}

/// Phần đầu của `NodeSceneEnvelope`, giải mã riêng từ cùng JSON: khi `scene` hỏng (khác bản) vẫn biết của Đầu ra
/// đích nào để báo về máy chủ.
public struct NodeSceneHeader: Sendable, Hashable, Codable {
    public var epoch: UUID
    public var target: OutputTarget

    public init(epoch: UUID, target: OutputTarget) {
        self.epoch = epoch
        self.target = target
    }
}

/// Khoá chuỗi bất kỳ cho từ điển giải mã khoan dung.
struct NodeAnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }

    init(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        nil
    }
}
