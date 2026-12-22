import CoreModel
import Foundation

/// "Thử phòng phụ" (TM.18, mục 2.1 và 4): theo dõi các máy con đường xa trong 30 giây, phát tiếng bíp một lần qua đường tiếng
/// chương trình, rồi trả kết quả cho ``NodeRemoteReadiness``. Thuần: tầng ứng dụng gọi mỗi giây, tự bật Ảnh thử, tự phát bíp.
/// Đang LIVE thì không được tạo, và phải bỏ ngay khi LIVE bật.
public struct NodeFarRoomProbe: Sendable, Equatable {
    public static let duration: TimeInterval = 30
    /// Phát bíp sau chừng này giây, để máy con kịp hiện Ảnh thử.
    public static let toneAfter: TimeInterval = 3
    /// Kết quả còn dùng cho Kiểm tra trước buổi nhóm trong chừng này giây.
    public static let resultLifetime: TimeInterval = 900

    public struct Result: Sendable, Hashable {
        /// Có lúc mất liên lạc.
        public var lostContact = false
        /// Nguồn tiếng ở máy chủ im suốt lúc thử.
        public var hostSilent = false

        public init(lostContact: Bool = false, hostSilent: Bool = false) {
            self.lostContact = lostContact
            self.hostSilent = hostSilent
        }
    }

    public enum Step: Sendable, Hashable {
        case wait
        /// Phát bíp; ra đúng một lần.
        case tone
        case finished([NodeID: Result])
    }

    public let nodes: Set<NodeID>
    public let startedAt: Date
    private var lost: Set<NodeID> = []
    private var tonePlayed = false
    private var heardSilence = false
    private var heardSignal = false

    public init(nodes: Set<NodeID>, now: Date) {
        self.nodes = nodes
        startedAt = now
    }

    /// `online`: máy con đang nối và nghe được. `audio`: tình trạng gửi tiếng chương trình, đo trước khi trộn bíp.
    public mutating func observe(online: Set<NodeID>, audio: NodeProgramAudioHostStatus, now: Date) -> Step {
        let elapsed = now.timeIntervalSince(startedAt)
        // Đồng hồ máy bị chỉnh lùi: kết thúc luôn, không thử mãi.
        let isOver = elapsed >= Self.duration || elapsed < 0
        lost.formUnion(nodes.subtracting(online))
        switch audio {
        case .noSignal:
            heardSilence = true
        case .sending where elapsed > NodeProgramAudioHostState.quietLimit:
            // Vừa mở thiết bị thì "đang gửi" chưa có nghĩa là có tín hiệu: chỉ tính sau ngưỡng im.
            heardSignal = true
        default:
            break
        }
        if isOver {
            let silent = heardSilence && !heardSignal
            let results = nodes.map { ($0, Result(lostContact: lost.contains($0), hostSilent: silent)) }
            return .finished(Dictionary(results, uniquingKeysWith: { first, _ in first }))
        }
        if !tonePlayed, elapsed >= Self.toneAfter {
            tonePlayed = true
            return .tone
        }
        return .wait
    }
}

/// Tiếng bíp 1 kHz dài 2 giây của "Thử phòng phụ", trộn vào mẫu đã thu ngay trước bộ nén nên chỉ máy con nghe thấy, không ra
/// loa hội trường. Thuần.
public struct NodeTestTone: Sendable, Equatable {
    public static let frequency = 1_000.0
    public static let seconds = 2.0
    /// −20 dBFS.
    public static let level = 0.1
    /// Vào và ra êm, không nghe tiếng tách.
    static let fade = 0.02

    /// Đã phát bao nhiêu giây.
    private var position = 0.0

    public init() {}

    /// Tiếng bíp ngắn của nút "Thử loa" ở cửa sổ máy con (TM.15 PR 3): một kênh, vào và ra êm.
    public static func beep(sampleRate: Double, seconds: Double = 0.6) -> [Float] {
        guard sampleRate.isFinite, (8_000...384_000).contains(sampleRate), seconds.isFinite else {
            return []
        }
        let length = min(max(seconds, 0.1), Self.seconds)
        return (0..<Int(length * sampleRate)).map { index in
            let time = Double(index) / sampleRate
            let edge = min(time, length - time) / fade
            return Float(sin(2 * .pi * frequency * time) * level * min(max(edge, 0), 1))
        }
    }

    /// Trộn phần kế tiếp vào khối. Trả `false` khi đã phát hết.
    public mutating func mix(into block: inout NodeProgramAudioCaptureRing.Block, sampleRate: Double) -> Bool {
        guard sampleRate.isFinite, sampleRate >= 8_000, position < Self.seconds else {
            return false
        }
        let count = min(block.left.count, block.right.count)
        for index in 0..<count {
            let time = position + Double(index) / sampleRate
            guard time < Self.seconds else {
                break
            }
            let edge = min(time, Self.seconds - time) / Self.fade
            let value = Float(sin(2 * .pi * Self.frequency * time) * Self.level * min(max(edge, 0), 1))
            block.left[index] = min(max(block.left[index] + value, -1), 1)
            block.right[index] = min(max(block.right[index] + value, -1), 1)
        }
        position += Double(count) / sampleRate
        return position < Self.seconds
    }
}

extension NodeRemoteReadiness {
    /// Các dòng Lưu ý và Lỗi cho Kiểm tra trước buổi nhóm; dòng Đạt không có gì để sửa nên không đưa vào. Chưa nối và khác
    /// giao thức là mức Chặn như máy con nội bộ; Lỗi khác là Nên sửa; Lưu ý là Biết thôi.
    public static func preflight(name: String, findings: [NodeReadinessFinding]) -> [PreflightExternalFinding] {
        findings.enumerated().compactMap { index, finding in
            let severity: PreflightFinding.Severity
            switch finding.level {
            case .ok: return nil
            case .note: severity = .info
            case .error: severity = finding.check == .connection || finding.check == .version ? .blocking : .shouldFix
            }
            return PreflightExternalFinding(
                source: name, order: index, title: NodeHostText.readinessTitle(finding.check),
                detail: NodeHostText.readinessDetail(finding), severity: severity)
        }
    }
}

extension NodeHoldingPage {
    /// Giá trị khoá thử Trang chờ, thắng ô chọn trên giao diện: mã media, hay tên tệp gốc lúc nhập vào thư viện (trùng tên thì
    /// lấy mã nhỏ nhất). Chỉ nhận ảnh và video; không tìm thấy là ảnh cấp sẵn. `nil`: không đặt khoá nào.
    public static func testValue(_ text: String?, seconds: Int?, library: [MediaAssetInfo]) -> NodeHoldingPage? {
        let wanted = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty || seconds != nil else {
            return nil
        }
        let usable = library.filter { $0.kind == .image || $0.kind == .video }
        let found =
            usable.first { $0.id.rawValue == wanted }
            ?? usable.filter { $0.originalName == wanted }.min { $0.id < $1.id }
        return NodeHoldingPage(mediaID: found?.id, afterSeconds: seconds ?? defaultAfterSeconds)
    }
}
