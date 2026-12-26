import ComposeAssistant
import CoreModel
import Foundation
import Importers
import LibraryStore
import LiveCaption
import Observation

/// Trạng thái cửa sổ Trợ lý soạn (TA.2 PR 3, mẫu `design/compose-assistant.html`): chữ đang dán, tuỳ chọn, bản nháp
/// theo luật, bản nháp đang hiện (theo luật, của AI, hoặc đã sửa tay) và lớp AI "Sắp song ngữ bằng AI".
///
/// Luật chạy ở nền sau khi dừng gõ 300 ms, thời hạn 2 giây, lần chạy cũ bị huỷ và kết quả cũ về sau bị bỏ. AI chỉ chạy
/// khi bạn bấm. Không có gì ở đây chạm đường trình chiếu; thư viện chỉ đổi khi bạn bấm Áp dụng.
@MainActor @Observable final class ComposeAssistantModel {
    /// Áp dụng vào đâu.
    enum Target: Equatable {
        case newSong
        case presentation(UUID)
    }

    /// Tab của cửa sổ.
    enum Tab: Hashable, Sendable {
        case lyrics
        case plan
        /// Bộ Nội dung (T1.26): chữ thô thành trang.
        case content
    }

    enum SourceMode: Hashable, Sendable {
        /// Hai ô: lời Việt và lời Anh.
        case twoBoxes
        /// Một ô lẫn hai thứ tiếng.
        case mixed
    }

    enum AIState: Equatable {
        case idle
        case running
        case done(changedPages: Int)
        case failed(message: String, isFree: Bool)
    }

    /// Tỉ giá cố định để hiện chi phí bằng đồng (khoảng 0,02 USD một bài là khoảng 500 đồng).
    static let dongPerUSD = 25_000.0
    /// Thời hạn của một lần chạy luật.
    static let composeDeadline = 2.0

    var tab: Tab = .lyrics
    /// Tab "Chương trình".
    let plan = PlanAssistantModel()
    /// Tab "Nội dung".
    let content = ContentAssistantModel()
    private(set) var target: Target = .newSong
    private(set) var mode: SourceMode = .twoBoxes
    private(set) var vietnamese = ""
    private(set) var english = ""
    private(set) var mixed = ""
    /// Tên bài; rỗng thì giữ tên đang có (bài đang mở) hoặc lấy từ dòng "Tiêu đề:" (bài mới).
    var title = ""
    /// Số dòng mỗi trang bạn chọn (mỗi thứ tiếng khi song ngữ); `nil` là trang gọn 2 dòng (không quá mẫu).
    private(set) var linesSetting: Int?
    /// Dùng thứ tự hát gợi ý khi Áp dụng.
    var useSuggestedOrder = true

    /// Bản nháp theo luật mới nhất.
    private(set) var rulesDraft = LyricsDraft()
    /// Bản nháp đang hiện và sẽ được áp dụng.
    private(set) var draft = LyricsDraft()
    private(set) var aiState: AIState = .idle
    /// Một ô lẫn hai thứ tiếng: Hệ thống đã tự tách lời Anh.
    private(set) var separatedLanguages = false
    /// Lần chạy luật gần nhất quá thời hạn.
    private(set) var timedOut = false
    private(set) var isComposing = false
    /// Có khoá `anthropic` trong Keychain (khoá chung với phiên dịch).
    private(set) var hasAIKey = false
    /// Chi phí thật của lần gọi AI gần nhất có trả lời, USD.
    private(set) var lastCostUSD: Double?

    /// Trang đang mở ô sửa.
    private(set) var selectedPage: LyricsDraft.PageRef?
    var editMain = ""
    var editTranslation = ""

    /// Số dòng mỗi trang của mẫu.
    private(set) var themeMaxLines = LyricsText.defaultMaxLinesPerSlide
    /// Số ký tự mỗi dòng nên có (mặc định của lõi khi chưa đo được mẫu).
    private(set) var maxCharactersPerLine = LyricsComposeOptions().maxCharactersPerLine

    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var composeTask: Task<Void, Never>?
    @ObservationIgnored private var aiTask: Task<Void, Never>?
    @ObservationIgnored private lazy var arranger = BilingualArranger(
        transport: URLSessionTransport(), secrets: KeychainSecrets())

    // MARK: - Mở

    /// Chuẩn bị cho một lần mở cửa sổ. Cùng đích với lần trước thì giữ chữ đang dán (lỡ tay đóng không mất); đích mới
    /// là bài có sẵn thì nạp lời của bài vào ô "Một ô lẫn hai thứ tiếng" để sắp lại được ngay.
    func prepare(target: Target, presentation: Presentation?, themeMaxLines: Int) {
        tab = .lyrics
        self.themeMaxLines = max(1, themeMaxLines)
        if target != self.target || isBlank {
            stopAI()
            self.target = target
            selectedPage = nil
            linesSetting = nil
            useSuggestedOrder = true
            if let presentation {
                mode = .mixed
                mixed = LyricsText.render(presentation)
                vietnamese = ""
                english = ""
                title = presentation.title
            } else {
                mode = .twoBoxes
                mixed = ""
                vietnamese = ""
                english = ""
                title = ""
            }
        }
        refreshKey()
        scheduleCompose(delay: false)
    }

    private var isBlank: Bool {
        vietnamese.isEmpty && english.isEmpty && mixed.isEmpty
    }

    /// Đọc Keychain ở nền.
    func refreshKey() {
        Task { [weak self] in
            let present = await KeychainSecrets.value("anthropic") != nil
            self?.hasAIKey = present
        }
    }

    // MARK: - Chữ dán, tuỳ chọn

    func setVietnamese(_ text: String) {
        guard text != vietnamese else { return }
        vietnamese = text
        sourceDidChange()
    }

    func setEnglish(_ text: String) {
        guard text != english else { return }
        english = text
        sourceDidChange()
    }

    func setMixed(_ text: String) {
        guard text != mixed else { return }
        mixed = text
        sourceDidChange()
    }

    func setMode(_ mode: SourceMode) {
        guard mode != self.mode else { return }
        // Đổi cách dán thì mang chữ sang: hai ô nối thành một ô, một ô thì vào ô Việt.
        if mode == .mixed, mixed.isEmpty {
            mixed = ComposeSourceText.twoBoxes(vietnamese: vietnamese, english: english)
        } else if mode == .twoBoxes, vietnamese.isEmpty, english.isEmpty {
            vietnamese = mixed
        }
        self.mode = mode
        sourceDidChange()
    }

    func setLines(_ lines: Int) {
        linesSetting = min(max(lines, 1), 6)
        sourceDidChange(delay: false)
    }

    /// Chữ hay tuỳ chọn đổi: bỏ bản AI và bản sửa tay, tính lại bản theo luật.
    private func sourceDidChange(delay: Bool = true) {
        stopAI()
        selectedPage = nil
        scheduleCompose(delay: delay)
    }

    /// Có lời dịch dự kiến: ô Anh có chữ, hoặc ô lẫn có dòng `//` hay chữ tiếng Anh tách được.
    private var expectsTranslation: Bool {
        switch mode {
        case .twoBoxes: !english.allSatisfy(\.isWhitespace) && !vietnamese.allSatisfy(\.isWhitespace)
        case .mixed: rulesDraft.isBilingual || mixed.contains("\n//")
        }
    }

    /// Số dòng mỗi trang đang dùng (mỗi thứ tiếng khi song ngữ). Mặc định là trang gọn 2 dòng như kho lời Hội Thánh
    /// (Phuoc 20/12), không quá số dòng mẫu cho phép; bạn chọn số khác ở ô "Dòng mỗi trang".
    var linesPerPage: Int {
        let themeLimit = expectsTranslation ? max(1, themeMaxLines / 2) : themeMaxLines
        return linesSetting ?? min(themeLimit, LyricsComposeOptions.compactLinesPerLanguage)
    }

    var options: LyricsComposeOptions {
        let lines = expectsTranslation ? linesPerPage * 2 : linesPerPage
        return LyricsComposeOptions(maxLinesPerSlide: lines, maxCharactersPerLine: maxCharactersPerLine)
    }

    private struct ComposeResult: Sendable {
        var draft: LyricsDraft
        var separated: Bool
    }

    private func scheduleCompose(delay: Bool) {
        generation &+= 1
        let current = generation
        let mode = mode
        let vietnamese = vietnamese
        let english = english
        let mixed = mixed
        let options = options
        composeTask?.cancel()
        isComposing = true
        composeTask = Task { [weak self] in
            if delay {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
            }
            let result = await ComposeDeadline.run(seconds: Self.composeDeadline) { () -> ComposeResult in
                switch mode {
                case .twoBoxes:
                    let text = ComposeSourceText.twoBoxes(vietnamese: vietnamese, english: english)
                    return ComposeResult(draft: LyricsComposer.compose(text, options: options), separated: false)
                case .mixed:
                    let split = ComposeSourceText.separatingLanguages(mixed)
                    return ComposeResult(
                        draft: LyricsComposer.compose(split.text, options: options), separated: split.changed)
                }
            }
            guard !Task.isCancelled, let self, self.generation == current else { return }
            self.finishCompose(result)
        }
    }

    private func finishCompose(_ result: ComposeResult?) {
        isComposing = false
        guard let result else {
            timedOut = true
            return
        }
        let wasBilingual = expectsTranslation
        timedOut = false
        rulesDraft = result.draft
        draft = result.draft
        separatedLanguages = result.separated
        // K8: bản nháp vừa về bản theo luật, dòng "AI đã sắp lại N trang" không còn đúng.
        if case .done = aiState { aiState = .idle }
        // Ô lẫn: chỉ biết có lời dịch sau khi luật chạy; số dòng mỗi trang theo mẫu đổi thì chạy lại một lần.
        if linesSetting == nil, wasBilingual != expectsTranslation {
            scheduleCompose(delay: false)
        }
    }

    // MARK: - Sắp song ngữ bằng AI

    /// Nút AI bật được: có khoá, có lời Việt, không đang chạy.
    var canArrangeWithAI: Bool {
        hasAIKey && !rulesDraft.isEmpty && aiState != .running && !isComposing
    }

    func arrangeWithAI() {
        guard canArrangeWithAI else { return }
        commitPageEdit()
        let rules = rulesDraft
        let options = options
        let mode = mode
        let vietnamese = vietnamese
        let english = english
        let current = generation
        let arranger = arranger
        aiState = .running
        selectedPage = nil
        aiTask = Task { [weak self] in
            do {
                let source = await Task.detached(priority: .userInitiated) { () -> BilingualSource in
                    mode == .twoBoxes
                        ? BilingualSource(vietnamese: vietnamese, english: english, options: options)
                        : BilingualSource(draft: rules)
                }.value
                try Task.checkCancellation()
                let result = try await arranger.arrange(source, rules: rules, options: options)
                guard let self else { return }
                // K8: lời đã đổi (bài mới ⌥⌘N, sửa chữ) trong lúc AI chạy: không áp kết quả cũ, nhưng vẫn ghi tiền đã
                // tốn và tắt thanh "AI đang đọc".
                guard !Task.isCancelled, self.generation == current else {
                    self.lastCostUSD = result.usage.costUSD
                    if self.aiState == .running { self.aiState = .idle }
                    return
                }
                self.draft = result.draft
                self.lastCostUSD = result.usage.costUSD
                self.aiState = .done(changedPages: result.draft.aiChangedPages.count)
            } catch is CancellationError {
                guard let self, self.generation == current else { return }
                if self.aiState == .running { self.aiState = .idle }
            } catch {
                let usage = await arranger.lastUsage
                guard let self, self.aiState == .running else { return }
                guard self.generation == current else {
                    self.aiState = .idle
                    return
                }
                if let usage { self.lastCostUSD = usage.costUSD }
                let failure = error as? BilingualArrangerError
                self.aiState = .failed(
                    message: failure?.message
                        ?? String(localized: "AI chưa giúp được với văn bản này. Bản theo luật vẫn giữ nguyên."),
                    isFree: failure?.isFree ?? false)
            }
        }
    }

    /// "Dừng": huỷ lời gọi, giữ bản đang hiện.
    func stopAI() {
        aiTask?.cancel()
        aiTask = nil
        if aiState == .running { aiState = .idle }
        if case .failed = aiState { aiState = .idle }
    }

    /// "Về bản theo luật".
    func revertToRules() {
        stopAI()
        selectedPage = nil
        draft = rulesDraft
        aiState = .idle
    }

    /// Chi phí hiện cạnh nút: chi phí thật lần trước, hoặc ước tính.
    var costLabel: String {
        guard let cost = lastCostUSD else { return String(localized: "~500 đ") }
        let dong = Int((cost * Self.dongPerUSD / 10).rounded()) * 10
        return UIText.s("%@ đ", "\(max(dong, 10))")
    }

    // MARK: - Sửa một trang

    func select(_ ref: LyricsDraft.PageRef?) {
        commitPageEdit()
        selectedPage = ref
        guard let ref, let page = draft.page(ref) else {
            selectedPage = nil
            return
        }
        editMain = page.main
        editTranslation = page.translation
    }

    /// Ghi chữ ô sửa vào bản nháp đang hiện.
    func commitPageEdit() {
        guard let ref = selectedPage, let page = draft.page(ref) else { return }
        guard page.main != editMain || page.translation != editTranslation else { return }
        draft = draft.replacingPage(ref, main: editMain, translation: editTranslation)
        if draft.page(ref) == nil { selectedPage = nil }
    }

    func splitSelectedPage() {
        commitPageEdit()
        guard let ref = selectedPage else { return }
        draft = draft.splittingPage(ref)
        select(ref)
    }

    func mergeSelectedPage() {
        commitPageEdit()
        guard let ref = selectedPage else { return }
        draft = draft.mergingPageWithNext(ref)
        select(ref)
    }

    /// Bỏ chữ đã dán (sau khi áp dụng xong).
    func clear() {
        stopAI()
        composeTask?.cancel()
        generation &+= 1
        vietnamese = ""
        english = ""
        mixed = ""
        title = ""
        selectedPage = nil
        rulesDraft = LyricsDraft()
        draft = LyricsDraft()
        aiState = .idle
        separatedLanguages = false
        timedOut = false
        isComposing = false
    }

    /// Cửa sổ đóng: dừng AI và lần chạy luật đang chờ; chữ dán vẫn giữ.
    func windowDidClose() {
        commitPageEdit()
        plan.windowDidClose()
        content.windowDidClose()
        stopAI()
        selectedPage = nil
    }
}

// MARK: - Mở và áp dụng

extension AppEnvironment {
    /// Mở Trợ lý soạn cho bài `presentationID`, hoặc cho một bài mới khi `nil`.
    func prepareComposeAssistant(for presentationID: UUID?) {
        flushLyrics()
        let presentation = presentationID.flatMap { library?.presentations[$0] }
        let target: ComposeAssistantModel.Target = presentation.map { .presentation($0.id) } ?? .newSong
        let theme = content?.theme(presentation?.themeID)
        composeAssistant.prepare(
            target: target, presentation: presentation,
            themeMaxLines: theme?.lyrics.maxLinesPerSlide ?? LyricsText.defaultMaxLinesPerSlide)
    }

    /// Bài của Trợ lý soạn đang lên màn và trình soạn không giữ Live: chưa áp dụng thẳng được.
    var composeTargetIsOnAir: Bool {
        guard case .presentation(let id) = composeAssistant.target, let show, let content else { return false }
        guard !presentationEditing.holdsLive else { return false }
        return show.state.presentationsOnAir(provider: content).contains(id)
    }

    /// Bài đích không còn trong thư viện.
    var composeTargetIsMissing: Bool {
        guard case .presentation(let id) = composeAssistant.target else { return false }
        return library?.presentations[id] == nil
    }

    /// "Áp dụng": bài mới thì lưu rồi mở trong Soạn thảo; bài đang mở thì hợp nhất thành một bước hoàn tác.
    /// `true` khi đã áp dụng.
    @discardableResult func applyComposeAssistant() -> Bool {
        let model = composeAssistant
        model.commitPageEdit()
        let draft = model.draft
        guard !draft.isEmpty, library != nil, model.aiState != .running else { return false }
        switch model.target {
        case .newSong:
            return saveComposeAsNewSong()
        case .presentation(let id):
            guard !composeTargetIsOnAir, library?.presentations[id] != nil else { return false }
            openEditor(id)
            guard editingPresentation?.id == id else { return false }
            let title = model.title
            let suggested = model.useSuggestedOrder
            editPresentation(String(localized: "Áp dụng lời từ Trợ lý soạn")) { presentation in
                presentation = ComposeApply.merge(
                    draft, into: presentation, title: title, useSuggestedOrder: suggested)
            }
            model.clear()
            return true
        }
    }

    /// "Lưu thành bài mới" (và Áp dụng của bài mới): lưu bản nháp thành bài hát mới rồi mở trong Soạn thảo.
    @discardableResult func saveComposeAsNewSong() -> Bool {
        let model = composeAssistant
        model.commitPageEdit()
        guard let library, !model.draft.isEmpty, model.aiState != .running else { return false }
        var title = model.title
        if case .presentation(let id) = model.target, let old = library.presentations[id],
            title.trimmingCharacters(in: .whitespacesAndNewlines) == old.title
        {
            title = old.title + String(localized: " (bản mới)")
        }
        let song = ComposeApply.makePresentation(
            model.draft, title: title, useSuggestedOrder: model.useSuggestedOrder,
            fallbackTitle: String(localized: "Bài hát mới"),
            now: Date())
        library.save(song)
        openEditor(song.id)
        requestEdit(song.id)
        model.clear()
        return true
    }
}
