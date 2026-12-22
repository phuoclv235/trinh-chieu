import CoreModel
import Foundation

// Câu chữ của mẫu TM.18m (`design/nodes.html`, Phuoc duyệt 2026-12-22): thẻ máy con đường xa có tình trạng phòng phụ, hộp
// mất liên lạc, khối tình trạng lớn ở cửa sổ máy con. Thuần, giao diện chỉ vẽ.

extension NodeRow {
    /// Dòng "Trang chờ" của một máy con đường xa.
    public struct Holding: Sendable, Equatable {
        /// Bản đang có hiệu lực.
        public var page: NodeHoldingPage
        /// Tên tệp đã chọn; `nil` là ảnh cấp sẵn, hay tệp không còn trong thư viện.
        public var mediaName: String?
        /// Tệp đã chọn không còn trong thư viện: máy con hiện ảnh cấp sẵn.
        public var isMissing: Bool

        public init(page: NodeHoldingPage, mediaName: String? = nil, isMissing: Bool = false) {
            self.page = page
            self.mediaName = mediaName
            self.isMissing = isMissing
        }
    }

    public struct FarRoom: Sendable, Equatable {
        /// Dòng "Đang phát"; `nil` khi mất liên lạc hay máy con chưa báo.
        public var playing: Fact?
        public var holding: Holding
        /// Màn phòng phụ đang hiện Trang chờ (suy từ số giây mất liên lạc, vì máy con không báo được).
        public var isHolding: Bool
        /// Các việc gần nhất, mới trước.
        public var recent: [NodeJournalLine]
        /// Hộp mất liên lạc có nút "Xem hướng dẫn dự phòng".
        public var showsBackupGuide: Bool
    }

    /// Gắn phần phòng phụ. Gọi sau `attachRemote` và `attachAudio`: mất liên lạc thì phần này thay lời của hộp cảnh báo,
    /// dòng "Mạng", "Tiếng" và cỡ màn. `recent`: việc gần nhất từ nhật ký.
    public mutating func attachFarRoom(
        status: NodeStatus?, holding: Holding, recent: [NodeJournalLine], now: Date, timeZone: TimeZone = .current
    ) {
        guard isFar else {
            farRoom = nil
            return
        }
        let isLost = lamp == .lost
        let lostFor = lastHeard.map { max(now.timeIntervalSince($0), 0) } ?? 0
        // Máy con phải từng báo trong lần mở này của máy chủ, và là bản biết Trang chờ; không thì không biết màn nó hiện gì.
        let isHolding =
            isLost && status?.report?.holding != nil && holding.page.isActive
            && lostFor >= TimeInterval(holding.page.afterSeconds)
        farRoom = FarRoom(
            playing: isLost ? nil : NodeHostText.playingFact(status), holding: holding, isHolding: isHolding,
            recent: recent, showsBackupGuide: isLost && status?.report != nil)
        guard isLost, status?.report != nil, let lastHeard else {
            return
        }
        alert = NodeHostText.farRoomLost(seconds: Int(lostFor), isHolding: isHolding)
        seenText = "Mất liên lạc · \(NodeHostText.span(Int(lostFor)))"
        network = Fact(
            kind: .warn, lead: "Không có trả lời từ \(NodeHostText.clockTime(lastHeard, timeZone: timeZone)).",
            text: "Đang thử nối lại mỗi \(Int(NodeReconnectPolicy.steadyDelay)) giây", fraction: nil)
        if audio.source == .program {
            audio.note = "Phòng phụ đang im"
        }
        for index in displays.indices where displays[index].held && displays[index].target != nil {
            displays[index].size = isHolding ? "Trang chờ" : "giữ hình cuối"
        }
    }
}

extension NodeHostText {
    public static let playingField = "Đang phát"
    public static let holdingField = "Trang chờ"
    public static let holdingBefore = "Hiện khi mất liên lạc quá"
    public static let holdingLabel = "Hiện Trang chờ sau khi mất liên lạc bao lâu"
    public static let holdingPick = "Chọn ảnh…"
    public static let holdingBuiltIn = "Dùng ảnh cấp sẵn"
    public static let holdingThumbnail = "ĐANG NỐI LẠI"
    public static let holdingShowing = ["Đang hiện trên màn phòng phụ.", " Nối lại là tự về cảnh đang chiếu"]
    /// Các mức của ô chọn thời gian chờ, giây; 0 là không bao giờ.
    public static let holdingChoices = [10, 30, 60, 120, 0]

    public static func holdingChoice(_ seconds: Int) -> String {
        seconds > 0 ? "\(seconds) giây" : "Không bao giờ, giữ hình cuối"
    }

    /// Các mức cho ô chọn, thêm mức đang đặt khi nó không nằm trong danh sách (đặt bằng khoá thử).
    public static func holdingChoices(including seconds: Int) -> [Int] {
        guard !holdingChoices.contains(seconds) else {
            return holdingChoices
        }
        return (holdingChoices.dropLast() + [seconds]).sorted() + [0]
    }

    /// "Hình 1080p · Tiếng đang phát · Chữ khớp"; `nil` khi máy con chưa báo (bản cũ).
    static func playingFact(_ status: NodeStatus?) -> NodeRow.Fact? {
        guard let status, let presenting = status.report?.presenting else {
            return nil
        }
        let picture = presenting.video.map { "Hình \($0)p" } ?? "Không có camera hay Zoom"
        let sound: String
        switch presenting.audio {
        case .playing: sound = "Tiếng đang phát"
        case .waiting: sound = "Tiếng đang chờ"
        case .off: sound = "Tiếng tắt"
        }
        let matches =
            !status.epochMismatch && !status.incompatible
            && !status.behind.values.contains { $0 >= NodeStatus.laggingRevisions }
        return NodeRow.Fact(
            kind: matches && presenting.audio != .waiting ? .ok : .warn, lead: "",
            text: [picture, sound, matches ? "Chữ khớp" : "Chữ đang trễ"].joined(separator: " · "), fraction: nil)
    }

    /// Hộp đỏ trên thẻ của phòng phụ đang mất liên lạc.
    static func farRoomLost(seconds: Int, isHolding: Bool) -> NodeRow.Alert {
        let screen = isHolding ? "Màn phòng phụ đang hiện Trang chờ, loa im." : "Màn phòng phụ giữ hình cuối, loa im."
        let hint =
            seconds > remoteLostHintAfter
            ? "Nhắn người phụ trách chuyển sang Zoom dự phòng."
            : "Quá \(remoteLostHintAfter) giây: nhắn người phụ trách chuyển sang Zoom dự phòng."
        return .lost(
            lead: "Phòng phụ mất liên lạc \(span(seconds)), đang tự nối lại.",
            text: screen + " " + hint)
    }

    // MARK: - Hướng dẫn dự phòng

    public static let backupGuideButton = "Xem hướng dẫn dự phòng"
    public static let backupGuideTitle = "Hướng dẫn dự phòng cho phòng phụ"
    /// Rút gọn từ `docs/huong-dan-phong-nhom-phu.md` mục 7.
    public static let backupGuideSteps = [
        "Chờ 30 giây. Hệ thống tự nối lại, không cần bấm gì ở cả hai nơi.",
        "Nhắn người phụ trách phòng phụ xem mạng và VPN của phòng còn chạy không.",
        "Quá 60 giây: nhắn người phụ trách mở Zoom dự phòng trên máy khác hay điện thoại, rồi nối ra màn và loa.",
        "Không đóng Hệ thống trên máy con. Có mạng lại là máy tự nối, không phải ghép lại.",
        "Hình và tiếng về lại thì tắt tiếng Zoom trước, rồi đưa màn và loa về máy con.",
    ]
}

// MARK: - Cửa sổ máy con (mẫu `node-window-audio-status`, `-weak`, `-lost`)

/// Khối tình trạng lớn của máy con phòng phụ, đọc được từ xa.
public struct NodeStatusBlock: Sendable, Equatable {
    public enum Tone: String, Sendable, Hashable {
        case ok
        case weak
        case lost
    }

    public var tone: Tone
    public var title: String
    public var detail: String
}

public struct NodeStatusBlockInput: Sendable, Equatable {
    public var isFar: Bool
    public var phase: NodeClientPhase
    public var isWeak = false
    /// Số giây mất liên lạc.
    public var lostFor: TimeInterval = 0
    public var isHolding = false
    /// Chiều cao nguồn hình thấp nhất đang nhận; `nil` khi cảnh không có Nguồn vào.
    public var videoHeight: Int?
    /// Tình trạng tiếng chương trình; `nil` khi máy chủ không đặt máy này nhận.
    public var programAudio: NodeProgramAudioReport?
    public var playoutMs = 0
    /// Hình đang bị hạ vì đường truyền (TM.17, ``NodeFarPictureTracker``).
    public var isPictureLowered = false

    public init(isFar: Bool, phase: NodeClientPhase) {
        self.isFar = isFar
        self.phase = phase
    }
}

extension NodeModeText {
    /// `nil` với máy mạng nội bộ, lúc ghép, và khi khác phiên bản (lời báo sẵn có lo phần đó).
    public static func statusBlock(_ input: NodeStatusBlockInput) -> NodeStatusBlock? {
        guard input.isFar else {
            return nil
        }
        switch input.phase {
        case .online where input.isWeak:
            return NodeStatusBlock(
                tone: .weak, title: "Đường yếu, Hệ thống đang tự chỉnh",
                detail: (input.isPictureLowered ? "Hình tạm hạ độ nét. " : "")
                    + "Chữ và tiếng không đổi. Không cần bấm gì.")
        case .online:
            var parts = [input.videoHeight.map { "Hình \($0)p" } ?? "Đang nhận cảnh"]
            switch input.programAudio?.state {
            case .playing?: parts.append("tiếng đang phát")
            case .silent?, .noDevice?, .off?: parts.append("tiếng đang chờ")
            case nil: break
            }
            if input.playoutMs > 0 {
                parts.append("phát chậm \(NodeHostText.seconds(input.playoutMs)) so với hội trường chính")
            }
            return NodeStatusBlock(
                tone: .ok, title: "Đang nhận từ hội trường chính", detail: parts.joined(separator: " · "))
        case .reconnecting:
            let total = input.lostFor.isFinite ? min(max(Int(input.lostFor), 0), 359_999) : 0
            func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
            let clock =
                (total >= 3_600 ? "\(two(total / 3_600)):" : "") + "\(two(total % 3_600 / 60)):\(two(total % 60))"
            return NodeStatusBlock(
                tone: .lost, title: "Mất liên lạc \(clock), đang tự nối lại",
                detail: "Không cần bấm gì. "
                    + (input.isHolding ? "Màn đang hiện Trang chờ." : "Màn đang giữ hình cuối.")
                    + (total > NodeHostText.remoteLostHintAfter ? " Nếu cần, mở Zoom theo hướng dẫn dự phòng." : ""))
        default:
            return nil
        }
    }

    /// Tình trạng tiếng khi mất liên lạc.
    public static let audioLostText = "Đang im vì mất liên lạc. Có lại đường là tự phát"
    public static let holdingTag = "Trang chờ"

    /// Dòng dưới tên màn khi màn đó đang hiện Trang chờ.
    public static func holdingDetail(index: Int) -> String { "Màn \(index + 1) · đang hiện Trang chờ" }
}
