import ComposeAssistant
import CoreModel
import Foundation
import Importers
import LibraryStore
import LiveCaption
import Observation

/// Tab "Nội dung" của Trợ lý soạn (T1.26 mục 4.2b, nút "Trình bày bằng AI…" của ô Soạn nhanh): dán chữ thô (thông
/// báo, dàn ý bài giảng), Hệ thống chia trang theo luật ngay; bấm AI (Claude Sonnet 5.5) để đặt tiêu đề, gom ý, rút gọn
/// câu. Bộ trình chiếu chỉ đổi khi bấm Áp dụng; AI lỗi thì bản theo luật vẫn dùng được.
@MainActor @Observable final class ContentAssistantModel {
    /// Bộ Nội dung sẽ nhận bản nháp.
    private(set) var targetID: UUID?
    private(set) var text = ""
    /// Bản nháp theo luật mới nhất.
    private(set) var rulesDraft = ContentDraft(sections: [], origin: .rules)
    /// Bản nháp đang hiện và sẽ được áp dụng.
    private(set) var draft = ContentDraft(sections: [], origin: .rules)
    private(set) var aiState: ComposeAssistantModel.AIState = .idle
    private(set) var isComposing = false
    private(set) var timedOut = false
    private(set) var hasAIKey = false
    private(set) var lastCostUSD: Double?

    @ObservationIgnored private var options = ContentComposeOptions()
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var composeTask: Task<Void, Never>?
    @ObservationIgnored private var aiTask: Task<Void, Never>?
    @ObservationIgnored private lazy var arranger = BilingualArranger(
        transport: URLSessionTransport(), secrets: KeychainSecrets())

    /// Chuẩn bị cho một lần mở. Cùng bộ với lần trước thì giữ chữ đang dán; bộ khác thì nạp chữ hiện có của bộ.
    func prepare(targetID: UUID, presentation: Presentation?, maxLines: Int) {
        options = ContentComposeOptions(maxLinesPerSlide: maxLines)
        if targetID != self.targetID || text.isEmpty {
            stopAI()
            self.targetID = targetID
            text = presentation.map(ContentText.render) ?? ""
            if text.allSatisfy(\.isWhitespace) { text = "" }
            aiState = .idle
        }
        refreshKey()
        schedule(delay: false)
    }

    func refreshKey() {
        Task { [weak self] in
            let present = await KeychainSecrets.value("anthropic") != nil
            self?.hasAIKey = present
        }
    }

    func setText(_ text: String) {
        guard text != self.text else { return }
        self.text = text
        stopAI()
        schedule(delay: true)
    }

    private func schedule(delay: Bool) {
        generation &+= 1
        let current = generation
        let text = text
        let options = options
        composeTask?.cancel()
        isComposing = true
        composeTask = Task { [weak self] in
            if delay {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
            }
            let result = await ComposeDeadline.run(seconds: ComposeAssistantModel.composeDeadline) {
                ContentComposer.compose(text, options: options)
            }
            guard !Task.isCancelled, let self, self.generation == current else { return }
            self.isComposing = false
            guard let result else {
                self.timedOut = true
                return
            }
            self.timedOut = false
            self.rulesDraft = result
            if self.aiState != .running { self.draft = result }
            if case .done = self.aiState { self.aiState = .idle }
        }
    }

    // MARK: - AI

    var canArrangeWithAI: Bool {
        hasAIKey && rulesDraft.pageCount > 0 && aiState != .running && !isComposing
    }

    func arrangeWithAI() {
        guard canArrangeWithAI else { return }
        let text = text
        let options = options
        let current = generation
        let arranger = arranger
        aiState = .running
        aiTask = Task { [weak self] in
            do {
                let result = try await arranger.arrangeContent(text, options: options)
                guard let self, !Task.isCancelled, self.generation == current else { return }
                self.draft = result.draft
                self.lastCostUSD = result.usage.costUSD
                self.aiState = .done(changedPages: result.draft.pageCount)
            } catch is CancellationError {
                guard let self, self.generation == current else { return }
                if self.aiState == .running { self.aiState = .idle }
            } catch {
                let usage = await arranger.lastUsage
                guard let self, self.generation == current, self.aiState == .running else { return }
                if let usage { self.lastCostUSD = usage.costUSD }
                let failure = error as? BilingualArrangerError
                self.aiState = .failed(
                    message: failure?.message
                        ?? String(localized: "AI chưa giúp được với chữ này. Bản theo luật vẫn giữ nguyên."),
                    isFree: failure?.isFree ?? false)
            }
        }
    }

    func stopAI() {
        aiTask?.cancel()
        aiTask = nil
        if aiState == .running { aiState = .idle }
        if case .failed = aiState { aiState = .idle }
    }

    /// "Về bản theo luật".
    func revertToRules() {
        stopAI()
        draft = rulesDraft
        aiState = .idle
    }

    var costLabel: String {
        guard let cost = lastCostUSD else { return String(localized: "~300 đ") }
        let dong = Int((cost * ComposeAssistantModel.dongPerUSD / 10).rounded()) * 10
        return UIText.s("%@ đ", "\(max(dong, 10))")
    }

    /// Bỏ chữ đã dán (sau khi áp dụng xong).
    func clear() {
        stopAI()
        composeTask?.cancel()
        generation &+= 1
        text = ""
        rulesDraft = ContentDraft(sections: [], origin: .rules)
        draft = rulesDraft
        aiState = .idle
        isComposing = false
        timedOut = false
    }

    func windowDidClose() {
        composeTask?.cancel()
        stopAI()
        isComposing = false
    }
}

extension AppEnvironment {
    /// Mở tab Nội dung cho bộ `presentationID`.
    func prepareContentAssistant(for presentationID: UUID) {
        flushLyrics()
        let presentation = library?.presentations[presentationID]
        let theme = content?.theme(presentation?.themeID)
        composeAssistant.tab = .content
        composeAssistant.content.prepare(
            targetID: presentationID, presentation: presentation,
            maxLines: theme?.lyrics.maxLinesPerSlide ?? ContentComposeOptions().maxLinesPerSlide)
    }

    /// Bộ của tab Nội dung đang lên màn và trình soạn không giữ Live: chưa áp dụng thẳng được.
    var contentTargetIsOnAir: Bool {
        guard let id = composeAssistant.content.targetID, let show, let content else { return false }
        guard !presentationEditing.holdsLive else { return false }
        return show.state.presentationsOnAir(provider: content).contains(id)
    }

    var contentTargetIsMissing: Bool {
        guard let id = composeAssistant.content.targetID else { return true }
        return library?.presentations[id] == nil
    }

    /// "Áp dụng": thay chữ của bộ bằng bản nháp (trang ảnh, video giữ nguyên), một bước hoàn tác. `true` khi đã áp.
    @discardableResult func applyContentAssistant() -> Bool {
        let model = composeAssistant.content
        guard let id = model.targetID, model.draft.pageCount > 0, model.aiState != .running else { return false }
        guard !contentTargetIsOnAir, library?.presentations[id] != nil else { return false }
        openEditor(id)
        guard editingPresentation?.id == id else { return false }
        let text = model.draft.text
        editPresentation(String(localized: "Áp dụng từ Trợ lý soạn")) { presentation in
            presentation = ContentText.merge(text, into: presentation)
        }
        model.clear()
        return true
    }
}
