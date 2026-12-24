import CoreModel
import Foundation

/// Một lượt nói: hồ sơ của kênh (nếu có), kênh, lúc bắt đầu.
public struct SpeakerTurn: Sendable, Hashable {
    public var profile: SpeakerProfile?
    public var channel: Int
    public var at: TimeInterval

    public init(profile: SpeakerProfile?, channel: Int, at: TimeInterval) {
        self.profile = profile
        self.channel = channel
        self.at = at
    }
}

/// Việc cần làm khi lượt đổi.
public struct SpeakerActions: Sendable, Hashable {
    /// Gọi `CaptionSession.newSpeaker()`.
    public var resetContext: Bool
    /// Ngôn ngữ ép cho các câu kế (`CaptionSession.setSpeakerHint`).
    public var forcedLanguage: CaptionLanguage?
    /// Ghi chú bối cảnh cho bộ dịch.
    public var contextNote: String?
    /// Dòng đánh dấu cho Bản chép ("Người nói: Thông dịch").
    public var transcriptMark: String

    public init(resetContext: Bool, forcedLanguage: CaptionLanguage?, contextNote: String?, transcriptMark: String) {
        self.resetContext = resetContext
        self.forcedLanguage = forcedLanguage
        self.contextNote = contextNote
        self.transcriptMark = transcriptMark
    }
}

/// Quyết định việc làm khi lượt nói đổi (TA.4 mục 4.4). Thuần.
public enum SpeakerPolicy {
    /// Cùng hồ sơ quay lại trong chừng này giây sau khoảng im thì không đặt lại ngữ cảnh.
    public static let sameSpeakerWindow: TimeInterval = 20
    /// Người trực vừa bấm "Người nói mới" trong chừng này giây thì bộ tự động không đặt lại lần nữa.
    public static let manualGrace: TimeInterval = 5

    /// - Parameters:
    ///   - previous: lượt trước (nếu có).
    ///   - silenceSince: lúc lượt trước dừng (sự kiện im); `nil` khi lượt đổi thẳng không qua khoảng im.
    ///   - manualResetAt: lúc người trực bấm "Người nói mới" gần nhất.
    public static func actions(
        from previous: SpeakerTurn?, to next: SpeakerTurn, silenceSince: TimeInterval? = nil,
        manualResetAt: TimeInterval? = nil
    ) -> SpeakerActions {
        let sameProfile = previous.map { Self.sameSpeaker($0, next) } ?? false
        var reset = true
        if sameProfile {
            let quietFrom = silenceSince ?? previous?.at ?? next.at
            reset = next.at - quietFrom > sameSpeakerWindow
        }
        if let manualResetAt, next.at - manualResetAt >= 0, next.at - manualResetAt <= manualGrace {
            reset = false
        }
        let name =
            next.profile.map(\.name).flatMap { $0.isEmpty ? nil : $0 } ?? UIText.s("Kênh %@", "\(next.channel + 1)")
        let note = next.profile?.contextNote.trimmingCharacters(in: .whitespacesAndNewlines)
        return SpeakerActions(
            resetContext: reset, forcedLanguage: next.profile?.language,
            contextNote: note.flatMap { $0.isEmpty ? nil : $0 }, transcriptMark: UIText.s("Người nói: %@", "\(name)"))
    }

    static func sameSpeaker(_ a: SpeakerTurn, _ b: SpeakerTurn) -> Bool {
        if let left = a.profile?.id, let right = b.profile?.id {
            return left == right
        }
        return a.profile == nil && b.profile == nil && a.channel == b.channel
    }
}
