import AVFoundation
import AppKit
import CoreModel
import Foundation
import LiveCaption
import Scripture
import os

private let interpretationLog = Logger(subsystem: "app.trinhchieu", category: "Interpretation")

/// Chiều dịch chọn ở menu Phiên dịch.
enum InterpretationDirection: String, CaseIterable, Identifiable {
    case vietnameseToEnglish
    case englishToVietnamese
    case both

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vietnameseToEnglish: "Việt sang Anh"
        case .englishToVietnamese: "Anh sang Việt"
        case .both: "Hai chiều"
        }
    }

    var spoken: [CaptionLanguage] {
        switch self {
        case .vietnameseToEnglish: [.vietnamese]
        case .englishToVietnamese: [.english]
        case .both: [.vietnamese, .english]
        }
    }

    /// Ngôn ngữ phụ đề của từng đầu ra.
    var outputs: [OutputTarget: String] {
        switch self {
        case .vietnameseToEnglish: [.program: "en", .broadcast: "en", .stage: "en"]
        case .englishToVietnamese: [.program: "vi", .broadcast: "vi", .stage: "vi"]
        case .both: CaptionState.defaultLanguages
        }
    }
}

/// Bật, Tắt phiên dịch AI trực tiếp (bản tối giản cho buổi nhóm thử 2026-12-03): micrô mặc định → Gemini Live →
/// lớp chốt sớm → dịch bằng Claude → khung phụ đề vào lõi qua `updateCaptions`. Lỗi mạng, khoá hay micrô chỉ hiện ở
/// dòng tình trạng của menu, không làm treo hay dừng phần trình chiếu.
@MainActor @Observable final class InterpretationController {
    private(set) var isRunning = false
    private(set) var status = "Đang tắt"
    var direction = InterpretationDirection.vietnameseToEnglish {
        didSet {
            guard direction != oldValue, isRunning, let environment else { return }
            stop()
            start(environment)
        }
    }

    @ObservationIgnored private weak var environment: AppEnvironment?
    @ObservationIgnored private var engine: InterpretationEngine?
    @ObservationIgnored private var translator: ClaudeTranslator?
    @ObservationIgnored private var capture: MicrophoneCapture?
    @ObservationIgnored private var feeder: Task<Void, Never>?
    /// Theo dõi trang đang chiếu để đưa bối cảnh cho bộ dịch (TP.8).
    @ObservationIgnored private var contextWatcher: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var columnFilter = ColumnFilter()
    @ObservationIgnored private var transcript: TranscriptLog?

    /// Bối cảnh buổi nhóm (chủ đề, tên riêng, thuật ngữ) của chương trình đang mở, ghép vào lời nhắc có lưu đệm của
    /// bộ dịch trên nền lời nhắc Tin Lành chung (Phuoc 2026-12-02: bối cảnh gắn với từng Chương trình). Lưu theo `id`
    /// chương trình trong cài đặt ứng dụng, không đổi định dạng tệp chương trình.
    private(set) var eventContext = ""
    /// Chương trình đang gắn bối cảnh; `nil` là chưa mở chương trình nào.
    @ObservationIgnored private var contextPlanID: UUID?
    @ObservationIgnored private var contextLoaded = false
    /// Bản cũ (một bối cảnh chung cho cả ứng dụng): chuyển cho chương trình đầu tiên mở ra mà chưa có bối cảnh.
    static let legacyEventContextKey = "interpretation.eventContext"
    static let eventContextsKey = "interpretation.eventContexts"
    /// Khoá cho lúc chưa mở chương trình nào.
    static let noPlanKey = "khong-chuong-trinh"

    /// Nạp bối cảnh của chương trình đang mở (gọi khi đổi chương trình, khi Bật, khi mở ô Bối cảnh).
    func syncEventContext(_ environment: AppEnvironment) {
        let planID = environment.activePlan?.id
        guard !contextLoaded || planID != contextPlanID else { return }
        contextLoaded = true
        contextPlanID = planID
        var stored = Self.storedContexts()
        let key = Self.contextKey(planID)
        let defaults = UserDefaults.standard
        if stored[key] == nil, planID != nil, let legacy = defaults.string(forKey: Self.legacyEventContextKey) {
            stored[key] = legacy
            defaults.set(stored, forKey: Self.eventContextsKey)
            defaults.removeObject(forKey: Self.legacyEventContextKey)
        }
        apply(stored[key] ?? "")
    }

    /// Lưu bối cảnh cho chương trình đang mở và đưa ngay vào bộ dịch.
    private func saveEventContext(_ text: String) {
        var stored = Self.storedContexts()
        stored[Self.contextKey(contextPlanID)] = text.isEmpty ? nil : text
        UserDefaults.standard.set(stored, forKey: Self.eventContextsKey)
        apply(text)
    }

    private func apply(_ text: String) {
        guard text != eventContext else { return }
        eventContext = text
        if let translator {
            let configuration = ClaudeTranslatorConfiguration(eventContext: text)
            Task { await translator.update(configuration) }
        }
    }

    private static func contextKey(_ planID: UUID?) -> String {
        planID?.uuidString ?? noPlanKey
    }

    private static func storedContexts() -> [String: String] {
        (UserDefaults.standard.dictionary(forKey: eventContextsKey) as? [String: String]) ?? [:]
    }

    /// Chốt sớm cho buổi nhóm thật (thử trên Mac 2026-12-02: mặc định ra cụm ngắn, có lúc cắt giữa câu): chờ cụm dài
    /// hơn và ổn định lâu hơn một chút, trễ thêm khoảng 0,3 giây, vẫn dưới 2,5 giây.
    static let liveLimits = DraftStabilizer.Limits(
        stableFor: 0.8, minWords: 7, maxWords: 20, maxHold: 2.1, silence: 0.7)

    func toggle(_ environment: AppEnvironment) {
        if isRunning { stop() } else { start(environment) }
    }

    func start(_ environment: AppEnvironment) {
        guard !isRunning else { return }
        self.environment = environment
        syncEventContext(environment)
        isRunning = true
        generation += 1
        let generation = self.generation
        status = "Đang kết nối"
        let direction = self.direction
        for (target, language) in direction.outputs {
            environment.send(.setCaptionLanguage(target, language))
        }
        environment.send(.setCaptionsRunning(true))
        columnFilter = ColumnFilter()
        // Hai chiều: khối Hai cột trên đầu ra chính và cửa sổ phát; một chiều thì trả về kiểu Khối.
        for target in [OutputTarget.program, .broadcast] {
            let current = environment.show?.state.captions.style(for: target)
            if direction == .both {
                environment.send(.setCaptionStyle(target, .columns))
            } else if current == .columns {
                environment.send(.setCaptionStyle(target, .block))
            }
        }

        let secrets = KeychainSecrets()
        let origin = Date()
        let transcriber = GeminiLiveTranscriber(
            secrets: secrets, connector: URLSessionWebSocketConnector(), origin: origin)
        let translator = ClaudeTranslator(
            configuration: ClaudeTranslatorConfiguration(eventContext: eventContext), secrets: secrets)
        let transcript = TranscriptLog.start(direction: direction.title, eventContext: eventContext)
        self.transcript = transcript
        let settings = InterpretationSettings(
            spokenLanguages: direction.spoken,
            outputLanguages: Dictionary(
                uniqueKeysWithValues: direction.outputs.map { ($0.key, CaptionLanguage(rawValue: $0.value)) }),
            // Phuoc 2026-12-02: không hiện lời gốc của người đang nói, chỉ hiện bản dịch.
            sameLanguagePolicy: .hide, stabilizer: Self.liveLimits)
        let engine = InterpretationEngine(
            configuration: settings.configuration(), transcriber: transcriber, translator: translator,
            scripture: NoScripture(), glossary: .standard, origin: origin,
            onFrame: { [environment, self] frame in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard environment.show?.state.captions.isRunning == true else {
                            interpretationLog.notice("Bỏ khung phụ đề: phiên phụ đề không chạy")
                            return
                        }
                        transcript?.record(frame)
                        let result = environment.send(.updateCaptions(self.columnFilter.apply(frame)))
                        interpretationLog.debug(
                            "Khung phụ đề: \(frame.lines.mapValues(\.count), privacy: .public) → \(String(describing: result), privacy: .public)"
                        )
                    }
                }
            },
            onHealth: { [self] health in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self.translationHealth(health, generation) }
                }
            },
            onUnit: { unit in transcript?.recordSource(unit.text, language: unit.language.rawValue) })
        self.engine = engine
        contextWatcher?.cancel()
        contextWatcher = Task { [weak self] in
            var lastSlide: UUID?
            var revision = 0
            while !Task.isCancelled {
                let live = environment.show?.state.live
                if live?.slideID != lastSlide {
                    lastSlide = live?.slideID
                    revision += 1
                    let context = Self.slideContext(environment, revision: revision)
                    await engine.session.update(slideContext: context)
                    interpretationLog.notice("Bối cảnh trang: \(context?.characterCount ?? 0) ký tự")
                }
                try? await Task.sleep(for: .milliseconds(300))
                if self == nil { return }
            }
        }
        self.translator = translator
        let capture = MicrophoneCapture()
        self.capture = capture

        // Bộ điều khiển và môi trường sống suốt đời ứng dụng nên giữ mạnh.
        feeder = Task { [self] in
            await transcriber.observeState { state in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self.transcriberState(state, generation) }
                }
            }
            guard await MicrophoneCapture.requestAccess() else {
                self.setStatus("Chưa được phép dùng micrô (Cài đặt hệ thống › Quyền riêng tư › Micrô)", generation)
                return
            }
            await engine.start(languages: direction.spoken)
            guard !Task.isCancelled else {
                await engine.shutdown()
                return
            }
            guard capture.start() else {
                self.setStatus("Không mở được micrô mặc định", generation)
                return
            }
            var count = 0
            var peak: Int16 = 0
            var lastReport = Date()
            var silentReports = 0
            for await samples in capture.samples {
                if Task.isCancelled { break }
                count += samples.count
                peak = max(peak, samples.map { $0 == .min ? .max : abs($0) }.max() ?? 0)
                if Date().timeIntervalSince(lastReport) >= 3 {
                    interpretationLog.notice("Micrô: \(count) mẫu, đỉnh \(peak)")
                    // Thiết bị vào câm hẳn (thiết bị ảo như NDI Audio, BlackHole đang là mặc định): báo rõ tên.
                    silentReports = peak == 0 ? silentReports + 1 : 0
                    if silentReports == 3 {
                        let name = AVCaptureDevice.default(for: .audio)?.localizedName ?? "?"
                        self.setStatus(
                            "Micrô \"\(name)\" không có tiếng: chọn lại thiết bị vào trong Cài đặt hệ thống › Âm thanh",
                            generation)
                    } else if silentReports == 0, self.status.hasPrefix("Micrô \"") {
                        self.setStatus("Đang nghe và dịch", generation)
                    }
                    count = 0
                    peak = 0
                    lastReport = Date()
                }
                await engine.append(samples)
            }
        }
    }

    /// Bối cảnh trang đang chiếu: chữ trang này, trang kế, ghi chú. Bài hát, Kinh Thánh, media: không có.
    private static func slideContext(_ environment: AppEnvironment, revision: Int) -> SlideContext? {
        guard let live = environment.show?.state.live, let sequence = environment.sequence(for: live.source),
            let index = sequence.index(of: live)
        else { return nil }
        var presentationID: UUID?
        var itemTitle: String?
        switch live.source {
        case .presentation(let id, _):
            presentationID = id
        case .planItem(let planID, let itemID):
            if let plan = environment.library?.plans[planID],
                case .presentation(let item)? = plan.items.first(where: { $0.id == itemID })
            {
                presentationID = item.presentationID
            }
        default:
            return nil
        }
        let presentation = presentationID.flatMap { environment.library?.presentations[$0] }
        itemTitle = presentation?.title
        return SlideContextExtractor.context(
            sequence: sequence, index: index, itemTitle: itemTitle, kind: presentation?.kind, revision: revision)
    }

    func stop() {
        guard isRunning else { return }
        contextWatcher?.cancel()
        contextWatcher = nil
        isRunning = false
        generation += 1
        status = "Đang tắt"
        feeder?.cancel()
        feeder = nil
        capture?.stop()
        capture = nil
        if let engine {
            Task { await engine.shutdown() }
        }
        engine = nil
        translator = nil
        transcript?.finish()
        transcript = nil
        environment?.send(.setCaptionsRunning(false))
        environment?.send(.clearCaptions)
    }

    /// Hỏi khoá qua hộp thoại, lưu vào Keychain.
    func askKey(name: String, title: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = "Khoá được lưu trong Keychain của máy này. Để trống rồi bấm Lưu để xoá khoá."
        alert.addButton(withTitle: "Lưu")
        alert.addButton(withTitle: "Huỷ")
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard KeychainSecrets.write(name, value: field.stringValue) else {
            status = "Không lưu được khoá vào Keychain"
            return
        }
        if let translator {
            Task { await translator.resetKey() }
        }
    }

    /// Hỏi bối cảnh buổi nhóm (chủ đề, tên riêng, thuật ngữ) bằng ô nhiều dòng; áp ngay cả khi đang dịch.
    /// Trao mic cho người khác: bộ dịch quên ngữ cảnh, phong cách của người trước, ghi dấu vào tệp lời.
    func newSpeaker() {
        guard isRunning, let engine else { return }
        transcript?.mark("Người nói mới")
        Task { await engine.session.newSpeaker() }
    }

    func askEventContext(_ environment: AppEnvironment) {
        syncEventContext(environment)
        let alert = NSAlert()
        let planTitle = environment.activePlan?.title ?? ""
        alert.messageText = planTitle.isEmpty ? "Bối cảnh buổi nhóm" : "Bối cảnh: \(planTitle)"
        alert.informativeText = """
            Chủ đề, tên diễn giả, tên riêng và thuật ngữ của buổi nhóm, để Hệ thống dịch sát hơn. Lưu riêng cho \
            chương trình đang mở. Tối đa \(TranslationPrompt.eventLimit) ký tự. Không làm chậm bản dịch.
            """
        alert.addButton(withTitle: "Lưu")
        alert.addButton(withTitle: "Huỷ")
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 160))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let text = NSTextView(frame: scroll.contentView.bounds)
        text.autoresizingMask = [.width]
        text.isRichText = false
        text.font = .systemFont(ofSize: NSFont.systemFontSize)
        text.string = eventContext
        scroll.documentView = text
        alert.accessoryView = scroll
        alert.window.initialFirstResponder = text
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        saveEventContext(String(text.string.prefix(TranslationPrompt.eventLimit)))
    }

    private func setStatus(_ text: String, _ generation: Int) {
        guard generation == self.generation else { return }
        status = text
    }

    private func transcriberState(_ state: TranscriberState, _ generation: Int) {
        interpretationLog.notice("Gemini: \(String(describing: state), privacy: .public)")
        let text: String
        switch state {
        case .idle: text = isRunning ? "Đang chờ micrô" : "Đang tắt"
        case .connecting: text = "Đang kết nối dịch vụ nhận dạng"
        case .live: text = "Đang nghe và dịch"
        case .reconnecting(let attempt, let retryIn):
            text = "Mất kết nối, thử lại lần \(attempt) sau \(Int(retryIn.rounded(.up))) giây"
        case .missingKey: text = "Chưa có khoá Gemini: menu Phiên dịch › Đặt khoá Gemini"
        case .rejected(let message): text = "Gemini từ chối: \(message)"
        }
        setStatus(text, generation)
    }

    private func translationHealth(_ health: CaptionSessionHealth, _ generation: Int) {
        interpretationLog.notice("Dịch: \(String(describing: health), privacy: .public)")
        switch health {
        case .ok: break
        case .slow: setStatus("Đang nghe; dịch chậm", generation)
        case .failing: setStatus("Đang nghe; dịch lỗi (kiểm tra khoá Anthropic, mạng)", generation)
        }
    }
}

/// Bản tối giản chưa tra Kinh Thánh khi người giảng đọc câu: để bộ dịch máy dịch như lời thường.
struct NoScripture: ScriptureTextProviding {
    func text(for reference: ScriptureReference, language: CaptionLanguage) async -> String? { nil }
}

/// Hai cột: cột của ngôn ngữ đang nói để trống (Phuoc 2026-12-02: "phần ngôn ngữ đang nói sẽ trống"). Cột nào vừa
/// có dòng mới thì cột kia bị xoá, tới khi chính cột kia có dòng mới.
struct ColumnFilter {
    private var last: [String: [String]] = [:]
    private var active: String?

    mutating func apply(_ frame: CaptionFrameSnapshot) -> CaptionFrameSnapshot {
        let vietnamese = frame.lines(for: "vi")
        let english = frame.lines(for: "en")
        if english.last != nil, english.last != last["en"]?.last { active = "en" }
        if vietnamese.last != nil, vietnamese.last != last["vi"]?.last { active = "vi" }
        last = ["vi": vietnamese, "en": english]
        var lines = frame.lines
        switch active {
        case "en": lines["vi"] = []
        case "vi": lines["en"] = []
        default: break
        }
        return CaptionFrameSnapshot(lines: lines)
    }
}
