import Foundation
import LiveCaption
import Testing

@testable import SpeechProbeKit

/// Bộ dịch giả: trả bản dịch cố định theo câu nguồn, đếm token cố định.
struct FakeTranslator: ProbeTranslator {
    var replies: [String: TranslatorReply]

    func translate(_ prompt: TranslationPrompt) async throws -> TranslatorReply {
        for (source, reply) in replies where prompt.user.hasSuffix(source) {
            return reply
        }
        throw ProbeError.service("không có bản dịch")
    }
}

/// Đồng hồ giả cho đường ống dịch.
final class ManualClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: TimeInterval = 0

    func set(_ time: TimeInterval) {
        lock.withLock { value = time }
    }

    func now() -> TimeInterval {
        lock.withLock { value }
    }
}

@Suite("Dịch bằng Claude")
struct TranslationTests {
    static let prompt = TranslationPrompt(system: "SYSTEM", user: "TRANSLATE\nXin chào")

    @Test("Haiku: tắt suy nghĩ, effort thấp, lưu đệm lời nhắc hệ thống, không dự phòng")
    func haikuBody() throws {
        let body = try decoded(ClaudeMessages.body(Self.prompt, mode: .haiku, fallbacks: true))
        #expect(body["model"] as? String == "claude-haiku-5-5")
        #expect((body["thinking"] as? [String: String])?["type"] == "disabled")
        #expect((body["output_config"] as? [String: String])?["effort"] == "low")
        let system = try #require((body["system"] as? [[String: Any]])?.first)
        #expect(system["text"] as? String == "SYSTEM")
        #expect((system["cache_control"] as? [String: String])?["type"] == "ephemeral")
        #expect(body["fallbacks"] == nil)
        #expect(ClaudeMessages.headers(mode: .haiku, fallbacks: true)["anthropic-beta"] == nil)
    }

    @Test("Sonnet: between_tools, dự phòng phía máy chủ khi bật")
    func sonnetBody() throws {
        let body = try decoded(ClaudeMessages.body(Self.prompt, mode: .sonnet, fallbacks: true))
        #expect(body["model"] as? String == "claude-sonnet-5-5")
        #expect((body["thinking"] as? [String: String])?["type"] == "between_tools")
        #expect(body["fallbacks"] as? String == "default")
        let headers = ClaudeMessages.headers(mode: .sonnet, fallbacks: true)
        #expect(headers["anthropic-beta"] == ClaudeMessages.fallbackBeta)
        #expect(headers["anthropic-version"] == ClaudeMessages.apiVersion)
        let plain = try decoded(ClaudeMessages.body(Self.prompt, mode: .sonnet, fallbacks: false))
        #expect(plain["fallbacks"] == nil)
        #expect(throws: ProbeError.self) {
            try ClaudeMessages.body(Self.prompt, mode: .vendor, fallbacks: false)
        }
    }

    @Test("Đọc trả lời: chữ, token có lưu đệm, từ chối, lỗi")
    func parseReply() throws {
        let json = """
            {"content":[{"type":"thinking","thinking":""},{"type":"text","text":"Hello"}],"stop_reason":"end_turn",
             "usage":{"input_tokens":40,"output_tokens":3,"cache_read_input_tokens":600,
                      "cache_creation_input_tokens":0}}
            """
        let reply = try ClaudeMessages.parse(Data(json.utf8))
        #expect(reply.text == "Hello" && !reply.refused)
        #expect(reply.usage == TokenUsage(input: 40, output: 3, cacheRead: 600, cacheWrite: 0))
        let refusal = #"{"content":[],"stop_reason":"refusal","usage":{"input_tokens":5,"output_tokens":0}}"#
        #expect(try ClaudeMessages.parse(Data(refusal.utf8)).refused)
        let error = #"{"type":"error","error":{"type":"overloaded_error","message":"busy"}}"#
        #expect(throws: ProbeError.self) {
            try ClaudeMessages.parse(Data(error.utf8))
        }
    }

    @Test("Giá: có và không có lưu đệm")
    func price() {
        let usage = TokenUsage(input: 1_000_000, output: 1_000_000, cacheRead: 1_000_000, cacheWrite: 0)
        #expect(abs(TranslatorPrice.haiku.cost(usage) - 0.61) < 1e-9)
        #expect(abs(TranslatorPrice.haiku.costWithoutCache(usage) - 0.70) < 1e-9)
        #expect(TranslatorPrice.of(.vendor) == nil && TranslatorPrice.of(.sonnet) == .sonnet)
    }

    @Test("Đường ống: gom chữ chốt thành câu, dịch, đo trễ từ cuối câu nguồn, đếm thuật ngữ dịch sai")
    func pipeline() async throws {
        let clock = ManualClock()
        let translator = FakeTranslator(replies: [
            "Ân điển của Đức Chúa Trời.": TranslatorReply(
                text: "The grace of the Lord.", usage: TokenUsage(input: 10, output: 5)),
            "Hội Thánh cầu nguyện.": TranslatorReply(text: "", refused: true),
        ])
        let pipeline = TranslationPipeline(translator: translator, defaultLanguage: "vi", clock: { clock.now() })
        clock.set(2)
        await pipeline.add(
            ProbeEvent(kind: .final, at: 2, text: "Ân điển của", language: "vi", audioStart: 0.5, audioEnd: 1.2))
        await pipeline.add(ProbeEvent(kind: .partial, at: 2.1, text: "Đức Chúa", language: "vi"))
        await pipeline.add(
            ProbeEvent(kind: .final, at: 2.5, text: "Đức Chúa Trời.", language: "vi", audioStart: 1.2, audioEnd: 1.8))
        await pipeline.add(
            ProbeEvent(kind: .final, at: 3, text: "Hội Thánh cầu nguyện.", audioStart: 2, audioEnd: 2.6))
        clock.set(3.4)
        await pipeline.finish()
        let records = await pipeline.records.sorted { $0.sequence < $1.sequence }
        #expect(records.count == 2)
        let first = try #require(records.first)
        #expect(first.source == "Ân điển của Đức Chúa Trời." && first.targetLanguage == "en")
        #expect(first.translation == "The grace of the Lord." && first.error == nil)
        #expect(first.audioEnd == 1.8)
        #expect(first.usage.input == 10)
        // "Đức Chúa Trời" trong bảng thuật ngữ dịch là "God"; bản dịch dùng "the Lord" nên tính một lần sai.
        #expect(first.glossaryMisses == ["God"])
        #expect(records[1].error == "refusal" && records[1].translation.isEmpty)
    }

    @Test("Đường ống: nhịp đồng hồ cắt câu chưa có dấu chấm khi lặng quá lâu")
    func tickFlushes() async {
        let clock = ManualClock()
        let translator = FakeTranslator(replies: ["Xin chào Hội Thánh": TranslatorReply(text: "Hello, church")])
        let pipeline = TranslationPipeline(translator: translator, defaultLanguage: "vi", clock: { clock.now() })
        await pipeline.add(
            ProbeEvent(kind: .final, at: 1.5, text: "Xin chào Hội Thánh", language: "vi", audioStart: 0, audioEnd: 1))
        await pipeline.tick(at: 1.5)
        await pipeline.tick(at: 2.5)
        await pipeline.finish()
        let records = await pipeline.records
        #expect(records.map(\.translation) == ["Hello, church"])
    }

    @Test("Đoán ngôn ngữ chữ không nhãn: dấu tiếng Việt là vi, còn lại là en")
    func guessesLanguage() {
        #expect(TranslationPipeline.guessLanguage("Xin chào Hội Thánh") == "vi")
        #expect(TranslationPipeline.guessLanguage("Đức") == "vi")
        #expect(TranslationPipeline.guessLanguage("Amen") == "en")
        #expect(TranslationPipeline.guessLanguage("Welcome to church") == "en")
    }

    @Test("Ngôn ngữ tự nhận: chữ tiếng Anh không nhãn được dịch sang tiếng Việt")
    func autoLanguageUnlabeledEnglish() async {
        let reply = TranslatorReply(text: "Chào mừng đến Hội Thánh.")
        let translator = FakeTranslator(replies: ["Welcome to church.": reply])
        let pipeline = TranslationPipeline(translator: translator, defaultLanguage: nil, clock: { 0 })
        await pipeline.add(ProbeEvent(kind: .final, at: 1, text: "Welcome to church.", audioStart: 0, audioEnd: 1))
        await pipeline.finish()
        let records = await pipeline.records
        #expect(records.count == 1)
        #expect(records.first?.sourceLanguage == "en" && records.first?.targetLanguage == "vi")
        #expect(records.first?.translation == "Chào mừng đến Hội Thánh.")
    }
}
