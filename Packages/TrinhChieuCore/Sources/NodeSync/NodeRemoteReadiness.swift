import CoreModel
import Foundation

/// Số liệu để xét phòng phụ (một máy con đường xa) đã sẵn sàng chưa (TM.18, mục 2.1). Trường tuỳ chọn `nil` là máy con bản cũ
/// không gửi, hay chưa có số đo.
public struct NodeRemoteReadinessInput: Sendable, Equatable {
    /// Tên máy con, cho dòng "Đang nối".
    public var name = ""
    public var connected = true
    /// Đã nối liên tục bao lâu (giây): đồng hồ cần vài lượt đo đầu.
    public var connectedFor: TimeInterval = .infinity
    public var protocolMatches = true
    public var appVersionMatches = true
    /// Bản của máy con; `nil` khi chưa báo.
    public var appVersion: String?
    public var clock: NodeClockReport?
    public var link: NodeLinkStats?
    /// Có lúc mất liên lạc trong 30 giây thử.
    public var probeLostContact = false
    /// ``link`` là số đo lúc thử 30 giây.
    public var linkProbed = false
    public var media: NodeMediaReport?
    /// Số tệp của chương trình hôm nay (và đang lên màn) máy con còn thiếu.
    public var missingProgramMedia = 0
    /// Tốc độ chép gần nhất, bit mỗi giây, để ước thời gian còn lại.
    public var copyBitsPerSecond: Double?
    public var missingFonts: [String] = []
    /// Số phông các mẫu đang dùng cần; 0 là chưa biết.
    public var fontCount = 0
    public var programAudioOn = false
    public var audioSource = NodeAudioSource.off
    public var programAudio: NodeProgramAudioReport?
    public var hostAudioDevicePresent = true
    /// Mức tiếng nguồn im suốt 30 giây thử.
    public var hostLevelSilent = false
    public var undecodableInputs: [InputSourceID] = []
    /// Máy con có báo đang phát gì (``NodeReport/presenting``).
    public var reportsPresenting = true
    /// Chiều cao nguồn hình thấp nhất đang nhận; `nil` khi cảnh không có Nguồn vào.
    public var lowestVideoHeight: Int?
    /// Tên các Nguồn vào máy con đang nhận.
    public var pictureNames: [String] = []
    public var playout = NodePlayout.immediate
    public var playoutManual = false
    public var advisedDelayMs = 0
    public var displays = 0
    public var assignedDisplays = 0
    public var minRefreshHz: Double?
    public var keepsAwake: Bool?

    public init() {}

    /// Từ tình trạng của máy chủ. Phần cài đặt và thiết bị của máy chủ (`programAudioOn`, `hostAudioDevicePresent`…) và kết
    /// quả thử do bên gọi điền tiếp.
    ///
    /// Máy con chỉ báo **số** tệp thiếu. Danh sách cần có chép theo thứ tự ưu tiên (đang lên màn, mục kế tiếp, phần còn lại
    /// của chương trình, thư viện), nên các tệp thiếu coi như nằm cuối danh sách: tệp của chương trình thiếu là phần vượt
    /// quá số tệp ngoài chương trình. Tệp cảnh đang vẽ còn thiếu thì chắc chắn thuộc chương trình.
    public init(
        status: NodeStatus, masterVersion: String, assigned: NodeAssignment, manifestCount: Int, programCount: Int
    ) {
        let report = status.report
        connected = status.connected && status.health != .offline
        protocolMatches = !status.incompatible
        appVersionMatches = report.map { $0.app.version == masterVersion } ?? true
        appVersion = report?.app.version
        clock = status.clock
        link = status.linkStats
        media = status.media
        let outside = max(manifestCount - programCount, 0)
        missingProgramMedia = max((media?.missingCount ?? 0) - outside, report?.missingMedia.count ?? 0, 0)
        copyBitsPerSecond = status.sendBitsPerSecond
        missingFonts = status.missingFonts
        programAudio = report?.programAudio
        undecodableInputs = status.unsupportedInputs
        reportsPresenting = report?.presenting != nil
        lowestVideoHeight = report?.presenting?.video
        advisedDelayMs = link.map(NodePlayoutAdvisor.suggestion) ?? 0
        displays = report?.displays.count ?? 0
        assignedDisplays = assigned.displays.count
        minRefreshHz = report?.displays.filter { assigned.displays[$0.id] != nil }.compactMap(\.refreshRate).min()
        keepsAwake = report?.awake
    }
}

/// Một dòng của mục "Phòng phụ". `detailKey` và `values` thành câu chữ ở ``NodeHostText/readinessDetail(_:)``.
public struct NodeReadinessFinding: Sendable, Hashable {
    /// Theo thứ tự bảng 2.1.
    public enum Check: String, Sendable, Hashable, Codable, CaseIterable {
        case connection
        case version
        case clock
        case link
        case media
        case fonts
        case programAudio
        case picture
        case playout
        case displays
        case awake
    }

    public enum Level: Int, Sendable, Hashable, Comparable, CaseIterable {
        /// Đạt.
        case ok
        /// Lưu ý.
        case note
        /// Lỗi.
        case error

        public static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var check: Check
    public var level: Level
    public var detailKey: String
    public var values: [String]

    /// Việc nút ở cuối dòng làm; `nil` là không có nút (sửa ở phòng phụ, hay không có gì để sửa).
    public var fix: Fix? {
        switch (check, detailKey) {
        case (.programAudio, "switchOffSelected"): .turnOnProgramAudio
        case (.programAudio, "notSelected"), (.programAudio, "hostDevice"), (.playout, "low"),
            (.displays, "unassigned"):
            .openNodeSettings
        default: nil
        }
    }

    public enum Fix: Sendable, Hashable, CaseIterable {
        /// Bật công tắc "Gửi tiếng chương trình".
        case turnOnProgramAudio
        /// Mở Cài đặt › Máy con.
        case openNodeSettings
    }

    public init(check: Check, level: Level, detailKey: String, values: [String] = []) {
        self.check = check
        self.level = level
        self.detailKey = detailKey
        self.values = values
    }
}

/// Bảng 2.1 của TM.18. Thuần.
public enum NodeRemoteReadiness {
    public static let minClockSamples = 4
    public static let clockSettle: TimeInterval = 20
    public static let maxClockUncertainty = 0.06
    public static let minVideoHeight = 720
    public static let playoutShortfallMs = 300
    public static let minRefresh = 50.0
    /// Khoá của "Chưa có số liệu".
    public static let noDataKey = "noData"

    /// Mười một dòng theo thứ tự cố định. Máy con không nối thì chỉ có dòng "Đang nối": báo cáo cũ không còn đáng tin.
    public static func findings(_ input: NodeRemoteReadinessInput) -> [NodeReadinessFinding] {
        guard input.connected else {
            return [NodeReadinessFinding(check: .connection, level: .error, detailKey: "offline")]
        }
        return [
            NodeReadinessFinding(check: .connection, level: .ok, detailKey: "ok", values: [input.name]),
            version(input), clock(input), link(input), media(input), fonts(input), programAudio(input),
            picture(input), playout(input), displays(input), awake(input),
        ]
    }

    /// Mức xấu nhất của các dòng.
    public static func worst(_ findings: [NodeReadinessFinding]) -> NodeReadinessFinding.Level {
        findings.map(\.level).max() ?? .ok
    }

    private static func noData(_ check: NodeReadinessFinding.Check) -> NodeReadinessFinding {
        NodeReadinessFinding(check: check, level: .note, detailKey: noDataKey)
    }

    private static func version(_ input: NodeRemoteReadinessInput) -> NodeReadinessFinding {
        if !input.protocolMatches {
            return NodeReadinessFinding(check: .version, level: .error, detailKey: "protocol")
        }
        return NodeReadinessFinding(
            check: .version, level: input.appVersionMatches ? .ok : .note,
            detailKey: input.appVersionMatches ? "ok" : "app", values: input.appVersion.map { [$0] } ?? [])
    }

    private static func milliseconds(_ seconds: Double) -> String {
        String(Int((min(max(seconds, 0), 3_600) * 1000).rounded()))
    }

    private static func clock(_ input: NodeRemoteReadinessInput) -> NodeReadinessFinding {
        guard let clock = input.clock else {
            return noData(.clock)
        }
        if clock.samples < minClockSamples {
            let settling = input.connectedFor < clockSettle
            return NodeReadinessFinding(
                check: .clock, level: settling ? .note : .error, detailKey: settling ? "settling" : "samples",
                values: [String(clock.samples)])
        }
        return NodeReadinessFinding(
            check: .clock, level: clock.uncertainty > maxClockUncertainty ? .note : .ok,
            detailKey: clock.uncertainty > maxClockUncertainty ? "uncertain" : "ok",
            values: [milliseconds(clock.uncertainty), String(clock.samples)])
    }

    private static func link(_ input: NodeRemoteReadinessInput) -> NodeReadinessFinding {
        if input.probeLostContact {
            return NodeReadinessFinding(check: .link, level: .error, detailKey: "lost")
        }
        guard let link = input.link else {
            return noData(.link)
        }
        // Khoá nào cũng có đủ ba số; phần tử thứ tư là đã thử 30 giây.
        let values =
            [milliseconds(link.roundTrip), milliseconds(link.jitter), String(link.lostRecent)]
            + (input.linkProbed ? ["probe"] : [])
        func row(_ level: NodeReadinessFinding.Level, _ key: String) -> NodeReadinessFinding {
            NodeReadinessFinding(check: .link, level: level, detailKey: key, values: values)
        }
        if link.roundTrip > NodeLinkGrading.weakRoundTrip {
            return row(.note, "roundTrip")
        }
        if link.jitter > NodeLinkGrading.weakJitter {
            return row(.note, "jitter")
        }
        return link.lostRecent > 0 ? row(.note, "loss") : row(.ok, "ok")
    }

    private static func media(_ input: NodeRemoteReadinessInput) -> NodeReadinessFinding {
        guard let media = input.media else {
            // Báo cáo không có tiến độ: chỉ biết tệp cảnh đang vẽ còn thiếu.
            return input.missingProgramMedia > 0
                ? NodeReadinessFinding(
                    check: .media, level: .error, detailKey: "missing", values: [String(input.missingProgramMedia)])
                : noData(.media)
        }
        let missing = max(input.missingProgramMedia, 0)
        let stuck = media.overBudgetCount + (media.brokenCount ?? 0)
        let copying = media.bytesRemaining > 0 && media.missingCount > stuck
        if missing > 0, !copying {
            return NodeReadinessFinding(
                check: .media, level: .error, detailKey: "missing", values: [String(missing)])
        }
        guard media.missingCount > 0 else {
            return NodeReadinessFinding(check: .media, level: .ok, detailKey: "ok")
        }
        guard copying else {
            return NodeReadinessFinding(check: .media, level: .note, detailKey: "stuck", values: [String(stuck)])
        }
        var values = [String(media.missingCount), String(media.bytesRemaining)]
        // Dưới 100 kb/s coi như chưa chép tới: không ước thời gian.
        if let rate = input.copyBitsPerSecond, rate.isFinite, rate >= 100_000 {
            values.append(String(Int(min((Double(media.bytesRemaining) * 8 / rate).rounded(.up), 864_000))))
        }
        return NodeReadinessFinding(check: .media, level: .note, detailKey: "copying", values: values)
    }

    private static func fonts(_ input: NodeRemoteReadinessInput) -> NodeReadinessFinding {
        input.missingFonts.isEmpty
            ? NodeReadinessFinding(
                check: .fonts, level: .ok, detailKey: "ok",
                values: input.fontCount > 0 ? [String(input.fontCount)] : [])
            : NodeReadinessFinding(
                check: .fonts, level: .error, detailKey: "missing", values: Array(input.missingFonts.prefix(3)))
    }

    private static func programAudio(_ input: NodeRemoteReadinessInput) -> NodeReadinessFinding {
        func row(_ level: NodeReadinessFinding.Level, _ key: String, _ values: [String] = []) -> NodeReadinessFinding {
            NodeReadinessFinding(check: .programAudio, level: level, detailKey: key, values: values)
        }
        guard input.programAudioOn else {
            // Máy con đang chờ tiếng mà không ai gửi: phòng phụ sẽ im (mẫu TM.18m). Máy con không đặt nhận thì chỉ nhắc.
            return input.audioSource == .program ? row(.error, "switchOffSelected") : row(.note, "switchOff")
        }
        if !input.hostAudioDevicePresent {
            return row(.error, "hostDevice")
        }
        guard input.audioSource == .program else {
            return row(.note, "notSelected")
        }
        guard let report = input.programAudio else {
            return noData(.programAudio)
        }
        switch report.state {
        case .noDevice:
            return row(.error, "nodeDevice")
        case .silent, .off:
            return row(.error, "noStream")
        case .playing:
            if input.hostLevelSilent {
                return row(.note, "hostSilent")
            }
            return report.underruns > 0 ? row(.note, "underruns", [String(report.underruns)]) : row(.ok, "ok")
        }
    }

    private static func picture(_ input: NodeRemoteReadinessInput) -> NodeReadinessFinding {
        if !input.undecodableInputs.isEmpty {
            return NodeReadinessFinding(
                check: .picture, level: .error, detailKey: "undecodable",
                values: [String(input.undecodableInputs.count)])
        }
        guard input.reportsPresenting else {
            return noData(.picture)
        }
        guard let height = input.lowestVideoHeight else {
            return NodeReadinessFinding(check: .picture, level: .ok, detailKey: "noVideo")
        }
        return NodeReadinessFinding(
            check: .picture, level: height < minVideoHeight ? .note : .ok,
            detailKey: height < minVideoHeight ? "low" : "ok",
            values: [String(height)] + input.pictureNames.prefix(3))
    }

    private static func playout(_ input: NodeRemoteReadinessInput) -> NodeReadinessFinding {
        let current = input.playout.delayMs
        let low = input.playoutManual && current + playoutShortfallMs <= input.advisedDelayMs
        return NodeReadinessFinding(
            check: .playout, level: low ? .note : .ok, detailKey: low ? "low" : "ok",
            values: [String(current), low ? String(input.advisedDelayMs) : input.playoutManual ? "manual" : "auto"])
    }

    private static func displays(_ input: NodeRemoteReadinessInput) -> NodeReadinessFinding {
        if input.displays < input.assignedDisplays {
            return NodeReadinessFinding(
                check: .displays, level: .error, detailKey: "missing",
                values: [String(input.displays), String(input.assignedDisplays)])
        }
        guard input.assignedDisplays > 0 else {
            return NodeReadinessFinding(check: .displays, level: .note, detailKey: "unassigned")
        }
        if let refresh = input.minRefreshHz, refresh < minRefresh {
            return NodeReadinessFinding(
                check: .displays, level: .note, detailKey: "slow", values: [String(Int(saturating: refresh.rounded()))])
        }
        return NodeReadinessFinding(
            check: .displays, level: .ok, detailKey: "ok",
            values: [String(input.assignedDisplays)]
                + (input.minRefreshHz.map { [String(Int(saturating: $0.rounded()))] } ?? []))
    }

    private static func awake(_ input: NodeRemoteReadinessInput) -> NodeReadinessFinding {
        guard let keepsAwake = input.keepsAwake else {
            return noData(.awake)
        }
        return NodeReadinessFinding(
            check: .awake, level: keepsAwake ? .ok : .error, detailKey: keepsAwake ? "ok" : "sleeps")
    }
}
