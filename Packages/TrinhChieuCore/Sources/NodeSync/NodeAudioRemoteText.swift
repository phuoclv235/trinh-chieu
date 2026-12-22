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
        "\(decimal(Double(max(milliseconds, 0)) / 1000)) giây"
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

    public static let farLabel = "Đường xa"
    public static let farHelp = "Nối qua VPN từ ngoài mạng nội bộ"
    public static let playoutField = "Độ trễ phát"
    public static let playoutAuto = "Tự chỉnh"
    public static let playoutAutoHelp = "Hệ thống tự tăng giảm độ trễ theo độ rung của đường truyền"

    /// "38 ms · mất gói 0,1%", đứng sau chữ "Khứ hồi".
    static func linkText(_ stats: NodeLinkStats) -> String {
        "\(Int((stats.roundTrip * 1000).rounded())) ms · mất gói \(decimal(stats.lossPercent))%"
    }

    /// Dòng "Mạng": khứ hồi, mất gói, tốc độ đang gửi. Đường yếu thì hai số đầu in đậm kèm dấu cảnh báo.
    public static func networkFact(stats: NodeLinkStats?, isWeak: Bool, bitsPerSecond: Double?) -> NodeRow.Fact {
        guard let stats else {
            return NodeRow.Fact(kind: .none, lead: "", text: "Chưa đo", fraction: nil)
        }
        let link = "Khứ hồi " + linkText(stats)
        let rate = bitsPerSecond.map { "· đang gửi \(megabits($0))" } ?? ""
        if isWeak {
            return NodeRow.Fact(kind: .warn, lead: link, text: rate, fraction: nil)
        }
        return NodeRow.Fact(kind: .ok, lead: "", text: rate.isEmpty ? link : link + " " + rate, fraction: nil)
    }

    static func playoutNote(isAuto: Bool, delayMs: Int, raisedFrom: Int?) -> String {
        if isAuto, let raisedFrom, raisedFrom > 0, raisedFrom < delayMs {
            return "tự tăng từ \(decimal(Double(raisedFrom) / 1000)) vì đường rung"
        }
        return "hình, tiếng, chữ khớp nhau"
    }

    // MARK: - Cho nối từ xa qua VPN

    public static let remoteAccessField = "Cho nối từ xa qua VPN"
    public static let remoteAccessHint =
        "Chỉ nhận máy con có địa chỉ trong dải này. Không mở cổng ra Internet; để trống là chỉ nhận máy trong mạng nội bộ"
    public static let remoteAccessLabel = "Dải địa chỉ VPN được nối, dạng địa chỉ/số bit"

    /// Hộp hỏi khi bỏ dải VPN mà còn máy con đường xa đang nối.
    public static func remoteCutTitle(count: Int) -> String {
        "Ngắt \(count) máy con đường xa?"
    }

    public static let remoteCutBody =
        "Máy con ngoài dải mới bị ngắt ngay: màn của nó giữ hình cuối, tiếng chương trình im. Nhập lại dải thì nó tự nối "
        + "lại, không cần ghép."
    public static let remoteCutButton = "Ngắt"

    // MARK: - Tiếng chương trình (mẫu `settings-audio`, `settings-audio-off`, `settings-audio-nodevice`)

    public static let programAudioTitle = "Tiếng chương trình"
    public static let programAudioMeta = "tiếng từ bàn trộn gửi sang máy con"
    public static let programAudioField = "Gửi tiếng chương trình"
    public static let programAudioHint =
        "Máy con đặt “Tiếng chương trình” sẽ phát tiếng này ra loa. Tắt là ngừng gửi ngay, máy con im"
    public static let programAudioSourceField = "Lấy tiếng từ"
    public static let programAudioSourceHint =
        "Mặc định dùng chung cặp kênh với “Tiếng gửi lên Zoom”. Có bus riêng cho phòng phụ thì chọn cặp kênh của bus đó"
    public static let programAudioSourceLabel = "Thiết bị và cặp kênh lấy tiếng"
    public static let programAudioMeterLabel = "Mức tiếng trái và phải"
    /// Lời cảnh báo tiếng vọng, các phần xen kẽ thường và đậm (chỉ số lẻ in đậm).
    public static let programAudioEchoParts = [
        "Phòng nghe được loa hội trường thì chọn ", "Tắt", " hoặc ", "Tự phát",
        ": tiếng chương trình tới chậm khoảng 0,2 giây sẽ thành tiếng vọng.",
    ]
    public static let newNodeAudioField = "Tiếng cho máy con mới ghép"
    public static let newNodeAudioHint = "Mỗi máy con chọn riêng ở dòng Tiếng của máy đó"

    /// Lời dưới "Lấy tiếng từ" khi không thấy thiết bị. `device` là tên thiết bị đã chọn nếu còn biết.
    public static func programAudioMissing(device: String?) -> String {
        "\(device ?? "Bàn trộn") chưa cắm hoặc đã tắt. Cắm lại là tự gửi tiếp, không cần bấm gì"
    }

    /// Chưa chọn thiết bị nào ở cả hai nơi.
    public static let programAudioUnset = "Chưa chọn thiết bị ở “Tiếng gửi lên Zoom”. Chọn thiết bị và cặp kênh ở đây"

    /// Một mục của danh sách "Lấy tiếng từ": "WING · USB 25–26 (như gửi Zoom)". Bàn Wing ghi số kênh USB như trên bàn,
    /// thiết bị khác ghi "kênh".
    public static func programAudioSourceOption(device: String, pair: ChannelPair, likeZoom: Bool) -> String {
        let port = device.range(of: "wing", options: .caseInsensitive) == nil ? "kênh" : "USB"
        return "\(device) · \(port) \(pair.title)" + (likeZoom ? " (như gửi Zoom)" : "")
    }

    /// Chữ ngắn trên điều khiển phân đoạn "Tiếng".
    public static func audioSourceShort(_ source: NodeAudioSource) -> String {
        switch source {
        case .off: "Tắt"
        case .local: "Tự phát"
        case .program: "Tiếng chương trình"
        }
    }

    /// Chữ cạnh công tắc "Gửi tiếng chương trình" (tắt là "Đang tắt").
    public static func programAudioSwitchText(_ status: NodeProgramAudioHostStatus) -> String {
        programAudioStatus(status) ?? "Đang tắt"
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
            return NodeRow.Audio(source: source, note: "Tiếng clip và nhạc nền phát từ tệp đã chép", isWaiting: false)
        case .program:
            guard !isLost else {
                return NodeRow.Audio(source: source, note: nil, isWaiting: false)
            }
            if host == .off {
                return waiting("Máy chủ đang tắt gửi")
            }
            if host == .noDevice {
                return waiting("Chờ thiết bị tiếng ở máy chủ")
            }
            switch report?.state {
            case .playing?:
                let buffer = report?.bufferMs ?? 0
                let misses = isFar ? " · \(report?.underruns ?? 0) lần hụt" : ""
                return NodeRow.Audio(
                    source: source, note: "Đang phát · đệm \(bufferText(buffer))\(misses)", isWaiting: false,
                    bufferMs: buffer)
            case .noDevice?:
                return waiting("Máy con không thấy thiết bị phát")
            case .silent?, .off?, nil:
                return waiting("Đang chờ tiếng")
            }
        }
    }

    // MARK: - Thanh công cụ (mẫu `toolbar-audio`)

    public static let sendAudioButton = "Gửi tiếng"

    /// Lời khi rê chuột lên nút "Gửi tiếng".
    public static func sendAudioHelp(_ status: NodeProgramAudioHostStatus) -> String {
        switch status {
        case .off: "Bấm để gửi tiếng bàn trộn tới máy con"
        case .sending(let nodes): "Đang gửi tiếng bàn trộn tới \(nodes) máy con. Bấm để ngừng gửi"
        default: "\(programAudioSwitchText(status)). Bấm để ngừng gửi"
        }
    }

    /// Dòng phụ của một máy con ở bảng nhỏ: "Đường xa · tiếng chương trình", "Tivi sảnh · tự phát". Máy nội bộ không
    /// phát tiếng thì giữ dòng vai của từng màn.
    public static func popoverDetail(_ row: NodeRow) -> String {
        let sound: String?
        switch row.audio.source {
        case .off: sound = nil
        case .local: sound = "tự phát"
        case .program: sound = "tiếng chương trình"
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
    public static let audioTitle = "Tiếng của máy này"
    public static let audioField = "Tiếng chương trình từ máy chủ"
    public static let audioDeviceField = "Phát ra"
    public static let audioDeviceHint = "Rút thiết bị này thì im; cắm lại là phát tiếp"
    public static let audioDeviceLabel = "Thiết bị phát tiếng"
    public static let audioDefaultDevice = "Loa mặc định của máy"
    public static let audioTestButton = "Thử loa"
    public static let audioTestHelp = "Phát một tiếng bíp ngắn ra thiết bị này"
    public static let audioTestFailed = "Chưa phát được tiếng thử: không mở được thiết bị này."

    /// Dòng tình trạng tiếng, chữ trên nhãn và có đang phát không. `misses`: số lần hụt và số phút đã theo dõi.
    public static func audioStatus(
        _ report: NodeProgramAudioReport?, misses: (count: Int, minutes: Int)?
    ) -> (text: String, pill: String, isPlaying: Bool) {
        switch report?.state {
        case .playing?:
            var text = "Đang phát · đệm \(NodeHostText.bufferText(report?.bufferMs ?? 0))"
            if let misses {
                text += " · \(misses.count) lần hụt trong \(misses.minutes) phút"
            }
            return (text, "Đang phát", true)
        case .off?, nil:
            return (
                "Máy chủ đang tắt gửi tiếng. Bật lại ở máy chủ là tự phát, không cần bấm gì ở đây", "Đang chờ", false
            )
        case .noDevice?:
            return ("Không thấy thiết bị phát. Cắm lại là phát tiếp, không cần bấm gì ở đây", "Đang chờ", false)
        case .silent?:
            return ("Đang chờ tiếng từ máy chủ", "Đang chờ", false)
        }
    }

    /// "Đường xa · khứ hồi 38 ms · mất gói 0,1% · trễ phát 1,0 giây"; `nil` khi nối mạng nội bộ.
    public static func farLine(link: NodeLink, stats: NodeLinkStats?, playoutMs: Int) -> String? {
        guard link == .far else {
            return nil
        }
        var parts = [NodeHostText.farLabel]
        if let stats {
            parts.append("khứ hồi " + NodeHostText.linkText(stats))
        } else {
            parts.append("chưa đo")
        }
        if playoutMs > 0 {
            parts.append("trễ phát \(NodeHostText.seconds(playoutMs))")
        }
        return parts.joined(separator: " · ")
    }
}
