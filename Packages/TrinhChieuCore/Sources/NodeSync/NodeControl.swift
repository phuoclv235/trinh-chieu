import CoreModel
import Foundation

// Tệp nguy hiểm: tên sự kiện và tên trường JSON ở đây là hợp đồng giữa máy chủ và máy con (TM.7). Mọi tin ở đây là
// thêm vào kiểu tương thích ngược: máy con bản cũ bỏ sự kiện lạ (`NodeClient.ignoredEvents`), máy chủ bản cũ trả `404`
// cho `POST /node/leave`; không tăng `NodeProtocolVersion.current`. Đổi tên hay nghĩa thì tăng và sửa
// `docs/giao-thuc-may-con.md`.

/// Tuỳ chọn máy chủ đặt cho máy con (sự kiện `config`, TM.7; Cài đặt › Máy con › "Khi có máy con"). Đọc khoan dung:
/// trường thiếu, hỏng hay giá trị lạ về mặc định.
public struct NodeOptions: Sendable, Hashable, Codable {
    /// "Khi máy chủ thoát" (khi máy chủ gửi `bye`). Sập hay rớt mạng thì luôn giữ hình cuối.
    public enum MasterExit: String, Sendable, Hashable, Codable, CaseIterable {
        /// Giữ hình cuối (mặc định).
        case hold
        /// Về đen.
        case black
    }

    /// "Tiếng trên máy con" (TM.15): mặc định tắt để tiếng không vọng giữa các phòng.
    public var audioSource: NodeAudioSource
    public var onMasterExit: MasterExit
    /// Máy con đang nối bằng đường nào (TM.14); ``NodeHub`` tự điền theo đường nối của từng máy con.
    public var link: NodeLink = .lan
    /// Trang chờ khi mất liên lạc (TM.18); ``NodeHub`` chỉ gửi cho máy con đường xa. `nil`: máy chủ chưa đặt, xem
    /// ``effectiveHolding``.
    public var holding: NodeHoldingPage?

    /// Trang chờ có hiệu lực: chưa đặt thì đường xa hiện ảnh cấp sẵn sau 30 giây, mạng nội bộ giữ khung cuối.
    public var effectiveHolding: NodeHoldingPage { NodeHoldingPage.effective(holding, link: link) }

    /// Máy con tự phát tiếng clip và nhạc nền (trường `audio` của TM.7, máy con bản cũ chỉ đọc trường này).
    public var audio: Bool { audioSource == .local }

    public init(audio: Bool = false, onMasterExit: MasterExit = .hold) {
        self.init(audioSource: audio ? .local : .off, onMasterExit: onMasterExit)
    }

    public init(audioSource: NodeAudioSource, onMasterExit: MasterExit = .hold) {
        self.audioSource = audioSource
        self.onMasterExit = onMasterExit
    }

    private enum CodingKeys: String, CodingKey {
        case audio
        case audioSource
        case onMasterExit
        case link
        case holding
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.audioSource), (try? container.decodeNil(forKey: .audioSource)) != true {
            let raw = (try? container.decode(String.self, forKey: .audioSource)) ?? ""
            audioSource = NodeAudioSource(rawValue: raw) ?? .off
        } else {
            // Máy chủ bản cũ, hay lựa chọn suy được từ `audio`.
            let audio = ((try? container.decodeIfPresent(Bool.self, forKey: .audio)) ?? nil) ?? false
            audioSource = audio ? .local : .off
        }
        let raw = ((try? container.decodeIfPresent(String.self, forKey: .onMasterExit)) ?? nil) ?? ""
        onMasterExit = MasterExit(rawValue: raw) ?? .hold
        let rawLink = ((try? container.decodeIfPresent(String.self, forKey: .link)) ?? nil) ?? ""
        link = NodeLink(rawValue: rawLink) ?? .lan
        holding = (try? container.decodeIfPresent(NodeHoldingPage.self, forKey: .holding)) ?? nil
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(audio, forKey: .audio)
        // `off`, `local` đã nằm trọn trong `audio`: không ghi thêm, JSON giống từng byte bản trước TM.15.
        if audioSource == .program {
            try container.encode(audioSource, forKey: .audioSource)
        }
        try container.encode(onMasterExit, forKey: .onMasterExit)
        // Mạng nội bộ không ghi: JSON giống từng byte bản trước TM.14.
        if link != .lan {
            try container.encode(link, forKey: .link)
        }
        // Chưa đặt thì không ghi: JSON giống từng byte bản trước TM.18.
        try container.encodeIfPresent(holding, forKey: .holding)
    }
}

/// Ảnh thử trên các màn của máy con (sự kiện `testPattern`, TM.7): trạng thái đầy đủ, không phải lệnh bật tắt. Màn có
/// trong `displays` hiện ảnh thử (tên máy, vai, độ phân giải, lưới) tới khi tin sau bỏ nó ra, hay quá `seconds` giây kể
/// từ lúc nhận (máy chủ sập giữa chừng thì ảnh thử vẫn tự tắt).
public struct NodeTestPattern: Sendable, Hashable, Codable {
    /// Thời hạn mặc định và trần (giây).
    public static let defaultSeconds: TimeInterval = 30
    public static let maxSeconds: TimeInterval = 120
    public static let maxDisplays = 8

    /// UUID màn của máy con.
    public var displays: [String]
    public var seconds: TimeInterval

    public init(displays: [String], seconds: TimeInterval = NodeTestPattern.defaultSeconds) {
        self.displays = Array(displays.prefix(Self.maxDisplays))
        self.seconds = seconds.isFinite ? min(max(seconds, 0), Self.maxSeconds) : Self.defaultSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case displays
        case seconds
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let ids = ((try? container.decodeIfPresent([String].self, forKey: .displays)) ?? nil) ?? []
        let seconds = ((try? container.decodeIfPresent(Double.self, forKey: .seconds)) ?? nil) ?? Self.defaultSeconds
        self.init(displays: ids.filter { !$0.isEmpty && $0.count <= 64 }, seconds: seconds)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(displays, forKey: .displays)
        try container.encode(seconds, forKey: .seconds)
    }
}

/// Vị trí thật của một video trên máy chủ (một mục của sự kiện `videoClock`).
public struct NodeVideoClockItem: Sendable, Hashable, Codable {
    public var playbackID: UUID
    /// Giây từ đầu clip, đọc từ bộ phát của máy chủ lúc `NodeVideoClock.at`.
    public var position: Double
    /// `VideoRef.seek?.id` lúc đọc: mốc của lần tua cũ không dùng cho lần tua mới.
    public var seekID: UUID?
    public var paused: Bool

    public init(playbackID: UUID, position: Double, seekID: UUID? = nil, paused: Bool = false) {
        self.playbackID = playbackID
        self.position = position.isFinite ? max(position, 0) : 0
        self.seekID = seekID
        self.paused = paused
    }
}

/// Sự kiện `videoClock` (TM.7): máy chủ đọc vị trí thật các video đang lên màn mỗi giây và gửi cho mọi máy con. Máy
/// chủ mở tệp mất vài trăm mili giây nên vị trí thật trễ hơn `VideoRef.startedAt`; máy con khớp theo mốc này.
public struct NodeVideoClock: Sendable, Hashable, Codable {
    public static let maxItems = 16
    /// Giờ máy chủ lúc đọc.
    public var at: Date
    public var items: [NodeVideoClockItem]

    public init(at: Date, items: [NodeVideoClockItem]) {
        self.at = at
        self.items = Array(items.prefix(Self.maxItems))
    }

    private enum CodingKeys: String, CodingKey {
        case at
        case items
    }

    /// Mục hỏng chỉ bỏ mục đó.
    private struct Lenient: Decodable {
        var value: NodeVideoClockItem?

        init(from decoder: any Decoder) throws {
            value = try? NodeVideoClockItem(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let at = try container.decode(Date.self, forKey: .at)
        let raw = ((try? container.decodeIfPresent([Lenient].self, forKey: .items)) ?? nil) ?? []
        let items = raw.compactMap(\.value).filter { $0.position.isFinite }.map {
            NodeVideoClockItem(playbackID: $0.playbackID, position: $0.position, seekID: $0.seekID, paused: $0.paused)
        }
        self.init(at: at, items: items)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(at, forKey: .at)
        try container.encode(items, forKey: .items)
    }

    /// Máy chủ dựng mốc từ vị trí đọc được ở bộ phát, chỉ cho video đang có trong cảnh đã phát cho máy con. Video
    /// đang tua (không có vị trí) hay tạm dừng thì bỏ: máy con tự theo `seek` và `pausedAt`.
    public static func anchors(at: Date, publication: ScenePublication?, positions: [UUID: Double]) -> NodeVideoClock? {
        guard let publication, !positions.isEmpty else { return nil }
        let videos = VideoSyncBook.videos(in: [publication.program, publication.broadcast, publication.stage])
        let items = videos.compactMap { video -> NodeVideoClockItem? in
            guard video.pausedAt == nil, let position = positions[video.playbackID], position.isFinite else {
                return nil
            }
            return NodeVideoClockItem(playbackID: video.playbackID, position: position, seekID: video.seek?.id)
        }
        return items.isEmpty ? nil : NodeVideoClock(at: at, items: items)
    }
}

/// Mốc vị trí của một video máy con đang giữ (từ ``NodeVideoClock``).
public struct NodeVideoAnchor: Sendable, Hashable {
    public var playbackID: UUID
    public var position: Double
    /// Giờ máy chủ của mốc.
    public var at: Date
    public var seekID: UUID?
    public var paused: Bool

    public init(playbackID: UUID, position: Double, at: Date, seekID: UUID? = nil, paused: Bool = false) {
        self.playbackID = playbackID
        self.position = position
        self.at = at
        self.seekID = seekID
        self.paused = paused
    }
}

/// Đếm byte của luồng SSE đã nhận mà chưa xử lý (TM.7). Mạng nhanh hơn luồng chính (máy con bận) thì hàng chờ phình;
/// quá `limit` byte thì tầng ứng dụng đóng luồng và `NodeClient` nối lại theo `NodeReconnectPolicy` (nối lại là nhận cảnh
/// hiện tại, không mất gì). Thuần, không khoá: tầng ứng dụng giữ dưới khoá của nó.
public struct NodeStreamBacklog: Sendable, Hashable {
    /// Trần mặc định: 16 MB (bốn sự kiện lớn nhất).
    public static let defaultLimit = 16 * 1024 * 1024

    public let limit: Int
    public private(set) var pending = 0
    public private(set) var overflowed = false

    public init(limit: Int = NodeStreamBacklog.defaultLimit) {
        self.limit = max(limit, 1)
    }

    /// Vừa nhận `count` byte. Trả `false` khi vượt trần (và từ đó luôn `false`).
    @discardableResult
    public mutating func received(_ count: Int) -> Bool {
        guard !overflowed else {
            return false
        }
        pending += max(count, 0)
        if pending > limit {
            overflowed = true
        }
        return !overflowed
    }

    /// Đã xử lý xong `count` byte.
    public mutating func consumed(_ count: Int) {
        pending = max(pending - max(count, 0), 0)
    }
}
