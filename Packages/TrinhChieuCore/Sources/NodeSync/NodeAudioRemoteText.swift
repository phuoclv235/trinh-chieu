import CoreModel
import Foundation

// Câu chữ của mẫu TM.14m (`design/nodes.html`, Phuoc duyệt 2026-12-22): tiếng chương trình, máy con đường xa, nút "Gửi
// tiếng" trên thanh công cụ và mục "Tiếng của máy này" ở cửa sổ máy con. Thuần, giao diện chỉ vẽ.

extension NodeRow {
    /// Dòng "Độ trễ phát" của máy con đường xa.
    public struct Playout: Sendable, Equatable {
        /// Mức đang áp (mili giây, 500...3000).
        public var delayMs: Int
        /// "Tự chỉnh" đang bật.
        public var isAuto: Bool
        public var note: String
    }

    /// Dòng "Tiếng" của một máy con.
    public struct Audio: Sendable, Equatable {
        public var source: NodeAudioSource
        public var note: String?
        /// Đặt nhận mà chưa có tiếng: chữ vàng chanh.
        public var isWaiting: Bool
        /// Mức đệm khi đang phát tiếng chương trình.
        public var bufferMs: Int?
    }

    static func remotePartsEqual(_ lhs: NodeRow, _ rhs: NodeRow) -> Bool {
        lhs.isFar == rhs.isFar && lhs.isWeak == rhs.isWeak && lhs.network == rhs.network && lhs.playout == rhs.playout
            && lhs.audio == rhs.audio && lhs.farRoom == rhs.farRoom && lhs.picture == rhs.picture
    }

    /// Gắn dòng "Mạng" và "Độ trễ phát". `raisedFrom`: mức trước khi Hệ thống tự tăng vì đường yếu. Máy mạng nội bộ
    /// không có hai dòng này.
    public mutating func attachRemote(status: NodeStatus?, setting: NodePlayoutSetting?, raisedFrom: Int? = nil) {
        guard isFar else {
            network = nil
            playout = nil
            return
        }
        network =
            lamp == .lost
            ? nil
            : NodeHostText.networkFact(
                stats: status?.linkStats, isWeak: isWeak, bitsPerSecond: status?.sendBitsPerSecond)
        let delay = setting?.delayMs ?? 0
        let isAuto = (setting?.mode ?? .auto) == .auto
        playout = Playout(
            delayMs: delay > 0 ? delay : NodePlayoutAdvisor.defaultDelayMs, isAuto: isAuto,
            note: NodeHostText.playoutNote(isAuto: isAuto, delayMs: delay, raisedFrom: raisedFrom))
    }

    /// Gắn dòng "Tiếng": lựa chọn của máy con, tình trạng gửi ở máy chủ, báo cáo của máy con.
    public mutating func attachAudio(
        source: NodeAudioSource, host: NodeProgramAudioHostStatus, report: NodeProgramAudioReport?
    ) {
        audio = NodeHostText.audioLine(
            source: source, host: host, report: report, isFar: isFar, isLost: lamp == .lost)
    }
}

extension NodeProgramAudioHostStatus {
    /// Số máy con đang nhận khi đường gửi đang chạy; `nil` khi không gửi.
    public var receivingNodes: Int? {
        switch self {
        case .sending(let nodes), .noSignal(let nodes): nodes
        case .off, .waiting, .starting, .noDevice: nil
        }
    }
}

extension NodeHostText {
    // MARK: - Số

    /// "1,0 giây".
    public static func seconds(_ milliseconds: Int) -> String {
        UIText.s("%@ giây", "\(decimal(Double(max(milliseconds, 0)) / 1000))")
    }

    /// Mức đệm: "200 ms", từ nửa giây trở lên thì "0,9 giây".
    public static func bufferText(_ milliseconds: Int) -> String {
        milliseconds < 500 ? "\(max(milliseconds, 0)) ms" : seconds(milliseconds)
    }

    /// Tốc độ gửi: "9,2 Mb/s".
    static func megabits(_ bitsPerSecond: Double) -> String {
        "\(decimal(max(bitsPerSecond, 0) / 1_000_000)) Mb/s"
    }

    // MARK: - Máy con đường xa (mẫu `settings-remote`, `settings-remote-weak`)

    public static let farLabel = UIText.t("Đường xa")
    public static let farHelp = UIText.t("Nối qua VPN từ ngoài mạng nội bộ")
    public static let playoutField = UIText.t("Độ trễ phát")
    public static let playoutAuto = UIText.t("Tự chỉnh")
    public static let playoutAutoHelp = UIText.t("Hệ thống tự tăng giảm độ trễ theo độ rung của đường truyền")

    /// "38 ms · mất gói 0,1%", đứng sau chữ "Khứ hồi".
    static func linkText(_ stats: NodeLinkStats) -> String {
        UIText.s("%@ ms · mất gói %@%%", "\(Int((stats.roundTrip * 1000).rounded()))", "\(decimal(stats.lossPercent))")
    }

    /// Dòng "Mạng": khứ hồi, mất gói, tốc độ đang gửi. Đường yếu thì hai số đầu in đậm kèm dấu cảnh báo.
    public static func networkFact(stats: NodeLinkStats?, isWeak: Bool, bitsPerSecond: Double?) -> NodeRow.Fact {
        guard let stats else {
            return NodeRow.Fact(kind: .none, lead: "", text: UIText.t("Chưa đo"), fraction: nil)
        }
        let link = UIText.t("Khứ hồi ") + linkText(stats)
        let rate = bitsPerSecond.map { UIText.s("· đang gửi %@", "\(megabits($0))") } ?? ""
        if isWeak {
            return NodeRow.Fact(kind: .warn, lead: link, text: rate, fraction: nil)
        }
        return NodeRow.Fact(kind: .ok, lead: "", text: rate.isEmpty ? link : link + " " + rate, fraction: nil)
    }

    static func playoutNote(isAuto: Bool, delayMs: Int, raisedFrom: Int?) -> String {
        if isAuto, let raisedFrom, raisedFrom > 0, raisedFrom < delayMs {
            return UIText.s("tự tăng từ %@ vì đường rung", "\(decimal(Double(raisedFrom) / 1000))")
        }
        return UIText.t("hình, tiếng, chữ khớp nhau")
    }

    // MARK: - Cho nối từ xa qua VPN

    public static let remoteAccessField = UIText.t("Cho nối từ xa qua VPN")
    public static let remoteAccessHint =
        UIText.t(
            "Chỉ nhận máy con có địa chỉ trong dải này. Không mở cổng ra Internet; để trống là chỉ nhận máy trong mạng nội bộ"
        )
    public static let remoteAccessLabel = UIText.t("Dải địa chỉ VPN được nối, dạng địa chỉ/số bit")

    /// Hộp hỏi khi bỏ dải VPN mà còn máy con đường xa đang nối.
    public static func remoteCutTitle(count: Int) -> String {
        UIText.s("Ngắt %@ máy con đường xa?", "\(count)")
    }

    public static let remoteCutBody =
        UIText.t(
            "Máy con ngoài dải mới bị ngắt ngay: màn của nó giữ hình cuối, tiếng chương trình im. Nhập lại dải thì nó tự nối "
        )
        + UIText.t("lại, không cần ghép.")
    public static let remoteCutButton = UIText.t("Ngắt")

    // MARK: - Tiếng chương trình (mẫu `settings-audio`, `settings-audio-off`, `settings-audio-nodevice`)

    public static let programAudioTitle = UIText.t("Tiếng chương trình")
    public static let programAudioMeta = UIText.t("tiếng từ bàn trộn gửi sang máy con")
    public static let programAudioField = UIText.t("Gửi tiếng chương trình")
    public static let programAudioHint =
        UIText.t("Máy con đặt “Tiếng chương trình” sẽ phát tiếng này ra loa. Tắt là ngừng gửi ngay, máy con im")
    public static let programAudioSourceField = UIText.t("Lấy tiếng từ")
    public static let programAudioSourceHint =
        UIText.t(
            "Mặc định dùng chung cặp kênh với “Tiếng gửi lên Zoom”. Có bus riêng cho phòng phụ thì chọn cặp kênh của bus đó"
        )
    public static let programAudioSourceLabel = UIText.t("Thiết bị và cặp kênh lấy tiếng")
    public static let programAudioMeterLabel = UIText.t("Mức tiếng trái và phải")
    /// Lời cảnh báo tiếng vọng, các phần xen kẽ thường và đậm (chỉ số lẻ in đậm).
    public static let programAudioEchoParts = [
        UIText.t("Phòng nghe được loa hội trường thì chọn "), UIText.t("Tắt"), UIText.t(" hoặc "), UIText.t("Tự phát"),
        UIText.t(": tiếng chương trình tới chậm khoảng 0,2 giây sẽ thành tiếng vọng."),
    ]
    public static let newNodeAudioField = UIText.t("Tiếng cho máy con mới ghép")
    public static let newNodeAudioHint = UIText.t("Mỗi máy con chọn riêng ở dòng Tiếng của máy đó")

    /// Lời dưới "Lấy tiếng từ" khi không thấy thiết bị. `device` là tên thiết bị đã chọn nếu còn biết.
    public static func programAudioMissing(device: String?) -> String {
        UIText.s("%@ chưa cắm hoặc đã tắt. Cắm lại là tự gửi tiếp, không cần bấm gì", device ?? UIText.t("Bàn trộn"))
    }

    /// Chưa chọn thiết bị nào ở cả hai nơi.
    public static let programAudioUnset = UIText.t(
        "Chưa chọn thiết bị ở “Tiếng gửi lên Zoom”. Chọn thiết bị và cặp kênh ở đây")

    /// Một mục của danh sách "Lấy tiếng từ": "WING · USB 25–26 (như gửi Zoom)". Bàn Wing ghi số kênh USB như trên bàn,
    /// thiết bị khác ghi "kênh".
    public static func programAudioSourceOption(device: String, pair: ChannelPair, likeZoom: Bool) -> String {
        let port = device.range(of: "wing", options: .caseInsensitive) == nil ? UIText.t("kênh") : "USB"
        return "\(device) · \(port) \(pair.title)" + (likeZoom ? UIText.t(" (như gửi Zoom)") : "")
    }

    /// Chữ ngắn trên điều khiển phân đoạn "Tiếng".
    public static func audioSourceShort(_ source: NodeAudioSource) -> String {
        switch source {
        case .off: UIText.t("Tắt")
        case .local: UIText.t("Tự phát")
        case .program: UIText.t("Tiếng chương trình")
        }
    }

    /// Chữ cạnh công tắc "Gửi tiếng chương trình" (tắt là "Đang tắt").
    public static func programAudioSwitchText(_ status: NodeProgramAudioHostStatus) -> String {
        programAudioStatus(status) ?? UIText.t("Đang tắt")
    }

    /// Ghi chú cạnh lựa chọn tiếng của một máy con.
    static func audioLine(
        source: NodeAudioSource, host: NodeProgramAudioHostStatus, report: NodeProgramAudioReport?, isFar: Bool,
        isLost: Bool
    ) -> NodeRow.Audio {
        func waiting(_ note: String) -> NodeRow.Audio {
            NodeRow.Audio(source: source, note: note, isWaiting: true)
        }
        switch source {
        case .off:
            return NodeRow.Audio(source: source, note: nil, isWaiting: false)
        case .local:
            return NodeRow.Audio(
                source: source, note: UIText.t("Tiếng clip và nhạc nền phát từ tệp đã chép"), isWaiting: false)
        case .program:
            guard !isLost else {
                return NodeRow.Audio(source: source, note: nil, isWaiting: false)
            }
            if host == .off {
                return waiting(UIText.t("Máy chủ đang tắt gửi"))
            }
            if host == .noDevice {
                return waiting(UIText.t("Chờ thiết bị tiếng ở máy chủ"))
            }
            switch report?.state {
            case .playing?:
                let buffer = report?.bufferMs ?? 0
                let misses = isFar ? UIText.s(" · %@ lần hụt", "\(report?.underruns ?? 0)") : ""
                return NodeRow.Audio(
                    source: source, note: UIText.s("Đang phát · đệm %@%@", "\(bufferText(buffer))", "\(misses)"),
                    isWaiting: false,
                    bufferMs: buffer)
            case .noDevice?:
                return waiting(UIText.t("Máy con không thấy thiết bị phát"))
            case .silent?, .off?, nil:
                return waiting(UIText.t("Đang chờ tiếng"))
            }
        }
    }

    // MARK: - Thanh công cụ (mẫu `toolbar-audio`)

    public static let sendAudioButton = UIText.t("Gửi tiếng")

    /// Lời khi rê chuột lên nút "Gửi tiếng".
    public static func sendAudioHelp(_ status: NodeProgramAudioHostStatus) -> String {
        switch status {
        case .off: UIText.t("Bấm để gửi tiếng bàn trộn tới máy con")
        case .sending(let nodes): UIText.s("Đang gửi tiếng bàn trộn tới %@ máy con. Bấm để ngừng gửi", "\(nodes)")
        default: UIText.s("%@. Bấm để ngừng gửi", "\(programAudioSwitchText(status))")
        }
    }

    /// Dòng phụ của một máy con ở bảng nhỏ: "Đường xa · tiếng chương trình", "Tivi sảnh · tự phát". Máy nội bộ không
    /// phát tiếng thì giữ dòng vai của từng màn.
    public static func popoverDetail(_ row: NodeRow) -> String {
        let sound: String?
        switch row.audio.source {
        case .off: sound = nil
        case .local: sound = UIText.t("tự phát")
        case .program: sound = UIText.t("tiếng chương trình")
        }
        if row.isFar {
            return farLabel + (sound.map { " · " + $0 } ?? "")
        }
        guard let sound, !row.roles.isEmpty else {
            return row.rolesText
        }
        return row.roles.map(\.display).joined(separator: ", ") + " · " + sound
    }
}

// MARK: - Cửa sổ máy con (mẫu `node-window-audio`, `node-window-audio-wait`)

extension NodeModeText {
    public static let audioTitle = UIText.t("Tiếng của máy này")
    public static let audioField = UIText.t("Tiếng chương trình từ máy chủ")
    public static let audioDeviceField = UIText.t("Phát ra")
    public static let audioDeviceHint = UIText.t("Rút thiết bị này thì im; cắm lại là phát tiếp")
    public static let audioDeviceLabel = UIText.t("Thiết bị phát tiếng")
    public static let audioDefaultDevice = UIText.t("Loa mặc định của máy")
    public static let audioTestButton = UIText.t("Thử loa")
    public static let audioTestHelp = UIText.t("Phát một tiếng bíp ngắn ra thiết bị này")
    public static let audioTestFailed = UIText.t("Chưa phát được tiếng thử: không mở được thiết bị này.")

    /// Dòng tình trạng tiếng, chữ trên nhãn và có đang phát không. `misses`: số lần hụt và số phút đã theo dõi.
    public static func audioStatus(
        _ report: NodeProgramAudioReport?, misses: (count: Int, minutes: Int)?
    ) -> (text: String, pill: String, isPlaying: Bool) {
        switch report?.state {
        case .playing?:
            var text = UIText.s("Đang phát · đệm %@", "\(NodeHostText.bufferText(report?.bufferMs ?? 0))")
            if let misses {
                text += UIText.s(" · %@ lần hụt trong %@ phút", "\(misses.count)", "\(misses.minutes)")
            }
            return (text, UIText.t("Đang phát"), true)
        case .off?, nil:
            return (
                UIText.t("Máy chủ đang tắt gửi tiếng. Bật lại ở máy chủ là tự phát, không cần bấm gì ở đây"),
                UIText.t("Đang chờ"), false
            )
        case .noDevice?:
            return (
                UIText.t("Không thấy thiết bị phát. Cắm lại là phát tiếp, không cần bấm gì ở đây"),
                UIText.t("Đang chờ"), false
            )
        case .silent?:
            return (UIText.t("Đang chờ tiếng từ máy chủ"), UIText.t("Đang chờ"), false)
        }
    }

    /// "Đường xa · khứ hồi 38 ms · mất gói 0,1% · trễ phát 1,0 giây"; `nil` khi nối mạng nội bộ.
    public static func farLine(link: NodeLink, stats: NodeLinkStats?, playoutMs: Int) -> String? {
        guard link == .far else {
            return nil
        }
        var parts = [NodeHostText.farLabel]
        if let stats {
            parts.append(UIText.t("khứ hồi ") + NodeHostText.linkText(stats))
        } else {
            parts.append(UIText.t("chưa đo"))
        }
        if playoutMs > 0 {
            parts.append(UIText.s("trễ phát %@", "\(NodeHostText.seconds(playoutMs))"))
        }
        return parts.joined(separator: " · ")
    }
}
