import CoreModel
import Foundation
import Importers
import LiveCaption

// Phần thuần của cửa sổ Trợ lý soạn (TA.2 PR 3): trang để vẽ, sửa một trang, dựng văn bản từ hai ô dán, áp dụng.
// Ứng dụng chỉ giữ trạng thái và vẽ; mọi biến đổi bản nháp nằm ở đây để test được trên Linux.

/// Một trang của bản nháp, sẵn để vẽ như màn LED: lời chính (Việt) trên, lời dịch (Anh) dưới.
public struct LyricsDraftPage: Sendable, Hashable, Identifiable {
    public var ref: LyricsDraft.PageRef
    /// Số thứ tự trong cả bản nháp, đếm từ 1.
    public var number: Int
    public var main: String
    /// Rỗng khi trang không song ngữ.
    public var translation: String
    /// Lý do cần xem lại ("Tiếng Anh ngắt khác chỗ", "Dòng quá dài, 46 ký tự"), hoặc `nil`.
    public var reason: String?
    /// Trang AI đã đổi so với bản theo luật.
    public var aiChanged: Bool

    public var id: LyricsDraft.PageRef { ref }
}

/// Một đoạn của bản nháp với các trang của nó.
public struct LyricsDraftPageGroup: Sendable, Hashable, Identifiable {
    public var section: Int
    public var label: GroupLabel
    public var name: String
    public var pages: [LyricsDraftPage]

    public var id: Int { section }
}

extension LyricsDraft {
    /// Các trang theo đoạn, kèm lý do cần xem lại theo `options` (số dòng, số ký tự mỗi dòng).
    public func pageGroups(options: LyricsComposeOptions) -> [LyricsDraftPageGroup] {
        let options = options.validated
        let changed = Set(aiChangedPages)
        var number = 0
        return lyrics.sections.enumerated().map { sectionIndex, section in
            let pages = section.slides.enumerated().map { pageIndex, text -> LyricsDraftPage in
                number += 1
                let unit = PageUnit(text: text)
                let ref = PageRef(section: sectionIndex, page: pageIndex)
                return LyricsDraftPage(
                    ref: ref, number: number, main: unit.main.joined(separator: "\n"),
                    translation: unit.translation.joined(separator: "\n"),
                    reason: Self.reviewReason(unit, bilingual: isBilingual, options: options),
                    aiChanged: changed.contains(ref))
            }
            return LyricsDraftPageGroup(
                section: sectionIndex, label: section.label, name: LyricsText.labelName(section.label), pages: pages)
        }
    }

    /// Số trang cần xem lại.
    public func reviewCount(options: LyricsComposeOptions) -> Int {
        pageGroups(options: options).reduce(0) { $0 + $1.pages.filter { $0.reason != nil }.count }
    }

    /// Tổng số trang.
    public var pageCount: Int { lyrics.sections.reduce(0) { $0 + $1.slides.count } }

    static func reviewReason(_ unit: PageUnit, bilingual: Bool, options: LyricsComposeOptions) -> String? {
        let hasTranslation = !unit.translation.isEmpty
        let limit = hasTranslation ? max(1, options.maxLinesPerSlide / 2) : options.maxLinesPerSlide
        if bilingual, !unit.main.isEmpty, !hasTranslation {
            return UIText.t("Thiếu lời tiếng Anh")
        }
        if hasTranslation, !unit.main.isEmpty, unit.main.count != unit.translation.count {
            return UIText.t("Tiếng Anh ngắt khác chỗ")
        }
        if unit.main.count > limit || unit.translation.count > limit {
            return UIText.s("Quá %@ dòng mỗi thứ tiếng", "\(limit)")
        }
        let longestMain = unit.main.map(\.count).max() ?? 0
        let longestTranslation = unit.translation.map(\.count).max() ?? 0
        let mainWidth = options.characterLimit(translation: false)
        let translationWidth = options.characterLimit(translation: true)
        if mainWidth > 0, longestMain > mainWidth {
            return UIText.s("Dòng quá dài, %@ ký tự", "\(longestMain)")
        }
        if translationWidth > 0, longestTranslation > translationWidth {
            return UIText.s("Dòng quá dài, %@ ký tự", "\(longestTranslation)")
        }
        return nil
    }

    // MARK: - Sửa một trang

    /// Lời chính và lời dịch của một trang, hoặc `nil` khi không có trang đó.
    public func page(_ ref: PageRef) -> (main: String, translation: String)? {
        guard let text = slideText(ref) else { return nil }
        let unit = PageUnit(text: text)
        return (unit.main.joined(separator: "\n"), unit.translation.joined(separator: "\n"))
    }

    /// Thay chữ một trang. Cả hai ô rỗng thì bỏ trang (đoạn còn ít nhất một trang thì mới bỏ).
    public func replacingPage(_ ref: PageRef, main: String, translation: String) -> LyricsDraft {
        guard slideText(ref) != nil else { return self }
        var draft = self
        let mainLines = LyricsText.cleanLines(main).filter { $0 != BilingualLyrics.separator }
        let translationLines = LyricsText.cleanLines(translation).filter { $0 != BilingualLyrics.separator }
        if mainLines.isEmpty, translationLines.isEmpty {
            guard lyrics.sections[ref.section].slides.count > 1 else { return self }
            draft.lyrics.sections[ref.section].slides.remove(at: ref.page)
            draft.forgetAIMarks(from: ref)
            return draft
        }
        draft.lyrics.sections[ref.section].slides[ref.page] = Self.pageText(
            main: mainLines, translation: translationLines)
        draft.aiChangedPages.removeAll { $0 == ref }
        return draft
    }

    /// "Tách trang": nửa đầu các dòng ở lại, nửa sau thành trang mới ngay sau. Không đủ hai dòng thì giữ nguyên.
    public func splittingPage(_ ref: PageRef) -> LyricsDraft {
        guard let text = slideText(ref) else { return self }
        let unit = PageUnit(text: text)
        guard unit.main.count >= 2 || unit.translation.count >= 2 else { return self }
        let mainCut = (unit.main.count + 1) / 2
        let translationCut = (unit.translation.count + 1) / 2
        let first = Self.pageText(
            main: Array(unit.main.prefix(mainCut)), translation: Array(unit.translation.prefix(translationCut)))
        let second = Self.pageText(
            main: Array(unit.main.dropFirst(mainCut)), translation: Array(unit.translation.dropFirst(translationCut)))
        var draft = self
        draft.lyrics.sections[ref.section].slides[ref.page] = first
        draft.lyrics.sections[ref.section].slides.insert(second, at: ref.page + 1)
        draft.forgetAIMarks(from: ref)
        return draft
    }

    /// Có trang sau trong cùng đoạn để gộp.
    public func canMergeWithNext(_ ref: PageRef) -> Bool {
        slideText(ref) != nil && slideText(PageRef(section: ref.section, page: ref.page + 1)) != nil
    }

    /// "Gộp với trang sau" trong cùng đoạn: lời chính nối lời chính, lời dịch nối lời dịch.
    public func mergingPageWithNext(_ ref: PageRef) -> LyricsDraft {
        let next = PageRef(section: ref.section, page: ref.page + 1)
        guard let text = slideText(ref), let nextText = slideText(next) else { return self }
        let first = PageUnit(text: text)
        let second = PageUnit(text: nextText)
        var draft = self
        draft.lyrics.sections[ref.section].slides[ref.page] = Self.pageText(
            main: first.main + second.main, translation: first.translation + second.translation)
        draft.lyrics.sections[ref.section].slides.remove(at: next.page)
        draft.forgetAIMarks(from: ref)
        return draft
    }

    private func slideText(_ ref: PageRef) -> String? {
        guard lyrics.sections.indices.contains(ref.section) else { return nil }
        let slides = lyrics.sections[ref.section].slides
        guard slides.indices.contains(ref.page) else { return nil }
        return slides[ref.page]
    }

    /// Trang trong cùng đoạn từ `ref` trở đi đã đổi chỗ: bỏ nhãn "AI đã sửa" của chúng.
    private mutating func forgetAIMarks(from ref: PageRef) {
        aiChangedPages.removeAll { $0.section == ref.section && $0.page >= ref.page }
    }

    static func pageText(main: [String], translation: [String]) -> String {
        guard !translation.isEmpty else { return main.joined(separator: "\n") }
        // K12: trang chỉ còn lời dịch vẫn giữ dòng `//`, để lời dịch không thành lời chính.
        guard !main.isEmpty else { return ([BilingualLyrics.separator] + translation).joined(separator: "\n") }
        return (main + [BilingualLyrics.separator] + translation).joined(separator: "\n")
    }

    // MARK: - Thứ tự hát

    /// Tên các đoạn theo thứ tự hát: thứ tự gợi ý khi `suggested` và có gợi ý, không thì thứ tự của văn bản.
    public func orderNames(suggested: Bool) -> [String] {
        let order = suggested ? (suggestedOrder ?? lyrics.order) : lyrics.order
        return order.compactMap { index in
            lyrics.sections.indices.contains(index) ? LyricsText.labelName(lyrics.sections[index].label) : nil
        }
    }
}

/// Văn bản đưa vào `LyricsComposer` từ các ô dán của cửa sổ Trợ lý soạn.
public enum ComposeSourceText {
    /// Hai ô riêng: lời Việt, rồi một dòng `//` giữa hai dòng trống, rồi lời Anh (dạng song ngữ cả bài mà luật đã
    /// nhận). Ô Anh trống thì chỉ lời Việt.
    public static func twoBoxes(vietnamese: String, english: String) -> String {
        guard !english.allSatisfy(\.isWhitespace) else { return vietnamese }
        guard !vietnamese.allSatisfy(\.isWhitespace) else { return english }
        return vietnamese + "\n\n" + BilingualLyrics.separator + "\n\n" + english
    }

    /// Một ô lẫn hai thứ tiếng mà không có dòng `//`: trong mỗi khối (cách nhau dòng trống), các dòng tiếng Anh ở
    /// cuối khối, sau ít nhất một dòng tiếng Việt, được tách bằng một dòng `//`. Dòng nhãn đầu khối giữ nguyên.
    /// Có dòng `//` sẵn thì trả nguyên. `changed` cho biết Hệ thống đã tách khối nào chưa.
    public static func separatingLanguages(_ text: String) -> (text: String, changed: Bool) {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(
            separator: "\n", omittingEmptySubsequences: false
        ).map(String.init)
        guard lines.count <= ComposeLimits.maxLines * 2,
            !lines.contains(where: { $0.trimmingCharacters(in: .whitespaces) == BilingualLyrics.separator })
        else { return (text, false) }
        var result: [String] = []
        var block: [String] = []
        var changed = false
        func flush() {
            let split = separate(block)
            changed = changed || split.count != block.count
            result += split
            block = []
        }
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                flush()
                result.append(line)
            } else {
                block.append(line)
            }
        }
        flush()
        return changed ? (result.joined(separator: "\n"), true) : (text, false)
    }

    private static func separate(_ block: [String]) -> [String] {
        let isLabel: (String) -> Bool = { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("["), trimmed.hasSuffix("]") { return true }
            let bare = trimmed.hasSuffix(":") ? String(trimmed.dropLast()) : trimmed
            return LyricsText.knownLabel(bare) != nil
        }
        let start = block.first.map(isLabel) == true ? 1 : 0
        let content = Array(block.dropFirst(start))
        guard content.count >= 2 else { return block }
        let vietnamese = content.map { ClaudeTranslator.isMostlyVietnamese($0) }
        guard let lastVietnamese = vietnamese.lastIndex(of: true), lastVietnamese + 1 < content.count else {
            return block
        }
        let tail = content[(lastVietnamese + 1)...]
        // Đuôi phải có chữ cái Latinh (không phải dòng số hay dấu câu).
        guard tail.allSatisfy({ $0.contains(where: \.isLetter) }) else { return block }
        return Array(block.prefix(start)) + Array(content[...lastVietnamese]) + [BilingualLyrics.separator]
            + Array(tail)
    }
}

/// Áp bản nháp vào bài hát (TA.2 mục 6 điểm 3).
public enum ComposeApply {
    /// Lời sẽ áp: thứ tự hát gợi ý thay thứ tự của văn bản khi `useSuggestedOrder`; `title` không rỗng thì thay tên.
    public static func lyrics(_ draft: LyricsDraft, title: String?, useSuggestedOrder: Bool) -> ParsedLyrics {
        var lyrics = draft.lyrics
        if useSuggestedOrder, let order = draft.suggestedOrder,
            order.allSatisfy({ lyrics.sections.indices.contains($0) })
        {
            lyrics.order = order
            lyrics.hasExplicitOrder = true
        }
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty { lyrics.title = trimmed }
        return lyrics
    }

    /// Bài mới từ bản nháp.
    public static func makePresentation(
        _ draft: LyricsDraft, title: String?, useSuggestedOrder: Bool, fallbackTitle: String, now: Date
    ) -> Presentation {
        lyrics(draft, title: title, useSuggestedOrder: useSuggestedOrder).makePresentation(
            fallbackTitle: fallbackTitle, now: now)
    }

    /// Hợp nhất bản nháp vào bài có sẵn (giữ mã trang, nền, ghi chú như `LyricsMerge`). Thông tin bài (số, tác giả,
    /// bản quyền, tông) bản nháp không có thì giữ của bài, không xoá.
    public static func merge(
        _ draft: LyricsDraft, into presentation: Presentation, title: String?, useSuggestedOrder: Bool
    ) -> Presentation {
        var lyrics = lyrics(draft, title: title, useSuggestedOrder: useSuggestedOrder)
        if let song = presentation.song {
            if (lyrics.number ?? "").isEmpty { lyrics.number = song.number }
            if lyrics.authors.isEmpty { lyrics.authors = song.authors }
            if (lyrics.copyright ?? "").isEmpty { lyrics.copyright = song.copyright }
            if (lyrics.key ?? "").isEmpty { lyrics.key = song.key }
        }
        return LyricsMerge.merge(lyrics, into: presentation)
    }
}

/// Chạy một việc đồng bộ ở nền với thời hạn (TA.2 mục 6 điểm 1). Hết hạn thì trả `nil` ngay; việc vẫn chạy tới xong
/// ở nền (lõi có giới hạn đầu vào nên luôn xong), kết quả muộn bị bỏ.
///
/// Việc và đồng hồ chạy trên hàng đợi GCD, không chiếm luồng của bể luồng Swift Concurrency: bể bận (nhiều việc nặng
/// cùng lúc) thì thời hạn vẫn đúng giờ.
public enum ComposeDeadline {
    public static func run<Value: Sendable>(
        seconds: Double, _ work: @escaping @Sendable () -> Value
    ) async -> Value? {
        let once = ResumeOnce<Value>()
        return await withCheckedContinuation { (continuation: CheckedContinuation<Value?, Never>) in
            once.set(continuation)
            DispatchQueue.global(qos: .userInitiated).async { once.resume(work()) }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + max(0, seconds)) {
                once.resume(nil)
            }
        }
    }
}

/// Continuation chỉ được tiếp tục một lần, ai tới trước thắng. `set` luôn chạy trước khi hai việc nền bắt đầu.
private final class ResumeOnce<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value?, Never>?

    func set(_ continuation: CheckedContinuation<Value?, Never>) {
        lock.withLock { self.continuation = continuation }
    }

    func resume(_ value: Value?) {
        let continuation = lock.withLock {
            let current = self.continuation
            self.continuation = nil
            return current
        }
        continuation?.resume(returning: value)
    }
}

extension PlanDraft {
    /// Trước khi Áp dụng (TA.2 mục 7): dòng bài hát đã khớp mà bài không còn trong thư viện thành "Chưa khớp", để
    /// chương trình không có mục trỏ tới bài đã mất.
    public func droppingMissingSongs(existing: Set<UUID>) -> PlanDraft {
        var draft = self
        for index in draft.rows.indices {
            guard case .song(let query, let number, let match?, let candidates) = draft.rows[index].content,
                !existing.contains(match.id)
            else { continue }
            let kept = candidates.filter { existing.contains($0.entry.id) }
            draft.rows[index].content = .song(query: query, number: number, match: nil, candidates: kept)
            draft.rows[index].status = .unmatched
        }
        return draft
    }
}
