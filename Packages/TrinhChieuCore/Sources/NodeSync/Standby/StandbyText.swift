import CoreModel
import Foundation

/// Dữ kiện về máy dự phòng nhìn từ máy chính (hay từ chính nó), đầu vào của mọi dòng tình trạng. Phần chưa biết để `nil`:
/// không đoán, không báo động.
public struct StandbyReplicaFacts: Sendable, Equatable {
    public var name: String
    public var isConnected: Bool
    /// Tiến độ thư viện theo ``StandbyAck``; `nil` khi chưa báo lần nào.
    public var library: StandbyAck.Library?
    /// Trạng thái buổi nhóm ở máy dự phòng chậm hơn máy chính bao lâu (giây); `nil` khi chưa có ảnh chụp nào.
    public var stateLag: TimeInterval?
    /// Máy dự phòng không đọc được ảnh chụp mới nhất.
    public var isStateUnreadable: Bool
    /// Lúc nhận bản đang giữ, để nói "Đang giữ bản lúc 09:12:40".
    public var stateHeldAt: Date?
    public var hasSettings: Bool
    public var hasAPIKeys: Bool?
    public var hasZoomBridge: Bool?
    /// Bản Hệ thống của máy dự phòng và của máy chính; rỗng là chưa biết.
    public var version: String
    public var masterVersion: String
    public var lastRehearsal: Date?

    public init(
        name: String, isConnected: Bool, library: StandbyAck.Library? = nil, stateLag: TimeInterval? = nil,
        isStateUnreadable: Bool = false, stateHeldAt: Date? = nil, hasSettings: Bool = false, hasAPIKeys: Bool? = nil,
        hasZoomBridge: Bool? = nil, version: String = "", masterVersion: String = "", lastRehearsal: Date? = nil
    ) {
        self.name = name
        self.isConnected = isConnected
        self.library = library
        self.stateLag = stateLag
        self.isStateUnreadable = isStateUnreadable
        self.stateHeldAt = stateHeldAt
        self.hasSettings = hasSettings
        self.hasAPIKeys = hasAPIKeys
        self.hasZoomBridge = hasZoomBridge
        self.version = version
        self.masterVersion = masterVersion
        self.lastRehearsal = lastRehearsal
    }

    public var missingFiles: Int? {
        library.map { max($0.need - $0.have, 0) }
    }

    public var isVersionMismatched: Bool {
        !version.isEmpty && !masterVersion.isEmpty && version != masterVersion
    }

    /// Dữ kiện cho Kiểm tra trước buổi nhóm.
    public var preflight: PreflightStandbyFacts {
        PreflightStandbyFacts(
            name: name, isConnected: isConnected, isIncompatible: isVersionMismatched || isStateUnreadable,
            missingFiles: library.flatMap { $0.need > 0 ? missingFiles : nil }, hasAPIKeys: hasAPIKeys,
            hasZoomBridge: hasZoomBridge, lastRehearsal: lastRehearsal)
    }
}

/// Vai dự phòng có gánh được ngay không.
public enum StandbyReadiness: Sendable, Hashable {
    public enum Reason: Sendable, Hashable {
        case disconnected
        case version
        case stateUnreadable
        /// Chưa nhận trạng thái buổi nhóm lần nào.
        case noState
        /// Chưa báo thư viện: vừa nối, hay chưa chọn thư mục.
        case libraryUnknown
    }

    case ready
    case copying(files: Int, bytes: Int)
    case notReady(Reason)

    public init(_ facts: StandbyReplicaFacts) {
        if !facts.isConnected {
            self = .notReady(.disconnected)
        } else if facts.isVersionMismatched {
            self = .notReady(.version)
        } else if facts.isStateUnreadable {
            self = .notReady(.stateUnreadable)
        } else if let library = facts.library, library.need > 0 {
            let missing = facts.missingFiles ?? 0
            if missing > 0 {
                self = .copying(files: missing, bytes: library.bytesLeft)
            } else {
                self = facts.stateLag == nil ? .notReady(.noState) : .ready
            }
        } else {
            self = .notReady(.libraryUnknown)
        }
    }
}

/// Câu chữ của Máy dự phòng (TM.11 mục 9, 10, mẫu TM.11m ở `design/nodes.html`). Thuần: giao diện chỉ vẽ.
public enum StandbyText {
    public enum Level: String, Sendable, Hashable {
        case ok
        case warning
        case bad
    }

    /// Một ô tình trạng: nhãn, giá trị, dòng phụ.
    public struct Cell: Sendable, Hashable {
        public var label: String
        public var level: Level
        public var value: String
        public var note: String
    }

    /// Một dòng có tiêu đề và mô tả.
    public struct Line: Sendable, Hashable {
        public var title: String
        public var detail: String
    }

    // MARK: - Số và giờ

    /// Số đếm có dấu cách không ngắt giữa hàng nghìn: `1 284`.
    static func count(_ value: Int) -> String {
        let digits = Array(String(max(value, 0)))
        var text = ""
        for (index, digit) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 {
                text += "\u{00A0}"
            }
            text.append(digit)
        }
        return text
    }

    private static func parts(_ date: Date, _ timeZone: TimeZone) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.dateComponents([.day, .month, .hour, .minute, .second], from: date)
    }

    private static func pad(_ value: Int?) -> String {
        let number = value ?? 0
        return number < 10 ? "0\(number)" : "\(number)"
    }

    /// `09:31`.
    public static func time(_ date: Date, timeZone: TimeZone) -> String {
        let value = parts(date, timeZone)
        return pad(value.hour) + ":" + pad(value.minute)
    }

    /// `09:31:08`.
    public static func preciseTime(_ date: Date, timeZone: TimeZone) -> String {
        time(date, timeZone: timeZone) + ":" + pad(parts(date, timeZone).second)
    }

    /// `14/12`.
    public static func day(_ date: Date, timeZone: TimeZone) -> String {
        let value = parts(date, timeZone)
        return pad(value.day) + "/" + pad(value.month)
    }

    private static func seconds(_ value: TimeInterval) -> Int {
        value.isFinite ? min(max(Int(min(value, 1e9)), 0), 1_000_000_000) : 0
    }

    // MARK: - Thẻ máy con

    public static let toggleTitle = "Dùng làm máy dự phòng"
    public static let toggleDetail =
        "Máy này giữ sẵn thư viện, trạng thái buổi nhóm và cài đặt để điều khiển thay khi máy chính hỏng. Mỗi lúc chỉ "
        + "một máy."
    public static let autoTakeoverTitle = "Tự nhận sau"
    public static let autoTakeoverDetail =
        "Tắt: máy dự phòng hỏi rồi mới nhận. Chỉ bật khi hai máy nối dây chung một bộ chia mạng"
    public static let deviceCommandTitle = "Lệnh thiết bị khi nhận quyền"
    public static let deviceCommandDetail =
        "Hệ thống gửi ngay khi máy dự phòng nhận điều khiển, ví dụ bấm bộ chuyển HDMI sang cổng của máy dự phòng"

    /// Các ô của khối dự phòng, theo thứ tự hiện. Khoá API và Zoom chỉ có ô khi đã biết.
    public static func cells(_ facts: StandbyReplicaFacts, timeZone: TimeZone) -> [Cell] {
        var cells = [libraryCell(facts), stateCell(facts, timeZone: timeZone)]
        cells.append(
            facts.hasSettings
                ? Cell(label: "Cài đặt", level: .ok, value: "Đã nhận", note: "Áp khi nhận điều khiển")
                : Cell(label: "Cài đặt", level: .warning, value: "Chưa nhận", note: "Đang chờ máy chính gửi"))
        if let keys = facts.hasAPIKeys {
            cells.append(
                keys
                    ? Cell(
                        label: "Khoá API", level: .ok, value: "Đã nhập ở máy dự phòng",
                        note: "Phiên dịch bật lại bằng tay")
                    : Cell(
                        label: "Khoá API", level: .warning, value: "Chưa nhập",
                        note: "Nhập ở máy dự phòng bằng tệp .tccfg"))
        }
        if let bridge = facts.hasZoomBridge {
            cells.append(
                bridge
                    ? Cell(
                        label: "Zoom", level: .ok, value: "Cầu nối đã cài, đã đăng nhập",
                        note: "Nhận xong thì bấm vào phòng")
                    : Cell(
                        label: "Zoom", level: .warning, value: "Cầu nối chưa sẵn sàng",
                        note: "Cài và đăng nhập Zoom ở máy dự phòng"))
        }
        cells.append(versionCell(facts))
        return cells
    }

    static func libraryCell(_ facts: StandbyReplicaFacts) -> Cell {
        guard let library = facts.library, library.need > 0, let missing = facts.missingFiles else {
            return Cell(
                label: "Thư viện", level: .warning, value: "Chưa có báo cáo", note: "Đang chờ máy dự phòng so tệp")
        }
        if missing == 0 {
            return Cell(
                label: "Thư viện", level: .ok, value: "Đủ · \(count(library.need)) tệp", note: "Khớp máy chính")
        }
        return Cell(
            label: "Thư viện", level: .warning, value: filesLeft(missing, library.bytesLeft),
            note: "Đang chép từ máy chính")
    }

    static func stateCell(_ facts: StandbyReplicaFacts, timeZone: TimeZone) -> Cell {
        if facts.isStateUnreadable {
            let note =
                facts.stateHeldAt.map { "Đang giữ bản lúc \(preciseTime($0, timeZone: timeZone))" }
                ?? "Hai máy khác phiên bản"
            return Cell(label: "Trạng thái", level: .bad, value: "Không đọc được", note: note)
        }
        guard let lag = facts.stateLag else {
            return Cell(
                label: "Trạng thái", level: .warning, value: "Chưa nhận", note: "Có khi máy chính đổi trang lần tới")
        }
        return Cell(
            label: "Trạng thái", level: .ok, value: "Trễ \(NodeHostText.decimal(max(lag, 0))) giây",
            note: "Trang, lớp, Cảnh đầu ra, đồng hồ")
    }

    static func versionCell(_ facts: StandbyReplicaFacts) -> Cell {
        let version = facts.version.isEmpty ? "Chưa rõ" : facts.version
        if facts.isVersionMismatched {
            return Cell(
                label: "Phiên bản", level: .bad, value: version, note: "Máy chính đang chạy \(facts.masterVersion)")
        }
        return facts.version.isEmpty
            ? Cell(label: "Phiên bản", level: .warning, value: version, note: "Chưa có báo cáo")
            : Cell(label: "Phiên bản", level: .ok, value: version, note: "Khớp máy chính")
    }

    /// "Còn 12 tệp · 1,2 GB".
    static func filesLeft(_ files: Int, _ bytes: Int) -> String {
        "Còn \(count(files)) tệp" + (bytes > 0 ? " · \(NodeHostText.bytes(bytes))" : "")
    }

    /// Các lựa chọn "Tự nhận sau": Tắt rồi ``StandbyNotice/autoTakeoverChoices``.
    public static func autoTakeoverOption(_ seconds: Int?) -> String {
        seconds.map { "\($0) giây" } ?? "Tắt"
    }

    /// Tóm tắt "Lệnh thiết bị khi nhận quyền": "2 lệnh · Bộ chuyển HDMI, WING". Tên lặp chỉ hiện một lần.
    public static func deviceCommandSummary(count number: Int, devices: [String]) -> String {
        guard number > 0 else {
            return "Chưa có lệnh nào"
        }
        var seen: Set<String> = []
        let names = devices.filter { !$0.isEmpty && seen.insert($0).inserted }
        return "\(count(number)) lệnh" + (names.isEmpty ? "" : " · " + names.joined(separator: ", "))
    }

    public static let editCommands = "Sửa lệnh…"
    public static let badge = "Máy dự phòng"
    public static let gridLabel = "Tình trạng bản sao ở máy dự phòng"

    /// Câu đọc cho VoiceOver của vạch nhịp tim: `missed` nhịp gần nhất máy dự phòng không nhận.
    public static func beatsLabel(missed: Int) -> String {
        missed > 0 ? "\(count(missed)) nhịp gần nhất không tới" : "Nhịp tim máy chính đều"
    }

    /// Dải trong thẻ khi chưa gánh được; `nil` khi sẵn sàng hay đang chép. `lead` in đậm.
    public static func cardAlert(_ facts: StandbyReplicaFacts) -> (lead: String, text: String)? {
        guard case .notReady(let why) = StandbyReadiness(facts) else {
            return nil
        }
        let versions = why == .version ? "Máy dự phòng \(facts.version), máy chính \(facts.masterVersion). " : ""
        return (
            "Chưa sẵn sàng: \(reason(why)).",
            versions
                + (why == .disconnected
                    ? "Nếu máy chính hỏng lúc này, chưa có máy điều khiển thay."
                    : "Nếu máy chính hỏng lúc này, máy dự phòng chỉ giữ được hình cuối, chưa điều khiển thay được.")
        )
    }

    public static let updateHelpButton = "Cách cập nhật"
    public static let updateHelp = Line(
        title: "Cập nhật máy dự phòng",
        detail: "Ở máy dự phòng, mở menu Hệ thống › Kiểm tra cập nhật… và cài cùng bản với máy này. Máy đó đang chiếu "
            + "thì Hệ thống chờ hết buổi nhóm rồi mới cài.")

    /// Dòng cạnh nút "Chuyển sang máy dự phòng…" ở chân khối.
    public static func handoverFootnote(_ facts: StandbyReplicaFacts, timeZone: TimeZone) -> String {
        if let blocked = handoverBlocked(StandbyReadiness(facts)) {
            return blocked + "."
        }
        let last =
            facts.lastRehearsal.map { "Diễn tập chuyển máy lần cuối: \(day($0, timeZone: timeZone))." }
            ?? "Chưa diễn tập chuyển máy lần nào."
        return last + " Máy này sẽ mở lại làm máy dự phòng của máy kia."
    }

    // MARK: - Thanh công cụ

    /// Phần thêm vào "3 / 3 đang nối" ở đầu bảng nhỏ.
    public static func popoverMeta(_ readiness: StandbyReadiness) -> String {
        switch readiness {
        case .ready: "máy dự phòng sẵn sàng"
        case .copying: "máy dự phòng đang chép"
        case .notReady: "máy dự phòng chưa sẵn sàng"
        }
    }

    /// Chữ bên phải dòng máy dự phòng ở bảng nhỏ: "Sẵn sàng · trễ 0,3 giây", "Còn 12 tệp · 1,2 GB", "Khác phiên bản".
    public static func popoverStatus(_ facts: StandbyReplicaFacts) -> String {
        switch StandbyReadiness(facts) {
        case .ready:
            return "Sẵn sàng" + (facts.stateLag.map { " · trễ \(NodeHostText.decimal(max($0, 0))) giây" } ?? "")
        case .copying(let files, let bytes):
            return filesLeft(files, bytes)
        case .notReady(let why):
            let text = reason(why)
            return text.prefix(1).uppercased() + text.dropFirst()
        }
    }

    public static func level(_ readiness: StandbyReadiness) -> Level {
        switch readiness {
        case .ready: .ok
        case .copying: .warning
        case .notReady: .bad
        }
    }

    /// Lý do ngắn, viết thường để ghép sau dấu hai chấm.
    public static func reason(_ reason: StandbyReadiness.Reason) -> String {
        switch reason {
        case .disconnected: "chưa nối"
        case .version: "khác phiên bản"
        case .stateUnreadable: "không đọc được trạng thái buổi nhóm"
        case .noState: "chưa nhận trạng thái buổi nhóm"
        case .libraryUnknown: "chưa báo tình trạng thư viện"
        }
    }

    /// Dòng tình trạng ở thẻ và cửa sổ máy dự phòng.
    public static func statusLine(_ readiness: StandbyReadiness) -> String {
        switch readiness {
        case .ready: "Sẵn sàng nhận điều khiển"
        case .copying: "Đang chép thư viện"
        case .notReady: "Chưa sẵn sàng"
        }
    }

    /// Dấu cạnh chấm máy con: chữ ngắn; `nil` là chưa đánh dấu máy nào.
    public static func toolbarTitle(_ readiness: StandbyReadiness?) -> String {
        switch readiness {
        case nil: "Chưa có dự phòng"
        case .ready: "Dự phòng"
        case .copying: "Dự phòng đang chép"
        case .notReady: "Dự phòng chưa sẵn sàng"
        }
    }

    /// Chú giải của dấu.
    public static func toolbarTip(_ readiness: StandbyReadiness?) -> String {
        switch readiness {
        case nil: "Chưa có máy dự phòng"
        case .ready: "Máy dự phòng sẵn sàng nhận điều khiển"
        case .copying(let files, _): "Máy dự phòng đang chép thư viện, còn \(count(files)) tệp"
        case .notReady(let why): "Máy dự phòng chưa sẵn sàng: \(reason(why))"
        }
    }

    /// Dải báo ở máy chính khi máy dự phòng chưa gánh được; `nil` khi sẵn sàng hay đang chép (không phải sự cố).
    public static func notReadyBanner(_ facts: StandbyReplicaFacts) -> String? {
        guard case .notReady(let why) = StandbyReadiness(facts) else {
            return nil
        }
        let versions = why == .version ? " (máy đó \(facts.version), máy này \(facts.masterVersion))" : ""
        return
            "Máy dự phòng \(facts.name) chưa sẵn sàng: \(reason(why))\(versions). Nếu máy này hỏng lúc này, chưa có máy "
            + "điều khiển thay."
    }

    // MARK: - Bảng lớn

    public struct Alert: Sendable, Hashable {
        public var title: String
        public var lead: String
        public var seconds: Int
        /// Chữ dưới số giây.
        public var caption: String
        public var primary: String
        public var secondary: String
        /// Dòng cạnh nút: đếm ngược, hay lời nhắc máy không tự làm gì.
        public var hint: String

        /// Câu đọc cho VoiceOver và nhật ký: "Mất liên lạc với máy chính 6 giây".
        public var spoken: String { "\(title) \(seconds) giây" }
    }

    /// Bảng lớn ở cửa sổ máy dự phòng; `nil` khi máy chính bình thường hay mới nghi ngờ. `autoSecondsLeft` theo
    /// ``TakeoverPolicy/autoSecondsLeft``.
    public static func alert(
        _ condition: MasterCondition, seconds elapsed: TimeInterval, masterName: String, now: Date, timeZone: TimeZone,
        autoSecondsLeft: TimeInterval? = nil
    ) -> Alert? {
        guard condition.isTrouble else {
            return nil
        }
        let whole = seconds(elapsed)
        let since = preciseTime(now.addingTimeInterval(-Double(whole)), timeZone: timeZone)
        let stalled = condition == .stalled
        let auto = autoSecondsLeft.map { Int(min(max($0, 0), 3_600).rounded(.up)) }
        return Alert(
            title: stalled ? "Máy chính đang đứng" : "Mất liên lạc với máy chính",
            lead: stalled
                ? "\(masterName) vẫn nối mạng nhưng đứng từ \(since). Màn của máy chính đang giữ hình cuối."
                : "\(masterName) không trả lời từ \(since). Có thể máy đã tắt, treo, hoặc dây mạng giữa hai máy bị rút.",
            seconds: whole,
            caption: stalled ? "máy chính không phản hồi" : "không có nhịp tim nào tới",
            primary: auto == nil ? "Nhận điều khiển" : "Nhận điều khiển ngay",
            secondary: auto == nil ? "Chưa cần" : "Dừng tự nhận",
            hint: auto.map { "Hệ thống tự nhận điều khiển sau \($0) giây" }
                ?? "Bạn chưa bấm thì máy này không tự làm gì. Bảng tự đóng khi máy chính chạy lại bình thường.")
    }

    /// Dòng ở cửa sổ máy dự phòng theo tình trạng máy chính.
    public static func masterLine(_ condition: MasterCondition) -> String {
        switch condition {
        case .normal: "Đang theo máy chính"
        case .suspect: "Máy chính chậm phản hồi"
        case .lost: "Mất liên lạc với máy chính"
        case .stalled: "Máy chính đang đứng"
        }
    }

    public static let holdHint = "Máy chính đang chạy: giữ 1 giây"
    public static let confirmTakeover = Line(
        title: "Nhận điều khiển khi máy chính còn chạy?",
        detail: "Máy này sẽ điều khiển buổi nhóm và các máy con theo máy này. Máy chính vẫn giữ hình trên màn của nó.")

    /// Hỏi trước khi dùng một thư mục đã có thư viện làm bản sao.
    public static func replaceFolder(_ folder: String, files: Int, masterName: String) -> Line {
        Line(
            title: "Dùng thư mục “\(folder)” làm bản sao?",
            detail:
                "Thư mục này đang có \(count(files)) tệp. Hệ thống sẽ thay nội dung cho khớp máy chính \(masterName). "
                + "Tệp bị thay chuyển vào thùng rác của thư viện và giữ 30 ngày.")
    }

    // MARK: - Sau khi nhận quyền

    /// Thứ máy vừa nhận quyền chưa có (mục 8).
    public enum Missing: Sendable, Hashable {
        /// Tiếng qua thiết bị này (ví dụ "Wing").
        case audio(device: String)
        case zoom(bridgeInstalled: Bool)
        case interpretation(hasKeys: Bool)
        /// Camera cắm ở máy chính.
        case camera
        case lightCable
        /// Remote web phải ghép lại.
        case remote
        case recording
        /// Thư viện bản sao thiếu tệp lúc nhận quyền.
        case files(Int)
        /// Bước nhận quyền không làm được.
        case step(TakeoverStep)
    }

    public static func tookOver(since: Date, timeZone: TimeZone) -> String {
        "Máy này đang điều khiển từ \(time(since, timeZone: timeZone))"
    }

    /// "Nhận thay Mac mini hội trường · 2 máy con đã theo".
    public static func tookOverDetail(masterName: String, followers: Int) -> String {
        "Nhận thay \(masterName) · "
            + (followers > 0 ? "\(count(followers)) máy con đã theo" : "chưa có máy con nào theo")
    }

    /// `nil` với bước không để lại gì cho người trực làm.
    public static func missing(_ item: Missing) -> Line? {
        switch item {
        case .audio(let device):
            Line(title: "Tiếng \(device)", detail: "Chuyển dây USB của \(device) sang máy này")
        case .zoom(let installed):
            Line(title: "Zoom", detail: installed ? "Chưa vào phòng" : "Chưa cài Cầu nối Zoom ở máy này")
        case .interpretation(let keys):
            Line(title: "Phiên dịch", detail: keys ? "Đang tắt" : "Chưa có khoá API ở máy này")
        case .camera:
            Line(title: "Camera của máy chính", detail: "Chuyển dây camera sang máy này")
        case .lightCable:
            Line(title: "Đèn", detail: "Chuyển dây USB-DMX sang máy này")
        case .remote:
            Line(title: "Remote web", detail: "Mở địa chỉ mới và ghép lại")
        case .recording:
            Line(title: "Ghi hình", detail: "Tệp ở máy chính đã dừng; bấm ghi lại nếu cần")
        case .files(let files):
            Line(title: "\(count(files)) tệp thư viện", detail: "Chưa kịp chép; lớp thiếu tệp sẽ trống")
        case .step(let step):
            missingStep(step)
        }
    }

    private static func missingStep(_ step: TakeoverStep) -> Line? {
        switch step {
        case .saveState, .restoreState:
            Line(title: "Trạng thái buổi nhóm", detail: "Không mở lại được; bạn chọn lại trang đang chiếu")
        case .applySettings:
            Line(title: "Cài đặt của máy chính", detail: "Không áp được; máy này dùng cài đặt của nó")
        case .loadNodes:
            Line(title: "Danh sách máy con", detail: "Không nạp được; bạn ghép lại từng máy con")
        case .advertise:
            Line(title: "Kết nối máy con", detail: "Chưa bật được; máy con đang giữ hình cuối")
        case .deviceCommand:
            Line(title: "Lệnh thiết bị", detail: "Không gửi được; bạn bấm bộ chuyển hình bằng tay")
        case .saveTerm, .switchMode, .relaunch, .report:
            nil
        }
    }

    /// Dòng thu gọn: "Chưa có: Tiếng Wing, Zoom, Phiên dịch"; `nil` khi đủ mọi thứ.
    public static func missingSummary(_ items: [Missing]) -> String? {
        var seen: Set<String> = []
        let titles = items.compactMap { missing($0)?.title }.filter { seen.insert($0).inserted }
        return titles.isEmpty ? nil : "Chưa có: " + titles.joined(separator: ", ")
    }

    // MARK: - Máy chính quay lại

    public struct ReturnPrompt: Sendable, Hashable {
        public var title: String
        public var body: String
        /// Lựa chọn mặc định (⏎).
        public var follow: Line
        public var reclaim: Line
        /// Chỉ có khi không nối được tới máy kia: giành quyền mà không chờ.
        public var seize: Line?
        public var footnote: String
    }

    /// Hộp hỏi khi máy chính cũ thấy máy khác đang cầm quyền (mục 5.4). `isPresenting`: máy này đang chiếu (hai máy cùng
    /// chạy rồi mạng nối lại), không phải vừa mở lại. `isReachable`: máy kia trả lời trong lần dò.
    public static func returnPrompt(
        standbyName: String, since: Date?, isPresenting: Bool = false, isReachable: Bool = true, timeZone: TimeZone
    ) -> ReturnPrompt {
        let from = since.map { " từ \(time($0, timeZone: timeZone))" } ?? ""
        return ReturnPrompt(
            title: "Máy dự phòng đang điều khiển buổi nhóm\(from)",
            body: "\(standbyName) đã nhận điều khiển khi máy này mất liên lạc. "
                + (isPresenting
                    ? "Máy này vẫn giữ hình trên màn của nó cho tới khi bạn chọn."
                    : "Máy này chưa phát cảnh nào ra màn; hình hội chúng đang thấy không đổi cho tới khi bạn chọn."),
            follow: Line(
                title: "Làm máy dự phòng cho máy đó",
                detail:
                    "Buổi nhóm chạy tiếp trên \(standbyName), không gián đoạn. Máy này tự ghép lại, chép ngược thư viện "
                    + "và trạng thái về."),
            reclaim: Line(
                title: "Lấy lại quyền điều khiển",
                detail:
                    "Máy này làm máy dự phòng của \(standbyName) trước, chép đủ thư viện và trạng thái buổi nhóm về, rồi xin "
                    + "người trực ở đó giao quyền. Các màn giữ hình vài giây lúc chuyển."),
            seize: isReachable
                ? nil
                : Line(
                    title: "Giành quyền ngay (không chờ máy kia)",
                    detail:
                        "Hệ thống không nối được tới \(standbyName). Máy này điều khiển ngay bằng thư viện và trạng thái đang "
                        + "có ở đây. Những gì đã đổi ở máy kia từ "
                        + (since.map { time($0, timeZone: timeZone) } ?? "lúc nhận điều khiển")
                        + " sẽ không có ở máy này."),
            footnote: isPresenting
                ? "Bạn chưa chọn thì máy này không đổi gì trên màn."
                : "Bạn chưa chọn thì máy này đứng chờ, không làm máy chủ và không đổi gì trên màn.")
    }

    // MARK: - Chuyển quyền điều khiển

    public static let handoverButton = "Chuyển sang máy dự phòng…"
    public static let handoverTip =
        "Chuyển quyền điều khiển có chủ ý: để diễn tập, hoặc để khởi động lại máy này"
    public static let confirmHandoverButton = "Chuyển quyền điều khiển"
    /// Đang khoá khi đang nhóm: giữ ⌥ mới bấm được.
    public static let handoverLocked = "Đang khoá khi đang nhóm. Giữ ⌥ rồi bấm nếu bạn vẫn muốn chuyển"
    public static let handoverNotSaved =
        "Hệ thống chưa ghi được mã nối cho máy này nên đã huỷ việc chuyển. Máy này vẫn đang điều khiển"
    public static let handoverNotSent =
        "Máy dự phòng vừa rớt kết nối nên chưa chuyển được. Máy này vẫn đang điều khiển"

    /// Thêm vào hộp xác nhận khi đang ghi hình.
    public static let handoverRecording = "Bản ghi hình đang chạy sẽ dừng và được lưu lại."
    /// Bấm chuyển khi chưa đánh dấu máy nào.
    public static let handoverNoStandby = Line(
        title: "Chưa có máy dự phòng",
        detail: "Mở Cài đặt › Máy con và bật “Dùng làm máy dự phòng” ở một máy con trước.")
    /// Hộp báo khi chưa chuyển được.
    public static let handoverRefused = "Chưa chuyển được quyền điều khiển"
    /// Để hộp hỏi ``returnPrompt(standbyName:since:isPresenting:timeZone:)`` lại sau, chỉ khi máy này đang chiếu.
    public static let postpone = "Để sau"

    /// Lệnh ở Bảng lệnh ⌘K.
    public static let handoverKeywords = [
        "standby", "handover", "may du phong", "chuyen quyen dieu khien", "dien tap chuyen may",
    ]

    public static func confirmHandover(standbyName: String) -> Line {
        Line(
            title: "Chuyển quyền điều khiển sang \(standbyName)?",
            detail:
                "Máy này sẽ mở lại làm máy dự phòng của máy đó. Các màn giữ hình vài giây trong lúc chuyển; nên làm khi "
                + "không có video đang phát.")
    }

    /// Lời báo ở máy chính; `nil` khi không có lần chuyển nào.
    public static func handover(_ status: StandbyHandoverStatus, standbyName: String, now: Date) -> String? {
        switch status {
        case .none:
            nil
        case .waiting(let until):
            "Đang chờ \(standbyName) nhận quyền điều khiển, còn \(seconds(until.timeIntervalSince(now).rounded(.up))) giây"
        case .accepted:
            "\(standbyName) đã nhận quyền điều khiển. Máy này đang mở lại làm máy dự phòng"
        case .expired:
            "\(standbyName) không trả lời nên Hệ thống đã huỷ việc chuyển. Máy này vẫn đang điều khiển"
        }
    }

    /// Lời báo ở máy dự phòng khi nhận `handover`.
    public static func handoverIncoming(masterName: String) -> String {
        "\(masterName) đang chuyển quyền điều khiển cho máy này"
    }

    public static func handoverCancelled(masterName: String) -> String {
        "Chưa chuyển được quyền điều khiển. \(masterName) vẫn đang điều khiển"
    }

    /// Vì sao chưa chuyển được (nút bị mờ); `nil` khi bấm được.
    public static func handoverBlocked(_ readiness: StandbyReadiness) -> String? {
        switch readiness {
        case .ready: nil
        case .copying(let files, _): "Máy dự phòng còn thiếu \(count(files)) tệp, bạn chờ chép xong rồi chuyển"
        case .notReady(.version): "Cập nhật máy dự phòng lên cùng bản rồi mới chuyển được"
        case .notReady(let why): "Máy dự phòng chưa sẵn sàng: \(reason(why))"
        }
    }

    // MARK: - Máy dự phòng xin lấy lại quyền

    public static let giveControl = "Giao quyền"

    /// Hộp hỏi ở máy đang điều khiển.
    public static func handoverRequest(from name: String, isRecording: Bool) -> Line {
        Line(
            title: "\(name) muốn lấy lại quyền điều khiển",
            detail:
                "Máy đó đã chép đủ thư viện và trạng thái buổi nhóm. Giao quyền thì máy này mở lại làm máy dự phòng; các màn "
                + "giữ hình vài giây, nên làm khi không có video đang phát."
                + (isRecording ? " " + handoverRecording : ""))
    }

    /// Dấu trước chữ "Giao quyền" khi đang khoá.
    public static let giveControlLockedKey = "⌥"

    /// Dòng cuối của hộp đó: hạn tự đóng, đang khoá thì thêm lời nhắc giữ ⌥.
    public static func handoverRequestFootnote(secondsLeft: TimeInterval, isLocked: Bool) -> String {
        (isLocked
            ? "Đang khoá khi đang nhóm: giữ ⌥ rồi bấm “\(giveControl)”."
            : "Bạn chưa chọn thì máy này vẫn điều khiển.")
            + " Yêu cầu tự hết sau \(seconds(secondsLeft.rounded(.up))) giây."
    }

    // MARK: - Kiểm tra trước buổi nhóm

    public static func preflight(
        _ issue: PreflightStandbyIssue, facts: StandbyReplicaFacts, timeZone: TimeZone
    ) -> Line {
        switch issue {
        case .offline:
            Line(title: "Máy dự phòng chưa nối", detail: "Không thấy \(facts.name) trong mạng nội bộ")
        case .version:
            Line(
                title: "Máy dự phòng khác phiên bản",
                detail: facts.isVersionMismatched
                    ? "Máy đó \(facts.version), máy này \(facts.masterVersion): chưa nhận điều khiển được"
                    : "\(facts.name) không đọc được trạng thái buổi nhóm: chưa nhận điều khiển được")
        case .missingFiles(let files):
            Line(
                title: "Máy dự phòng thiếu \(count(files)) tệp",
                detail: (facts.library?.bytesLeft ?? 0) > 0
                    ? "\(facts.name) còn chép \(NodeHostText.bytes(facts.library?.bytesLeft ?? 0))"
                    : "\(facts.name) đang chép thư viện")
        case .libraryUnknown:
            Line(
                title: "Máy dự phòng chưa báo tình trạng thư viện",
                detail: "\(facts.name) vừa nối hoặc chưa chọn thư mục thư viện")
        case .noAPIKey:
            Line(title: "Máy dự phòng chưa có khoá API", detail: "Nhận điều khiển xong chưa bật được phiên dịch")
        case .noZoomBridge:
            Line(title: "Máy dự phòng chưa cài Cầu nối Zoom", detail: "Nhận điều khiển xong chưa vào được phòng Zoom")
        case .rehearsalDue:
            Line(
                title: "Chưa diễn tập chuyển máy trong 30 ngày",
                detail: (facts.lastRehearsal.map { "Lần cuối \(day($0, timeZone: timeZone)). " } ?? "")
                    + "Nên diễn tập trước giờ nhóm")
        }
    }

    /// Các điểm cần xem cho `PreflightMachineFacts.standby`, `subject` là tiêu đề và mô tả ngăn bằng `\u{1F}`.
    public static func preflightFindings(
        _ facts: StandbyReplicaFacts, now: Date, timeZone: TimeZone
    ) -> [PreflightFinding] {
        facts.preflight.issues(now: now).map { issue in
            let line = preflight(issue, facts: facts, timeZone: timeZone)
            return PreflightFinding(
                kind: issue.kind, severity: issue.severity, subject: "\(line.title)\u{1F}\(line.detail)")
        }
    }

    public static let rehearseButton = "Diễn tập…"
    /// Nhãn nhóm chứa ``preflightReady(_:timeZone:)``.
    public static let preflightChecked = "ĐÃ KIỂM · không có gì cần xem"

    /// Dòng "đã kiểm" khi không có điểm nào nặng hơn nhắc nhẹ.
    public static func preflightReady(_ facts: StandbyReplicaFacts, timeZone: TimeZone) -> Line {
        var parts = [facts.name + " · thư viện đủ"]
        if let lag = facts.stateLag {
            parts.append("trễ \(NodeHostText.decimal(max(lag, 0))) giây")
        }
        if !facts.version.isEmpty {
            parts.append("bản \(facts.version)")
        }
        let rehearsal = facts.lastRehearsal.map { " · diễn tập \(day($0, timeZone: timeZone))" } ?? ""
        return Line(title: "Máy dự phòng sẵn sàng", detail: parts.joined(separator: ", ") + rehearsal)
    }
}
