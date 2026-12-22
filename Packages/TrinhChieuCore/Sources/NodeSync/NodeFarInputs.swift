import CoreModel
import Foundation

// Tệp nguy hiểm: tên trường của `NodeInputFar` (khoá `far` của một mục `inputs`), `NodeDecodeReport` (khoá `decode` của
// báo cáo), `NodeReceivedInput` (khoá `inputs` của báo cáo) và giá trị `NodeInputProfile`, `NodeInputCodec` là hợp đồng
// giữa máy chủ và máy con (TM.17). Thêm vào kiểu tương thích ngược, không tăng `NodeProtocolVersion.current`.

/// Hồ sơ của một luồng `GET /node/input/<id>` (TM.17, tham số `profile`).
public enum NodeInputProfile: String, Sendable, Hashable, Codable, CaseIterable {
    /// Hồ sơ TM.9 (H.264 720p), chung cho mọi máy con mạng nội bộ.
    case lan
    /// Hồ sơ đường xa: bộ nén riêng, tới 1080p, bậc đổi theo đường truyền.
    case far

    /// Tên tham số trên đường dẫn.
    public static let queryName = "profile"

    /// Tham số thiếu hay lạ là `lan`: máy con bản cũ không đổi gì.
    public init(query: String?) {
        self = query.flatMap(NodeInputProfile.init(rawValue:)) ?? .lan
    }
}

public enum NodeInputCodec: String, Sendable, Hashable, Codable, CaseIterable {
    case h264
    case hevc
}

/// Hồ sơ đường xa của một Nguồn vào (khoá tuỳ chọn `far` của ``NodeInputItem``, TM.17). Chỉ máy con đường xa giải nén được
/// mới nhận khoá này (``NodeInputs/visible(link:decode:)``).
public struct NodeInputFar: Sendable, Hashable, Codable {
    /// Trần tốc độ đọc được (bit/giây); quá là tin hỏng.
    static let maxBitRate = 100_000_000

    public var width: Int
    public var height: Int
    public var fps: Int
    public var codec: NodeInputCodec
    /// Bit/giây; 0 khi tạm dừng.
    public var bitrate: Int
    /// Máy chủ tạm dừng nguồn này vì đường yếu: máy con giữ khung cuối, đóng luồng, không tính là thiếu nguồn.
    public var paused: Bool

    public init(
        width: Int, height: Int, fps: Int, codec: NodeInputCodec = .hevc, bitrate: Int, paused: Bool = false
    ) {
        self.width = width
        self.height = height
        self.fps = fps
        self.codec = codec
        self.bitrate = bitrate
        self.paused = paused
    }

    private enum CodingKeys: String, CodingKey {
        case width, height, fps, codec, bitrate, paused
    }

    /// Bộ nén lạ (máy chủ bản mới hơn) thì hỏng cả khoá `far`: máy con dùng hồ sơ mạng nội bộ.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            width: try container.decode(Int.self, forKey: .width),
            height: try container.decode(Int.self, forKey: .height),
            fps: try container.decode(Int.self, forKey: .fps),
            codec: try container.decode(NodeInputCodec.self, forKey: .codec),
            bitrate: ((try? container.decodeIfPresent(Int.self, forKey: .bitrate)) ?? nil) ?? 0,
            paused: ((try? container.decodeIfPresent(Bool.self, forKey: .paused)) ?? nil) ?? false)
    }

    var isValid: Bool {
        (1...8192).contains(width) && (1...8192).contains(height) && (1...120).contains(fps)
            && (0...Self.maxBitRate).contains(bitrate)
    }
}

/// Máy con giải nén được gì (khoá `decode` của báo cáo, TM.17); chỉ máy con đường xa gửi. Vắng là máy con bản cũ: không
/// bao giờ được cấp hồ sơ `far`. Đọc khoan dung.
public struct NodeDecodeReport: Sendable, Hashable, Codable {
    /// Giải nén HEVC bằng phần cứng.
    public var hevc: Bool
    /// Chiều cao lớn nhất giải nén kịp thời gian thực.
    public var maxHeight: Int

    public static let defaultMaxHeight = 1080

    public init(hevc: Bool, maxHeight: Int = NodeDecodeReport.defaultMaxHeight) {
        self.hevc = hevc
        self.maxHeight = min(max(maxHeight, 0), 8192)
    }

    private enum CodingKeys: String, CodingKey {
        case hevc, maxHeight
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            hevc: ((try? container.decodeIfPresent(Bool.self, forKey: .hevc)) ?? nil) ?? false,
            maxHeight: ((try? container.decodeIfPresent(Int.self, forKey: .maxHeight)) ?? nil)
                ?? Self.defaultMaxHeight)
    }

    /// Dùng được hồ sơ này không.
    public func accepts(_ far: NodeInputFar) -> Bool {
        (far.codec == .h264 || hevc) && far.height <= maxHeight
    }
}

/// Một nguồn máy con đường xa đang nhận (khoá `inputs` của báo cáo, TM.17): bậc đang nhận và số khung bỏ vì muộn.
public struct NodeReceivedInput: Sendable, Hashable, Codable {
    public static let maxItems = NodeInputs.maxItems

    public var id: InputSourceID
    public var profile: NodeInputProfile
    /// Chiều cao của hình đang giải nén (theo bản ghi cấu hình của luồng).
    public var height: Int
    /// Số khung không trình vì tới muộn, từ lúc mở luồng.
    public var lateFrames: Int

    public init(id: InputSourceID, profile: NodeInputProfile, height: Int, lateFrames: Int = 0) {
        self.id = id
        self.profile = profile
        self.height = max(height, 0)
        self.lateFrames = max(lateFrames, 0)
    }

    private enum CodingKeys: String, CodingKey {
        case id, profile, height, lateFrames
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(InputSourceID.self, forKey: .id),
            profile: NodeInputProfile(
                query: (try? container.decodeIfPresent(String.self, forKey: .profile)) ?? nil),
            height: ((try? container.decodeIfPresent(Int.self, forKey: .height)) ?? nil) ?? 0,
            lateFrames: ((try? container.decodeIfPresent(Int.self, forKey: .lateFrames)) ?? nil) ?? 0)
    }

    static func cleaned(_ list: [NodeReceivedInput]) -> [NodeReceivedInput] {
        var seen = Set<InputSourceID>()
        return Array(
            list.filter { NodeInputItem.isValidID($0.id.rawValue) && seen.insert($0.id).inserted }.prefix(maxItems))
    }
}

/// Phần tử của một mảng đọc khoan dung: mục hỏng thành `nil`, không làm hỏng cả mảng.
struct NodeLenientElement<Value: Decodable>: Decodable {
    var value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}

extension NodeInputs {
    /// Bản gửi một máy con: khoá `far` chỉ giữ cho máy con đường xa đã báo giải nén được hồ sơ đó. Máy nội bộ và máy con
    /// bản cũ nhận đúng từng byte như trước TM.17.
    public func visible(link: NodeLink, decode: NodeDecodeReport?) -> NodeInputs {
        guard items.contains(where: { $0.far != nil }) else {
            return self
        }
        return NodeInputs(
            items: items.map { item in
                var item = item
                if let far = item.far, link != .far || decode?.accepts(far) != true {
                    item.far = nil
                }
                return item
            })
    }

    /// Gắn hồ sơ đường xa của ``NodeFarInputPlanner`` vào danh sách của bộ chuyển tiếp TM.9.
    public func attaching(_ far: [InputSourceID: NodeInputFar]) -> NodeInputs {
        NodeInputs(
            items: items.map { item in
                var item = item
                item.far = far[item.id]
                return item
            })
    }

    /// Nguồn máy chủ đang tạm dừng ở đường xa.
    public var pausedIDs: Set<InputSourceID> {
        Set(items.filter { $0.far?.paused == true }.map(\.id))
    }
}

extension NodeInputItem {
    /// Đường dẫn `GET` của một nguồn theo hồ sơ; hồ sơ `lan` giống từng byte bản trước TM.17. `nil` khi mã nguồn hỏng.
    public static func path(_ id: InputSourceID, profile: NodeInputProfile = .lan) -> String? {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        guard isValidID(id.rawValue), let encoded = id.rawValue.addingPercentEncoding(withAllowedCharacters: allowed)
        else {
            return nil
        }
        let query = profile == .lan ? "" : "?\(NodeInputProfile.queryName)=\(profile.rawValue)"
        return "/node/input/" + encoded + query
    }
}

/// Phía máy con: mỗi nguồn trong `inputs` nên mở hồ sơ nào (TM.17, mục 3.1, 6). Máy chủ trả `409` cho hồ sơ `far` thì dùng
/// `lan` một lúc rồi thử lại. Thuần, đồng hồ truyền vào.
public struct NodeInputProfileBook: Sendable {
    /// Bị từ chối `far` thì chờ chừng này giây mới xin lại (bằng thời gian máy chủ giữ bộ nén vừa lỗi).
    public static let retryAfter: TimeInterval = NodeFarInputPlanner.failureCooldown
    /// Tạm dừng quá chừng này giây thì ô đó mờ đi để người xem không tưởng hình đứng là sự cố (đề xuất, Cần xác nhận).
    public static let dimAfter: TimeInterval = 60

    public enum Choice: Sendable, Hashable {
        case stream(NodeInputProfile)
        /// Đóng luồng, giữ khung cuối.
        case paused
    }

    private var refusedUntil: [InputSourceID: TimeInterval] = [:]
    private var pausedSince: [InputSourceID: TimeInterval] = [:]

    public init() {}

    public mutating func choice(for item: NodeInputItem, link: NodeLink, now: TimeInterval) -> Choice {
        guard link == .far, let far = item.far else {
            refusedUntil[item.id] = nil
            pausedSince[item.id] = nil
            return .stream(.lan)
        }
        guard !far.paused else {
            pausedSince[item.id] = pausedSince[item.id] ?? now
            // Lần từ chối vừa rồi là vì nguồn sắp tạm dừng, không phải bộ nén hỏng.
            refusedUntil[item.id] = nil
            return .paused
        }
        pausedSince[item.id] = nil
        if let until = refusedUntil[item.id] {
            guard now >= until else {
                return .stream(.lan)
            }
            refusedUntil[item.id] = nil
        }
        return .stream(.far)
    }

    /// Máy chủ vừa trả `409` cho `?profile=far` của nguồn này.
    public mutating func refused(_ id: InputSourceID, now: TimeInterval) {
        refusedUntil[id] = now + Self.retryAfter
    }

    public func isDimmed(_ id: InputSourceID, now: TimeInterval) -> Bool {
        pausedSince[id].map { now - $0 >= Self.dimAfter } ?? false
    }

    /// Quên nguồn không còn trong `inputs`.
    public mutating func keep(_ ids: Set<InputSourceID>) {
        refusedUntil = refusedUntil.filter { ids.contains($0.key) }
        pausedSince = pausedSince.filter { ids.contains($0.key) }
    }
}
