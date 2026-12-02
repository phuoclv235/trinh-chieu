import AppKit
import CoreModel
import Foundation
import LiveCaption
import Scripture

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
    @ObservationIgnored private var slideWatcher: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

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
        isRunning = true
        generation += 1
        let generation = self.generation
        status = "Đang kết nối"
        let direction = self.direction
        for (target, language) in direction.outputs {
            environment.send(.setCaptionLanguage(target, language))
        }
        environment.send(.setCaptionsRunning(true))

        let secrets = KeychainSecrets()
        let origin = Date()
        let transcriber = GeminiLiveTranscriber(
            secrets: secrets, connector: URLSessionWebSocketConnector(), origin: origin)
        let translator = ClaudeTranslator(secrets: secrets)
        let settings = InterpretationSettings(
            spokenLanguages: direction.spoken,
            outputLanguages: Dictionary(
                uniqueKeysWithValues: direction.outputs.map { ($0.key, CaptionLanguage(rawValue: $0.value)) }),
            stabilizer: Self.liveLimits)
        let engine = InterpretationEngine(
            configuration: settings.configuration(), transcriber: transcriber, translator: translator,
            scripture: NoScripture(), glossary: .standard, origin: origin,
            onFrame: { [environment] frame in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard environment.show?.state.captions.isRunning == true else { return }
                        environment.send(.updateCaptions(frame))
                    }
                }
            },
            onHealth: { [self] health in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self.translationHealth(health, generation) }
                }
            })
        self.engine = engine
        self.translator = translator
        slideWatcher = Task { [self] in await watchSlides(engine, environment: environment) }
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
            for await samples in capture.samples {
                if Task.isCancelled { break }
                await engine.append(samples)
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        generation += 1
        status = "Đang tắt"
        feeder?.cancel()
        feeder = nil
        slideWatcher?.cancel()
        slideWatcher = nil
        capture?.stop()
        capture = nil
        if let engine {
            Task { await engine.shutdown() }
        }
        engine = nil
        translator = nil
        environment?.send(.setCaptionsRunning(false))
        environment?.send(.clearCaptions)
    }

    /// Bối cảnh trang đang chiếu cho bộ dịch (TP.8): chữ trang hiện tại, trang kế và ghi chú; đang chiếu bài hát thì
    /// nghỉ, không dịch. Xem lại 2 lần mỗi giây, chỉ gửi khi trang đổi.
    private func watchSlides(_ engine: InterpretationEngine, environment: AppEnvironment) async {
        var last: LivePosition?
        var revision = 0
        while !Task.isCancelled {
            let live = environment.show?.state.live
            if live?.source != last?.source || live?.slideIndex != last?.slideIndex {
                last = live
                revision += 1
                var context: SlideContext?
                var isSong = false
                if let live, let sequence = environment.sequence(for: live.source) {
                    let presentation = sequence.slides.first?.presentationID.flatMap {
                        environment.library?.presentations[$0]
                    }
                    isSong = presentation?.kind == .song
                    context = SlideContextExtractor.context(
                        sequence: sequence, index: live.slideIndex, itemTitle: presentation?.title,
                        kind: presentation?.kind, revision: revision)
                }
                await engine.session.update(slideContext: context)
                await engine.setResting(isSong)
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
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

    private func setStatus(_ text: String, _ generation: Int) {
        guard generation == self.generation else { return }
        status = text
    }

    private func transcriberState(_ state: TranscriberState, _ generation: Int) {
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
