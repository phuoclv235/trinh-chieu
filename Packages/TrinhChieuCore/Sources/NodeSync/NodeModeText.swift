import CoreModel
import Foundation

/// Màn của máy con hiện gì (TM.6, mẫu `design/nodes.html` trạng thái `node-pairing*`, `node-paired-waiting`).
public enum NodeScreenContent: Sendable, Hashable {
    /// Vẽ cảnh của Đầu ra đích này (lõi dựng hình, `OutputRouter`).
    case output(OutputTarget)
    /// Màn ghép: tên máy và mã 6 số (hoặc "Đang tìm máy chủ").
    case pairing
    /// Đã ghép, máy chủ chưa gán vai cho màn nào của máy này.
    case waiting
    /// Không dùng: trả màn cho macOS.
    case unused
}

/// Chia màn của máy con theo pha và vai được gán (TM.6). Thuần, test trên Linux.
public enum NodeScreenPlan {
    /// Pha mà máy con đang (hay sắp) hiện mã ghép: chưa có mã thiết bị.
    public static func isPairing(phase: NodeClientPhase, hasCredentials: Bool) -> Bool {
        switch phase {
        case .pairing, .revoked:
            return true
        case .searching, .incompatible:
            return !hasCredentials
        case .connecting, .online, .reconnecting:
            return false
        }
    }

    /// - Parameters:
    ///   - displayIDs: UUID các màn đang cắm, theo thứ tự trái sang phải.
    ///   - controlDisplayID: màn chứa cửa sổ của máy con. Khi máy có hơn một màn, màn ghép và màn chờ không phủ lên màn
    ///     này (người trực còn thấy cửa sổ); máy chỉ một màn (máy sảnh không bàn phím) thì vẫn phủ.
    ///   - assignment: vai đã gán (lần cuối nhận, hay bản lưu lúc mở ứng dụng).
    /// - Returns: nội dung theo UUID màn. Màn có vai luôn vẽ đầu ra, trừ lúc ghép (về màn ghép, như mẫu
    ///   `node-window-leave`: "Hai màn của máy này sẽ về màn ghép").
    public static func plan(
        displayIDs: [String],
        controlDisplayID: String?,
        phase: NodeClientPhase,
        hasCredentials: Bool,
        assignment: NodeAssignment
    ) -> [String: NodeScreenContent] {
        let free = Set(displayIDs.filter { displayIDs.count < 2 || $0 != controlDisplayID })
        let pairing = isPairing(phase: phase, hasCredentials: hasCredentials)
        let anyAssigned = displayIDs.contains { assignment.displays[$0] != nil }
        var result: [String: NodeScreenContent] = [:]
        for id in displayIDs {
            let target = assignment.displays[id]
            if pairing {
                result[id] = free.contains(id) || target != nil ? .pairing : .unused
            } else if let target {
                result[id] = .output(target)
            } else if hasCredentials, !anyAssigned, free.contains(id) {
                result[id] = .waiting
            } else {
                result[id] = .unused
            }
        }
        return result
    }

    /// Màn chứa cửa sổ máy con có đang bị phủ không (màn ghép, màn chờ, đầu ra hay Ảnh thử). Bị phủ thì tầng ứng dụng
    /// nâng cửa sổ máy con lên trên các lớp đó, để người trực luôn thấy nút "Về chế độ đầy đủ…" (máy một màn mở lên
    /// chỉ thấy màn ghép đen, Phuoc báo 2026-12-21).
    /// - Parameters:
    ///   - plan: kết quả ``plan(displayIDs:controlDisplayID:phase:hasCredentials:assignment:)``.
    ///   - controlDisplayID: màn chứa cửa sổ máy con; `nil` khi chưa biết thì coi như không phủ.
    ///   - testPatternDisplays: các màn đang hiện Ảnh thử.
    public static func coversControl(
        _ plan: [String: NodeScreenContent], controlDisplayID: String?, testPatternDisplays: Set<String> = []
    ) -> Bool {
        guard let controlDisplayID else { return false }
        if testPatternDisplays.contains(controlDisplayID) { return true }
        switch plan[controlDisplayID] {
        case .none, .some(.unused):
            return false
        case .some(.pairing), .some(.waiting), .some(.output):
            return true
        }
    }
}

/// Vai dựng hình của từng kênh trên máy con (TM.8 PR 2, `plans/giai-doan-2b/TM.8-bo-cuc-rieng.md` mục 3.3). Lõi dựng
/// hình của máy con có ba vai (Đầu ra chính, Cửa sổ phát, Màn hình nhắc); kênh chung luôn dựng ở vai của nó, kênh riêng
/// mượn một vai còn trống (ưu tiên vai gốc, rồi theo thứ tự Đầu ra đích), nên không phải sửa lõi dựng hình. Một máy con
/// có tối đa ba kênh khác nhau thì luôn đủ chỗ; quá ba thì kênh riêng thừa không có vai (màn đó giữ hình cũ). Thuần.
public enum NodeChannelRoles {
    /// - Parameter previous: vai lần trước, để kênh riêng giữ vai cũ khi còn trống (không nhảy hình khi gán màn khác).
    public static func roles(
        for channels: Set<NodeChannel>, previous: [NodeChannel: OutputTarget] = [:]
    ) -> [NodeChannel: OutputTarget] {
        var result: [NodeChannel: OutputTarget] = [:]
        var used = Set<OutputTarget>()
        let sorted = channels.sorted()
        for channel in sorted where !channel.isPrivate {
            result[channel] = channel.target
            used.insert(channel.target)
        }
        var pending: [NodeChannel] = []
        for channel in sorted where channel.isPrivate {
            if let role = previous[channel], !used.contains(role) {
                result[channel] = role
                used.insert(role)
            } else {
                pending.append(channel)
            }
        }
        for channel in pending {
            let order = [channel.target] + OutputTarget.allCases
            if let role = order.first(where: { !used.contains($0) }) {
                result[channel] = role
                used.insert(role)
            }
        }
        return result
    }
}

/// Chữ của màn ghép, màn chờ trên đầu ra máy con (mẫu `node-pairing`, `node-pairing-search`, `node-paired-waiting`).
public struct NodeScreenCard: Sendable, Equatable {
    public enum Dot: Sendable, Equatable {
        /// Xanh: đã thấy máy chủ, đang nối.
        case ok
        /// Rỗng: đang tìm.
        case idle
    }

    /// "Máy con".
    public var kind = UIText.t("Máy con")
    public var title: String
    /// "Màn 1 / 2 · Tivi sảnh · 1920 × 1080".
    public var screenLine: String
    /// Hai nửa mã 6 số ("481", "072"); `nil` khi chưa có mã (đang tìm máy chủ) hay màn chờ.
    public var code: [String]?
    /// "Gõ mã này ở máy chủ:" và phần đậm "Cài đặt › Máy con".
    public var howTo: String?
    public var howToEmphasis: String?
    /// Màn chờ: "Đã ghép. Chờ máy chủ chọn nội dung cho màn này." và dòng phụ.
    public var waiting: String?
    public var waitingDetail: String?
    public var status: String
    public var dot: Dot
    /// "còn 4:12" và phần còn lại (0...1) của vòng đếm; `nil` khi không đếm.
    public var countdown: String?
    public var countdownFraction: Double?
}

/// Dữ liệu đầu vào của cửa sổ máy con (mẫu `node-window*`).
public struct NodeWindowInput: Sendable, Equatable {
    public var nodeName: String
    public var phase: NodeClientPhase
    public var hasCredentials: Bool
    public var masterName: String?
    public var masterHost: String?
    /// Giờ mất liên lạc đã định dạng ("9:41:06"); `nil` khi đang nối.
    public var lostSince: String?
    /// Số giây tới lần thử nối kế (làm tròn lên); `nil` khi không biết.
    public var retryIn: Int?
    public var clock: ClockEstimate?
    public var media: NodeMediaReport?
    /// Số mục của Danh sách cần có; `nil` khi chưa nhận.
    public var manifestCount: Int?
    public var appVersion: String
    /// Số Đầu ra đích đang kẹt ở cảnh không đọc được (máy chủ khác bản).
    public var unreadableScenes: Int
    /// Nối qua VPN (TM.14, mẫu `node-window-audio`).
    public var isFar: Bool
    /// Đường xa đang yếu (TM.18, mẫu `node-window-audio-status-weak`).
    public var isWeak = false
    /// Máy chủ chưa xác minh được (TM.19, ``NodeClientEffect/masterUnverified(_:)``); `nil` khi đã xác minh.
    public var unverified: NodeMasterUnverified?

    public init(
        nodeName: String, phase: NodeClientPhase, hasCredentials: Bool, masterName: String? = nil,
        masterHost: String? = nil, lostSince: String? = nil, retryIn: Int? = nil, clock: ClockEstimate? = nil,
        media: NodeMediaReport? = nil, manifestCount: Int? = nil, appVersion: String, unreadableScenes: Int = 0,
        isFar: Bool = false
    ) {
        self.nodeName = nodeName
        self.phase = phase
        self.hasCredentials = hasCredentials
        self.masterName = masterName
        self.masterHost = masterHost
        self.lostSince = lostSince
        self.retryIn = retryIn
        self.clock = clock
        self.media = media
        self.manifestCount = manifestCount
        self.appVersion = appVersion
        self.unreadableScenes = unreadableScenes
        self.isFar = isFar
    }
}

/// Chữ của cửa sổ máy con.
public struct NodeWindowText: Sendable, Equatable {
    public enum Tone: Sendable, Equatable {
        /// Xanh lá: đang nối.
        case ok
        /// Rỗng, xám: chờ ghép, đang tìm.
        case idle
        /// Vàng chanh: khác phiên bản, đang nối lại lần đầu.
        case late
        /// Đỏ: mất liên lạc.
        case lost
    }

    public struct Fact: Sendable, Equatable {
        public var label: String
        public var value: String
        /// Phần đã chép (0...1) cho thanh tiến độ media; `nil` khi không có thanh.
        public var progress: Double?
        public var tone: Tone?
    }

    public var tone: Tone
    public var pill: String
    /// Dòng phụ dưới tên máy: phần thường, tên máy chủ (đậm), phần thường.
    public var subtitle: [String]
    public var facts: [Fact]
    /// Lời báo trên danh sách màn (mất liên lạc, khác phiên bản); `nil` khi không có.
    public var notice: String?
    /// Thẻ "Giữ hình cuối" trên ảnh nhỏ của màn đang chiếu.
    public var holdsLastFrame: Bool
    /// Nút "Rời máy chủ này…" (chỉ khi đã ghép).
    public var canLeave: Bool
}

/// Câu chữ phía máy con (TM.6). Thuần, không đọc giờ, test trên Linux.
public enum NodeModeText {
    public static let windowTitle = UIText.t("Hệ thống · Chế độ máy con")

    /// Ba chữ số đầu và ba chữ số cuối của mã 6 số; mã lạ thì `nil`.
    public static func codeHalves(_ code: String) -> [String]? {
        guard code.count == 6, code.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }
        return [String(code.prefix(3)), String(code.suffix(3))]
    }

    /// "1920 × 1080".
    public static func size(_ size: PixelSize) -> String {
        "\(whole(size.width)) × \(whole(size.height))"
    }

    /// Số nguyên an toàn (không hữu hạn hay quá lớn thì 0), không bao giờ sập khi đổi kiểu.
    static func whole(_ value: Double) -> Int {
        guard value.isFinite, abs(value) < 1e9 else {
            return 0
        }
        return Int(value.rounded())
    }

    /// "Màn 1 · 1920 × 1080" (dòng phụ một màn ở cửa sổ máy con).
    public static func displayDetail(index: Int, display: NodeDisplay) -> String {
        UIText.s("Màn %@ · ", "\(index + 1)") + size(display.pixelSize)
    }

    /// Dòng nhỏ dưới tên vai của màn có Cảnh đầu ra riêng (mẫu `node-window-look`): "Cảnh: Chỉ lời, nền đen". Máy chủ
    /// không gửi tên (bản cũ hơn) thì "Cảnh riêng".
    public static func lookLine(look: UUID?, name: String?) -> String? {
        guard look != nil else {
            return nil
        }
        return name.map { UIText.t("Cảnh: ") + $0 } ?? UIText.t("Cảnh riêng")
    }

    /// "Đang nhận 2 nguồn hình" ở cửa sổ máy con (TM.9, mẫu `node-window-look`); `nil` khi không nhận nguồn nào.
    public static func inputsLine(count: Int) -> String? {
        count > 0 ? UIText.s("Đang nhận %@ nguồn hình", "\(count)") : nil
    }

    /// Chữ bên phải một màn ở cửa sổ máy con.
    public static func screenRole(_ content: NodeScreenContent) -> String {
        switch content {
        case .output(let target): NodeHostText.roleName(target)
        case .pairing: UIText.t("Đang hiện mã ghép")
        case .waiting: UIText.t("Chờ máy chủ gán vai")
        case .unused: UIText.t("Không dùng")
        }
    }

    public static func card(
        content: NodeScreenContent,
        nodeName: String,
        display: NodeDisplay,
        index: Int,
        count: Int,
        phase: NodeClientPhase,
        code: String?,
        masterName: String?,
        secondsLeft: Int?,
        lifetime: TimeInterval = 300
    ) -> NodeScreenCard? {
        let screenLine =
            UIText.s("Màn %@ / %@ · %@ · ", "\(index + 1)", "\(max(count, index + 1))", "\(display.name)")
            + size(display.pixelSize)
        let master = masterName ?? UIText.t("máy chủ")
        switch content {
        case .pairing:
            let halves = code.flatMap(codeHalves)
            let found = halves != nil
            var card = NodeScreenCard(
                title: nodeName, screenLine: screenLine, code: halves,
                howTo: found ? UIText.t("Gõ mã này ở máy chủ:") : nil,
                howToEmphasis: found ? UIText.t("Cài đặt › Máy con") : nil,
                status: found ? UIText.s("Đã thấy máy chủ: %@", "\(master)") : UIText.t("Đang tìm máy chủ trong mạng…"),
                dot: found ? .ok : .idle)
            if case .incompatible = phase {
                card.status = UIText.s("Máy chủ %@ khác phiên bản Hệ thống", "\(master)")
                card.dot = .idle
            }
            if found, let secondsLeft {
                card.countdown = UIText.t("còn ") + NodeHostText.countdown(secondsLeft)
                card.countdownFraction = lifetime > 0 ? min(max(Double(secondsLeft) / lifetime, 0), 1) : nil
            }
            return card
        case .waiting:
            return NodeScreenCard(
                title: nodeName, screenLine: screenLine,
                waiting: UIText.t("Đã ghép. Chờ máy chủ chọn nội dung cho màn này."),
                waitingDetail: UIText.s(
                    "Ở máy chủ %@: Cài đặt › Máy con › %@ › %@", "\(master)", "\(nodeName)", "\(display.name)"),
                status: statusLine(phase: phase, master: master), dot: isOnline(phase) ? .ok : .idle)
        case .output, .unused:
            return nil
        }
    }

    private static func isOnline(_ phase: NodeClientPhase) -> Bool {
        if case .online = phase {
            return true
        }
        return false
    }

    private static func statusLine(phase: NodeClientPhase, master: String) -> String {
        switch phase {
        case .online: UIText.s("Đang nối với %@", "\(master)")
        case .connecting: UIText.s("Đang nối tới %@…", "\(master)")
        case .reconnecting: UIText.s("Mất liên lạc với %@, đang thử lại", "\(master)")
        case .searching: UIText.t("Đang tìm máy chủ trong mạng…")
        case .incompatible: UIText.s("Máy chủ %@ khác phiên bản Hệ thống", "\(master)")
        case .pairing, .revoked: UIText.t("Chờ ghép")
        }
    }

    /// Dòng tình trạng khi máy chủ chưa xác minh được (TM.19 mục 6).
    public static func unverifiedLine(_ reason: NodeMasterUnverified) -> String {
        switch reason {
        case .refused:
            UIText.t(
                "Máy chủ không nhận ra máy này. Hệ thống giữ hình cuối và đang thử lại. Nếu bạn đã cài lại máy chủ, bấm Rời máy chủ này… rồi ghép lại."
            )
        case .mismatch:
            UIText.t(
                "Có máy tự nhận là máy chủ nhưng không xác minh được. Hệ thống bỏ qua máy đó và đang tìm máy chủ đã ghép."
            )
        case .outdated:
            UIText.t("Máy chủ đang chạy bản cũ nên chưa xác minh được. Hãy cập nhật Hệ thống trên máy chủ.")
        }
    }

    public static func window(_ input: NodeWindowInput) -> NodeWindowText {
        let master = input.masterName ?? UIText.t("máy chủ")
        let pairing = NodeScreenPlan.isPairing(phase: input.phase, hasCredentials: input.hasCredentials)
        let versionProblem: Bool
        if case .incompatible = input.phase {
            versionProblem = true
        } else {
            versionProblem = input.unreadableScenes > 0
        }
        var tone: NodeWindowText.Tone
        var pill: String
        var subtitle: [String]
        var status: String
        var notice: String?
        var holds = false
        switch input.phase {
        case .online:
            tone = .ok
            pill = UIText.t("Đang nối")
            subtitle = [
                UIText.t("Đang nối với máy chủ "), master,
                (input.isFar ? " qua VPN" : "") + (input.masterHost.map { " · " + $0 } ?? ""),
            ]
            status = UIText.t("Đang nhận cảnh")
            if input.isFar, input.isWeak {
                tone = .late
                pill = UIText.t("Đường yếu")
            }
        case .connecting:
            tone = .idle
            pill = UIText.t("Đang nối")
            subtitle = [UIText.t("Đang nối tới máy chủ "), master, input.masterHost.map { " · " + $0 } ?? ""]
            status = UIText.t("Đang nối")
        case .reconnecting:
            tone = .lost
            pill = UIText.t("Mất liên lạc, đang thử lại")
            subtitle = [
                UIText.t("Mất liên lạc với máy chủ "), master, input.lostSince.map { UIText.t(" từ ") + $0 } ?? "",
            ]
            status = input.retryIn.map { UIText.s("Thử lại sau %@ giây", "\($0)") } ?? UIText.t("Đang thử lại")
            // Phòng phụ có khối tình trạng lớn nói màn đang hiện gì; lời ở dưới chỉ còn giờ mất và lần thử kế.
            notice =
                input.isFar
                ? UIText.t("Mất liên lạc với hội trường chính")
                    + (input.lostSince.map { UIText.s(" từ %@", "\($0)") } ?? "") + ". \(status)."
                : UIText.t("Màn đầu ra giữ nguyên hình đang chiếu và không hiện chữ gì; hội chúng không thấy sự cố. ")
                    + UIText.t("Video đang phát vẫn chạy.")
            holds = true
        case .searching:
            tone = .idle
            pill = input.hasCredentials ? UIText.t("Đang tìm máy chủ") : UIText.t("Đang chờ ghép")
            subtitle = [UIText.t("Đang tìm máy chủ trong mạng nội bộ"), "", ""]
            status = UIText.t("Đang tìm máy chủ")
            holds = input.hasCredentials
        case .pairing:
            tone = .idle
            pill = UIText.t("Đang chờ ghép")
            subtitle = [UIText.t("Đã thấy máy chủ "), master, UIText.t(" · chờ gõ mã ở máy đó")]
            status = UIText.t("Chờ ghép")
        case .revoked:
            tone = .idle
            pill = UIText.t("Đang chờ ghép")
            subtitle = [UIText.t("Máy chủ "), master, UIText.t(" đã gỡ máy này")]
            status = UIText.t("Chờ ghép")
        case .incompatible(let proto):
            tone = .late
            pill = UIText.t("Khác phiên bản")
            subtitle = [UIText.t("Máy chủ "), master, UIText.t(" khác phiên bản Hệ thống")]
            status = UIText.t("Giữ hình")
            notice =
                UIText.s(
                    "Máy chủ dùng giao thức máy con bản %@, máy này bản %@. Máy này ", "\(proto)",
                    "\(NodeProtocolVersion.current)")
                + UIText.t("giữ hình đang chiếu, không nhận cảnh mới tới khi hai máy cùng bản Hệ thống.")
            holds = input.hasCredentials
        }
        if versionProblem, case .online = input.phase {
            tone = .late
            pill = UIText.t("Khác phiên bản")
            status = UIText.t("Giữ hình")
            notice =
                UIText.t(
                    "Máy chủ gửi cảnh máy này chưa đọc được. Máy này giữ hình đang chiếu, không nhận cảnh mới tới khi ")
                + UIText.t("hai máy cùng bản Hệ thống.")
            holds = true
        }
        // TM.19: máy chủ chưa xác minh được thì dòng tình trạng nói rõ lý do (giữ hình như mất liên lạc).
        if let reason = input.unverified, !pairing {
            notice = unverifiedLine(reason)
            if case .online = input.phase {
                tone = .late
            }
        }
        let clock: String
        if pairing {
            clock = UIText.t("Chưa đo")
        } else if case .reconnecting = input.phase {
            clock = "—"
        } else if let estimate = input.clock {
            clock = UIText.s("lệch %@ ms", "\(NodeHostText.decimal(estimate.uncertainty * 1000))")
        } else {
            clock = UIText.t("Đang đo")
        }
        let media: NodeWindowText.Fact
        if let total = input.manifestCount, !pairing {
            let missing = min(max(input.media?.missingCount ?? total, 0), total)
            let have = total - missing
            media = NodeWindowText.Fact(
                label: "Media", value: "\(have) / \(total)",
                progress: total > 0 ? Double(have) / Double(total) : 1, tone: nil)
        } else {
            media = NodeWindowText.Fact(label: "Media", value: UIText.t("Chưa chép"), progress: nil, tone: nil)
        }
        let facts = [
            NodeWindowText.Fact(label: UIText.t("Trạng thái"), value: status, progress: nil, tone: nil),
            NodeWindowText.Fact(label: UIText.t("Đồng hồ"), value: clock, progress: nil, tone: nil),
            media,
            NodeWindowText.Fact(
                label: UIText.t("Phiên bản"), value: input.appVersion, progress: nil, tone: versionProblem ? .late : nil
            ),
        ]
        return NodeWindowText(
            tone: tone, pill: pill, subtitle: subtitle, facts: facts, notice: notice, holdsLastFrame: holds,
            canLeave: input.hasCredentials && !pairing)
    }

    // MARK: - Hộp hỏi

    public static func leaveTitle(master: String?) -> String {
        UIText.s("Rời máy chủ “%@”?", master ?? UIText.t("máy chủ"))
    }

    public static func leaveBody(displayCount: Int) -> String {
        let screens =
            displayCount == 1 ? UIText.t("Màn của máy này") : UIText.s("%@ màn của máy này", "\(displayCount)")
        return
            UIText.s(
                "%@ sẽ về màn ghép và hiện mã 6 số mới. Muốn nối lại, bạn phải ghép lại ở máy chủ. Media đã chép ",
                "\(screens)")
            + UIText.t("vẫn giữ.")
    }

    public static let toFullTitle = UIText.t("Về chế độ đầy đủ?")
    public static let toFullBody =
        UIText.t(
            "Hệ thống sẽ thoát rồi mở lại ở chế độ đầy đủ: có thư viện, soạn bài và điều khiển buổi nhóm. Màn của máy này "
        )
        + UIText.t(
            "thôi nhận cảnh từ máy chủ. Máy chủ vẫn nhớ máy này; chọn lại Chế độ máy con là nối lại, không cần ghép.")
    public static let toNodeTitle = UIText.t("Chuyển sang Chế độ máy con?")
    public static let toNodeBody =
        UIText.t(
            "Hệ thống sẽ thoát rồi mở lại ở Chế độ máy con: chỉ chiếu lại hình từ máy chủ ra màn cắm vào máy này, không "
        )
        + UIText.t(
            "có thư viện, không soạn, không điều khiển. Thư viện và cài đặt của máy này vẫn giữ; đổi lại được ở cửa sổ "
        )
        + UIText.t("của máy con.")
}

/// Chữ của Ảnh thử trên một màn của máy con (TM.7).
public struct NodeTestPatternText: Sendable, Equatable {
    /// "Ảnh thử".
    public var kind: String
    /// Tên máy con.
    public var title: String
    /// "Màn 1 / 2 · Tivi sảnh".
    public var screenLine: String
    /// "Đầu ra chính · 1920 × 1080".
    public var roleLine: String
    /// "Từ máy chủ Mac mini chính · tự tắt sau 30 giây".
    public var footer: String
}

extension NodeModeText {
    /// Chữ Ảnh thử: tên máy, màn, vai, độ phân giải.
    public static func testPattern(
        nodeName: String, display: NodeDisplay, index: Int, count: Int, content: NodeScreenContent,
        masterName: String?, seconds: Int?
    ) -> NodeTestPatternText {
        let role: String
        switch content {
        case .output(let target): role = NodeHostText.roleName(target)
        default: role = UIText.t("Chưa gán vai")
        }
        var footer = UIText.s("Từ máy chủ %@", masterName ?? UIText.t("đã ghép"))
        if let seconds {
            footer += UIText.s(" · tự tắt sau %@ giây", "\(max(seconds, 0))")
        }
        return NodeTestPatternText(
            kind: UIText.t("Ảnh thử"),
            title: nodeName,
            screenLine: UIText.s("Màn %@ / %@ · %@", "\(index + 1)", "\(max(count, index + 1))", "\(display.name)"),
            roleLine: role + " · " + size(display.pixelSize),
            footer: footer)
    }
}

/// Ảnh thử đang bật trên máy con (TM.7), thuần: tin `testPattern` mới thay cả trạng thái; quá thời hạn thì tắt.
public struct NodeTestPatternState: Sendable, Equatable {
    public private(set) var displays: Set<String> = []
    /// Mốc đồng hồ đơn điệu lúc tự tắt; `nil` khi không màn nào bật.
    public private(set) var until: TimeInterval?

    public init() {}

    public mutating func apply(_ pattern: NodeTestPattern, now: TimeInterval) {
        displays = Set(pattern.displays)
        until = displays.isEmpty || pattern.seconds <= 0 ? nil : now + pattern.seconds
        if until == nil {
            displays = []
        }
    }

    /// Màn đang hiện Ảnh thử lúc `now` (hết hạn thì tắt hết).
    public mutating func active(now: TimeInterval) -> Set<String> {
        if let until, now >= until {
            displays = []
            self.until = nil
        }
        return displays
    }

    /// Số giây còn lại (làm tròn lên); `nil` khi tắt.
    public func secondsLeft(now: TimeInterval) -> Int? {
        guard let until, !displays.isEmpty else {
            return nil
        }
        return max(Int((until - now).rounded(.up)), 0)
    }

    /// Tắt hết (mất máy chủ, rời máy chủ).
    public mutating func clear() {
        displays = []
        until = nil
    }
}

/// Địa chỉ máy chủ nhập tay ở cửa sổ máy con (mẫu `node-pairing-manual`): dùng khi mạng chặn Bonjour. Thuần: kiểm dạng,
/// dựng yêu cầu thử, đọc kết quả thử. Tầng ứng dụng gửi yêu cầu thử ngoài luồng chính, có thời hạn.
public enum NodeManualAddress {
    public enum Check: Sendable, Hashable {
        /// Ô trống: bỏ địa chỉ nhập tay, chỉ tự tìm.
        case empty
        /// Sai dạng `địa chỉ:cổng` hay cổng ngoài 1...65535.
        case invalid
        case valid(NodeMasterEndpoint)
    }

    /// Kết quả của một lần bấm Nối.
    public enum Problem: Sendable, Hashable {
        case invalid
        case unreachable
    }

    public static func check(_ text: String) -> Check {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .empty
        }
        guard let endpoint = NodeMasterEndpoint.parse(manual: trimmed) else {
            return .invalid
        }
        return .valid(endpoint)
    }

    /// Yêu cầu thử: hỏi một yêu cầu ghép không có (`GET /node/pair/<mã ngẫu nhiên>`). Máy chủ đã bật "Cho máy con nối
    /// vào" trả `410`; máy khác (hay máy chủ chưa bật) trả mã khác hoặc không trả. Không tạo yêu cầu ghép, không tốn
    /// lượt giới hạn của `POST /node/pair`.
    public static func probe(_ endpoint: NodeMasterEndpoint, id: NodeRequestID, nonce: UUID) -> NodeRequest {
        NodeRequest(id: id, endpoint: endpoint, method: "GET", path: "/node/pair/\(nonce.uuidString)")
    }

    /// Máy ở địa chỉ đó là máy chủ đang cho máy con nối vào. `nil` là lỗi mạng hay hết giờ.
    public static func isMaster(status: Int?) -> Bool {
        status == 410
    }

    // MARK: - Chữ (mẫu `node-pairing-manual`)

    public static let title = UIText.t("Nối với máy chủ")
    public static let toggle = UIText.t("Nhập địa chỉ máy chủ…")
    public static let hint =
        UIText.t("Dùng khi mạng chặn tự tìm. Địa chỉ ở máy chủ: Cài đặt › Máy con, dòng “Máy này là Máy chủ”.")
    public static let fieldLabel = UIText.t("Địa chỉ máy chủ, dạng địa chỉ:cổng")
    /// Dải địa chỉ dành cho tài liệu (RFC 5737), không phải máy thật.
    public static let placeholder = "192.0.2.10:8717"
    public static let connect = UIText.t("Nối")
    public static let checking = UIText.t("Đang thử…")
    public static let saved = UIText.t("Hệ thống sẽ nối máy chủ ở địa chỉ này cả khi không tự tìm thấy.")

    /// Lời báo lỗi: phần đầu, phần gợi cách gỡ.
    public static func message(_ problem: Problem) -> (lead: String, help: String) {
        switch problem {
        case .invalid:
            (
                UIText.t("Địa chỉ chưa đúng dạng."),
                UIText.s("Gõ địa chỉ:cổng như %@; cổng từ 1 đến 65535.", "\(placeholder)")
            )
        case .unreachable:
            (
                UIText.t("Không nối được máy chủ ở địa chỉ này."),
                UIText.t("Xem máy chủ đã bật “Cho máy con nối vào” và hai máy cùng mạng.")
            )
        }
    }
}

// MARK: - Camera máy con (TM.12)

extension NodeModeText {
    /// Khối "Camera của máy này" ở cửa sổ máy con (mẫu `node-window-camera-off`, `-on`, `-denied`, Phuoc duyệt
    /// 2026-12-18).
    public static let cameraTitle = UIText.t("Camera của máy này")
    public static let cameraShareField = UIText.t("Cho máy chủ dùng camera của máy này")
    public static let cameraShareHint =
        UIText.t(
            "Bật thì máy chủ mới thấy và dùng được camera của máy này. Camera chỉ mở khi máy chủ đang cần; tiếng không gửi đi."
        )
    public static let cameraDeniedLine = UIText.t("macOS chưa cho Hệ thống dùng camera.")
    public static let cameraDeniedDetail =
        UIText.t("Máy chủ chưa thấy camera nào của máy này. Cho phép ở Quyền riêng tư › Camera.")
    public static let cameraDeniedButton = UIText.t("Mở Cài đặt hệ thống")
    public static let cameraNone = UIText.t("Chưa thấy camera nào. Cắm camera hay card thu hình vào máy này.")

    /// Một camera đang mở để gửi về máy chủ: tên, cỡ nén, số khung mỗi giây.
    public struct SendingCamera: Sendable, Hashable {
        public var name: String
        public var height: Int
        public var fps: Int

        public init(name: String, height: Int, fps: Int) {
            self.name = name
            self.height = height
            self.fps = fps
        }
    }

    /// Dải "Đang gửi camera: tên" (phần in đậm) và "720p 30 · máy chủ đang dùng" (phần sau), có chấm đỏ đi kèm; `nil`
    /// khi không gửi camera nào.
    public static func uplinkLine(_ cameras: [SendingCamera]) -> (lead: String, detail: String)? {
        guard !cameras.isEmpty else {
            return nil
        }
        let names = cameras.map(\.name).joined(separator: ", ")
        var formats: [String] = []
        for camera in cameras {
            let format = "\(camera.height)p \(camera.fps)"
            if !formats.contains(format) {
                formats.append(format)
            }
        }
        return (
            UIText.t("Đang gửi camera: ") + names, formats.joined(separator: ", ") + UIText.t(" · máy chủ đang dùng")
        )
    }

    /// Chữ bên phải từng camera trong danh sách: "Đang gửi" hay "Tắt · máy chủ chưa cần".
    public static func cameraState(sending: Bool) -> String {
        sending ? UIText.t("Đang gửi") : UIText.t("Tắt · máy chủ chưa cần")
    }

    /// Dòng phụ dưới tên camera theo loại thiết bị.
    public enum CameraKind: Sendable, Hashable {
        case builtIn
        case continuity
        case external
    }

    public static func cameraKindText(_ kind: CameraKind) -> String {
        switch kind {
        case .builtIn: UIText.t("Sẵn trong máy")
        case .continuity: UIText.t("iPhone qua Camera Liền mạch")
        case .external: UIText.t("Cắm ngoài · USB hay card thu")
        }
    }
}
