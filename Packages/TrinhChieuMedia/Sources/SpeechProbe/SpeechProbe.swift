import Foundation
import LiveCaption
import SpeechProbeKit

// Công cụ đo phiên dịch (TP.0): gửi tệp âm thanh theo nhịp thời gian thật tới một dịch vụ nhận dạng, dịch bằng dịch
// kèm hoặc Claude, ghi số đo ra báo cáo. Chạy: `swift run -c release --package-path Packages/TrinhChieuMedia
// SpeechProbe --help`. Đặc tả: `plans/giai-doan-1b/TP.0-ban-thu-phien-dich.md`.

@main
enum SpeechProbeTool {
    static func main() async {
        switch ProbeOptions.parse(Array(CommandLine.arguments.dropFirst())) {
        case .help:
            Console.out(ProbeOptions.usage)
        case .failure(let message):
            Console.err(message)
            Console.err(ProbeOptions.usage)
            exit(64)
        case .success(let options):
            do {
                try await run(options)
            } catch {
                Console.err("Lỗi: \(redactedSecrets(in: String(describing: error)))")
                exit(1)
            }
        }
    }

    /// Lỗi `URLSession` in nguyên địa chỉ, mà địa chỉ WebSocket của Gemini mang khoá ở `key=`: che giá trị các tham số
    /// khoá trước khi in ra terminal (dò lỗi 25/12, M12).
    static func redactedSecrets(in text: String) -> String {
        text.replacingOccurrences(
            of: #"(?i)\b(key|api_key|apikey|access_token|token)=[^&\s"'>]+"#, with: "$1=***",
            options: .regularExpression)
    }

    static func run(_ options: ProbeOptions) async throws {
        let audio = try AudioLoader.load(options.audio)
        let activity = SpeechActivity(audio: audio)
        var glossary = Glossary.standard
        if let url = options.glossary {
            glossary = try JSONDecoder().decode(Glossary.self, from: Data(contentsOf: url))
        }
        let terms = options.sendTerms ? glossary.hints() : []
        let config = RecognizerConfig(
            vendor: options.vendor, model: options.model, language: options.language,
            vendorTranslation: options.translation == .vendor, terms: terms, endpoint: options.endpoint)
        try config.validate()
        let key = try Keychain.key(for: options.vendor.rawValue)
        let reference = try options.reference.map { try String(contentsOf: $0, encoding: .utf8) }

        let clock = ProbeClock()
        var pipeline: TranslationPipeline?
        if options.translation == .haiku || options.translation == .sonnet {
            let anthropic = try Keychain.key(for: "anthropic")
            let translator = ClaudeTranslator(key: anthropic, mode: options.translation, fallbacks: options.fallbacks)
            pipeline = TranslationPipeline(
                translator: translator, defaultLanguage: Self.defaultLanguage(options.language), glossary: glossary,
                clock: { clock.now() })
        }
        let recorder = EventRecorder(pipeline: pipeline)
        let minutes = String(format: "%.1f", audio.duration / 60)
        Console.err("Đang gửi \(minutes) phút âm thanh tới \(options.vendor.rawValue) theo nhịp thời gian thật…")
        try await stream(audio.chunks(), config: config, key: key, clock: clock, recorder: recorder, pipeline: pipeline)
        await pipeline?.finish()

        let info = ProbeRunInfo(
            vendor: options.vendor, model: config.model, translation: options.translation, language: options.language,
            audioName: options.audio.lastPathComponent, audioDuration: audio.duration, date: Date(),
            termCount: min(terms.count, 300), asrUSDPerHour: options.asrUSDPerHour)
        let events = await recorder.events
        let records = await pipeline?.records ?? []
        let summary = ProbeSummary(
            info: info, events: events, records: records, reference: reference, terms: glossary.hints(),
            activity: activity)
        try write(summary, events: events, records: records, options: options)
        Console.out(summary.markdown())
    }

    /// Ngôn ngữ của chữ chốt không mang nhãn: theo ngôn ngữ đặt; tự nhận thì để đường ống đoán theo chữ cái.
    static func defaultLanguage(_ language: ProbeLanguage) -> String? {
        switch language {
        case .vi: "vi"
        case .en: "en"
        case .auto: nil
        }
    }

    /// Dịch vụ đóng kết nối trước khi nhận hết âm thanh: báo lỗi thay vì viết báo cáo cho một phần tệp.
    static func requireComplete(_ outcome: StreamRunner.Outcome, total: Int, vendor: ASRVendor) throws {
        guard outcome.closedEarly else {
            return
        }
        let sent = String(format: "%.1f", Double(outcome.sentChunks) * ProbeAudio.chunkDuration)
        let all = String(format: "%.1f", Double(total) * ProbeAudio.chunkDuration)
        let message = "\(vendor.rawValue) đóng kết nối sau \(sent)/\(all) giây âm thanh; không viết báo cáo."
        throw ProbeError.service(message)
    }

    // MARK: - Kết nối từng dịch vụ

    static func stream(
        _ chunks: [Data], config: RecognizerConfig, key: String, clock: ProbeClock, recorder: EventRecorder,
        pipeline: TranslationPipeline?
    ) async throws {
        let startText: (Data) -> Frame = { .text(String(decoding: $0, as: UTF8.self)) }
        switch config.vendor {
        case .soniox:
            var request = URLRequest(url: config.endpoint ?? SonioxProtocol.endpoint)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            let box = SonioxBox()
            let runner = StreamRunner(
                request: request, start: startText(SonioxProtocol.startMessage(config)), waitForSetup: false,
                encode: { .binary($0) }, end: { _ in .text("") }, drain: 30,
                parser: MessageParser { try box.parser.parse($0, at: $1) }, clock: clock, recorder: recorder,
                pipeline: pipeline)
            let outcome = try await runner.run(chunks: chunks, from: 0)
            try requireComplete(outcome, total: chunks.count, vendor: config.vendor)
        case .deepgram:
            var request = URLRequest(url: try DeepgramProtocol.url(config))
            request.setValue("Token \(key)", forHTTPHeaderField: "Authorization")
            let language = config.language
            let runner = StreamRunner(
                request: request, start: nil, waitForSetup: false, encode: { .binary($0) },
                end: { _ in .text(DeepgramProtocol.closeMessage) }, drain: 30,
                parser: MessageParser { try DeepgramProtocol.parse($0, at: $1, language: language) }, clock: clock,
                recorder: recorder, pipeline: pipeline)
            let outcome = try await runner.run(chunks: chunks, from: 0)
            try requireComplete(outcome, total: chunks.count, vendor: config.vendor)
        case .speechmatics:
            var request = URLRequest(url: config.endpoint ?? SpeechmaticsProtocol.endpoint)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            let language = config.language
            let runner = StreamRunner(
                request: request, start: startText(SpeechmaticsProtocol.startMessage(config)), waitForSetup: true,
                encode: { .binary($0) },
                end: { .text(String(decoding: SpeechmaticsProtocol.endMessage(lastSequence: $0), as: UTF8.self)) },
                drain: 30, parser: MessageParser { try SpeechmaticsProtocol.parse($0, at: $1, language: language) },
                clock: clock, recorder: recorder, pipeline: pipeline)
            let outcome = try await runner.run(chunks: chunks, from: 0)
            if !outcome.setupComplete {
                throw ProbeError.service("Speechmatics không báo RecognitionStarted trong 15 giây.")
            }
            try requireComplete(outcome, total: chunks.count, vendor: config.vendor)
        case .gemini:
            try await streamGemini(
                chunks, config: config, key: key, clock: clock, recorder: recorder, pipeline: pipeline)
        }
    }

    /// Gemini giới hạn mỗi phiên khoảng 10 phút: khi phiên đóng giữa chừng, nối lại bằng mã nối phiên và gửi tiếp
    /// từ khối chưa gửi. Phiên không nhận `customVocabulary` thì thử lại không có nó.
    static func streamGemini(
        _ chunks: [Data], config: RecognizerConfig, key: String, clock: ProbeClock, recorder: EventRecorder,
        pipeline: TranslationPipeline?
    ) async throws {
        let request = URLRequest(url: try GeminiProtocol.url(config, key: key))
        var first = 0
        var handle: String?
        var vocabulary = !config.terms.isEmpty
        var reconnects = 0
        while first < chunks.count {
            let offset = Double(first) * ProbeAudio.chunkDuration
            let language = config.language
            let setup = GeminiProtocol.setupMessage(config, vocabulary: vocabulary, resumption: handle)
            let runner = StreamRunner(
                request: request, start: .text(String(decoding: setup, as: UTF8.self)), waitForSetup: true,
                encode: { .text(String(decoding: GeminiProtocol.audioMessage($0), as: UTF8.self)) },
                end: { _ in .text(String(decoding: GeminiProtocol.audioEnd, as: UTF8.self)) }, drain: 8,
                parser: MessageParser { try GeminiProtocol.parse($0, at: $1, offset: offset, language: language) },
                clock: clock, recorder: recorder, pipeline: pipeline)
            let outcome = try await runner.run(chunks: chunks, from: first)
            if !outcome.setupComplete {
                guard vocabulary else {
                    throw ProbeError.service("Gemini không báo setupComplete trong 15 giây.")
                }
                vocabulary = false
                let note = ProbeEvent(kind: .error, at: clock.now(), text: "", detail: "Gemini: bỏ customVocabulary")
                await recorder.record([note])
                continue
            }
            guard outcome.closedEarly else {
                return
            }
            reconnects += 1
            guard reconnects <= 20 else {
                throw ProbeError.service("Gemini đóng phiên quá 20 lần.")
            }
            handle = outcome.resumptionHandle ?? handle
            first = outcome.sentChunks
            let note = ProbeEvent(kind: .error, at: clock.now(), text: "", detail: "Gemini: nối lại lần \(reconnects)")
            await recorder.record([note])
        }
    }

    // MARK: - Ghi tệp

    static func write(
        _ summary: ProbeSummary, events: [ProbeEvent], records: [TranslationRecord], options: ProbeOptions
    ) throws {
        let base = options.report.deletingPathExtension()
        try Data(summary.markdown().utf8).write(to: options.report)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let lines = try events.map { String(decoding: try encoder.encode($0), as: UTF8.self) }
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: base.appendingPathExtension("events.jsonl"))
        try Data((summary.transcript + "\n").utf8).write(to: base.appendingPathExtension("transcript.txt"))
        if !records.isEmpty {
            let text = records.sorted { $0.sequence < $1.sequence }.map { record in
                let latency = String(format: "%.2f", record.latency)
                let result = record.error.map { "[lỗi: \($0)]" } ?? record.translation
                let header = "[\(record.sourceLanguage)→\(record.targetLanguage), \(latency) s]"
                return "\(header) \(record.source)\n=> \(result)"
            }
            let joined = text.joined(separator: "\n\n") + "\n"
            try Data(joined.utf8).write(to: base.appendingPathExtension("translation.txt"))
        }
        if let url = options.summary {
            var table = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            if table.isEmpty {
                table = ProbeSummary.summaryHeader + "\n"
            }
            table += summary.summaryRow() + "\n"
            try Data(table.utf8).write(to: url)
        }
    }
}

/// Bộ đọc Soniox có trạng thái; chỉ tác vụ nhận dùng, tuần tự.
final class SonioxBox: @unchecked Sendable {
    var parser = SonioxProtocol.Parser()
}
