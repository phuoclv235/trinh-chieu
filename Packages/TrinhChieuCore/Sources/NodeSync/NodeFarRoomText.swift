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
        seenText = UIText.s("Mất liên lạc · %@", "\(NodeHostText.span(Int(lostFor)))")
        network = Fact(
            kind: .warn,
            lead: UIText.s("Không có trả lời từ %@.", "\(NodeHostText.clockTime(lastHeard, timeZone: timeZone))"),
            text: UIText.s("Đang thử nối lại mỗi %@ giây", "\(Int(NodeReconnectPolicy.steadyDelay))"), fraction: nil)
        if audio.source == .program {
            audio.note = UIText.t("Phòng phụ đang im")
        }
        for index in displays.indices where displays[index].held && displays[index].target != nil {
            displays[index].size = isHolding ? UIText.t("Trang chờ") : UIText.t("giữ hình cuối")
        }
    }
}

extension NodeHostText {
    public static let playingField = UIText.t("Đang phát")
    public static let holdingField = UIText.t("Trang chờ")
    public static let holdingBefore = UIText.t("Hiện khi mất liên lạc quá")
    public static let holdingLabel = UIText.t("Hiện Trang chờ sau khi mất liên lạc bao lâu")
    public static let holdingPick = UIText.t("Chọn ảnh…")
    public static let holdingBuiltIn = UIText.t("Dùng ảnh cấp sẵn")
    public static let holdingThumbnail = UIText.t("ĐANG NỐI LẠI")
    public static let holdingShowing = [
        UIText.t("Đang hiện trên màn phòng phụ."), UIText.t(" Nối lại là tự về cảnh đang chiếu"),
    ]
    /// Các mức của ô chọn thời gian chờ, giây; 0 là không bao giờ.
    public static let holdingChoices = [10, 30, 60, 120, 0]

    public static func holdingChoice(_ seconds: Int) -> String {
        seconds > 0 ? UIText.s("%@ giây", "\(seconds)") : UIText.t("Không bao giờ, giữ hình cuối")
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
        let picture = presenting.video.map { UIText.s("Hình %@p", "\($0)") } ?? UIText.t("Không có camera hay Zoom")
        let sound: String
        switch presenting.audio {
        case .playing: sound = UIText.t("Tiếng đang phát")
        case .waiting: sound = UIText.t("Tiếng đang chờ")
        case .off: sound = UIText.t("Tiếng tắt")
        }
        let matches =
            !status.epochMismatch && !status.incompatible
            && !status.behind.values.contains { $0 >= NodeStatus.laggingRevisions }
        return NodeRow.Fact(
            kind: matches && presenting.audio != .waiting ? .ok : .warn, lead: "",
            text: [picture, sound, matches ? UIText.t("Chữ khớp") : UIText.t("Chữ đang trễ")].joined(separator: " · "),
            fraction: nil)
    }

    /// Hộp đỏ trên thẻ của phòng phụ đang mất liên lạc.
    static func farRoomLost(seconds: Int, isHolding: Bool) -> NodeRow.Alert {
        let screen =
            isHolding
            ? UIText.t("Màn phòng phụ đang hiện Trang chờ, loa im.") : UIText.t("Màn phòng phụ giữ hình cuối, loa im.")
        let hint =
            seconds > remoteLostHintAfter
            ? UIText.t("Nhắn người phụ trách chuyển sang Zoom dự phòng.")
            : UIText.s("Quá %@ giây: nhắn người phụ trách chuyển sang Zoom dự phòng.", "\(remoteLostHintAfter)")
        return .lost(
            lead: UIText.s("Phòng phụ mất liên lạc %@, đang tự nối lại.", "\(span(seconds))"),
            text: screen + " " + hint)
    }

    // MARK: - Hướng dẫn dự phòng

    public static let backupGuideButton = UIText.t("Xem hướng dẫn dự phòng")
    public static let backupGuideTitle = UIText.t("Hướng dẫn dự phòng cho phòng phụ")
    /// Rút gọn từ `docs/huong-dan-phong-nhom-phu.md` mục 7.
    public static let backupGuideSteps = [
        UIText.t("Chờ 30 giây. Hệ thống tự nối lại, không cần bấm gì ở cả hai nơi."),
        UIText.t("Nhắn người phụ trách phòng phụ xem mạng và VPN của phòng còn chạy không."),
        UIText.t(
            "Quá 60 giây: nhắn người phụ trách mở Zoom dự phòng trên máy khác hay điện thoại, rồi nối ra màn và loa."),
        UIText.t("Không đóng Hệ thống trên máy con. Có mạng lại là máy tự nối, không phải ghép lại."),
        UIText.t("Hình và tiếng về lại thì tắt tiếng Zoom trước, rồi đưa màn và loa về máy con."),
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
                tone: .weak, title: UIText.t("Đường yếu, Hệ thống đang tự chỉnh"),
                detail: (input.isPictureLowered ? UIText.t("Hình tạm hạ độ nét. ") : "")
                    + UIText.t("Chữ và tiếng không đổi. Không cần bấm gì."))
        case .online:
            var parts = [input.videoHeight.map { UIText.s("Hình %@p", "\($0)") } ?? UIText.t("Đang nhận cảnh")]
            switch input.programAudio?.state {
            case .playing?: parts.append(UIText.t("tiếng đang phát"))
            case .silent?, .noDevice?, .off?: parts.append(UIText.t("tiếng đang chờ"))
            case nil: break
            }
            if input.playoutMs > 0 {
                parts.append(
                    UIText.s("phát chậm %@ so với hội trường chính", "\(NodeHostText.seconds(input.playoutMs))"))
            }
            return NodeStatusBlock(
                tone: .ok, title: UIText.t("Đang nhận từ hội trường chính"), detail: parts.joined(separator: " · "))
        case .reconnecting:
            let total = input.lostFor.isFinite ? min(max(Int(input.lostFor), 0), 359_999) : 0
            func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
            let clock =
                (total >= 3_600 ? "\(two(total / 3_600)):" : "") + "\(two(total % 3_600 / 60)):\(two(total % 60))"
            return NodeStatusBlock(
                tone: .lost, title: UIText.s("Mất liên lạc %@, đang tự nối lại", "\(clock)"),
                detail: UIText.t("Không cần bấm gì. ")
                    + (input.isHolding ? UIText.t("Màn đang hiện Trang chờ.") : UIText.t("Màn đang giữ hình cuối."))
                    + (total > NodeHostText.remoteLostHintAfter
                        ? UIText.t(" Nếu cần, mở Zoom theo hướng dẫn dự phòng.") : ""))
        default:
            return nil
        }
    }

    /// Tình trạng tiếng khi mất liên lạc.
    public static let audioLostText = UIText.t("Đang im vì mất liên lạc. Có lại đường là tự phát")
    public static let holdingTag = UIText.t("Trang chờ")

    /// Dòng dưới tên màn khi màn đó đang hiện Trang chờ.
    public static func holdingDetail(index: Int) -> String { UIText.s("Màn %@ · đang hiện Trang chờ", "\(index + 1)") }
}
