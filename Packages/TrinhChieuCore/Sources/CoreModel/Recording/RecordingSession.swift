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
}
