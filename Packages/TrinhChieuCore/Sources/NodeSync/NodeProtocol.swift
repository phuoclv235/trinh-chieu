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
    /// `NodeUplinks`: camera của máy con này mà máy chủ đang cần gửi về (TM.12, gửi riêng từng máy con). Máy con bản
    /// cũ bỏ qua.
    public static let uplinks = "uplinks"
    /// `NodeAudio`: lớp Âm thanh (nhạc nền) của máy chủ (TM.13). Máy con bản cũ bỏ qua.
    public static let audio = "audio"
    /// `NodeProgramAudio`: máy chủ có đang gửi tiếng chương trình không (TM.15). Máy con bản cũ bỏ qua.
    public static let programAudio = "programAudio"
    /// `NodePlayout`: độ trễ phát của máy con này (TM.16, gửi riêng từng máy con đường xa). Máy con bản cũ bỏ qua.
    public static let playout = "playout"
    /// `StandbyBeat`: nhịp tim của máy chính (TM.11, chỉ gửi máy dự phòng). Máy con bản cũ bỏ qua.
    public static let beat = "beat"
    /// `StandbyStateEnvelope`: ảnh chụp trạng thái buổi nhóm (TM.11, chỉ gửi máy dự phòng).
    public static let standbyState = "standbyState"
    /// `StandbyNotice`: số phiên bản thư viện, cài đặt, danh sách máy con (TM.11, chỉ gửi máy dự phòng).
    public static let standby = "standby"
    /// `StandbyHandover`: máy chính giao quyền (TM.11, chỉ gửi máy dự phòng).
    public static let handover = "handover"

    public static let all: [String] = [
        hello, assign, scene, manifest, resync, revoked, bye, config, testPattern, videoClock, captions, inputs,
        uplinks, audio, programAudio, playout, beat, standbyState, standby, handover,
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

/// Kênh cảnh (TM.8): một vai gốc (Đầu ra đích của máy chủ) cộng Cảnh đầu ra riêng tuỳ chọn. `look == nil` là kênh
/// chung, đúng cảnh máy chủ đang dùng cho vai đó (như trước TM.8); có `look` là kênh riêng: máy chủ dựng thêm cảnh của
/// vai gốc với Cảnh đầu ra `look` (``NodeLookScenes``). Nội dung (trang, phụ đề bật tắt) luôn theo vai gốc.
///
/// JSON: `{"look":"<UUID>","target":"program"}`, `look` vắng là kênh chung.
public struct NodeChannel: Sendable, Hashable, Codable, Comparable, CustomStringConvertible {
    /// Tiêu đề máy con gửi kèm `GET /node/events` và `GET /node/scene` để báo nó hiểu kênh riêng. Máy con không gửi
    /// (bản cũ) chỉ nhận kênh chung của các vai gốc, nên màn có Cảnh riêng chiếu vai gốc như trước.
    public static let header = "X-Node-Channels"
    public static let headerValue = "1"

    public var target: OutputTarget
    public var look: UUID?

    public init(target: OutputTarget, look: UUID? = nil) {
        self.target = target
        self.look = look
    }

    /// Kênh chung của một vai gốc.
    public static func shared(_ target: OutputTarget) -> NodeChannel {
        NodeChannel(target: target)
    }

    /// Có Cảnh đầu ra riêng.
    public var isPrivate: Bool { look != nil }

    public var description: String {
        look.map { "\(target.rawValue)+\($0.uuidString)" } ?? target.rawValue
    }

    /// Thứ tự cố định: theo Đầu ra đích (`program`, `broadcast`, `stage`), kênh chung trước, rồi theo mã Cảnh.
    public static func < (lhs: NodeChannel, rhs: NodeChannel) -> Bool {
        let left = OutputTarget.allCases.firstIndex(of: lhs.target) ?? 0
        let right = OutputTarget.allCases.firstIndex(of: rhs.target) ?? 0
        if left != right {
            return left < right
        }
        switch (lhs.look, rhs.look) {
        case (nil, nil): return false
        case (nil, _): return true
        case (_, nil): return false
        case (let a?, let b?): return a.uuidString < b.uuidString
        }
    }
}

/// Vai của từng màn của máy con (sự kiện `assign`). Màn không có khoá là Không dùng.
///
/// Giải mã khoan dung: một giá trị Đầu ra đích lạ (máy chủ bản mới hơn) chỉ bỏ mục đó, không làm hỏng cả tin.
///
/// TM.8: `looks` (khoá JSON `looks`, chỉ ghi khi không rỗng) là Cảnh đầu ra riêng của từng màn; màn không có khoá theo
/// máy chủ. Không có Cảnh riêng nào thì JSON giống từng byte bản trước TM.8 (Keychain, tệp mẫu `node-replay`). Máy con
/// bản cũ bỏ khoá lạ và chiếu vai gốc.
///
/// TM.11: `standby` (khoá JSON `standby`, chỉ ghi khi `true`) báo máy này là máy dự phòng. Do ``NodeHub/setStandby(_:now:)``
/// điền, không lấy từ bản lưu.
///
/// TM.8 PR 2: `lookNames` (khoá JSON `lookNames`, mã Cảnh → tên, chỉ ghi khi có) là tên các Cảnh riêng đang dùng để cửa
/// sổ máy con hiện "Cảnh: …" (mẫu `node-window-look`). Chỉ có trong `assign` gửi máy con hiểu kênh riêng
/// (``NodeHub/setLookNames(_:)``); không lưu Keychain. Thêm trường, không tăng `proto`: máy con bản cũ bỏ khoá lạ.
public struct NodeAssignment: Sendable, Hashable, Codable {
    /// Số ký tự tối đa của một tên Cảnh (đọc khoan dung: dài hơn thì cắt).
    public static let maxLookNameLength = 120

    /// Khoá là `NodeDisplay.id`.
    public var displays: [String: OutputTarget]
    /// Cảnh đầu ra riêng theo `NodeDisplay.id` (TM.8). Chỉ có nghĩa với màn có trong `displays`.
    public var looks: [String: UUID]
    /// Tên Cảnh đầu ra riêng theo mã Cảnh (TM.8 PR 2). Chỉ có nghĩa với Cảnh có trong `looks`.
    public var lookNames: [UUID: String]
    /// Máy này là máy dự phòng (TM.11).
    public var standby = false

    public init(displays: [String: OutputTarget] = [:], looks: [String: UUID] = [:], lookNames: [UUID: String] = [:]) {
        self.displays = displays
        let used = looks.filter { displays[$0.key] != nil }
        self.looks = used
        let ids = Set(used.values)
        self.lookNames = lookNames.filter { ids.contains($0.key) }
    }

    /// Tên Cảnh riêng của một màn; `nil` khi màn theo máy chủ hay máy chủ không gửi tên.
    public func lookName(for displayID: String) -> String? {
        guard displays[displayID] != nil, let look = looks[displayID] else {
            return nil
        }
        return lookNames[look]
    }

    /// Bản kèm tên các Cảnh riêng đang dùng (bỏ tên của Cảnh không dùng, cắt tên quá dài).
    public func named(_ names: [UUID: String]) -> NodeAssignment {
        var result = self
        result.lookNames = [:]
        for (displayID, look) in looks where displays[displayID] != nil {
            if let name = names[look] {
                result.lookNames[look] = String(name.prefix(Self.maxLookNameLength))
            }
        }
        return result
    }

    /// Các Đầu ra đích (vai gốc) máy con cần nhận cảnh, kể cả vai gốc của màn có Cảnh riêng.
    public var targets: Set<OutputTarget> {
        Set(displays.values)
    }

    /// Kênh của một màn; `nil` khi màn Không dùng.
    public func channel(for displayID: String) -> NodeChannel? {
        displays[displayID].map { NodeChannel(target: $0, look: looks[displayID]) }
    }

    /// Kênh của mọi màn đang dùng (máy con hiểu kênh riêng).
    public var channels: Set<NodeChannel> {
        Set(displays.keys.compactMap { channel(for: $0) })
    }

    /// Kênh riêng (có Cảnh đầu ra) của máy con này.
    public var privateChannels: Set<NodeChannel> {
        channels.filter(\.isPrivate)
    }

    /// Kênh mà máy con bản cũ (không hiểu kênh riêng) nhận: kênh chung của mọi vai gốc.
    public var legacyChannels: Set<NodeChannel> {
        Set(targets.map(NodeChannel.shared))
    }

    /// Kênh theo khả năng của máy con.
    public func channels(acceptsLooks: Bool) -> Set<NodeChannel> {
        acceptsLooks ? channels : legacyChannels
    }

    private enum CodingKeys: String, CodingKey {
        case displays
        case looks
        case lookNames
        case standby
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
        var looks: [String: UUID] = [:]
        if let lookEntries = try? container.nestedContainer(keyedBy: NodeAnyKey.self, forKey: .looks) {
            for key in lookEntries.allKeys where displays[key.stringValue] != nil {
                if let look = try? lookEntries.decode(UUID.self, forKey: key) {
                    looks[key.stringValue] = look
                }
            }
        }
        var lookNames: [UUID: String] = [:]
        let ids = Set(looks.values)
        if let nameEntries = try? container.nestedContainer(keyedBy: NodeAnyKey.self, forKey: .lookNames) {
            for key in nameEntries.allKeys {
                guard let look = UUID(uuidString: key.stringValue), ids.contains(look),
                    let name = try? nameEntries.decode(String.self, forKey: key)
                else {
                    continue
                }
                lookNames[look] = String(name.prefix(Self.maxLookNameLength))
            }
        }
        self.displays = displays
        self.looks = looks
        self.lookNames = lookNames
        standby = ((try? container.decodeIfPresent(Bool.self, forKey: .standby)) ?? nil) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(displays, forKey: .displays)
        let used = looks.filter { displays[$0.key] != nil }
        if !used.isEmpty {
            try container.encode(used, forKey: .looks)
        }
        let ids = Set(used.values)
        var names: [String: String] = [:]
        for (look, name) in lookNames where ids.contains(look) {
            names[look.uuidString] = name
        }
        if !names.isEmpty {
            try container.encode(names, forKey: .lookNames)
        }
        if standby {
            try container.encode(true, forKey: .standby)
        }
    }
}

/// Sự kiện `hello`: máy chủ chào máy con vừa nối.
public struct NodeHello: Sendable, Hashable, Codable {
    /// Tiêu đề máy con gửi khi mở `/node/events`: nhiệm kỳ cao nhất từng thấy (TM.11). Không gửi khi là 0.
    public static let termHeader = "X-Node-Term"

    public var masterID: UUID
    public var masterName: String
    /// UUID mới mỗi lần máy chủ khởi động.
    public var epoch: UUID
    public var proto: Int
    /// Giờ máy chủ lúc gửi.
    public var now: Date
    /// Nhiệm kỳ của máy chủ (TM.11, ``StandbyTerm``); vắng là 0, và 0 thì không ghi ra JSON.
    public var term: Int

    public init(
        masterID: UUID, masterName: String, epoch: UUID, proto: Int = NodeProtocolVersion.current, now: Date,
        term: Int = 0
    ) {
        self.masterID = masterID
        self.masterName = masterName
        self.epoch = epoch
        self.proto = proto
        self.now = now
        self.term = term
    }

    private enum CodingKeys: String, CodingKey {
        case masterID
        case masterName
        case epoch
        case proto
        case now
        case term
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        masterID = try container.decode(UUID.self, forKey: .masterID)
        masterName = try container.decode(String.self, forKey: .masterName)
        epoch = try container.decode(UUID.self, forKey: .epoch)
        proto = try container.decode(Int.self, forKey: .proto)
        now = try container.decode(Date.self, forKey: .now)
        term = StandbyTerm.read(container, .term)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(masterID, forKey: .masterID)
        try container.encode(masterName, forKey: .masterName)
        try container.encode(epoch, forKey: .epoch)
        try container.encode(proto, forKey: .proto)
        try container.encode(now, forKey: .now)
        if term > 0 {
            try container.encode(term, forKey: .term)
        }
    }
}

/// Sự kiện `scene`: cảnh đầy đủ của một kênh (không gửi phần chênh). `look` vắng là kênh chung của `target` (như trước
/// TM.8); có `look` là kênh riêng, chỉ gửi cho máy con báo hiểu kênh riêng (``NodeChannel/header``).
public struct NodeSceneEnvelope: Sendable, Equatable, Codable {
    public var epoch: UUID
    public var target: OutputTarget
    /// Cảnh đầu ra riêng của kênh (TM.8); `nil` là kênh chung, không ghi ra JSON.
    public var look: UUID?
    public var scene: RenderScene
    /// Giờ máy chủ lúc gửi.
    public var sentAt: Date
    /// Giờ máy chủ cần áp ("Đổi đồng khung", TM.7). `nil`: áp ngay khi nhận; không ghi ra JSON.
    public var applyAt: Date?

    public init(
        epoch: UUID, target: OutputTarget, look: UUID? = nil, scene: RenderScene, sentAt: Date, applyAt: Date? = nil
    ) {
        self.epoch = epoch
        self.target = target
        self.look = look
        self.scene = scene
        self.sentAt = sentAt
        self.applyAt = applyAt
    }

    public init(epoch: UUID, channel: NodeChannel, scene: RenderScene, sentAt: Date) {
        self.init(epoch: epoch, target: channel.target, look: channel.look, scene: scene, sentAt: sentAt)
    }

    public var channel: NodeChannel { NodeChannel(target: target, look: look) }

    private enum CodingKeys: String, CodingKey {
        case epoch
        case target
        case look
        case scene
        case sentAt
        case applyAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        epoch = try container.decode(UUID.self, forKey: .epoch)
        target = try container.decode(OutputTarget.self, forKey: .target)
        look = try container.decodeIfPresent(UUID.self, forKey: .look)
        scene = try container.decode(RenderScene.self, forKey: .scene)
        sentAt = try container.decode(Date.self, forKey: .sentAt)
        applyAt = try container.decodeIfPresent(Date.self, forKey: .applyAt)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(epoch, forKey: .epoch)
        try container.encode(target, forKey: .target)
        try container.encodeIfPresent(look, forKey: .look)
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
    /// Kênh riêng (TM.8); vắng là kênh chung.
    public var look: UUID?

    public init(epoch: UUID, target: OutputTarget, look: UUID? = nil) {
        self.epoch = epoch
        self.target = target
        self.look = look
    }

    public var channel: NodeChannel { NodeChannel(target: target, look: look) }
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
