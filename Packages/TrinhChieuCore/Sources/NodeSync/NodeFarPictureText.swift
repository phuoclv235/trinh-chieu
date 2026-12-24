import CoreModel
import Foundation

// Câu chữ và số suy ra của hình đường xa (TM.17, mẫu `settings-remote-watch`, `settings-remote-weak`, `node-window-audio-weak`
// trong `design/nodes.html`, Phuoc duyệt 2026-12-22). Thuần, giao diện chỉ vẽ.

extension NodeRow {
    /// Dòng "Hình gửi đi" của một máy con đường xa.
    public struct Picture: Sendable, Equatable {
        public var setting: NodeFarRateSetting
        /// Nguồn nào đang gửi ở bậc nào.
        public var note: String
    }

    /// Gắn dòng "Hình gửi đi". Máy mạng nội bộ không có dòng này.
    public mutating func attachPicture(setting: NodeFarRateSetting?, sources: [NodeHostText.PictureEntry]) {
        guard isFar else {
            picture = nil
            return
        }
        picture = Picture(
            setting: setting ?? .automatic, note: NodeHostText.pictureNote(sources, isLost: lamp == .lost))
    }

    /// Đường yếu làm hình hạ xuống, hay có nguồn đang tạm dừng: dòng "Nguồn vào" nói rõ. Gọi **trước**
    /// ``attachInputs(received:held:)``; lời báo máy con chưa hiện được Nguồn vào vẫn đứng trước. `isReduced`: trần của máy
    /// này đang thấp hơn lúc đầu vì đường truyền.
    public mutating func attachLoweredPicture(sources: [NodeHostText.PictureEntry], isReduced: Bool) {
        guard isFar, inputs == nil, lamp != .lost, let fact = NodeHostText.loweredFact(sources),
            sources.contains(where: \.isPaused) || (isWeak && isReduced)
        else {
            return
        }
        inputs = fact
    }
}

extension NodeHostText {
    /// Một nguồn đang gửi tới máy con đường xa.
    public struct PictureEntry: Sendable, Hashable {
        public var name: String
        public var height: Int
        public var bitsPerSecond: Int
        public var isPaused: Bool

        /// Có hồ sơ đường xa thì theo nó, không thì bản 720p chung (TM.9).
        public init(name: String, item: NodeInputItem) {
            self.name = name
            height = item.far?.height ?? item.height
            bitsPerSecond = item.far?.bitrate ?? NodeInputBudget.bitRate(for: item.id)
            isPaused = item.far?.paused ?? false
        }
    }

    public static let pictureField = UIText.t("Hình gửi đi")

    public static func pictureLabel(_ name: String) -> String {
        UIText.s("Tốc độ hình gửi tới %@", "\(name)")
    }

    public static func pictureOption(_ setting: NodeFarRateSetting) -> String {
        setting.bitsPerSecond.map { UIText.s("Tối đa %@", "\(shortMegabits($0))") } ?? UIText.t("Tự động (khuyến nghị)")
    }

    /// Bỏ phần lẻ bằng 0: "6 Mb/s", "1,5 Mb/s".
    static func shortMegabits(_ bitsPerSecond: Double) -> String {
        let text = decimal(max(bitsPerSecond, 0) / 1_000_000)
        return (text.hasSuffix(",0") ? String(text.dropLast(2)) : text) + " Mb/s"
    }

    /// "Camera sân khấu 1080p · 6 Mb/s; Zoom 720p · 1,5 Mb/s".
    static func pictureNote(_ sources: [PictureEntry], isLost: Bool) -> String {
        guard !isLost else {
            return UIText.t("Tạm ngừng gửi")
        }
        guard !sources.isEmpty else {
            return UIText.t("Không có camera hay Zoom")
        }
        return sources.map { source in
            source.isPaused
                ? UIText.s("%@ tạm dừng", "\(source.name)")
                : "\(source.name) \(source.height)p · \(shortMegabits(Double(source.bitsPerSecond)))"
        }.joined(separator: "; ")
    }

    /// "Hình hạ còn 3 Mb/s, đã tạm bỏ Camera toàn cảnh. Chữ và tiếng không đổi"; `nil` khi không gửi nguồn nào.
    static func loweredFact(_ sources: [PictureEntry]) -> NodeRow.Fact? {
        let running = sources.filter { !$0.isPaused }
        guard !running.isEmpty else {
            return nil
        }
        let rate = shortMegabits(Double(running.reduce(0) { $0 + $1.bitsPerSecond }))
        let paused = sources.filter(\.isPaused).map(\.name)
        return NodeRow.Fact(
            kind: .warn, lead: UIText.s("Hình hạ còn %@%@", "\(rate)", paused.isEmpty ? "." : ","),
            text: (paused.isEmpty ? "" : UIText.s("đã tạm bỏ %@. ", paused.joined(separator: ", ")))
                + UIText.t("Chữ và tiếng không đổi"),
            fraction: nil)
    }

    /// Cảnh báo nhẹ khi bộ nén đường xa của một nguồn lỗi: phòng phụ dùng bản 720p chung.
    public static func farEncoderWarning(_ names: [String]) -> String {
        UIText.s("Hình đường xa của %@ đang dùng bản 720p. Hệ thống thử lại sau ", names.joined(separator: ", "))
            + UIText.s("%@ giây.", "\(Int(NodeFarInputPlanner.failureCooldown))")
    }
}

extension NodeFarRateSetting {
    /// Trần của khoá thử `TCNodeFarMaxMbps` (Mb/s, số hay chữ, chấm hoặc phẩy), bit/giây; `nil` khi vắng hay không dùng được.
    public static func testCeiling(_ raw: Any?) -> Double? {
        let value =
            (raw as? Double) ?? (raw as? Int).map(Double.init)
            ?? (raw as? String).flatMap {
                Double($0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
            }
        guard let value, value.isFinite, value > 0, value <= 100 else {
            return nil
        }
        return value * 1_000_000
    }
}

/// Phía máy con: hình đang bị hạ so với mức tốt nhất từng nhận trong lần nối này (câu "Hình tạm hạ độ nét.").
public struct NodeFarPictureTracker: Sendable {
    private var best: [InputSourceID: Int] = [:]
    public private(set) var isLowered = false

    public init() {}

    /// Gọi mỗi khi có `inputs` mới. Nguồn không còn hồ sơ đường xa thì quên.
    public mutating func update(_ inputs: NodeInputs) {
        var next: [InputSourceID: Int] = [:]
        var lowered = false
        for item in inputs.items {
            guard let far = item.far else {
                continue
            }
            let top = max(best[item.id] ?? 0, far.bitrate)
            next[item.id] = top
            lowered = lowered || far.paused || far.bitrate < top
        }
        best = next
        isLowered = lowered
    }
}

extension SourceAdjust {
    /// Phần sáng còn lại của nguồn tạm dừng quá ``NodeInputProfileBook/dimAfter`` (đề xuất, Cần xác nhận).
    public static let pausedLight = 0.6

    /// Bản tối đi cho nguồn đang tạm dừng lâu ở đường xa; các chỉnh khác giữ nguyên.
    public var dimmedForPause: SourceAdjust {
        var next = clamped()
        next.brightness =
            next.brightness > 0
            ? next.brightness - (1 - Self.pausedLight) : (1 + next.brightness) * Self.pausedLight - 1
        return next
    }
}
