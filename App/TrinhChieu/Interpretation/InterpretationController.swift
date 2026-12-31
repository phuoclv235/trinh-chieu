import AVFoundation
import AppKit
import CoreModel
import Foundation
import LiveCaption
import RenderEngine
import Scripture
import os

private let interpretationLog = Logger(.caption, "Interpretation")

/// Chiều dịch chọn ở menu Phiên dịch.
enum InterpretationDirection: String, CaseIterable, Identifiable {
    case vietnameseToEnglish
    case englishToVietnamese
    case both

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vietnameseToEnglish: String(localized: "Việt sang Anh")
        case .englishToVietnamese: String(localized: "Anh sang Việt")
        case .both: String(localized: "Hai chiều")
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
    /// Đang dịch (phụ đề). Chỉ nghe để gợi ý câu thì `false`, xem ``listensOnly``.
    private(set) var isRunning = false
    /// Phiên dịch tắt nhưng vẫn nghe để gợi ý câu Kinh Thánh (TA.1): gửi tiếng tới bộ nhận dạng, không dịch, không có
    /// phụ đề.
    private(set) var listensOnly = false
    private(set) var status = String(localized: "Đang tắt")
    var direction = InterpretationDirection.vietnameseToEnglish {
        didSet {
            guard direction != oldValue, isRunning || listensOnly, let environment else { return }
            let listening = listensOnly
            stop()
            start(environment, listenOnly: listening)
        }
    }
    /// Gợi ý câu Kinh Thánh khi nghe lời giảng (TA.1).
    let suggestions = ScriptureSuggestionCoordinator()
    /// Công tắc "Chỉ nghe để gợi ý câu": khi phiên dịch tắt thì vẫn nghe để gợi ý. Chỉ nhớ trong lần mở này, để mở máy
    /// không tự gửi tiếng đi.
    private(set) var listensWhenOff = false

    /// Bật tắt công tắc "Chỉ nghe để gợi ý câu". Đang dịch thì chỉ nhớ, tắt dịch mới về chỉ nghe.
    func setListensWhenOff(_ on: Bool, environment: AppEnvironment) {
        guard on != listensWhenOff else { return }
        listensWhenOff = on
        if on, !isRunning, !listensOnly {
            start(environment, listenOnly: true)
        } else if !on, listensOnly {
            stop()
        }
    }

    /// Dòng tình trạng khi đang nghe bình thường.
    private var liveStatus: String { listensOnly ? Self.listeningStatus : String(localized: "Đang nghe và dịch") }
    static let listeningStatus = String(localized: "Chỉ nghe để gợi ý câu")
    /// Tắt hẳn gợi ý câu: `defaults write <mã ứng dụng> interpretation.suggestScripture -bool NO`.
    static let suggestScriptureKey = "interpretation.suggestScripture"
    /// Tắt dò câu đọc nguyên văn: `defaults write <mã ứng dụng> interpretation.suggestQuotes -bool NO`.
    static let suggestQuotesKey = "interpretation.suggestQuotes"

    @ObservationIgnored private weak var environment: AppEnvironment?
    @ObservationIgnored private var engine: InterpretationEngine?
    @ObservationIgnored private var translator: ClaudeTranslator?
    @ObservationIgnored private var capture: MicrophoneCapture?
    @ObservationIgnored private var feeder: Task<Void, Never>?
    /// Theo dõi trang đang chiếu để đưa bối cảnh cho bộ dịch (TP.8).
    @ObservationIgnored private var contextWatcher: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var columnFilter = ColumnFilter()
    /// Một tệp lời cho cả buổi (thử trên Mac 2026-12-02: mỗi lần đổi chiều, bật lại ra một tệp vụn): giữ qua Tắt, Bật,
    /// đổi chiều khi vẫn cùng chương trình, trong ngày; đổi chương trình hay sang ngày khác thì mở tệp mới.
    @ObservationIgnored private var transcript: TranscriptLog?
    /// Có tệp lời của buổi đang mở (TA.3): bảng Phiên dịch hiện nút "Xuất lời buổi này…" sau khi Tắt.
    private(set) var hasTranscript = false

    /// Các dòng phụ đề gần nhất cho bảng Phiên dịch, kèm dấu "Đã sửa" (TP.4m mục 3).
    private(set) var recentLines: [CaptionRevisionTracker.Entry] = []
    @ObservationIgnored private var revisionTracker = CaptionRevisionTracker()
    /// Tiếng đang thật sự rời máy (TP.4m mục 5): bộ nhận dạng đang nối và micrô có khối tiếng trong một giây qua.
    private(set) var isSendingAudio = false
    @ObservationIgnored private var transcriberLive = false
    /// Chi phí dịch của lần Bật này theo token thật (USD); `nil` khi chưa có lượt dịch nào (TP.4m mục 4).
    private(set) var sessionCostUSD: Double?
    /// Tăng mỗi khi khoá trong Keychain đổi, để Cài đặt › Phiên dịch đọc lại trạng thái khoá.
    private(set) var keysRevision = 0
    /// Tiền dịch mỗi giờ đo ở buổi gần nhất đủ dài (Cài đặt › Phiên dịch › Dịch vụ, ước chi phí); `nil` khi chưa đo.
    private(set) var measuredTranslationUSDPerHour =
        UserDefaults.standard.object(forKey: InterpretationController.translationPerHourKey) as? Double
    static let translationPerHourKey = "interpretation.lastTranslationUSDPerHour"
    @ObservationIgnored private var sessionStartedAt: Date?
    @ObservationIgnored private var transcriptKey: String?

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

    /// Tệp lời của buổi: dùng lại tệp đang mở nếu cùng chương trình và cùng ngày, ghi dấu bật lại ngay trong tệp.
    private func openTranscript(_ environment: AppEnvironment) -> TranscriptLog? {
        let day = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        let key = "\(Self.contextKey(environment.activePlan?.id))|\(day)"
        guard saveTranscript else {
            transcript?.finish()
            transcript = nil
            transcriptKey = nil
            hasTranscript = false
            return nil
        }
        if let transcript, transcriptKey == key {
            transcript.mark(UIText.s("Bật phiên dịch: %@", "\(direction.title)"), entryNote: TranscriptEntry.resumeNote)
            return transcript
        }
        transcript?.finish()
        transcript = TranscriptLog.start(direction: direction.title, eventContext: eventContext)
        transcriptKey = key
        hasTranscript = transcript != nil
        return transcript
    }

    func toggle(_ environment: AppEnvironment) {
        if isRunning {
            stop()
            // Công tắc "Chỉ nghe để gợi ý câu" đang bật: tắt dịch thì về chỉ nghe.
            if listensWhenOff { start(environment, listenOnly: true) }
        } else {
            if listensOnly { stop() }
            start(environment)
        }
    }

    /// Thiết lập gợi ý câu của máy: mặc định bật, tắt được bằng `defaults write`.
    private static func suggestionSettings() -> InterpretationSettings {
        let defaults = UserDefaults.standard
        return InterpretationSettings(
            suggestScripture: defaults.object(forKey: suggestScriptureKey) as? Bool ?? true,
            suggestQuotes: defaults.object(forKey: suggestQuotesKey) as? Bool ?? true,
            suggestParaphrase: defaults.bool(forKey: suggestParaphraseKey))
    }

    /// - Parameter listenOnly: chỉ nghe để gợi ý câu: không dịch, không có phụ đề, không ghi tệp lời.
    func start(_ environment: AppEnvironment, listenOnly: Bool = false) {
        guard !isRunning, !listensOnly else { return }
        self.environment = environment
        syncEventContext(environment)
        isRunning = !listenOnly
        listensOnly = listenOnly
        environment.lyricFollow.setListening(true, environment: environment)
        generation += 1
        let generation = self.generation
        status = String(localized: "Đang kết nối")
        sessionCostUSD = nil
        sessionStartedAt = listenOnly ? nil : Date()
        transcriberLive = false
        let direction = self.direction
        if !listenOnly {
            for (target, language) in direction.outputs {
                environment.send(.setCaptionLanguage(target, language))
            }
            environment.send(.setCaptionsRunning(true))
            columnFilter = ColumnFilter()
            applyCaptionStyles(environment)
        }

        let secrets = KeychainSecrets()
        let origin = Date()
        let transcriber = GeminiLiveTranscriber(
            secrets: secrets, connector: URLSessionWebSocketConnector(), origin: origin)
        let translator = ClaudeTranslator(
            configuration: ClaudeTranslatorConfiguration(eventContext: eventContext), secrets: secrets)
        let transcript = listenOnly ? nil : openTranscript(environment)
        let settings = InterpretationSettings(
            spokenLanguages: direction.spoken,
            outputLanguages: Dictionary(
                direction.outputs.map { ($0.key, CaptionLanguage(rawValue: $0.value)) },
                uniquingKeysWith: { first, _ in first }),
            // Phuoc 2026-12-02: không hiện lời gốc của người đang nói, chỉ hiện bản dịch.
            // Chỉ nghe: mỗi câu chỉ đi thẳng sang đúng ngôn ngữ của nó, không bao giờ gọi bộ dịch.
            mode: listenOnly ? .interleaved : .machine,
            sameLanguagePolicy: .hide, stabilizer: Self.liveLimits)
        let suggest = Self.suggestionSettings()
        if suggest.suggestScripture {
            suggestions.begin(
                environment: environment, origin: origin, listensOnly: listenOnly, useQuotes: suggest.suggestQuotes,
                useParaphrase: suggest.suggestParaphrase)
        }
        let unitSink = suggest.suggestScripture ? suggestions.unitSink : nil
        // `defaults write <mã ứng dụng> interpretation.debugLog -bool YES`: ghi cả chữ lời nói vào nhật ký hệ thống.
        let verbose = UserDefaults.standard.bool(forKey: "interpretation.debugLog")
        let engine = InterpretationEngine(
            configuration: settings.configuration(), transcriber: transcriber, translator: translator,
            scripture: OpenedScripture(environment: environment), glossary: .standard, origin: origin,
            onFrame: { [environment, self] frame in
                guard !listenOnly else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        // Z14: khung của phiên cũ (vừa Tắt hay đổi chiều) tới muộn thì bỏ, không lên LED.
                        guard generation == self.generation else { return }
                        guard environment.show?.state.captions.isRunning == true else {
                            interpretationLog.notice("Bỏ khung phụ đề: phiên phụ đề không chạy")
                            return
                        }
                        transcript?.record(frame)
                        let result = environment.send(.updateCaptions(self.columnFilter.apply(frame)))
                        self.refreshOverlay(environment)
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
            onUnit: { [environment] unit in
                unitSink?.yield(unit)
                if !listenOnly {
                    let id = unit.id
                    let text = unit.text
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { environment.captionWeb.source(id: id, text: text) }
                    }
                }
                let text = verbose ? unit.text : String(localized: "(ẩn chữ)")
                interpretationLog.notice(
                    "Câu gốc \(unit.language.rawValue, privacy: .public) \(unit.text.count) ký tự: \(text, privacy: .public)"
                )
                transcript?.recordSource(unit.text, language: unit.language.rawValue)
                transcript?.recordSource(unit, sessionStart: origin)
            },
            onSegment: { [environment] segment in
                // Dò theo lời hát (TA.7 PR 2): bộ dò tự bỏ qua khi bài đang lên không bật dò.
                let heardText = segment.text
                let segmentID = segment.id
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        environment.lyricFollow.heard(heardText, segmentID: segmentID, environment: environment)
                    }
                }
                // Chẩn đoán nhận dạng (Mac thử 2026-12-03: mất đuôi câu tiếng Anh): mọi đoạn nháp và chốt của Gemini.
                // Chữ lời nói chỉ vào nhật ký hệ thống khi bật khoá chẩn đoán; mặc định chỉ ghi độ dài.
                let kind = segment.isFinal ? String(localized: "chốt") : String(localized: "nháp")
                let id = String(segment.id.uuidString.prefix(8))
                let time = String(format: "%.2f–%.2f", segment.startTime, segment.endTime)
                let text = verbose ? segment.text : String(localized: "(ẩn chữ)")
                interpretationLog.notice(
                    "Nhận dạng \(kind, privacy: .public) \(id, privacy: .public) \(segment.language.rawValue, privacy: .public) \(time, privacy: .public) \(segment.text.count) ký tự: \(text, privacy: .public)"
                )
            },
            onCaptionFrame: { [environment, self] frame in
                // Trang phụ đề trên điện thoại (TP.7) và nút CC của Zoom (TP.6) cần id từng dòng.
                guard !listenOnly else { return }
                // Bản chép buổi nhóm (TA.3): ghi ở hàng đợi riêng của tệp, không chờ luồng chính.
                transcript?.recordCaptionFrame(frame)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        // Z14: dòng của phiên cũ không lên trang điện thoại và CC Zoom của phiên mới.
                        guard generation == self.generation else { return }
                        environment.captionWeb.feed(frame)
                        environment.zoomCaptions.feed(frame)
                        self.revisionTracker.observe(frame, at: Date())
                        let lines = self.revisionTracker.entries
                        if lines != self.recentLines { self.recentLines = lines }
                    }
                }
            })
        self.engine = engine
        if !listenOnly {
            environment.captionWeb.interpretation(running: true, resting: false)
            environment.zoomCaptions.setLanguage(direction.outputs[.broadcast])
        }
        contextWatcher?.cancel()
        contextWatcher = Task { [weak self] in
            var lastSlide: UUID?
            var revision = 0
            var resting = false
            var costTick = 0
            while !Task.isCancelled {
                let live = environment.show?.state.live
                // Nghỉ dịch chỉ khi người trực bật mục này và trang bài hát đang thật sự có chữ trên đầu ra; xét lại
                // mỗi nhịp (thử trên Mac 2026-12-03: xoá chữ hay đổi trang vẫn nghỉ mãi vì chỉ xét khi đổi trang).
                let song = (self?.restsDuringSongs ?? false) && Self.isSongLive(environment)
                if song != resting {
                    resting = song
                    await engine.setResting(song)
                    if self?.isRunning == true {
                        environment.captionWeb.interpretation(running: true, resting: song)
                    }
                    self?.status = song ? Self.restingStatus : (self?.liveStatus ?? "")
                    interpretationLog.notice("Nghỉ dịch khi chiếu bài hát: \(song, privacy: .public)")
                }
                if live?.slideID != lastSlide {
                    lastSlide = live?.slideID
                    revision += 1
                    let context = Self.slideContext(environment, revision: revision)
                    await engine.session.update(slideContext: context)
                    interpretationLog.notice("Bối cảnh trang: \(context?.characterCount ?? 0) ký tự")
                }
                self?.refreshOverlayIfMoved(environment)
                costTick += 1
                if costTick % 16 == 0, let translator = self?.translator {
                    let usage = await translator.usage
                    if usage.succeeded > 0, self?.translator === translator {
                        self?.sessionCostUSD = usage.estimatedCostUSD
                    }
                }
                try? await Task.sleep(for: .milliseconds(300))
                if self == nil { return }
            }
        }
        self.translator = translator
        let capture = MicrophoneCapture(input: captureInput)
        // TR.9 PR 6: micrô đã chọn rớt, có lại vào sổ sự kiện (đặt trước khi thu).
        capture.onPresenceChange = { [weak environment] present in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if present {
                        environment?.diagnostics.linkBack(.audioInput, device: "interpretation")
                    } else {
                        environment?.diagnostics.linkLost(.audioInput, device: "interpretation")
                    }
                }
            }
        }
        self.capture = capture

        // Bộ điều khiển và môi trường sống suốt đời ứng dụng nên giữ mạnh.
        feeder = Task { [self] in
            await transcriber.observeState { state in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self.transcriberState(state, generation) }
                }
            }
            guard await MicrophoneCapture.requestAccess() else {
                self.setStatus(
                    String(localized: "Chưa được phép dùng micrô (Cài đặt hệ thống › Quyền riêng tư › Micrô)"),
                    generation)
                return
            }
            await engine.start(languages: direction.spoken)
            guard !Task.isCancelled else {
                await engine.shutdown()
                return
            }
            guard await capture.start() else {
                self.setStatus(
                    String(localized: "Không mở được thiết bị thu tiếng (Cài đặt › Phiên dịch › Nguồn tiếng)"),
                    generation)
                return
            }
            var count = 0
            var peak: Int16 = 0
            var lastReport = Date()
            var silentReports = 0
            // P14: cảnh báo câm đang hiện, để gỡ đúng nó khi có tiếng lại (không so tiền tố chữ Việt, vì giao diện
            // tiếng Anh có chữ khác).
            var silenceWarning: String?
            var meterPeak: Int16 = 0
            var lastMeter = Date()
            var lastAudio = Date.distantPast
            for await samples in capture.samples {
                if Task.isCancelled { break }
                if !samples.isEmpty { lastAudio = Date() }
                count += samples.count
                let chunkPeak = Self.peak(of: samples)
                peak = max(peak, chunkPeak)
                meterPeak = max(meterPeak, chunkPeak)
                if Date().timeIntervalSince(lastMeter) >= 0.1 {
                    // Vạch mức âm ở Cài đặt › Phiên dịch: mười lần mỗi giây là đủ, không làm giao diện bận.
                    self.setInputLevel(Double(meterPeak) / Double(Int16.max), generation)
                    self.setSending(Date().timeIntervalSince(lastAudio) < 1, generation)
                    meterPeak = 0
                    lastMeter = Date()
                }
                if Date().timeIntervalSince(lastReport) >= 3 {
                    interpretationLog.notice("Micrô: \(count) mẫu, đỉnh \(peak)")
                    // Thiết bị vào câm hẳn (thiết bị ảo như NDI Audio, BlackHole đang là mặc định): báo rõ tên.
                    silentReports = peak == 0 ? silentReports + 1 : 0
                    let source = capture.status
                    if let warning = Self.sourceWarning(source) {
                        if self.status != warning { self.setStatus(warning, generation) }
                    } else if silentReports >= 3 {
                        let name = source.deviceName.isEmpty ? "?" : source.deviceName
                        let warning =
                            UIText.s(
                                "Micrô \"%@\" không có tiếng: chọn lại thiết bị và kênh trong Cài đặt › Phiên dịch",
                                "\(name)")
                        silenceWarning = warning
                        if self.status != warning { self.setStatus(warning, generation) }
                    } else if (silenceWarning != nil && self.status == silenceWarning)
                        || self.status.hasPrefix(Self.sourceWarningPrefix)
                    {
                        silenceWarning = nil
                        self.setStatus(self.liveStatus, generation)
                    }
                    count = 0
                    peak = 0
                    lastReport = Date()
                }
                // Khối rỗng: bộ thu báo đang câm (Z2), chỉ để cập nhật dòng tình trạng.
                if !samples.isEmpty { await engine.append(samples) }
            }
        }
    }

    /// Bối cảnh trang đang chiếu: chữ trang này, trang kế, ghi chú. Kinh Thánh: câu đang chiếu kèm bản tiếng Anh
    /// (KJV) của đúng các câu đó. Bài hát, media: không có.
    private static func slideContext(_ environment: AppEnvironment, revision: Int) -> SlideContext? {
        guard let live = environment.show?.state.live, let sequence = environment.sequence(for: live.source),
            let index = sequence.index(of: live)
        else { return nil }
        var presentationID: UUID?
        var itemTitle: String?
        switch live.source {
        case .presentation(let id, _):
            presentationID = id
        case .scripture:
            return scriptureContext(environment, sequence: sequence, index: index, revision: revision)
        case .planItem(let planID, let itemID):
            switch environment.library?.plans[planID]?.items.first(where: { $0.id == itemID }) {
            case .presentation(let item)?:
                presentationID = item.presentationID
            case .scripture?:
                return scriptureContext(environment, sequence: sequence, index: index, revision: revision)
            default:
                break
            }
        default:
            return nil
        }
        let presentation = presentationID.flatMap { environment.library?.presentations[$0] }
        itemTitle = presentation?.title
        return SlideContextExtractor.context(
            sequence: sequence, index: index, itemTitle: itemTitle, kind: presentation?.kind, revision: revision)
    }

    /// Trang đang lên đầu ra thuộc một bài hát (trình chiếu loại bài hát, trực tiếp hay qua chương trình) và lớp chữ
    /// đang hiện (đã xoá chữ thì không tính).
    private static func isSongLive(_ environment: AppEnvironment) -> Bool {
        guard let state = environment.show?.state, state.layers[.slide] != nil, let live = state.live else {
            return false
        }
        var presentationID: UUID?
        switch live.source {
        case .presentation(let id, _):
            presentationID = id
        case .planItem(let planID, let itemID):
            let item = environment.library?.plans[planID]?.items.first(where: { $0.id == itemID })
            if case .presentation(let entry)? = item { presentationID = entry.presentationID }
        default:
            break
        }
        return presentationID.flatMap { environment.library?.presentations[$0] }?.kind == .song
    }

    /// Trang Kinh Thánh: địa chỉ của trang (nhãn trang) tra trong bản tiếng Anh đã mở.
    private static func scriptureContext(
        _ environment: AppEnvironment, sequence: SlideSequence, index: Int, revision: Int
    ) -> SlideContext? {
        guard sequence.slides.indices.contains(index) else { return nil }
        let reference = sequence.slides[index].slide.label ?? ""
        var english: (reference: String, text: String)?
        if let code = environment.englishTranslationCode, !reference.isEmpty,
            let text = environment.content?.verseText(reference, translation: code)
        {
            english = (reference, text)
        }
        return SlideContextExtractor.scripture(sequence: sequence, index: index, english: english, revision: revision)
    }

    /// Thoát app (Z16): tắt như bấm Tắt, ghi các dòng cuối còn trên màn vào tệp lời, đóng tệp và chờ ghi xong.
    func shutdownForQuit() async {
        stop()
        guard let transcript else { return }
        self.transcript = nil
        transcriptKey = nil
        transcript.finish()
        await transcript.drained()
    }

    func stop() {
        guard isRunning || listensOnly else { return }
        let wasTranslating = isRunning
        contextWatcher?.cancel()
        contextWatcher = nil
        isRunning = false
        listensOnly = false
        if let environment { environment.lyricFollow.setListening(false, environment: environment) }
        suggestions.end()
        generation += 1
        status = String(localized: "Đang tắt")
        feeder?.cancel()
        feeder = nil
        capture?.stop()
        capture = nil
        inputLevel = 0
        isSendingAudio = false
        transcriberLive = false
        revisionTracker.reset()
        recentLines = []
        sessionCostUSD = nil
        measureTranslationCost(translator, startedAt: sessionStartedAt)
        sessionStartedAt = nil
        if let engine {
            Task { await engine.shutdown() }
        }
        engine = nil
        translator = nil
        guard wasTranslating else { return }
        environment?.captionWeb.interpretation(running: false, resting: false)
        environment?.zoomCaptions.interpretationStopped()
        transcript?.pause("Tắt phiên dịch")
        environment?.send(.setCaptionsRunning(false))
        environment?.send(.clearCaptions)
        clearOverlay(environment)
        // TP.5 PR 2: bỏ ảnh các dòng phụ đề đã dựng, trả bộ nhớ.
        environment?.engine?.purgeCaptionTextures()
    }

    // MARK: - Nguồn tiếng

    static let inputDeviceKey = "interpretation.inputDevice"
    static let inputChannelKey = "interpretation.inputChannel"
    static let sourceWarningPrefix = String(localized: "Nguồn tiếng: ")

    /// Thiết bị phiên dịch nghe (`uniqueID` Core Audio); `nil` là thiết bị vào mặc định của hệ thống. Nhớ qua các
    /// lần mở; gắn với máy này nên không đi theo tệp cấu hình.
    var inputDeviceUID = UserDefaults.standard.string(forKey: InterpretationController.inputDeviceKey) {
        didSet {
            guard inputDeviceUID != oldValue else { return }
            UserDefaults.standard.set(inputDeviceUID, forKey: Self.inputDeviceKey)
            capture?.reconfigure(captureInput)
        }
    }

    /// Kênh phiên dịch nghe, tính từ 0 (Wing: kênh 3 mang bus "Lời nói" là 2).
    var inputChannel = max(0, UserDefaults.standard.integer(forKey: InterpretationController.inputChannelKey)) {
        didSet {
            guard inputChannel != oldValue else { return }
            UserDefaults.standard.set(inputChannel, forKey: Self.inputChannelKey)
            capture?.reconfigure(captureInput)
        }
    }

    var captureInput: CaptureInput { CaptureInput(deviceUID: inputDeviceUID, channel: inputChannel) }

    /// Mức âm nguồn tiếng (đỉnh, 0...1) khi đang nghe; 0 khi tắt. Cho vạch mức âm ở Cài đặt › Phiên dịch.
    private(set) var inputLevel = 0.0

    /// Đèn "Đang gửi": chỉ sáng khi bộ nhận dạng đang nối và có tiếng thật được đưa vào nó.
    private func setSending(_ hasAudio: Bool, _ generation: Int) {
        guard generation == self.generation else { return }
        let sending = hasAudio && transcriberLive && (isRunning || listensOnly)
        if sending != isSendingAudio { isSendingAudio = sending }
    }

    private func setInputLevel(_ level: Double, _ generation: Int) {
        guard generation == self.generation, abs(level - inputLevel) > 0.005 else { return }
        inputLevel = min(max(level, 0), 1)
    }

    /// Đỉnh của một khối mẫu (giá trị tuyệt đối, `Int16.min` tính như `Int16.max`).
    nonisolated static func peak(of samples: [Int16]) -> Int16 {
        samples.reduce(0) { max($0, $1 == .min ? .max : abs($1)) }
    }

    /// Cảnh báo khi nguồn đang nghe không đúng lựa chọn (thiết bị rút, kênh không có).
    static func sourceWarning(_ source: MicrophoneCapture.Status) -> String? {
        if source.stalled {
            let name = source.deviceName.isEmpty ? "?" : source.deviceName
            return sourceWarningPrefix
                + UIText.s("không nhận được tiếng từ \"%@\", đang thử nối lại", "\(name)")
        }
        if source.usesFallback {
            return sourceWarningPrefix
                + UIText.s("thiết bị đã chọn đang không cắm, tạm nghe \"%@\"", "\(source.deviceName)")
        }
        if source.channelMissing {
            return sourceWarningPrefix
                + UIText.s("\"%@\" không có kênh đã chọn, đang nghe kênh 1", "\(source.deviceName)")
        }
        return nil
    }

    // MARK: - Nghỉ dịch khi chiếu bài hát

    static let restDuringSongsKey = "interpretation.restDuringSongs"
    static let restingStatus = String(localized: "Đang nghỉ dịch vì đang chiếu bài hát")

    /// Tạm nghỉ dịch khi trang bài hát đang chiếu. Mặc định tắt: luôn dịch, an toàn hơn cho buổi nhóm (thử trên Mac
    /// 2026-12-03: nghỉ nhầm cả buổi). Nhớ qua các lần mở.
    /// "Lưu lời buổi nhóm" (TA.3 PR 2): ghi tệp lời `.txt` và Bản chép buổi nhóm `.jsonl`. Mặc định bật.
    var saveTranscript =
        UserDefaults.standard.object(forKey: InterpretationController.saveTranscriptKey) as? Bool ?? true
    {
        didSet {
            guard saveTranscript != oldValue else { return }
            UserDefaults.standard.set(saveTranscript, forKey: Self.saveTranscriptKey)
        }
    }
    static let saveTranscriptKey = "interpretation.saveTranscript"

    /// "Gợi ý cả khi Mục sư diễn ý (dùng AI)" (TA.1 PR 4): mặc định tắt. Có hiệu lực từ lần Bật nghe kế tiếp.
    var suggestParaphrase = UserDefaults.standard.bool(forKey: InterpretationController.suggestParaphraseKey) {
        didSet {
            guard suggestParaphrase != oldValue else { return }
            UserDefaults.standard.set(suggestParaphrase, forKey: Self.suggestParaphraseKey)
        }
    }
    static let suggestParaphraseKey = "interpretation.suggestParaphrase"

    var restsDuringSongs = UserDefaults.standard.bool(forKey: InterpretationController.restDuringSongsKey) {
        didSet {
            guard restsDuringSongs != oldValue else { return }
            UserDefaults.standard.set(restsDuringSongs, forKey: Self.restDuringSongsKey)
        }
    }

    // MARK: - Lớp hiệu ứng phụ đề

    /// Hai chiều trên LED dùng lớp hiệu ứng (kính, chữ hiện dần, đẩy mượt); tắt thì về Hai cột vẽ thường. Nhớ qua các
    /// lần mở; là đường lùi nếu lớp hiệu ứng có vấn đề trên máy thật.
    var usesOverlay = UserDefaults.standard.object(forKey: InterpretationController.overlayKey) as? Bool ?? true {
        didSet {
            guard usesOverlay != oldValue else { return }
            UserDefaults.standard.set(usesOverlay, forKey: Self.overlayKey)
            if isRunning, let environment {
                applyCaptionStyles(environment)
                refreshOverlay(environment)
            }
        }
    }
    static let overlayKey = "interpretation.overlay"

    /// Phụ đề dạng đoạn văn: viết nối tiếp, trôi lên, tự mờ khi hết tiếng, nói lại thì mở đoạn mới. Tắt thì về kiểu
    /// từng dòng (đường lùi). Nhớ qua các lần mở.
    var paragraphCaptions = InterpretationController.storedParagraphCaptions {
        didSet {
            guard paragraphCaptions != oldValue else { return }
            UserDefaults.standard.set(paragraphCaptions, forKey: Self.paragraphKey)
            clearOverlay(environment)
            if isRunning, let environment { refreshOverlay(environment) }
        }
    }
    static let paragraphKey = "interpretation.paragraphCaptions"
    private static var storedParagraphCaptions: Bool {
        UserDefaults.standard.object(forKey: paragraphKey) as? Bool ?? true
    }
    @ObservationIgnored private let overlay = CaptionOverlay()

    /// Đầu ra chính dùng lớp hiệu ứng ở cả hai chiều lẫn một chiều (một cột rộng hết vùng); tắt lớp hiệu ứng thì Hai
    /// cột hay Khối. Cửa sổ phát: Hai cột khi hai chiều, Khối khi một chiều.
    private func applyCaptionStyles(_ environment: AppEnvironment) {
        for target in [OutputTarget.program, .broadcast] {
            let current = environment.show?.state.captions.style(for: target)
            if target == .program, usesOverlay {
                if current != .overlay { environment.send(.setCaptionStyle(target, .overlay)) }
            } else if direction == .both {
                if current != .columns { environment.send(.setCaptionStyle(target, .columns)) }
            } else if current == .columns || current == .overlay {
                environment.send(.setCaptionStyle(target, .block))
            }
        }
    }

    /// Vẽ lại lớp hiệu ứng theo phụ đề hiện tại của đầu ra chính (gọi sau mỗi khung phụ đề và khi bật tắt phụ đề).
    func refreshOverlay(_ environment: AppEnvironment) {
        guard let show = environment.show, let engine = environment.engine, let provider = environment.content else {
            clearOverlay(environment)
            return
        }
        let state = show.state
        guard isRunning, state.captions.isRunning, state.captions.style(for: .program) == .overlay else {
            clearOverlay(environment)
            return
        }
        let columns = state.captions.columns(for: .program)
        let placement = SceneResolver().captionPlacement(for: .program, state: state, provider: provider)
        overlayPlacement = placement.map { OverlayPlacement(frame: $0.frame, canvas: $0.canvas) }
        let only = direction == .both ? nil : direction.outputs[.program]
        let shown = state.captions.visible.contains(.program) ? placement : nil
        let followsBlock = SceneResolver().hasLivePlacement(.captions, for: .program, state: state, provider: provider)
        overlay.update(
            vietnamese: columns.vietnamese, english: columns.english, only: only, paragraph: paragraphCaptions,
            placement: shown, followsBlock: followsBlock, on: engine.overlayHosts(for: .program))
        // TM.10: máy con có màn vai Đầu ra chính vẽ cùng lớp phủ từ cùng dữ liệu (máy con tắt thì không làm gì).
        environment.nodes.publishCaptions(
            vietnamese: columns.vietnamese, english: columns.english, only: only, paragraph: paragraphCaptions,
            placement: shown)
    }

    /// Bỏ lớp hiệu ứng ở máy chủ và báo máy con bỏ theo (TM.10).
    private func clearOverlay(_ environment: AppEnvironment?) {
        overlay.clear()
        environment?.nodes.clearCaptions()
    }

    /// Vùng phụ đề lần vẽ lớp hiệu ứng gần nhất.
    private struct OverlayPlacement: Equatable {
        var frame: PixelRect
        var canvas: PixelSize
    }

    @ObservationIgnored private var overlayPlacement: OverlayPlacement?

    /// Đổi cảnh đầu ra hay khung vẽ khi phụ đề đang hiện: vẽ lại lớp hiệu ứng ở vùng mới, không chờ khung phụ đề sau.
    private func refreshOverlayIfMoved(_ environment: AppEnvironment) {
        guard isRunning, let show = environment.show, let provider = environment.content,
            show.state.captions.style(for: .program) == .overlay
        else { return }
        let placement = SceneResolver().captionPlacement(for: .program, state: show.state, provider: provider)
        if placement.map({ OverlayPlacement(frame: $0.frame, canvas: $0.canvas) }) != overlayPlacement {
            refreshOverlay(environment)
        }
    }

    /// Hỏi khoá qua hộp thoại, lưu vào Keychain.
    /// Ghi tiền dịch mỗi giờ của buổi vừa tắt (chỉ khi buổi đủ dài, ``InterpretationCostEstimate``), đọc số token ở nền.
    private func measureTranslationCost(_ translator: ClaudeTranslator?, startedAt: Date?) {
        guard let translator, let startedAt else { return }
        let duration = Date().timeIntervalSince(startedAt)
        Task { [weak self] in
            let usage = await translator.usage
            guard usage.succeeded > 0,
                let perHour = InterpretationCostEstimate.translationUSDPerHour(
                    sessionCostUSD: usage.estimatedCostUSD, duration: duration)
            else { return }
            UserDefaults.standard.set(perHour, forKey: Self.translationPerHourKey)
            self?.measuredTranslationUSDPerHour = perHour
        }
    }

    /// Nút "Kiểm tra kết nối" (TP.4m): một yêu cầu đọc danh sách model, không tốn tiền, hạn 5 giây.
    func checkConnection(service: InterpretationService) async -> ServiceCheckResult {
        switch service {
        case .speech: await ServiceConnectionCheck.gemini(secrets: KeychainSecrets())
        case .translation: await ServiceConnectionCheck.anthropic(secrets: KeychainSecrets())
        }
    }

    func askKey(name: String, title: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = String(
            localized: "Khoá được lưu trong Keychain của máy này. Để trống rồi bấm Lưu để xoá khoá.")
        alert.addButton(withTitle: String(localized: "Lưu"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 24))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard KeychainSecrets.write(name, value: field.stringValue) else {
            status = String(localized: "Không lưu được khoá vào Keychain")
            return
        }
        keysDidChange()
    }

    /// Khoá trong Keychain vừa đổi (đặt tay hay nhập cấu hình): bộ dịch đang chạy đọc lại khoá ở lượt gọi sau.
    func keysDidChange() {
        keysRevision += 1
        if let translator {
            Task { await translator.resetKey() }
        }
    }

    /// Bối cảnh buổi nhóm vừa được nhập từ tệp cấu hình: nạp lại cho chương trình đang mở.
    func reloadEventContext(_ environment: AppEnvironment) {
        contextLoaded = false
        syncEventContext(environment)
    }

    /// Trao mic cho người khác: bộ dịch quên ngữ cảnh, phong cách của người trước, ghi dấu vào tệp lời.
    func newSpeaker() {
        suggestions.newSpeaker()
        guard isRunning, let engine else { return }
        transcript?.mark("Người nói mới", entryNote: TranscriptEntry.newSpeakerNote)
        Task { await engine.session.newSpeaker() }
    }

    /// Hỏi bối cảnh buổi nhóm (chủ đề, tên riêng, thuật ngữ) bằng ô nhiều dòng; áp ngay cả khi đang dịch.
    func askEventContext(_ environment: AppEnvironment) {
        syncEventContext(environment)
        let alert = NSAlert()
        let planTitle = environment.activePlan?.title ?? ""
        alert.messageText =
            planTitle.isEmpty ? String(localized: "Bối cảnh buổi nhóm") : UIText.s("Bối cảnh: %@", "\(planTitle)")
        alert.informativeText = """
            Chủ đề, tên diễn giả, tên riêng và thuật ngữ của buổi nhóm, để Hệ thống dịch sát hơn. Lưu riêng cho \
            chương trình đang mở. Tối đa \(TranslationPrompt.eventLimit) ký tự. Không làm chậm bản dịch.
            """
        alert.addButton(withTitle: String(localized: "Lưu"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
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
        if generation == self.generation {
            transcriberLive = state == .live
            if !transcriberLive, isSendingAudio { isSendingAudio = false }
        }
        let text: String
        switch state {
        case .idle:
            text = isRunning || listensOnly ? String(localized: "Đang chờ micrô") : String(localized: "Đang tắt")
        case .connecting: text = String(localized: "Đang kết nối dịch vụ nhận dạng")
        case .live: text = listensOnly ? Self.listeningStatus : String(localized: "Đang nghe và dịch")
        case .reconnecting(let attempt, let retryIn):
            text = UIText.s("Mất kết nối, thử lại lần %@ sau %@ giây", "\(attempt)", "\(Int(retryIn.rounded(.up)))")
        case .missingKey: text = String(localized: "Chưa có khoá Gemini: menu Phiên dịch › Đặt khoá Gemini")
        case .rejected(let message): text = UIText.s("Gemini từ chối: %@", "\(message)")
        }
        setStatus(text, generation)
    }

    private func translationHealth(_ health: CaptionSessionHealth, _ generation: Int) {
        interpretationLog.notice("Dịch: \(String(describing: health), privacy: .public)")
        switch health {
        case .ok: break
        case .slow: setStatus(String(localized: "Đang nghe; dịch chậm"), generation)
        case .failing: setStatus(String(localized: "Đang nghe; dịch lỗi (kiểm tra khoá Anthropic, mạng)"), generation)
        }
    }
}

/// Nguyên văn Kinh Thánh từ các bản dịch thư viện đã mở (TA.1 PR 3, thay bản tối giản không tra câu): tiếng Việt
/// theo bản mặc định nếu là tiếng Việt, không thì `vi1925`; tiếng Anh `kjv` hay bản song ngữ tiếng Anh. Thiếu bản dịch
/// hay câu không có thì `nil`: bộ dịch máy dịch như lời thường.
struct OpenedScripture: ScriptureTextProviding {
    let translations: [CaptionLanguage: BibleTranslation]

    @MainActor init(environment: AppEnvironment) {
        translations = ScriptureSuggestionCoordinator.translationCodes(environment)
            .compactMapValues { environment.bibleTranslation($0) }
    }

    init(translations: [CaptionLanguage: BibleTranslation]) {
        self.translations = translations
    }

    func text(for reference: ScriptureReference, language: CaptionLanguage) async -> String? {
        guard let translation = translations[language], let verses = try? translation.verses(reference),
            !verses.isEmpty
        else { return nil }
        return verses.map(\.text).joined(separator: " ")
    }

    func translationCode(for language: CaptionLanguage) -> String {
        translations[language]?.info.code ?? language.rawValue
    }
}

/// Hai cột: cột của ngôn ngữ đang nói để trống (Phuoc 2026-12-02: "phần ngôn ngữ đang nói sẽ trống"). Cột nào vừa
/// có dòng mới thì cột kia bị xoá, tới khi chính cột kia có dòng mới.
struct ColumnFilter {
    private var last: [String: [String]] = [:]
    private var active: String?

    mutating func apply(_ frame: CaptionFrameSnapshot) -> CaptionFrameSnapshot {
        let vietnamese = frame.lines(for: "vi")
        // Dòng tiếng Việt lọt vào cột tiếng Anh (thử trên Mac 2026-12-03: lời gốc nhận nhầm ngôn ngữ): bỏ.
        let english = frame.lines(for: "en").filter { !ClaudeTranslator.isMostlyVietnamese($0) }
        if english.last != nil, english.last != last["en"]?.last { active = "en" }
        if vietnamese.last != nil, vietnamese.last != last["vi"]?.last { active = "vi" }
        last = ["vi": vietnamese, "en": english]
        var lines = frame.lines
        lines["en"] = lines["en"]?.filter { !ClaudeTranslator.isMostlyVietnamese($0) }
        switch active {
        case "en": lines["vi"] = []
        case "vi": lines["en"] = []
        default: break
        }
        return CaptionFrameSnapshot(lines: lines)
    }
}
