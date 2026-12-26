import CoreModel
import Foundation

// Tệp nguy hiểm: tên trường JSON là hợp đồng giữa máy con (gửi `POST /node/report`) và máy chủ (TM.2).

/// Độ lệch đồng hồ máy con báo về (giây).
public struct NodeClockReport: Sendable, Hashable, Codable {
    /// Giờ máy chủ (giây từ 1970) trừ đồng hồ đơn điệu của máy con.
    public var offset: Double
    /// Thời gian khứ hồi nhanh nhất trong cửa sổ.
    public var roundTrip: Double
    /// Sai số ước lượng: nửa thời gian khứ hồi nhanh nhất.
    public var uncertainty: Double
    /// Số mẫu trong cửa sổ.
    public var samples: Int

    /// Số không hữu hạn thành 0 để tin luôn mã hoá được.
    public init(offset: Double, roundTrip: Double, uncertainty: Double, samples: Int) {
        self.offset = offset.isFinite ? offset : 0
        self.roundTrip = roundTrip.isFinite ? roundTrip : 0
        self.uncertainty = uncertainty.isFinite ? uncertainty : 0
        self.samples = max(samples, 0)
    }
}

/// Sức khoẻ vòng dựng hình của máy con.
public struct NodeHealthReport: Sendable, Hashable, Codable {
    public var framesPerSecond: Double
    public var droppedFrames: Int

    /// Số không hữu hạn hay âm thành 0.
    public init(framesPerSecond: Double, droppedFrames: Int) {
        self.framesPerSecond = framesPerSecond.isFinite && framesPerSecond > 0 ? framesPerSecond : 0
        self.droppedFrames = max(droppedFrames, 0)
    }
}

/// Tiến độ media máy con gửi trong báo cáo (trường `media` của `NodeReport`).
public struct NodeMediaReport: Sendable, Hashable, Codable {
    /// `version` của Danh sách cần có máy con đang theo.
    public var manifestVersion: UInt64
    public var bytesRemaining: Int
    /// Số mục của danh sách chưa có bản đủ đúng phiên bản.
    public var missingCount: Int
    /// Số mục để lại vì bộ đệm đã chạm trần.
    public var overBudgetCount: Int
    /// Số tệp giải mã hỏng hai lần cùng phiên bản, máy con thôi tải tới khi máy chủ có tệp khác (TM.7, tuỳ chọn:
    /// `nil` hay 0 thì không ghi ra JSON; máy chủ bản cũ bỏ qua).
    public var brokenCount: Int?

    /// Số âm thành 0.
    public init(
        manifestVersion: UInt64, bytesRemaining: Int, missingCount: Int, overBudgetCount: Int, brokenCount: Int? = nil
    ) {
        self.manifestVersion = manifestVersion
        self.bytesRemaining = max(bytesRemaining, 0)
        self.missingCount = max(missingCount, 0)
        self.overBudgetCount = max(overBudgetCount, 0)
        self.brokenCount = brokenCount.flatMap { $0 > 0 ? $0 : nil }
    }

    /// Từ kế hoạch đồng bộ.
    public init(manifestVersion: UInt64, plan: MediaSyncPlan) {
        self.init(
            manifestVersion: manifestVersion, bytesRemaining: plan.bytesRemaining, missingCount: plan.missingCount,
            overBudgetCount: plan.overBudgetCount, brokenCount: plan.blockedCount)
    }

    private enum CodingKeys: String, CodingKey {
        case manifestVersion
        case bytesRemaining
        case missingCount
        case overBudgetCount
        case brokenCount
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            manifestVersion: try container.decode(UInt64.self, forKey: .manifestVersion),
            bytesRemaining: try container.decodeIfPresent(Int.self, forKey: .bytesRemaining) ?? 0,
            missingCount: try container.decodeIfPresent(Int.self, forKey: .missingCount) ?? 0,
            overBudgetCount: try container.decodeIfPresent(Int.self, forKey: .overBudgetCount) ?? 0,
            brokenCount: (try? container.decodeIfPresent(Int.self, forKey: .brokenCount)) ?? nil
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(manifestVersion, forKey: .manifestVersion)
        try container.encode(bytesRemaining, forKey: .bytesRemaining)
        try container.encode(missingCount, forKey: .missingCount)
        try container.encode(overBudgetCount, forKey: .overBudgetCount)
        try container.encodeIfPresent(brokenCount, forKey: .brokenCount)
    }
}

/// Máy con đang phát gì (trường `presenting` của ``NodeReport``, TM.18), gom từ số đã có của máy con để máy chủ không phải
/// suy ra. Đọc khoan dung.
public struct NodePresentingReport: Sendable, Hashable, Codable {
    public enum Audio: String, Sendable, Hashable, Codable, CaseIterable {
        case playing
        /// Được đặt nhận tiếng mà chưa phát được (đang chờ đệm, mất luồng, không có thiết bị).
        case waiting
        case off
    }

    /// Chiều cao (điểm ảnh) của nguồn hình thấp nhất đang nhận; `nil` khi cảnh không có Nguồn vào.
    public var video: Int?
    /// Số khung hình lên trễ từ lúc mở.
    public var lateFrames: Int
    public var audio: Audio

    public init(video: Int? = nil, lateFrames: Int = 0, audio: Audio = .off) {
        self.video = video.flatMap { $0 > 0 ? $0 : nil }
        self.lateFrames = max(lateFrames, 0)
        self.audio = audio
    }

    /// Theo tình trạng tiếng chương trình của máy con.
    public static func audio(_ report: NodeProgramAudioReport?) -> Audio {
        switch report?.state {
        case .playing: .playing
        case .silent, .noDevice: .waiting
        case .off, nil: .off
        }
    }

    private enum CodingKeys: String, CodingKey {
        case video
        case lateFrames
        case audio
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = ((try? container.decodeIfPresent(String.self, forKey: .audio)) ?? nil) ?? ""
        self.init(
            video: (try? container.decodeIfPresent(Int.self, forKey: .video)) ?? nil,
            lateFrames: ((try? container.decodeIfPresent(Int.self, forKey: .lateFrames)) ?? nil) ?? 0,
            audio: Audio(rawValue: raw) ?? .off)
    }
}

/// Tình trạng máy con gửi về máy chủ (`POST /node/report`, 2 giây một lần).
///
/// Có trần: mỗi mảng tối đa `maxEntries` mục, phần dư bị cắt và `truncated` bật. Trần áp cả khi dựng lẫn khi giải mã
/// (máy chủ không tin số mục một máy con gửi lên).
public struct NodeReport: Sendable, Equatable, Codable {
    public static let maxEntries = 200

    public var nodeID: NodeID
    public var app: NodeAppInfo
    /// `epoch` của máy chủ mà các cảnh đã áp thuộc về; `nil` khi chưa nhận cảnh nào.
    public var epoch: UUID?
    /// `revision` của cảnh đang vẽ theo từng Đầu ra đích. JSON là đối tượng khoá chuỗi (`{"program": 12}`).
    public var applied: [OutputTarget: UInt64]
    public private(set) var missingMedia: [MediaID]
    public private(set) var missingFonts: [String]
    public private(set) var unsupportedInputs: [InputSourceID]
    /// Số cảnh không giải mã được từ lúc mở (khác phiên bản, tin hỏng).
    public var incompatibleScenes: Int
    public private(set) var displays: [NodeDisplay]
    public var clock: NodeClockReport?
    public var health: NodeHealthReport?
    /// Tiến độ chép media (TM.3); `nil` thì không ghi ra JSON, tin cũ thiếu trường vẫn đọc được.
    public var media: NodeMediaReport?
    /// Camera của máy con cho máy chủ dùng (TM.12, tuỳ chọn): chỉ có khi máy con bật "Cho máy chủ dùng camera của
    /// máy này" và có quyền; `nil` thì không ghi ra JSON (máy con bản cũ, hay không chia sẻ). Tối đa 8 mục, trùng `key`
    /// giữ mục đầu, mục hỏng bị bỏ.
    public private(set) var cameras: [NodeCameraInfo]?
    /// Công tắc chia sẻ camera của máy con (TM.12, tuỳ chọn; giá trị lạ đọc thành `nil`).
    public var cameraShare: NodeCameraShare?
    /// Tình trạng phát tiếng chương trình (TM.15, tuỳ chọn); `nil` thì không ghi ra JSON.
    public var programAudio: NodeProgramAudioReport?
    /// Số đo đường nối (TM.14, tuỳ chọn): chỉ máy con đường xa gửi; `nil` thì không ghi ra JSON.
    public var link: NodeLinkStats?
    /// Hệ thống đang giữ được máy con thức (TM.18, tuỳ chọn): chỉ máy con đường xa gửi, như ba trường dưới.
    public var awake: Bool?
    /// Đang hiện, hay vừa hiện, Trang chờ (TM.18); chỉ khi máy chủ có đặt Trang chờ.
    public var holding: Bool?
    /// Đang phát gì (TM.18).
    public var presenting: NodePresentingReport?
    /// Máy con giải nén được gì (TM.17, tuỳ chọn): chỉ máy con đường xa gửi, như trường dưới.
    public var decode: NodeDecodeReport?
    /// Các nguồn đang nhận, theo hồ sơ (TM.17). Tối đa ``NodeReceivedInput/maxItems`` mục, mục hỏng bị bỏ.
    public private(set) var inputs: [NodeReceivedInput]?
    /// Số địa chỉ tự nhận là máy chủ mà không chứng minh được trong 10 phút gần nhất (TM.19, tuỳ chọn): kẹp 0 đến 99,
    /// chỉ ghi khi lớn hơn 0.
    public private(set) var unverifiedMasters: Int?
    /// Có mảng bị cắt bớt vì vượt `maxEntries`.
    public private(set) var truncated: Bool

    public init(
        nodeID: NodeID,
        app: NodeAppInfo,
        epoch: UUID? = nil,
        applied: [OutputTarget: UInt64] = [:],
        missingMedia: [MediaID] = [],
        missingFonts: [String] = [],
        unsupportedInputs: [InputSourceID] = [],
        incompatibleScenes: Int = 0,
        displays: [NodeDisplay] = [],
        clock: NodeClockReport? = nil,
        health: NodeHealthReport? = nil,
        media: NodeMediaReport? = nil,
        cameras: [NodeCameraInfo]? = nil,
        cameraShare: NodeCameraShare? = nil,
        programAudio: NodeProgramAudioReport? = nil,
        link: NodeLinkStats? = nil,
        awake: Bool? = nil,
        holding: Bool? = nil,
        presenting: NodePresentingReport? = nil,
        decode: NodeDecodeReport? = nil,
        inputs: [NodeReceivedInput]? = nil,
        unverifiedMasters: Int? = nil,
        truncated: Bool = false
    ) {
        self.nodeID = nodeID
        self.app = app
        self.epoch = epoch
        self.applied = applied
        self.incompatibleScenes = max(incompatibleScenes, 0)
        self.clock = clock
        self.health = health
        self.media = media
        self.cameras = cameras.map(NodeCameraInfo.cleaned)
        self.cameraShare = cameraShare
        self.programAudio = programAudio
        self.link = link
        self.awake = awake
        self.holding = holding
        self.presenting = presenting
        self.decode = decode
        self.inputs = inputs.map(NodeReceivedInput.cleaned)
        self.unverifiedMasters = unverifiedMasters.map { min(max($0, 0), 99) }.flatMap { $0 > 0 ? $0 : nil }
        var cut = truncated
        self.missingMedia = Self.capped(missingMedia, &cut)
        self.missingFonts = Self.capped(missingFonts, &cut)
        self.unsupportedInputs = Self.capped(unsupportedInputs, &cut)
        self.displays = Self.capped(displays, &cut)
        self.truncated = cut
    }

    /// Đặt danh sách camera (đã làm sạch như khi dựng).
    public mutating func setCameras(_ list: [NodeCameraInfo]?) {
        cameras = list.map(NodeCameraInfo.cleaned)
    }

    /// Đặt số địa chỉ chứng minh hỏng (TM.19), kẹp như khi dựng.
    public mutating func setUnverifiedMasters(_ count: Int) {
        unverifiedMasters = count > 0 ? min(count, 99) : nil
    }

    /// Đặt các nguồn đang nhận (đã làm sạch như khi dựng).
    public mutating func setInputs(_ list: [NodeReceivedInput]?) {
        inputs = list.map(NodeReceivedInput.cleaned)
    }

    private static func capped<T>(_ values: [T], _ truncated: inout Bool) -> [T] {
        guard values.count > maxEntries else {
            return values
        }
        truncated = true
        return Array(values.prefix(maxEntries))
    }

    private enum CodingKeys: String, CodingKey {
        case nodeID
        case app
        case epoch
        case applied
        case missingMedia
        case missingFonts
        case unsupportedInputs
        case incompatibleScenes
        case displays
        case clock
        case health
        case media
        case cameras
        case cameraShare
        case programAudio
        case link
        case awake
        case holding
        case presenting
        case decode
        case inputs
        case unverifiedMasters
        case truncated
    }

    private struct LenientCamera: Decodable {
        var value: NodeCameraInfo?

        init(from decoder: any Decoder) throws {
            value = try? NodeCameraInfo(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decodeIfPresent([String: UInt64].self, forKey: .applied) ?? [:]
        var applied: [OutputTarget: UInt64] = [:]
        for (key, revision) in raw {
            // Đầu ra đích lạ (máy con bản mới hơn) thì bỏ.
            if let target = OutputTarget(rawValue: key) {
                applied[target] = revision
            }
        }
        self.init(
            nodeID: try container.decode(NodeID.self, forKey: .nodeID),
            app: try container.decode(NodeAppInfo.self, forKey: .app),
            epoch: try container.decodeIfPresent(UUID.self, forKey: .epoch),
            applied: applied,
            missingMedia: try container.decodeIfPresent([MediaID].self, forKey: .missingMedia) ?? [],
            missingFonts: try container.decodeIfPresent([String].self, forKey: .missingFonts) ?? [],
            unsupportedInputs: try container.decodeIfPresent([InputSourceID].self, forKey: .unsupportedInputs) ?? [],
            incompatibleScenes: try container.decodeIfPresent(Int.self, forKey: .incompatibleScenes) ?? 0,
            displays: try container.decodeIfPresent([NodeDisplay].self, forKey: .displays) ?? [],
            clock: try container.decodeIfPresent(NodeClockReport.self, forKey: .clock),
            health: try container.decodeIfPresent(NodeHealthReport.self, forKey: .health),
            // Trường hỏng không làm hỏng cả báo cáo.
            media: try? container.decodeIfPresent(NodeMediaReport.self, forKey: .media),
            cameras: ((try? container.decodeIfPresent([LenientCamera].self, forKey: .cameras)) ?? nil)?
                .compactMap(\.value),
            cameraShare: (try? container.decodeIfPresent(NodeCameraShare.self, forKey: .cameraShare)) ?? nil,
            programAudio: (try? container.decodeIfPresent(NodeProgramAudioReport.self, forKey: .programAudio)) ?? nil,
            link: (try? container.decodeIfPresent(NodeLinkStats.self, forKey: .link)) ?? nil,
            awake: (try? container.decodeIfPresent(Bool.self, forKey: .awake)) ?? nil,
            holding: (try? container.decodeIfPresent(Bool.self, forKey: .holding)) ?? nil,
            presenting: (try? container.decodeIfPresent(NodePresentingReport.self, forKey: .presenting)) ?? nil,
            decode: (try? container.decodeIfPresent(NodeDecodeReport.self, forKey: .decode)) ?? nil,
            inputs: ((try? container.decodeIfPresent([NodeLenientElement<NodeReceivedInput>].self, forKey: .inputs))
                ?? nil)?.compactMap(\.value),
            unverifiedMasters: (try? container.decodeIfPresent(Int.self, forKey: .unverifiedMasters)) ?? nil,
            truncated: try container.decodeIfPresent(Bool.self, forKey: .truncated) ?? false
        )
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(nodeID, forKey: .nodeID)
        try container.encode(app, forKey: .app)
        try container.encodeIfPresent(epoch, forKey: .epoch)
        var raw: [String: UInt64] = [:]
        for (target, revision) in applied {
            raw[target.rawValue] = revision
        }
        try container.encode(raw, forKey: .applied)
        try container.encode(missingMedia, forKey: .missingMedia)
        try container.encode(missingFonts, forKey: .missingFonts)
        try container.encode(unsupportedInputs, forKey: .unsupportedInputs)
        try container.encode(incompatibleScenes, forKey: .incompatibleScenes)
        try container.encode(displays, forKey: .displays)
        try container.encodeIfPresent(clock, forKey: .clock)
        try container.encodeIfPresent(health, forKey: .health)
        try container.encodeIfPresent(media, forKey: .media)
        try container.encodeIfPresent(cameras, forKey: .cameras)
        try container.encodeIfPresent(cameraShare, forKey: .cameraShare)
        try container.encodeIfPresent(programAudio, forKey: .programAudio)
        try container.encodeIfPresent(link, forKey: .link)
        try container.encodeIfPresent(awake, forKey: .awake)
        try container.encodeIfPresent(holding, forKey: .holding)
        try container.encodeIfPresent(presenting, forKey: .presenting)
        try container.encodeIfPresent(decode, forKey: .decode)
        try container.encodeIfPresent(inputs, forKey: .inputs)
        try container.encodeIfPresent(unverifiedMasters, forKey: .unverifiedMasters)
        try container.encode(truncated, forKey: .truncated)
    }
}
