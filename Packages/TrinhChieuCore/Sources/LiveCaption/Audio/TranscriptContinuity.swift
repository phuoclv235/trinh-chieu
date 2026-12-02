import CoreModel
import Foundation

/// Làm liền mạch chữ của Gemini Live trước lớp chốt sớm (thử thật trên Mac 2026-12-02, chế độ Hai chiều: cụm vụn,
/// lặp "and then in English" rồi "then in English", mất đầu câu).
///
/// - Bản nháp bắt đầu lại giữa lời (đầu bản sau không khớp đầu bản trước, dịch vụ đổi đoạn khi tự nhận ngôn ngữ):
///   giữ phần đã nghe, nối phần mới, bỏ phần chồng, để lớp chốt sớm luôn thấy cả lời từ đầu.
/// - Lời mới mở đầu bằng đúng đuôi của lời vừa chốt (dịch vụ nghe chồng ở ranh giới lời): bỏ phần lặp.
/// - Nhãn ngôn ngữ lật một tin giữa lời: giữ nhãn cũ; hai tin liền nhãn mới thì mới đổi.
///
/// Không bao giờ ném lỗi; chữ không đổi gì thì trả nguyên văn.
struct TranscriptContinuity: Sendable {
    /// Số từ cuối của lời vừa chốt dùng để dò phần lặp.
    static let carryWords = 8
    /// Lời mới bắt đầu quá ngần này giây sau lời chốt trước thì không dò phần lặp.
    static let overlapGap: TimeInterval = 2
    /// Phần lặp ở đầu lời mới ít nhất ngần này từ mới bỏ (tránh bỏ nhầm lời lặp tu từ ngắn).
    static let minOverlap = 3
    /// Dò chỗ chồng trong ngần này từ cuối.
    static let searchWords = 12

    struct Output: Sendable, Hashable {
        var text: String
        var language: CaptionLanguage
    }

    /// Phần đã nghe của lời đang mở, trước bản nháp hiện tại (chỉ khác rỗng khi bản nháp đã bắt đầu lại).
    private var base: [String] = []
    private var window: [String] = []
    private var carry: [String] = []
    private var carryActive = false
    private var lastFinalAt: TimeInterval?
    private var opened = false
    private var label: CaptionLanguage?
    private var pendingLabel: CaptionLanguage?

    /// Bản nháp của lời đang mở; `nil` khi cả bản nháp chỉ là phần lặp của lời trước.
    mutating func interim(_ text: String, language: CaptionLanguage, at time: TimeInterval) -> Output? {
        let language = vote(language)
        open(at: time)
        guard let (words, stripped) = strip(TextWords.pieces(text)) else { return nil }
        if !window.isEmpty, Self.isRestart(old: window, new: words) {
            base = Self.merge(base, window)
        }
        window = words
        if base.isEmpty, !stripped { return Output(text: text, language: language) }
        return Output(text: Self.merge(base, words).joined(separator: " "), language: language)
    }

    /// Đoạn chốt của lời đang mở (kết thúc lời); `nil` khi cả đoạn chỉ là phần lặp của lời trước.
    mutating func final(_ text: String, language: CaptionLanguage, at time: TimeInterval) -> Output? {
        let language = vote(language)
        open(at: time)
        defer { closeUtterance(at: time) }
        guard let (words, stripped) = strip(TextWords.pieces(text)) else { return nil }
        if !window.isEmpty, Self.isRestart(old: window, new: words) {
            base = Self.merge(base, window)
        }
        let all = base.isEmpty ? words : Self.merge(base, words)
        carry = Array(all.suffix(Self.carryWords))
        if base.isEmpty, !stripped { return Output(text: text, language: language) }
        return Output(text: all.joined(separator: " "), language: language)
    }

    /// Lời đang mở bị bỏ ngang (chữ không nhận, nối phiên mới).
    mutating func abandon() {
        base = []
        window = []
        carry = []
        carryActive = false
        lastFinalAt = nil
        opened = false
        label = nil
        pendingLabel = nil
    }

    // MARK: - Trong

    private mutating func open(at time: TimeInterval) {
        guard !opened else { return }
        opened = true
        carryActive = lastFinalAt.map { time - $0 <= Self.overlapGap } ?? false
        if !carryActive { carry = [] }
    }

    private mutating func closeUtterance(at time: TimeInterval) {
        base = []
        window = []
        opened = false
        carryActive = false
        lastFinalAt = time
        label = nil
        pendingLabel = nil
    }

    private mutating func vote(_ language: CaptionLanguage) -> CaptionLanguage {
        guard language != .undetermined else { return label ?? language }
        guard let current = label, current != language else {
            label = language
            pendingLabel = nil
            return language
        }
        if pendingLabel == language {
            label = language
            pendingLabel = nil
            return language
        }
        pendingLabel = language
        return current
    }

    /// Bỏ phần đầu lặp đuôi lời trước. `nil`: cả chữ là phần lặp (hoặc rỗng).
    private func strip(_ words: [String]) -> ([String], Bool)? {
        guard !words.isEmpty else { return nil }
        guard carryActive, !carry.isEmpty else { return (words, false) }
        let overlap = Self.overlap(carry: carry, words: words)
        if overlap == 0 { return (words, false) }
        if overlap >= words.count { return nil }
        return (Array(words[overlap...]), true)
    }

    /// Số từ đầu của `words` lặp lại đuôi `carry`: chồng đầu–đuôi từ ``minOverlap`` từ, hoặc `words` nằm trọn trong
    /// đuôi `carry` (bản nháp còn ngắn, chưa biết có lặp hay không thì chờ bản sau).
    static func overlap(carry: [String], words: [String]) -> Int {
        let c = carry.map(TextWords.key)
        let w = words.map(TextWords.key)
        for start in max(0, c.count - searchWords)..<c.count {
            let length = min(c.count - start, w.count)
            guard length > 0, Array(c[start..<(start + length)]) == Array(w[0..<length]) else { continue }
            if length >= minOverlap || length == w.count { return length }
        }
        return 0
    }

    /// Bản nháp bắt đầu lại: các từ đầu phần lớn khác bản trước.
    static func isRestart(old: [String], new: [String]) -> Bool {
        let count = min(3, old.count, new.count)
        guard count > 0 else { return false }
        var agree = 0
        for index in 0..<count where TextWords.key(old[index]) == TextWords.key(new[index]) { agree += 1 }
        return agree * 2 < count
    }

    /// Nối `words` sau `head`, bỏ phần chồng (đầu `words` khớp một đoạn trong đuôi `head`).
    static func merge(_ head: [String], _ words: [String]) -> [String] {
        guard !head.isEmpty else { return words }
        guard !words.isEmpty else { return head }
        let h = head.map(TextWords.key)
        let w = words.map(TextWords.key)
        for start in max(0, h.count - searchWords)..<h.count {
            let length = min(h.count - start, w.count)
            guard Array(h[start..<(start + length)]) == Array(w[0..<length]) else { continue }
            // Chồng một từ chỉ tính khi là từ cuối (tránh khớp nhầm từ thông dụng giữa câu).
            guard length >= 2 || start == h.count - 1 else { continue }
            if start + length < h.count { return head }
            return Array(head[..<start]) + words
        }
        return head + words
    }
}
