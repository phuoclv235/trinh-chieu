import Foundation

/// Câu chữ của cửa sổ máy dự phòng, bảng lớn và dải "Đã nhận điều khiển" (TM.11 PR 4, mẫu `standby-window`,
/// `standby-alert-*`, `standby-took`).
extension StandbyText {
    // MARK: - Cửa sổ máy dự phòng

    public static let windowTitle = "Hệ thống · Máy dự phòng"
    public static let beatsTitle = "Nhịp tim máy chính"
    public static let beatsScale = "mỗi vạch một giây"
    public static let copiesTitle = "Bản sao trên máy này"
    public static let takeoverButton = "Nhận điều khiển…"
    /// Bàn trộn của Hội Thánh, nối USB với một máy (mục 7).
    public static let mixerName = "Wing"

    /// "nhịp cuối 09:31:08".
    public static func lastBeat(_ at: Date?, timeZone: TimeZone) -> String {
        at.map { "nhịp cuối \(preciseTime($0, timeZone: timeZone))" } ?? "chưa có nhịp nào"
    }

    /// Dòng cạnh vạch nhịp ở bảng lớn: máy chính đứng thì nói đứng từ lúc nào.
    public static func alertBeat(
        _ condition: MasterCondition, seconds: TimeInterval, lastBeat at: Date?, now: Date, timeZone: TimeZone
    ) -> String {
        guard condition == .stalled else {
            return lastBeat(at, timeZone: timeZone)
        }
        let whole = seconds.isFinite ? min(max(seconds, 0), 1e9).rounded(.down) : 0
        return "đứng từ \(preciseTime(now.addingTimeInterval(-whole), timeZone: timeZone))"
    }

    /// Bốn ô dưới tên máy: Thư viện, Trạng thái, Cài đặt, Phiên bản (khoá API và Zoom có dòng riêng bên dưới).
    public static func windowCells(_ facts: StandbyReplicaFacts, timeZone: TimeZone) -> [Cell] {
        var own = facts
        own.hasAPIKeys = nil
        own.hasZoomBridge = nil
        return cells(own, timeZone: timeZone)
    }

    public static let folderTitle = "Thư mục thư viện"
    public static let chooseFolder = "Chọn thư mục…"
    public static let chooseOtherFolder = "Chọn thư mục khác…"
    public static let replaceFolderButton = "Thay nội dung thư mục này"

    /// "~/… · 21,4 GB · còn trống 186 GB"; phần chưa đo thì bỏ.
    public static func folderDetail(path: String, home: String, bytes: Int?, free: Int?) -> String {
        let prefix = home.hasSuffix("/") ? home : home + "/"
        let shown = path.hasPrefix(prefix) ? "~/" + path.dropFirst(prefix.count) : path
        return [
            shown, bytes.map { NodeHostText.bytes(max($0, 0)) },
            free.map { "còn trống " + NodeHostText.bytes(max($0, 0)) },
        ].compactMap { $0 }.joined(separator: " · ")
    }

    public static let keysTitle = "Khoá API và tài khoản Zoom"
    public static let keysDetail = "Không chép qua mạng. Nhập một lần ở máy này"
    public static let importKeys = "Nhập từ tệp .tccfg…"

    public static func keysState(_ ready: Bool?) -> String {
        switch ready {
        case nil: "Đang kiểm"
        case true?: "Đã nhập"
        case false?: "Chưa nhập"
        }
    }

    public static let bridgeTitle = "Cầu nối Zoom"

    public static func bridgeDetail(installed: Bool, signedIn: Bool) -> String {
        switch (installed, signedIn) {
        case (true, true): "Đã cài, đã đăng nhập. Nhận điều khiển xong thì bấm vào phòng"
        case (true, false): "Đã cài, chưa đăng nhập. Đăng nhập ở Cài đặt › Zoom của chế độ đầy đủ"
        case (false, _): "Chưa cài ở máy này. Cài ở Cài đặt › Zoom của chế độ đầy đủ"
        }
    }

    public static func bridgeState(installed: Bool, signedIn: Bool) -> String {
        installed && signedIn ? "Sẵn sàng" : "Chưa sẵn sàng"
    }

    /// Dòng báo khi chép thư viện chưa đi tiếp được; `nil` với việc tự hết (mạng, máy chính bận).
    public static func syncProblem(_ problem: StandbySyncProblem?) -> String? {
        switch problem {
        case .disk:
            "Không ghi được vào thư mục bản sao. Bạn kiểm ổ còn chỗ, còn cắm, hoặc chọn thư mục khác."
        case .skipped:
            "Có tệp chưa chép được: máy chính không còn tệp đó, hoặc trong thư mục bản sao có thứ chắn chỗ."
        case .unauthorized, .refused:
            "Máy chính không cho chép thư viện. Bạn kiểm máy này còn được chọn làm máy dự phòng ở máy chính."
        case .network, .busy, nil:
            nil
        }
    }

    public static let folderUnavailable =
        "Không mở được thư mục bản sao. Máy này vẫn chiếu như một máy con; bạn chọn thư mục khác để làm dự phòng."

    // MARK: - Lấy lại quyền điều khiển (máy chính cũ)

    /// Một đoạn chữ của dòng có phần in đậm.
    public struct Span: Sendable, Hashable {
        public var text: String
        public var isStrong: Bool

        public init(_ text: String, isStrong: Bool = false) {
            self.text = text
            self.isStrong = isStrong
        }
    }

    /// Dòng ở cửa sổ máy dự phòng, `isStrong` là phần in đậm. `isStandby`: máy kia đã chọn máy này làm máy dự phòng.
    /// `facts` của chính máy này cho biết còn phải chép bao nhiêu.
    public static func reclaimLine(
        _ phase: StandbyReclaim.Phase, isStandby: Bool, masterName: String, facts: StandbyReplicaFacts
    ) -> [Span] {
        switch phase {
        case .copying where !isStandby:
            return [Span("Đang chờ máy kia nhận máy này làm máy dự phòng để lấy lại quyền điều khiển…")]
        case .copying:
            let start = "Đang chép bản sao để lấy lại quyền điều khiển"
            let end = ". Chép xong Hệ thống tự gửi yêu cầu."
            guard let missing = facts.missingFiles, missing > 0 else {
                return [Span(start + end)]
            }
            let bytes = facts.library?.bytesLeft ?? 0
            let left = "\(count(missing)) tệp" + (bytes > 0 ? " · \(NodeHostText.bytes(bytes))" : "")
            return [Span(start + ", còn "), Span(left, isStrong: true), Span(end)]
        case .waiting:
            return [
                Span("Đã gửi yêu cầu. Chờ người trực ở "), Span(masterName, isStrong: true),
                Span(" bấm “\(giveControl)”."),
            ]
        case .refused:
            return [
                Span(masterName, isStrong: true),
                Span(" chưa giao quyền và vẫn đang điều khiển. Bạn gửi lại khi bên đó sẵn sàng."),
            ]
        case .unsupported:
            return [
                Span("Máy kia chạy bản Hệ thống chưa nhận được yêu cầu này. Bạn bấm “\(handoverButton)” ở máy đó.")
            ]
        }
    }

    public static let reclaimRetry = "Gửi lại"
    public static let reclaimStop = "Thôi, ở lại làm máy dự phòng"

    // MARK: - Bảng lớn

    /// Ba ô dưới vạch nhịp.
    public static func alertFacts(_ condition: MasterCondition, missing: [Missing], deviceSteps: Int) -> [Line] {
        let commands = deviceSteps > 0 ? ". Gửi \(count(deviceSteps)) lệnh thiết bị" : ""
        let titles = missing.compactMap { Self.missing($0)?.title }
        return [
            Line(
                title: "Hội chúng đang thấy",
                detail: condition == .stalled
                    ? "Hình cuối của máy chính, đứng yên" : "Hình cuối. Video và nhạc nền đang phát vẫn chạy"),
            Line(
                title: "Khi bạn nhận điều khiển",
                detail: "Màn giữ hình vài giây, không đen. Đúng trang, lớp, Cảnh đầu ra" + commands),
            Line(title: "Chưa có ngay", detail: titles.isEmpty ? "Không thiếu gì" : titles.joined(separator: ", ")),
        ]
    }

    /// Dòng thay cho nút trong lúc đang nhận quyền.
    public static let takingOver = "Đang nhận điều khiển. Màn giữ hình, Hệ thống mở lại trong vài giây…"

    /// Báo khi bước nhận quyền bắt buộc không làm được; bảng hỏi hiện lại.
    public static func takeoverFailed(_ step: TakeoverStep) -> String {
        step == .saveTerm
            ? "Chưa nhận được điều khiển: không ghi được xuống đĩa. Bạn kiểm ổ còn chỗ rồi bấm lại."
            : "Chưa nhận được điều khiển: Hệ thống không mở lại được. Bạn bấm lại, hoặc thoát rồi mở Hệ thống bằng tay."
    }

    // MARK: - Dải sau khi nhận quyền

    public static let missingTitle = "Chưa có"
    public static let joinZoom = "Vào phòng Zoom"
    public static let startInterpretation = "Bật phiên dịch"
    public static let collapse = "Thu gọn"
    public static let nothingMissing = "Đã đủ mọi thứ"
}
