import Foundation

/// Sổ ghi dở (TG.1): ghi ra `recording-session.json` khi bắt đầu và sau mỗi lần mở phần mới, xoá khi dừng sạch. Lần
/// mở app sau mà còn sổ nghĩa là lần ghi trước chưa kết thúc đúng cách (app sập, mất điện).
public struct RecordingSession: Sendable, Hashable, Codable {
    public var id: UUID
    public var startedAt: Date
    /// Đường dẫn các phần, theo thứ tự.
    public var parts: [String]
    public var appVersion: String

    public init(id: UUID = UUID(), startedAt: Date, parts: [String] = [], appVersion: String) {
        self.id = id
        self.startedAt = startedAt
        self.parts = parts
        self.appVersion = appVersion
    }

    public static let fileName = "recording-session.json"
}

public enum RecordingRecovery {
    /// Lúc mở app: có sổ ghi dở thì trả các tệp còn tồn tại (không trùng, theo thứ tự) để báo người dùng; sổ rỗng,
    /// hỏng hay không còn tệp nào thì rỗng.
    public static func unfinished(journal: Data?, fileExists: (String) -> Bool) -> [String] {
        guard let journal, !journal.isEmpty,
            let session = try? JSONDecoder().decode(RecordingSession.self, from: journal)
        else {
            return []
        }
        var seen: Set<String> = []
        return session.parts.filter { !$0.isEmpty && seen.insert($0).inserted && fileExists($0) }
    }
}

/// Đếm cho đèn trạng thái và nhật ký của bản ghi.
public struct RecordingStats: Sendable, Hashable {
    public var framesWritten: Int
    public var framesDropped: Int
    public var bytesWritten: Int64

    /// 0,1%: ngưỡng đề xuất, chốt lại sau lần đo đầu (TG.1 PR 2).
    public static let dropWarnRatio = 0.001

    public init(framesWritten: Int = 0, framesDropped: Int = 0, bytesWritten: Int64 = 0) {
        self.framesWritten = framesWritten
        self.framesDropped = framesDropped
        self.bytesWritten = bytesWritten
    }

    /// Tỉ lệ khung bỏ trên tổng khung; chưa có khung nào thì 0.
    public var dropRatio: Double {
        let total = max(0, framesWritten) + max(0, framesDropped)
        return total == 0 ? 0 : Double(max(0, framesDropped)) / Double(total)
    }

    public var isDroppingTooMuch: Bool {
        dropRatio > Self.dropWarnRatio
    }

    /// Cộng dồn hai phần ghi (đổi ổ giữa chừng thì bản ghi có nhiều phần).
    public static func + (lhs: RecordingStats, rhs: RecordingStats) -> RecordingStats {
        RecordingStats(
            framesWritten: lhs.framesWritten + rhs.framesWritten, framesDropped: lhs.framesDropped + rhs.framesDropped,
            bytesWritten: lhs.bytesWritten + rhs.bytesWritten)
    }

    /// Dòng "Khung rớt" của bảng Ghi (mẫu `design/recording.html`): "0,01% · 12 khung, dưới ngưỡng 0,1%".
    public var dropText: String {
        let dropped = max(0, framesDropped)
        let percent = Self.percent(dropRatio)
        let threshold = Self.percent(Self.dropWarnRatio)
        guard dropped > 0 else { return UIText.t("0% · không rớt khung nào") }
        let side = isDroppingTooMuch ? UIText.t("trên") : UIText.t("dưới")
        return UIText.s("%@ · %@ khung, %@ ngưỡng %@", "\(percent)", "\(dropped)", "\(side)", "\(threshold)")
    }

    /// Phần trăm kiểu Việt, tối đa hai chữ số lẻ, bỏ số 0 thừa: 0,0001 → "0,01%", 0,001 → "0,1%".
    static func percent(_ ratio: Double) -> String {
        let value = ((ratio * 100) * 100).rounded() / 100
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        if text == "0", ratio > 0 { text = "0.01" }
        return text.replacingOccurrences(of: ".", with: ",") + "%"
    }
}
