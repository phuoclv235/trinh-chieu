import CoreModel
import Foundation

/// Cảnh báo về một máy con, để ứng dụng đưa vào thanh cảnh báo (TM.5). Enum thuần, không chữ giao diện.
public enum NodeWarning: Sendable, Hashable {
    /// Không nghe được máy con từ 10 giây.
    case offline(NodeID)
    /// Nghe chậm (3 đến 10 giây) hoặc còn chậm nhiều cảnh so với máy chủ.
    case lagging(NodeID)
    /// Khác phiên bản giao thức, hoặc máy con không giải mã được cảnh.
    case versionMismatch(NodeID)
    /// Máy con còn thiếu ngần ấy media.
    case missingMedia(NodeID, count: Int)
    /// Máy con thiếu các phông này.
    case missingFonts(NodeID, [String])
    /// Máy con không có các nguồn vào này (Zoom, camera, cửa sổ; TM.9).
    case noInputs(NodeID, [InputSourceID])
    /// Máy chủ đang gửi tiếng chương trình, máy con được đặt nhận mà không phát được (TM.15).
    case noProgramAudio(NodeID)
    /// Đường xa tới máy con đang yếu (TM.14).
    case linkWeak(NodeID)
    /// Máy con đường xa đang hiện, hay vừa hiện, Trang chờ (TM.18).
    case holdingShown(NodeID)
    /// Phòng phụ (máy con đường xa) mất liên lạc ngần ấy giây (TM.18), thay `offline`. Chỉ ``NodeWarningGate`` tạo ra.
    case remoteLost(NodeID, seconds: Int)
    /// Máy con thấy một máy tự nhận là máy chủ mà không chứng minh được (TM.19, báo cáo `unverifiedMasters`).
    case unverifiedMaster(NodeID)
}

/// Tình trạng một máy con ở máy chủ (chấm trên thanh công cụ, dòng ở Cài đặt › Máy con).
public struct NodeStatus: Sendable, Equatable {
    /// Chậm từ chừng này cảnh trở lên ở một Đầu ra đích thì cảnh báo `lagging`.
    public static let laggingRevisions: UInt64 = 3

    public var nodeID: NodeID
    /// Theo lần cuối nghe được máy con.
    public var health: NodeLinkHealth
    public var lastHeard: Date?
    /// Đang có luồng `/node/events` mở.
    public var connected: Bool
    /// Số `revision` máy chủ đã phát trừ số máy con đã áp, theo Đầu ra đích được gán; chỉ tính khi cùng `epoch`,
    /// chỉ ghi mục lớn hơn 0.
    public var behind: [OutputTarget: UInt64]
    /// Báo cáo gần nhất mang `epoch` khác máy chủ (máy con chưa nhận cảnh của lần mở này).
    public var epochMismatch: Bool
    /// Khác phiên bản giao thức, hoặc có cảnh không giải mã được.
    public var incompatible: Bool
    /// Số media còn thiếu: `media.missingCount` khi máy con có gửi tiến độ chép media, không thì số media cảnh
    /// đang vẽ còn thiếu.
    public var missingMediaCount: Int
    /// Tiến độ chép media gần nhất (TM.3): phiên bản danh sách, số byte còn phải tải, số mục vượt trần.
    public var media: NodeMediaReport?
    public var missingFonts: [String]
    public var unsupportedInputs: [InputSourceID]
    public var clock: NodeClockReport?
    /// Báo cáo gần nhất (`nil` khi chưa nhận).
    public var report: NodeReport?
    /// Từ lúc nào máy con đáng lẽ phát tiếng chương trình mà báo cáo nói không phát (TM.15); `nil` khi đang phát hay
    /// không được đặt nhận. ``NodeWarningGate`` chỉ báo sau ``NodeWarningGate/programAudioGrace`` giây.
    public var programAudioMissingSince: Date?
    /// Đường nối của máy con (TM.14).
    public var link: NodeLink
    /// Số đo của máy con đường xa (dòng "Mạng"); `nil` là "Chưa đo" hay máy nội bộ.
    public var linkStats: NodeLinkStats?
    /// Hạng đường của máy con đường xa; `nil` khi chưa đo hay máy nội bộ.
    public var linkGrade: NodeLinkGrade?
    /// Tốc độ máy chủ đang gửi cho máy con này, bit mỗi giây (tầng ứng dụng điền từ ``NodeSendMeter``); `nil` khi chưa
    /// đo.
    public var sendBitsPerSecond: Double?

    public init(
        nodeID: NodeID,
        health: NodeLinkHealth,
        lastHeard: Date? = nil,
        connected: Bool = false,
        behind: [OutputTarget: UInt64] = [:],
        epochMismatch: Bool = false,
        incompatible: Bool = false,
        missingMediaCount: Int = 0,
        media: NodeMediaReport? = nil,
        missingFonts: [String] = [],
        unsupportedInputs: [InputSourceID] = [],
        clock: NodeClockReport? = nil,
        report: NodeReport? = nil,
        programAudioMissingSince: Date? = nil,
        link: NodeLink = .lan,
        linkStats: NodeLinkStats? = nil,
        linkGrade: NodeLinkGrade? = nil,
        sendBitsPerSecond: Double? = nil
    ) {
        self.nodeID = nodeID
        self.health = health
        self.lastHeard = lastHeard
        self.connected = connected
        self.behind = behind
        self.epochMismatch = epochMismatch
        self.incompatible = incompatible
        self.missingMediaCount = missingMediaCount
        self.media = media
        self.missingFonts = missingFonts
        self.unsupportedInputs = unsupportedInputs
        self.clock = clock
        self.report = report
        self.programAudioMissingSince = programAudioMissingSince
        self.link = link
        self.linkStats = linkStats
        self.linkGrade = linkGrade
        self.sendBitsPerSecond = sendBitsPerSecond
    }

    /// Cảnh báo dựng từ tình trạng. Máy con đỏ (mất liên lạc) chỉ có `offline`: báo cáo cũ không còn đáng tin.
    public var warnings: [NodeWarning] {
        if health == .offline {
            return [.offline(nodeID)]
        }
        var result: [NodeWarning] = []
        if health == .lagging || behind.values.contains(where: { $0 >= Self.laggingRevisions }) {
            result.append(.lagging(nodeID))
        }
        if incompatible {
            result.append(.versionMismatch(nodeID))
        }
        if missingMediaCount > 0 {
            result.append(.missingMedia(nodeID, count: missingMediaCount))
        }
        if !missingFonts.isEmpty {
            result.append(.missingFonts(nodeID, missingFonts))
        }
        if !unsupportedInputs.isEmpty {
            result.append(.noInputs(nodeID, unsupportedInputs))
        }
        if programAudioMissingSince != nil {
            result.append(.noProgramAudio(nodeID))
        }
        if linkGrade == .weak {
            result.append(.linkWeak(nodeID))
        }
        if (report?.unverifiedMasters ?? 0) > 0 {
            result.append(.unverifiedMaster(nodeID))
        }
        return result
    }
}
