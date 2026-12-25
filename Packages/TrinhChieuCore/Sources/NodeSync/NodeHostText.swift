import CoreModel
import Foundation

/// Câu chữ và mô hình trình bày của Cài đặt › Máy con, chấm máy con trên thanh công cụ và thanh cảnh báo ở máy chủ
/// (TM.5, mẫu `design/nodes.html` Phuoc duyệt 2026-12-17). Thuần: giao diện SwiftUI chỉ vẽ những gì ở đây.
public enum NodeHostText {
    // MARK: - Tên chung

    /// Tên vai trên giao diện (`docs/thuat-ngu.md`); `nil` là Không dùng.
    public static func roleName(_ target: OutputTarget?) -> String {
        switch target {
        case .program: UIText.t("Đầu ra chính")
        case .broadcast: UIText.t("Cửa sổ phát")
        case .stage: UIText.t("Màn hình nhắc")
        case nil: UIText.t("Không dùng")
        }
    }

    /// Thứ tự bốn vai của điều khiển phân đoạn.
    public static let roleChoices: [OutputTarget?] = [.program, .broadcast, .stage, nil]

    // MARK: - Số

    /// Số có một chữ số lẻ, dấu phẩy thập phân: `0,4`.
    public static func decimal(_ value: Double) -> String {
        guard value.isFinite else {
            return "—"
        }
        let tenths = Int(saturating: (abs(value) * 10).rounded())
        let sign = value < 0 && tenths > 0 ? "-" : ""
        return "\(sign)\(tenths / 10),\(tenths % 10)"
    }

    /// Dung lượng ngắn: `1,2 GB`, `350 MB`, `12 KB`.
    public static func bytes(_ count: Int) -> String {
        let value = Double(max(count, 0))
        if value >= 1_000_000_000 {
            return "\(decimal(value / 1_000_000_000)) GB"
        }
        if value >= 1_000_000 {
            return "\(Int(saturating: (value / 1_000_000).rounded())) MB"
        }
        return "\(Int(saturating: (value / 1_000).rounded(.up))) KB"
    }

    /// Khoảng thời gian ngắn: `12 giây`, `5 phút`, `3 giờ`, `2 ngày`.
    public static func duration(_ seconds: TimeInterval) -> String {
        let value = seconds.isFinite ? max(Int(saturating: seconds), 0) : 0
        if value < 60 {
            return UIText.s("%@ giây", "\(value)")
        }
        if value < 3_600 {
            return UIText.s("%@ phút", "\(value / 60)")
        }
        if value < 86_400 {
            return UIText.s("%@ giờ", "\(value / 3_600)")
        }
        return UIText.s("%@ ngày", "\(value / 86_400)")
    }

    /// Giờ `9:41:06` theo múi giờ cho trước.
    public static func clockTime(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        let hour = parts.hour ?? 0
        let minute = parts.minute ?? 0
        let second = parts.second ?? 0
        return "\(hour):" + (minute < 10 ? "0" : "") + "\(minute):" + (second < 10 ? "0" : "") + "\(second)"
    }

    /// `4:12`: số giây còn lại của một yêu cầu ghép.
    public static func countdown(_ seconds: Int) -> String {
        let value = max(seconds, 0)
        return "\(value / 60):" + (value % 60 < 10 ? "0" : "") + "\(value % 60)"
    }

    // MARK: - Đầu danh sách, thanh công cụ

    /// "2 / 8 · 2 đang nối · 1 mất liên lạc"; rỗng thì "tối đa 8 máy".
    public static func listMeta(rows: [NodeRow], maxNodes: Int = NodeHub.maxNodes) -> String {
        guard !rows.isEmpty else {
            return UIText.s("tối đa %@ máy", "\(maxNodes)")
        }
        let lost = rows.filter { $0.lamp == .lost }.count
        var text = UIText.s("%@ / %@ · %@ đang nối", "\(rows.count)", "\(maxNodes)", "\(rows.count - lost)")
        if lost > 0 {
            text += UIText.s(" · %@ mất liên lạc", "\(lost)")
        }
        return text
    }

    /// Màu cụm máy con trên thanh công cụ.
    public enum IndicatorLevel: String, Sendable, Hashable {
        /// Mọi máy đang nối, không có gì cần để ý.
        case ok
        /// Có máy chậm, thiếu media, thiếu phông, khác bản.
        case late
        /// Có máy mất liên lạc.
        case lost
    }

    /// Cụm máy con: số máy đang nối, màu, chú giải. `nil` khi chưa ghép máy nào (không hiện cụm).
    public static func indicator(rows: [NodeRow], warnings: [NodeWarning]) -> (
        level: IndicatorLevel, connected: Int, summary: String
    )? {
        guard !rows.isEmpty else {
            return nil
        }
        let connected = rows.filter { $0.lamp != .lost }.count
        let lost = rows.count - connected
        let level: IndicatorLevel
        if warnings.contains(where: { isLost($0) }) {
            level = .lost
        } else if !warnings.isEmpty {
            level = .late
        } else {
            level = .ok
        }
        var summary = UIText.s("Máy con: %@ đang nối", "\(connected)")
        if lost > 0 {
            summary += UIText.s(", %@ mất liên lạc", "\(lost)")
        }
        return (level, connected, summary)
    }

    private static func isLost(_ warning: NodeWarning) -> Bool {
        switch warning {
        case .offline, .remoteLost: true
        default: false
        }
    }

    /// "2 / 3 đang nối" ở đầu bảng nhỏ của thanh công cụ; đang gửi tiếng thì thêm "· đang gửi tiếng tới 2 máy".
    public static func popoverMeta(rows: [NodeRow], audio: NodeProgramAudioHostStatus = .off) -> String {
        let text = UIText.s("%@ / %@ đang nối", "\(rows.filter { $0.lamp != .lost }.count)", "\(rows.count)")
        guard let count = audio.receivingNodes, count > 0 else {
            return text
        }
        return text + UIText.s(" · đang gửi tiếng tới %@ máy", "\(count)")
    }

    /// Chữ bên phải một dòng của bảng nhỏ: mất liên lạc, đang chép media, hay độ lệch.
    public static func popoverStatus(_ row: NodeRow) -> (text: String, tone: NodeRow.Tone) {
        if row.lamp == .lost {
            return (row.seenText.replacingOccurrences(of: " · ", with: " "), .danger)
        }
        if let copy = row.copyProgress {
            return (UIText.s("Chép media %@ / %@", "\(copy.done)", "\(copy.total)"), .normal)
        }
        if row.lamp == .late {
            return (row.seenText, .late)
        }
        if let playout = row.playout {
            return (UIText.s("trễ %@", "\(seconds(playout.delayMs))"), .normal)
        }
        if let buffer = row.audio.bufferMs {
            return (UIText.s("đệm %@", "\(bufferText(buffer))"), .normal)
        }
        return (row.clockText, row.clockLate ? .late : .normal)
    }

    // MARK: - Thanh cảnh báo

    /// Lời cảnh báo cho một `NodeWarning`. `name` là tên máy con.
    public static func warning(_ warning: NodeWarning, name: String, status: NodeStatus?, now: Date) -> String {
        switch warning {
        case .offline:
            let since = status?.lastHeard.map { " " + duration(now.timeIntervalSince($0)) } ?? ""
            return UIText.s("Máy con %@ mất liên lạc%@. Màn của nó đang giữ hình cuối.", "\(name)", "\(since)")
        case .lagging:
            return UIText.s("Máy con %@ đang chậm: cảnh trên màn của nó có thể đổi trễ.", "\(name)")
        case .versionMismatch:
            return UIText.s(
                "Máy con %@ khác phiên bản với máy chủ: màn của nó giữ hình đang chiếu tới khi cập nhật.", "\(name)")
        case .missingMedia(_, let count):
            return UIText.s("Máy con %@ còn thiếu %@ media; lớp thiếu tạm giữ hình cũ.", "\(name)", "\(count)")
        case .missingFonts(_, let fonts):
            return UIText.s(
                "Máy con %@ thiếu phông %@; chữ dùng phông thay thế.", "\(name)",
                fonts.prefix(3).joined(separator: ", "))
        case .noInputs:
            return UIText.s("Máy con %@ chưa hiện được Zoom, camera; ô đó để trống, chữ và nền vẫn đúng.", "\(name)")
        case .noProgramAudio:
            return UIText.s("Máy con %@ không nhận được tiếng chương trình; hình trên màn của nó vẫn đúng.", "\(name)")
        case .linkWeak:
            return UIText.s(
                "Đường xa tới máy con %@ đang yếu: hình, tiếng trên máy đó có thể trễ hay khựng.", "\(name)")
        case .holdingShown:
            return UIText.s("Phòng phụ %@ vừa phải hiện Trang chờ vì mất liên lạc; Hệ thống đã nối lại.", "\(name)")
        case .remoteLost(_, let seconds):
            return remoteLost(name: name, seconds: seconds)
        case .unverifiedMaster:
            return UIText.s(
                "Máy con %@ thấy một máy khác tự nhận là máy chủ. Hệ thống đã bỏ qua máy đó. Hãy kiểm tra các máy trong mạng.",
                "\(name)")
        }
    }

    /// Thẻ máy con ở máy chủ khi máy con bản cũ chưa biết xác minh máy chủ (TM.19 mục 6).
    public static let updateNodeHint = UIText.t("Nên cập nhật Hệ thống trên máy con này để nối an toàn hơn.")

    /// Cảnh báo nhẹ khi quá ngân sách chuyển tiếp Nguồn vào (TM.9; câu chữ theo đặc tả mục 6, chờ mẫu bổ sung).
    public static func inputBudgetWarning(dropped: Int) -> String {
        UIText.s(
            "Quá %@ nguồn hình gửi máy con, %@ nguồn nhỏ nhất giữ hình cũ trên máy con.",
            "\(NodeInputBudget.maxSources)", "\(dropped)")
    }

    /// Ba lựa chọn tiếng của máy con (TM.15), tên đầy đủ (lời khi rê chuột, trợ năng).
    public static func audioSourceOption(_ source: NodeAudioSource) -> String {
        switch source {
        case .off: UIText.t("Tắt")
        case .local: UIText.t("Tự phát tiếng clip và nhạc nền")
        case .program: UIText.t("Tiếng chương trình từ máy chủ")
        }
    }

    /// Dòng tình trạng gửi tiếng chương trình (TM.15 mục 2); `nil` khi công tắc tắt.
    public static func programAudioStatus(_ status: NodeProgramAudioHostStatus) -> String? {
        switch status {
        case .off: nil
        case .waiting: UIText.t("Đã bật, chưa máy con nào nhận")
        case .starting: UIText.t("Đang mở thiết bị tiếng")
        case .noDevice: UIText.t("Không thấy thiết bị tiếng")
        case .noSignal: UIText.t("Chưa có tín hiệu từ Wing")
        case .sending(let nodes): UIText.s("Đang gửi tới %@ máy con", "\(nodes)")
        }
    }

    /// Cảnh báo nhẹ khi đang bật gửi mà thiết bị thu không cắm (TM.15).
    public static let programAudioDeviceWarning =
        UIText.t("Không thấy thiết bị tiếng để gửi tiếng chương trình; máy con đang im, cắm lại là có tiếng.")

    /// Công tắc "Zoom và camera trên máy con" (TM.9, mẫu `settings-inputs`).
    public static let relayInputsField = UIText.t("Zoom và camera trên máy con")
    public static let relayInputsHint =
        UIText.s("Tối đa %@ nguồn hình cùng lúc; nguồn nhỏ nhất giữ hình cũ khi quá.", "\(NodeInputBudget.maxSources)")

    /// Công tắc "Đổi đồng khung" (TM.7b, mẫu `settings-sync`). Số giây theo ``NodeFrameSync/delay``, dấu phẩy thập phân.
    public static let frameSyncField = UIText.t("Đổi đồng khung")
    public static var frameSyncHint: String {
        let tenths = Int((NodeFrameSync.delay * 10).rounded())
        return UIText.s(
            "Mọi màn đổi trang cùng một khung hình; trang lên chậm hơn khoảng %@,%@ giây.", "\(tenths / 10)",
            "\(tenths % 10)")
    }

    /// Dòng cảnh báo trong nhóm "Khi có máy con" khi quá ngân sách (mẫu `settings-inputs-over`): phần đậm, phần
    /// thường. `nil` khi không nguồn nào bị bỏ. Tối đa 4 tên, còn lại ghi "và n nguồn khác".
    public static func inputBudgetNotice(held: [String]) -> (lead: String, text: String)? {
        guard !held.isEmpty else {
            return nil
        }
        return (
            UIText.s("Quá %@ nguồn hình,", "\(NodeInputBudget.maxSources)"),
            UIText.s("nguồn nhỏ nhất giữ hình cũ trên máy con: %@.", "\(names(held))")
        )
    }

    /// Dòng "Nguồn vào" của một máy con đang nhận nguồn chuyển tiếp (mẫu `settings-inputs`, `settings-inputs-over`).
    /// `received`: tên nguồn máy con đang nhận; `held`: nguồn trên cảnh của nó bị bỏ vì quá ngân sách. `nil` khi cả hai
    /// rỗng.
    public static func inputsFact(received: [String], held: [String]) -> NodeRow.Fact? {
        if !held.isEmpty {
            return NodeRow.Fact(
                kind: .warn, lead: UIText.s("Đang nhận %@ nguồn hình.", "\(received.count)"),
                text: UIText.s("%@ giữ hình cũ vì quá %@ nguồn", "\(names(held))", "\(NodeInputBudget.maxSources)"),
                fraction: nil)
        }
        guard !received.isEmpty else {
            return nil
        }
        return NodeRow.Fact(
            kind: .ok, lead: "",
            text: UIText.s("Đang nhận %@ nguồn hình · %@", "\(received.count)", "\(names(received))"), fraction: nil)
    }

    private static func names(_ list: [String]) -> String {
        let shown = list.prefix(4).joined(separator: ", ")
        return list.count > 4 ? UIText.s("%@ và %@ nguồn khác", "\(shown)", "\(list.count - 4)") : shown
    }

    /// Cảnh báo nhẹ khi bộ nén phần cứng của máy chủ không nén được một nguồn (TM.9).
    public static let inputEncoderWarning =
        UIText.t(
            "Hệ thống chưa nén được một nguồn hình gửi máy con (bộ nén phần cứng bận); máy con giữ hình cũ của nguồn đó, "
        )
        + UIText.t("màn LED không bị ảnh hưởng. Hệ thống thử lại sau 30 giây.")

    /// Mã ổn định của một cảnh báo (để ẩn rồi hiện lại khi tình trạng đổi).
    public static func warningKey(_ warning: NodeWarning) -> String {
        switch warning {
        case .offline(let id): "offline.\(id)"
        case .lagging(let id): "lagging.\(id)"
        case .versionMismatch(let id): "version.\(id)"
        case .missingMedia(let id, _): "media.\(id)"
        case .missingFonts(let id, _): "fonts.\(id)"
        case .noInputs(let id, _): "inputs.\(id)"
        case .noProgramAudio(let id): "program-audio.\(id)"
        case .linkWeak(let id): "link.\(id)"
        case .holdingShown(let id): "holding.\(id)"
        case .remoteLost(let id, _): "remote-lost.\(id)"
        case .unverifiedMaster(let id): "unverified-master.\(id)"
        }
    }

    public static func nodeID(of warning: NodeWarning) -> NodeID {
        switch warning {
        case .offline(let id), .lagging(let id), .versionMismatch(let id), .missingMedia(let id, _),
            .missingFonts(let id, _), .noInputs(let id, _), .noProgramAudio(let id), .linkWeak(let id),
            .holdingShown(let id), .remoteLost(let id, _), .unverifiedMaster(let id):
            id
        }
    }

    // MARK: - Cảnh đầu ra riêng (TM.8, mẫu `settings-look`, `settings-look-menu`, `settings-look-missing`)

    /// Chữ của ô "Cảnh đầu ra" một màn: "Theo máy chủ", tên Cảnh, hay "… (đã xoá)". `name` là tên đã biết (kể cả tên
    /// lần cuối của Cảnh đã xoá); chưa biết tên thì "Cảnh đã xoá".
    public static func lookLabel(look: UUID?, name: String?, missing: Bool) -> String {
        guard look != nil else {
            return lookFollowHost
        }
        if missing {
            return name.map { UIText.s("%@ (đã xoá)", "\($0)") } ?? UIText.t("Cảnh đã xoá")
        }
        return name ?? UIText.t("Cảnh riêng")
    }

    /// Lời khi rê chuột lên ô "Cảnh đầu ra".
    public static func lookTip(look: UUID?, name: String?, missing: Bool) -> String {
        guard missing else {
            return lookLabel(look: look, name: name, missing: false)
        }
        return UIText.s("Cảnh “%@” đã bị xoá; màn này đang chiếu theo máy chủ", name ?? UIText.t("riêng"))
    }

    /// "Theo máy chủ".
    public static let lookFollowHost = UIText.t("Theo máy chủ")
    /// Nhãn ô chọn.
    public static let lookField = UIText.t("Cảnh đầu ra")
    /// Đầu nhóm trong danh sách Cảnh.
    public static let lookSavedHeader = UIText.t("Cảnh đã lưu")
    /// Lời báo dưới màn có Cảnh riêng đã bị xoá.
    public static let lookMissingNotice = UIText.t("Cảnh đầu ra của màn này không còn. Đang chiếu theo máy chủ.")

    /// Chân danh sách Cảnh: "Đang dùng 1 / 4 Cảnh riêng trên mọi máy con".
    public static func lookUsage(used: Int, limit: Int = NodeHub.maxPrivateChannels) -> String {
        UIText.s("Đang dùng %@ / %@ Cảnh riêng trên mọi máy con", "\(min(max(used, 0), limit))", "\(limit)")
    }

    /// Cảnh báo nhẹ ở thanh cảnh báo khi Cảnh riêng của một màn máy con không còn (màn đó chiếu theo máy chủ).
    public static func lookMissingWarning(node: String, display: String) -> String {
        UIText.s(
            "Cảnh đầu ra của màn %@ (máy con %@) không còn. Màn đó đang chiếu theo máy chủ.", "\(display)", "\(node)")
    }

    /// Tỉ lệ khung vẽ rút gọn: "16:9", "32:9", "4:3"; số lạ thì "1920 × 1080".
    public static func aspect(_ size: PixelSize) -> String {
        let width = Int(saturating: size.width.rounded())
        let height = Int(saturating: size.height.rounded())
        guard width > 0, height > 0, size.width.isFinite, size.height.isFinite else {
            return "—"
        }
        var a = width
        var b = height
        while b != 0 {
            (a, b) = (b, a % b)
        }
        let w = width / a
        let h = height / a
        if w <= 64, h <= 64 {
            return "\(w):\(h)"
        }
        return "\(width) × \(height)"
    }

    // MARK: - Ghép

    /// Dòng phụ của một yêu cầu ghép: "Hệ thống 0.9.17 · 192.168.1.34 · 1 màn" (địa chỉ, số màn khi máy con gửi).
    public static func pairingDetail(_ request: NodePairingRequestInfo) -> String {
        var parts = [UIText.s("Hệ thống %@", "\(request.app.version)")]
        if let address = request.address {
            parts.append(address)
        }
        if let count = request.displayCount {
            parts.append(count == 0 ? UIText.t("chưa cắm màn") : UIText.s("%@ màn", "\(count)"))
        }
        return parts.joined(separator: " · ")
    }

    /// Lời báo sau khi gõ mã.
    public static func approval(_ result: NodeApprovalResult) -> (text: String, isError: Bool) {
        switch result {
        case .approved(let node):
            return (UIText.s("Đã ghép %@. Gán vai cho màn của nó ở danh sách dưới.", "\(node.name)"), false)
        case .wrongCode(let left):
            return (
                UIText.s(
                    "Mã chưa đúng, còn %@ lần. Sai cả %@ lần thì yêu cầu bị huỷ, máy con hiện mã mới.", "\(left)",
                    "\(left)"), true
            )
        case .cancelled:
            return (UIText.t("Sai mã quá số lần: yêu cầu đã huỷ, máy con hiện mã mới."), true)
        case .expired:
            return (UIText.t("Yêu cầu đã quá 5 phút: máy con hiện mã mới, chờ nó gửi lại."), true)
        case .notFound:
            return (UIText.t("Yêu cầu này không còn: máy con đã huỷ hay đã gửi lại."), true)
        case .full:
            return (UIText.s("Đã đủ %@ máy con. Gỡ bớt một máy trước khi ghép thêm.", "\(NodeHub.maxNodes)"), true)
        }
    }
}

/// Một máy con trong Cài đặt › Máy con và bảng nhỏ của thanh công cụ (mẫu `design/nodes.html`).
public struct NodeRow: Sendable, Equatable, Identifiable {
    public enum Lamp: String, Sendable, Hashable {
        case ok
        case late
        case lost
    }

    public enum Tone: String, Sendable, Hashable {
        case normal
        case late
        case danger
    }

    /// Một màn của máy con.
    public struct Display: Sendable, Equatable, Identifiable {
        public var id: String
        public var name: String
        /// "Màn 1".
        public var detail: String
        /// "1920 × 1080", "giữ hình cuối", "đã rút".
        public var size: String
        public var target: OutputTarget?
        /// Máy con không còn báo màn này (đã rút): điều khiển mờ, vai vẫn giữ.
        public var gone: Bool
        /// Máy con mất liên lạc: màn giữ hình cuối.
        public var held: Bool
        /// Cảnh đầu ra riêng của màn (TM.8); `nil` là theo máy chủ.
        public var look: UUID?
        /// Tên Cảnh riêng khi còn trong thư viện.
        public var lookName: String?
        /// Cảnh riêng không còn trong thư viện: màn đang chiếu theo máy chủ.
        public var lookMissing: Bool

        /// Kênh của màn; `nil` khi Không dùng.
        public var channel: NodeChannel? {
            target.map { NodeChannel(target: $0, look: look) }
        }
    }

    /// Một dòng "Media", "Phông", "Nguồn vào".
    public struct Fact: Sendable, Equatable {
        public enum Kind: String, Sendable, Hashable {
            case ok
            case warn
            case progress
            case none
            /// Camera máy con đang gửi về (chấm đỏ thở, TM.12).
            case sending
            /// Camera máy con không gửi (biểu tượng camera mờ, TM.12).
            case idle
        }

        public var kind: Kind
        /// Phần in đậm đứng đầu (ví dụ "Thiếu phông:"), có thể rỗng.
        public var lead: String
        public var text: String
        /// 0...1 với `progress`.
        public var fraction: Double?
    }

    public enum Alert: Sendable, Equatable {
        case lost(lead: String, text: String)
        case version(lead: String, text: String)
    }

    public var id: NodeID
    public var name: String
    public var lamp: Lamp
    /// "Tivi sảnh: Đầu ra chính · …" hoặc "Chưa gán màn nào".
    public var roles: [(display: String, role: String)]
    public var clockText: String
    public var clockLate: Bool
    public var versionText: String
    public var versionLate: Bool
    public var seenText: String
    public var seenTone: Tone
    public var alert: Alert?
    public var displays: [Display]
    public var media: Fact
    public var fonts: Fact
    public var inputs: Fact?
    /// Dòng "Camera" (TM.12, ``NodeHostText/cameraFact(share:cameras:)``).
    public var camera: Fact?
    /// Đang chép: đã có, tổng.
    public var copyProgress: (done: Int, total: Int)?
    /// Nối bằng "Đường xa" (TM.14, mẫu `settings-remote`).
    public var isFar = false
    /// Đường xa đang yếu.
    public var isWeak = false
    /// Dòng "Mạng" của máy con đường xa; `nil` khi mất liên lạc hay máy mạng nội bộ.
    public var network: Fact?
    /// Dòng "Độ trễ phát" (TM.16); `nil` với máy mạng nội bộ.
    public var playout: Playout?
    /// Dòng "Tiếng" (TM.15).
    public var audio = Audio(source: .off, note: nil, isWaiting: false)
    /// Lần cuối nghe được máy con (báo cáo, hay lần nối trước đã lưu).
    public var lastHeard: Date?
    /// Phần của phòng phụ (TM.18, ``attachFarRoom(status:holding:playoutMs:recent:now:timeZone:)``); `nil` với máy mạng
    /// nội bộ.
    public var farRoom: FarRoom?
    /// Dòng "Hình gửi đi" (TM.17); `nil` với máy mạng nội bộ.
    public var picture: Picture?

    /// TM.19: máy con đang nối mà chưa hỏi `prove` lần nào (bản cũ) thì dòng phiên bản nhắc cập nhật.
    public mutating func attachProofHint(proved: Bool, connected: Bool) {
        guard connected, !proved else { return }
        versionText += " · " + NodeHostText.updateNodeHint
        versionLate = true
    }

    public var rolesText: String {
        roles.isEmpty
            ? UIText.t("Chưa gán màn nào") : roles.map { "\($0.display): \($0.role)" }.joined(separator: " · ")
    }

    public static func == (lhs: NodeRow, rhs: NodeRow) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name && lhs.lamp == rhs.lamp && lhs.rolesText == rhs.rolesText
            && lhs.clockText == rhs.clockText && lhs.clockLate == rhs.clockLate && lhs.versionText == rhs.versionText
            && lhs.versionLate == rhs.versionLate && lhs.seenText == rhs.seenText && lhs.seenTone == rhs.seenTone
            && lhs.alert == rhs.alert && lhs.displays == rhs.displays && lhs.media == rhs.media
            && lhs.fonts == rhs.fonts && lhs.inputs == rhs.inputs && lhs.camera == rhs.camera
            && lhs.copyProgress?.done == rhs.copyProgress?.done
            && lhs.copyProgress?.total == rhs.copyProgress?.total && remotePartsEqual(lhs, rhs)
    }

    /// Dựng dòng từ máy con đã ghép, tình trạng của hub (`nil` khi hub chưa biết), Danh sách cần có hiện tại và bản
    /// của máy chủ. `lookNames`: tên các Cảnh đầu ra còn trong thư viện (TM.8); `nil` là chưa biết (không báo Cảnh đã
    /// xoá).
    public init(
        node: PairedNode,
        status: NodeStatus?,
        manifest: MediaManifest?,
        masterVersion: String,
        now: Date,
        timeZone: TimeZone = .current,
        lookNames: [UUID: String]? = nil
    ) {
        id = node.id
        name = node.name
        let health = status?.health ?? .offline
        let lost = health == .offline
        let lastHeard = status?.lastHeard ?? node.lastSeen
        let report = status?.report
        let lagging =
            health == .lagging || (status?.behind.values.contains { $0 >= NodeStatus.laggingRevisions } ?? false)
        let far = (status?.link ?? node.link) == .far
        let weak = far && !lost && status?.linkGrade == .weak
        isFar = far
        self.lastHeard = lastHeard
        isWeak = weak
        lamp = lost ? .lost : (lagging || weak ? .late : .ok)

        // Màn: các màn máy con báo, rồi các màn đã gán mà không còn báo (đã rút).
        var displays: [Display] = []
        for (index, display) in node.displays.enumerated() {
            let size = "\(Int(saturating: display.pixelSize.width)) × \(Int(saturating: display.pixelSize.height))"
            displays.append(
                Display(
                    id: display.id, name: display.name, detail: UIText.s("Màn %@", "\(index + 1)"),
                    size: lost ? UIText.t("giữ hình cuối") : size, target: node.assignment.displays[display.id],
                    gone: false, held: lost))
            displays[displays.count - 1].attach(look: node.assignment.looks[display.id], names: lookNames)
        }
        let known = Set(node.displays.map(\.id))
        for (displayID, target) in node.assignment.displays.sorted(by: { $0.key < $1.key })
        where !known.contains(displayID) {
            displays.append(
                Display(
                    id: displayID, name: UIText.t("Màn đã rút"), detail: UIText.t("cắm lại là chiếu tiếp"),
                    size: UIText.t("đã rút"),
                    target: target, gone: true, held: false))
            displays[displays.count - 1].attach(look: node.assignment.looks[displayID], names: lookNames)
        }
        self.displays = displays
        roles = displays.compactMap { display in
            display.target.map { target in
                let look = display.look != nil && !display.lookMissing ? display.lookName.map { ", " + $0 } ?? "" : ""
                return (display.name, NodeHostText.roleName(target) + look)
            }
        }

        if lost {
            clockText = UIText.t("lệch —")
            clockLate = false
        } else if let clock = status?.clock, clock.samples > 0 {
            clockText = UIText.s("lệch %@ ms", "\(NodeHostText.decimal(clock.uncertainty * 1000))")
            // Đường xa: sai số luôn vài chục mili giây, chỉ đánh dấu khi đường yếu.
            clockLate = isFar ? isWeak : clock.uncertainty > 0.001
        } else {
            clockText = UIText.t("lệch —")
            clockLate = false
        }
        let incompatible = status?.incompatible ?? false
        let nodeVersion = report?.app.version
        versionText = UIText.s("bản %@", nodeVersion ?? "—")
        versionLate = incompatible || (nodeVersion != nil && nodeVersion != masterVersion)

        if lost {
            seenText = UIText.s("Mất liên lạc · %@", "\(NodeHostText.duration(now.timeIntervalSince(lastHeard)))")
            seenTone = .danger
            let time = NodeHostText.clockTime(lastHeard, timeZone: timeZone)
            alert = .lost(
                lead: UIText.s("Mất liên lạc từ %@.", "\(time)"),
                text: UIText.t(
                    "Màn của máy này đang giữ hình cuối, không hiện chữ gì lên màn. Máy con tự nối lại khi có mạng."))
        } else {
            if weak {
                seenText = UIText.t("Đường yếu")
                seenTone = .late
            } else if lagging {
                if let roundTrip = status?.clock?.roundTrip, roundTrip >= 0.05 {
                    seenText = UIText.s("Chậm · trễ %@ ms", "\(Int(saturating: (roundTrip * 1000).rounded()))")
                } else {
                    seenText = UIText.t("Chậm")
                }
                seenTone = .late
            } else {
                seenText = UIText.t("Đang nối")
                seenTone = .normal
            }
            if incompatible {
                alert = .version(
                    lead: UIText.t("Khác phiên bản:"),
                    text: UIText.s(
                        "máy con %@, máy chủ %@. Máy con giữ hình đang chiếu, ", nodeVersion ?? "—", "\(masterVersion)")
                        + UIText.t("không nhận cảnh mới tới khi cập nhật."))
            } else {
                alert = nil
            }
        }

        // Media.
        let total = manifest?.items.count ?? 0
        let totalBytes = manifest?.items.reduce(0) { $0 + max($1.byteCount, 0) } ?? 0
        var copyProgress: (done: Int, total: Int)?
        if let report {
            let missing = status?.missingMediaCount ?? report.missingMedia.count
            let progress = report.media
            if lost {
                let time = NodeHostText.clockTime(lastHeard, timeZone: timeZone)
                media =
                    missing == 0
                    ? Fact(
                        kind: .ok, lead: "", text: UIText.s("Đủ media lúc báo lần cuối (%@)", "\(time)"), fraction: nil)
                    : Fact(
                        kind: .warn, lead: "",
                        text: UIText.s("Thiếu %@ media lúc báo lần cuối (%@)", "\(missing)", "\(time)"),
                        fraction: nil)
            } else if let progress, let broken = progress.brokenCount, broken > 0 {
                // TM.7: tệp giải mã hỏng hai lần trên máy con; lớp đó trống, phần khác vẫn chiếu.
                media = Fact(
                    kind: .warn, lead: UIText.t("Tệp hỏng:"),
                    text: UIText.s(
                        "%@ media máy con không giải mã được. Kiểm tệp gốc trên máy chủ rồi thay tệp", "\(broken)"),
                    fraction: nil)
            } else if let progress, progress.overBudgetCount > 0 {
                media = Fact(
                    kind: .warn, lead: UIText.t("Ổ máy con đầy:"),
                    text: UIText.s(
                        "%@ media không chép được. Dọn ổ của máy con rồi chờ chép tiếp", "\(progress.overBudgetCount)"),
                    fraction: nil)
            } else if missing > 0 {
                let whole = max(total, missing)
                let done = whole - missing
                copyProgress = (done, whole)
                var text = UIText.s("Đã chép %@ / %@ media", "\(done)", "\(whole)")
                if let progress, progress.bytesRemaining > 0 {
                    text += UIText.s(" · còn %@", "\(NodeHostText.bytes(progress.bytesRemaining))")
                }
                media = Fact(
                    kind: .progress, lead: "", text: text,
                    fraction: whole > 0 ? Double(done) / Double(whole) : 0)
            } else {
                media = Fact(
                    kind: .ok, lead: "",
                    text: total > 0
                        ? UIText.s("Đủ media · %@ tệp, %@", "\(total)", "\(NodeHostText.bytes(totalBytes))")
                        : UIText.t("Đủ media"),
                    fraction: nil)
            }
        } else {
            media = Fact(kind: .none, lead: "", text: UIText.t("Chưa nhận báo cáo từ máy con"), fraction: nil)
        }
        self.copyProgress = copyProgress

        // Phông.
        let missingFonts = status?.missingFonts ?? []
        if report == nil {
            fonts = Fact(kind: .none, lead: "", text: UIText.t("Chưa nhận báo cáo từ máy con"), fraction: nil)
        } else if missingFonts.isEmpty {
            let count = manifest?.fonts.count ?? 0
            fonts = Fact(
                kind: .ok, lead: "",
                text: count > 0
                    ? UIText.s("Đủ %@ phông của các mẫu đang dùng", "\(count)")
                    : UIText.t("Đủ phông của các mẫu đang dùng"),
                fraction: nil)
        } else {
            fonts = Fact(
                kind: .warn, lead: UIText.t("Thiếu phông:"),
                text: missingFonts.prefix(6).joined(separator: ", ")
                    + UIText.t(". Cài tay trên máy con; tạm thời chữ dùng phông thay thế"),
                fraction: nil)
        }

        // Nguồn vào.
        if let inputs = status?.unsupportedInputs, !inputs.isEmpty, !lost {
            self.inputs = Fact(
                kind: .warn, lead: UIText.t("Chưa hiện được Zoom, camera."),
                text: UIText.t("Cảnh đang có Nguồn vào; ô đó trên máy con để trống, chữ và nền vẫn đúng"), fraction: nil
            )
        } else {
            self.inputs = nil
        }
    }
}

extension NodeRow.Display {
    init(
        id: String, name: String, detail: String, size: String, target: OutputTarget?, gone: Bool, held: Bool
    ) {
        self.id = id
        self.name = name
        self.detail = detail
        self.size = size
        self.target = target
        self.gone = gone
        self.held = held
        look = nil
        lookName = nil
        lookMissing = false
    }

    /// Gắn Cảnh riêng của màn và tên của nó; `names` `nil` là chưa biết thư viện (không báo Cảnh đã xoá).
    mutating func attach(look: UUID?, names: [UUID: String]?) {
        guard target != nil, let look else {
            return
        }
        self.look = look
        lookName = names?[look]
        lookMissing = names.map { $0[look] == nil } ?? false
    }
}

extension NodeRow {
    /// Gắn dòng "Nguồn vào" của nguồn chuyển tiếp (TM.9). Không đè cảnh báo máy con chưa hiện được Nguồn vào (máy bản
    /// cũ) và không hiện khi máy con mất liên lạc.
    public mutating func attachInputs(received: [String], held: [String]) {
        guard inputs == nil, lamp != .lost, let fact = NodeHostText.inputsFact(received: received, held: held) else {
            return
        }
        inputs = fact
    }

    /// Gắn dòng "Camera" (TM.12). Không hiện khi máy con mất liên lạc (báo cáo cũ).
    public mutating func attachCamera(share: NodeCameraShare?, cameras: [NodeHostText.CameraEntry]) {
        guard lamp != .lost else {
            camera = nil
            return
        }
        camera = NodeHostText.cameraFact(share: share, cameras: cameras)
    }
}

// MARK: - Camera máy con (TM.12)

extension NodeHostText {
    /// Một camera máy con báo, cho dòng "Camera": tên camera, tên Nguồn vào ở máy chủ khi đã thêm, đang gửi về không.
    public struct CameraEntry: Sendable, Hashable {
        public var name: String
        public var source: String?
        public var sending: Bool

        public init(name: String, source: String?, sending: Bool) {
            self.name = name
            self.source = source
            self.sending = sending
        }
    }

    /// Dòng "Camera" của một máy con ở Cài đặt › Máy con (mẫu `settings-node-camera`, Phuoc duyệt 2026-12-18):
    /// "**2 camera · đang gửi 1:** Elgato Cam Link 4K, dùng làm “Camera phòng phụ” · Camera FaceTime HD chưa thêm",
    /// "Chưa cho dùng camera. Bật ở cửa sổ Chế độ máy con trên máy đó.", hay (vàng chanh) "macOS chưa cho dùng camera
    /// trên máy đó". `nil` khi máy con bản cũ chưa báo gì về camera.
    public static func cameraFact(share: NodeCameraShare?, cameras: [CameraEntry]) -> NodeRow.Fact? {
        switch share {
        case nil:
            return nil
        case .off?:
            return NodeRow.Fact(
                kind: .idle, lead: "", text: UIText.t("Chưa cho dùng camera. Bật ở cửa sổ Chế độ máy con trên máy đó."),
                fraction: nil)
        case .denied?:
            return NodeRow.Fact(
                kind: .warn, lead: "", text: UIText.t("macOS chưa cho dùng camera trên máy đó"), fraction: nil)
        case .on?:
            guard !cameras.isEmpty else {
                return NodeRow.Fact(
                    kind: .idle, lead: "", text: UIText.t("Không thấy camera nào trên máy đó"), fraction: nil)
            }
            let sending = cameras.filter(\.sending).count
            let lead = "\(cameras.count) camera" + (sending > 0 ? UIText.s(" · đang gửi %@:", "\(sending)") : ":")
            let ordered = cameras.filter(\.sending) + cameras.filter { !$0.sending }
            let parts = ordered.map { camera -> String in
                guard let source = camera.source else {
                    return UIText.s("%@ chưa thêm", "\(camera.name)")
                }
                return camera.sending
                    ? UIText.s("%@, dùng làm “%@”", "\(camera.name)", "\(source)")
                    : UIText.s("%@, đã thêm làm “%@”", "\(camera.name)", "\(source)")
            }
            return NodeRow.Fact(
                kind: sending > 0 ? .sending : .idle, lead: lead, text: parts.joined(separator: " · "), fraction: nil)
        }
    }

    /// Nhãn trễ ở hộp "Thêm camera" (mẫu `camera-add-node`).
    public static let nodeCameraDelayLabel = UIText.t("trễ khoảng 0,1 đến 0,2 giây")

    /// Dòng phụ của một camera máy con ở hộp "Thêm camera": "Tên máy con · trễ khoảng 0,1 đến 0,2 giây".
    public static func nodeCameraDetail(nodeName: String) -> String {
        "\(nodeName) · \(nodeCameraDelayLabel)"
    }

    /// Cảnh báo nhẹ khi một camera máy con được cần mà chưa gửi được, theo lý do giữ lại của ``NodeUplinkPlanner``.
    public static func uplinkHeldWarning(_ reason: NodeUplinkHoldReason, camera: String, node: String) -> String {
        switch reason {
        case .overBudget:
            UIText.s(
                "Quá %@ camera máy con cùng lúc: %@ giữ khung cuối.", "\(NodeUplinkBudget.maxCameras)", "\(camera)")
        case .nodeOffline:
            UIText.s("Máy con %@ mất liên lạc: %@ giữ khung cuối, nối lại thì tự chạy tiếp.", "\(node)", "\(camera)")
        case .shareOff:
            UIText.s("Máy con %@ chưa cho dùng camera: %@ chưa có hình.", "\(node)", "\(camera)")
        case .denied:
            UIText.s(
                "Máy con %@ chưa có quyền Camera: %@ chưa có hình. Mở Cài đặt hệ thống trên máy con để cho phép.",
                "\(node)", "\(camera)")
        case .cameraMissing:
            UIText.s("%@ không còn trên máy con %@: cắm lại thì tự chạy tiếp.", "\(camera)", "\(node)")
        }
    }
}

// MARK: - Camera máy con trên khung Media và hộp Thêm camera (TM.12m)

extension NodeHostText {
    /// Hai nhóm của danh sách thiết bị trong hộp Thêm camera (mẫu `camera-add-node`).
    public static let hostCameraGroup = UIText.t("Máy này")
    public static let nodeCameraGroup = UIText.t("Camera trên máy con")
    /// Nhãn góc của hình xem trước khi đang xem camera máy con.
    public static let nodeCameraPreviewLabel = UIText.t("Xem trước qua máy con")
    public static let nodeCameraWaitingLabel = UIText.t("Đang chờ máy con")
    /// Ghi chú dưới hình xem trước.
    public static let nodeCameraLagNote =
        UIText.t(
            "Hình đi qua mạng nội bộ nên chậm hơn camera cắm máy này khoảng 0,1 đến 0,2 giây. Hợp gửi Zoom, ghi hình, chiếu toàn cảnh. Chiếu cận người đang nói lên LED cùng phòng thì nên dùng camera cắm máy này."
        )
    public static let nodeCameraFormatHint = UIText.t("Camera qua máy con gửi tối đa 1280 × 720, 30 khung.")
    public static let nodeCameraKeepWarmHint =
        UIText.t(
            "Tắt: máy con chỉ mở camera và gửi hình khi camera có trong cảnh. Bật: bấm là lên hình ngay, nhưng tốn mạng suốt buổi."
        )
    public static let nodeCameraMainHint =
        UIText.t("Bố cục có vùng “Camera chính” dùng camera này. Đổi qua lại khi đang chiếu bằng một lần bấm trên thẻ.")
    public static let nodeCameraMirrorHint = UIText.t(
        "Lật gương đặt ở camera cắm máy này; camera qua máy con gửi đúng chiều.")
    public static let nodeCameraFacts = [
        UIText.t("Máy con mất liên lạc: giữ khung cuối, nối lại tự chạy"), UIText.t("Không thu tiếng của camera"),
    ]
    /// Nút trên thẻ camera khi rê chuột (mẫu `camera-switch`, mọi thẻ camera chưa là chính).
    public static let setMainLabel = UIText.t("Đặt làm chính")
    public static let setMainHelp =
        UIText.t("Đặt làm Camera chính: mọi bố cục có vùng Camera chính đổi sang camera này ngay")

    /// Dòng dưới danh sách camera máy con: máy con đang nối mà chưa cho dùng camera (hay chưa có quyền), và trần 2.
    public static func nodeCameraListNote(unavailable: [String]) -> String {
        let limit = UIText.s("Tối đa %@ camera máy con gửi về cùng lúc.", "\(NodeUplinkBudget.maxCameras)")
        guard !unavailable.isEmpty else {
            return limit
        }
        return unavailable.joined(separator: ", ")
            + UIText.t(" chưa cho dùng camera: bật ở cửa sổ Chế độ máy con trên máy đó. ") + limit
    }

    /// Phần sau tiêu đề nhóm Camera ở khung Media: thêm "· N qua máy con" khi có camera máy con.
    public static func cameraHeaderDetail(count: Int, viaNode: Int) -> String {
        UIText.s("luôn sẵn sàng · tối đa %@ camera · %@ camera", "\(NodeUplinkBudget.maxCameras)", "\(count)")
            + (viaNode > 0 ? UIText.s(" · %@ qua máy con", "\(viaNode)") : "")
    }

    /// Tình trạng thẻ camera máy con.
    public struct NodeCameraCardState: Sendable, Hashable {
        public enum Tone: Sendable, Hashable {
            /// Có hình, đang nhận.
            case running
            /// Chưa cần, sẵn sàng.
            case ready
            /// Đang chờ hay hỏng: chữ vàng chanh, hình mờ.
            case waiting
        }

        public var text: String
        public var tone: Tone

        public init(text: String, tone: Tone) {
            self.text = text
            self.tone = tone
        }
    }

    /// Dòng trạng thái dưới tên thẻ camera máy con (mẫu `camera-node-lost`): `held` là lý do bị giữ của
    /// ``NodeUplinkPlanner``, `sending` là đang trong kế hoạch gửi về, `hasFrame` là đã có khung (giữ khung cuối).
    public static func nodeCameraCardState(
        held: NodeUplinkHoldReason?, sending: Bool, receiving: Bool, hasFrame: Bool, camera: String
    ) -> NodeCameraCardState {
        let what = camera.isEmpty ? UIText.t("camera máy con") : camera
        switch held {
        case .nodeOffline?:
            return NodeCameraCardState(
                text: hasFrame
                    ? UIText.t("Máy con mất liên lạc · giữ khung cuối")
                    : UIText.t("Máy con mất liên lạc · nối lại là tự chạy"),
                tone: .waiting)
        case .shareOff?:
            return NodeCameraCardState(text: UIText.t("Máy con chưa cho dùng camera"), tone: .waiting)
        case .denied?:
            return NodeCameraCardState(text: UIText.t("Máy con chưa có quyền Camera"), tone: .waiting)
        case .cameraMissing?:
            return NodeCameraCardState(text: UIText.t("Không còn trên máy con · cắm lại là tự chạy"), tone: .waiting)
        case .overBudget?:
            return NodeCameraCardState(
                text: UIText.s("Đang dùng hết %@ camera máy con", "\(NodeUplinkBudget.maxCameras)"), tone: .waiting)
        case nil:
            guard sending else {
                return NodeCameraCardState(text: UIText.s("Sẵn sàng · %@", "\(what)"), tone: .ready)
            }
            return receiving
                ? NodeCameraCardState(text: UIText.s("Đang bắt · %@", "\(what)"), tone: .running)
                : NodeCameraCardState(text: UIText.s("Đang nối · %@", "\(what)"), tone: .waiting)
        }
    }

    /// Dòng cảnh báo đầu khung Media khi máy con của một camera đang dùng mất liên lạc (mẫu `camera-node-lost`).
    public static func nodeCameraLostNote(node: String, camera: String, seconds: Int) -> (title: String, detail: String)
    {
        (
            UIText.s("Máy con “%@” mất liên lạc %@ giây.", "\(node)", "\(max(seconds, 0))"),
            UIText.s(
                "“%@” giữ khung cuối trên LED và hình gửi Zoom; máy con nối lại là hình tự chạy tiếp.", "\(camera)")
        )
    }

    public static let openNodeSettingsButton = UIText.t("Mở Cài đặt › Máy con")
}
