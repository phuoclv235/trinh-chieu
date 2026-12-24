import CoreModel
import Foundation

/// Câu chữ của cửa sổ máy dự phòng, bảng lớn và dải "Đã nhận điều khiển" (TM.11 PR 4, mẫu `standby-window`,
/// `standby-alert-*`, `standby-took`).
extension StandbyText {
    // MARK: - Cửa sổ máy dự phòng

    public static let windowTitle = UIText.t("Hệ thống · Máy dự phòng")
    public static let beatsTitle = UIText.t("Nhịp tim máy chính")
    public static let beatsScale = UIText.t("mỗi vạch một giây")
    public static let copiesTitle = UIText.t("Bản sao trên máy này")
    public static let takeoverButton = UIText.t("Nhận điều khiển…")
    /// Bàn trộn của Hội Thánh, nối USB với một máy (mục 7).
    public static let mixerName = "Wing"

    /// "nhịp cuối 09:31:08".
    public static func lastBeat(_ at: Date?, timeZone: TimeZone) -> String {
        at.map { UIText.s("nhịp cuối %@", "\(preciseTime($0, timeZone: timeZone))") } ?? UIText.t("chưa có nhịp nào")
    }

    /// Dòng cạnh vạch nhịp ở bảng lớn: máy chính đứng thì nói đứng từ lúc nào.
    public static func alertBeat(
        _ condition: MasterCondition, seconds: TimeInterval, lastBeat at: Date?, now: Date, timeZone: TimeZone
    ) -> String {
        guard condition == .stalled else {
            return lastBeat(at, timeZone: timeZone)
        }
        let whole = seconds.isFinite ? min(max(seconds, 0), 1e9).rounded(.down) : 0
        return UIText.s("đứng từ %@", "\(preciseTime(now.addingTimeInterval(-whole), timeZone: timeZone))")
    }

    /// Bốn ô dưới tên máy: Thư viện, Trạng thái, Cài đặt, Phiên bản (khoá API và Zoom có dòng riêng bên dưới).
    public static func windowCells(_ facts: StandbyReplicaFacts, timeZone: TimeZone) -> [Cell] {
        var own = facts
        own.hasAPIKeys = nil
        own.hasZoomBridge = nil
        return cells(own, timeZone: timeZone)
    }

    public static let folderTitle = UIText.t("Thư mục thư viện")
    public static let chooseFolder = UIText.t("Chọn thư mục…")
    public static let chooseOtherFolder = UIText.t("Chọn thư mục khác…")
    public static let replaceFolderButton = UIText.t("Thay nội dung thư mục này")

    /// "~/… · 21,4 GB · còn trống 186 GB"; phần chưa đo thì bỏ.
    public static func folderDetail(path: String, home: String, bytes: Int?, free: Int?) -> String {
        let prefix = home.hasSuffix("/") ? home : home + "/"
        let shown = path.hasPrefix(prefix) ? "~/" + path.dropFirst(prefix.count) : path
        return [
            shown, bytes.map { NodeHostText.bytes(max($0, 0)) },
            free.map { UIText.t("còn trống ") + NodeHostText.bytes(max($0, 0)) },
        ].compactMap { $0 }.joined(separator: " · ")
    }

    public static let keysTitle = UIText.t("Khoá API và tài khoản Zoom")
    public static let keysDetail = UIText.t("Không chép qua mạng. Nhập một lần ở máy này")
    public static let importKeys = UIText.t("Nhập từ tệp .tccfg…")

    public static func keysState(_ ready: Bool?) -> String {
        switch ready {
        case nil: UIText.t("Đang kiểm")
        case true?: UIText.t("Đã nhập")
        case false?: UIText.t("Chưa nhập")
        }
    }

    public static let bridgeTitle = UIText.t("Cầu nối Zoom")

    public static func bridgeDetail(installed: Bool, signedIn: Bool) -> String {
        switch (installed, signedIn) {
        case (true, true): UIText.t("Đã cài, đã đăng nhập. Nhận điều khiển xong thì bấm vào phòng")
        case (true, false): UIText.t("Đã cài, chưa đăng nhập. Đăng nhập ở Cài đặt › Zoom của chế độ đầy đủ")
        case (false, _): UIText.t("Chưa cài ở máy này. Cài ở Cài đặt › Zoom của chế độ đầy đủ")
        }
    }

    public static func bridgeState(installed: Bool, signedIn: Bool) -> String {
        installed && signedIn ? UIText.t("Sẵn sàng") : UIText.t("Chưa sẵn sàng")
    }

    /// Dòng báo khi chép thư viện chưa đi tiếp được; `nil` với việc tự hết (mạng, máy chính bận).
    public static func syncProblem(_ problem: StandbySyncProblem?) -> String? {
        switch problem {
        case .disk:
            UIText.t("Không ghi được vào thư mục bản sao. Bạn kiểm ổ còn chỗ, còn cắm, hoặc chọn thư mục khác.")
        case .skipped:
            UIText.t("Có tệp chưa chép được: máy chính không còn tệp đó, hoặc trong thư mục bản sao có thứ chắn chỗ.")
        case .unauthorized, .refused:
            UIText.t("Máy chính không cho chép thư viện. Bạn kiểm máy này còn được chọn làm máy dự phòng ở máy chính.")
        case .network, .busy, nil:
            nil
        }
    }

    public static let folderUnavailable =
        UIText.t(
            "Không mở được thư mục bản sao. Máy này vẫn chiếu như một máy con; bạn chọn thư mục khác để làm dự phòng.")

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
            return [Span(UIText.t("Đang chờ máy kia nhận máy này làm máy dự phòng để lấy lại quyền điều khiển…"))]
        case .copying:
            let start = UIText.t("Đang chép bản sao để lấy lại quyền điều khiển")
            let end = UIText.t(". Chép xong Hệ thống tự gửi yêu cầu.")
            guard let missing = facts.missingFiles, missing > 0 else {
                return [Span(start + end)]
            }
            let bytes = facts.library?.bytesLeft ?? 0
            let left = UIText.s("%@ tệp", "\(count(missing))") + (bytes > 0 ? " · \(NodeHostText.bytes(bytes))" : "")
            return [Span(start + UIText.t(", còn ")), Span(left, isStrong: true), Span(end)]
        case .waiting:
            return [
                Span(UIText.t("Đã gửi yêu cầu. Chờ người trực ở ")), Span(masterName, isStrong: true),
                Span(UIText.s(" bấm “%@”.", "\(giveControl)")),
            ]
        case .refused:
            return [
                Span(masterName, isStrong: true),
                Span(UIText.t(" chưa giao quyền và vẫn đang điều khiển. Bạn gửi lại khi bên đó sẵn sàng.")),
            ]
        case .unsupported:
            return [
                Span(
                    UIText.s(
                        "Máy kia chạy bản Hệ thống chưa nhận được yêu cầu này. Bạn bấm “%@” ở máy đó.",
                        "\(handoverButton)"))
            ]
        }
    }

    public static let reclaimRetry = UIText.t("Gửi lại")
    public static let reclaimStop = UIText.t("Thôi, ở lại làm máy dự phòng")

    // MARK: - Bảng lớn

    /// Ba ô dưới vạch nhịp.
    public static func alertFacts(_ condition: MasterCondition, missing: [Missing], deviceSteps: Int) -> [Line] {
        let commands = deviceSteps > 0 ? UIText.s(". Gửi %@ lệnh thiết bị", "\(count(deviceSteps))") : ""
        let titles = missing.compactMap { Self.missing($0)?.title }
        return [
            Line(
                title: UIText.t("Hội chúng đang thấy"),
                detail: condition == .stalled
                    ? UIText.t("Hình cuối của máy chính, đứng yên")
                    : UIText.t("Hình cuối. Video và nhạc nền đang phát vẫn chạy")),
            Line(
                title: UIText.t("Khi bạn nhận điều khiển"),
                detail: UIText.t("Màn giữ hình vài giây, không đen. Đúng trang, lớp, Cảnh đầu ra") + commands),
            Line(
                title: UIText.t("Chưa có ngay"),
                detail: titles.isEmpty ? UIText.t("Không thiếu gì") : titles.joined(separator: ", ")),
        ]
    }

    /// Dòng thay cho nút trong lúc đang nhận quyền.
    public static let takingOver = UIText.t("Đang nhận điều khiển. Màn giữ hình, Hệ thống mở lại trong vài giây…")

    /// Báo khi bước nhận quyền bắt buộc không làm được; bảng hỏi hiện lại.
    public static func takeoverFailed(_ step: TakeoverStep) -> String {
        step == .saveTerm
            ? UIText.t("Chưa nhận được điều khiển: không ghi được xuống đĩa. Bạn kiểm ổ còn chỗ rồi bấm lại.")
            : UIText.t(
                "Chưa nhận được điều khiển: Hệ thống không mở lại được. Bạn bấm lại, hoặc thoát rồi mở Hệ thống bằng tay."
            )
    }

    // MARK: - Dải sau khi nhận quyền

    public static let missingTitle = UIText.t("Chưa có")
    public static let joinZoom = UIText.t("Vào phòng Zoom")
    public static let startInterpretation = UIText.t("Bật phiên dịch")
    public static let collapse = UIText.t("Thu gọn")
    public static let nothingMissing = UIText.t("Đã đủ mọi thứ")
}
