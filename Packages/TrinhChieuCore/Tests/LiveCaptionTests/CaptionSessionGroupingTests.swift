import Foundation
import Testing

@testable import LiveCaption

extension SessionHarness {
    /// Một lời nói liền không dấu câu: mỗi 0,3 giây bản nháp thêm một từ (cùng `id`), `tick` mỗi 0,1 giây tới `until`.
    func speak(_ words: [String], from start: TimeInterval, until: TimeInterval) async {
        let id = UUID()
        var now = start
        var step = 0
        while now <= until + 1e-9 {
            if step % 3 == 0, step / 3 < words.count {
                let text = words.prefix(step / 3 + 1).joined(separator: " ")
                await session.ingest(
                    TranscriptSegment(
                        id: id, language: .vietnamese, text: text, isFinal: false, startTime: start, endTime: now))
            }
            await session.tick()
            step += 1
            now = start + Double(step) * 0.1
            clock.set(now)
        }
    }
}

@Suite("Gom trọn câu trước khi dịch (thử trên Mac 2026-12-02: câu bị cắt vụn)")
struct CaptionSessionGroupingTests {
    @Test("Câu nói liền không dấu, cụm chốt sớm tới rời rạc: dịch một lần cả câu khi người nói ngưng")
    func chunksJoinIntoSentence() async throws {
        let harness = SessionHarness(targets: [.english]) { $0.stabilizer = .init() }
        harness.clock.set(1)
        let words = "bây giờ thì cần nối lại để cài lên máy".split(separator: " ").map(String.init)
        await harness.speak(words, from: 1, until: 6)
        await harness.settle()
        let texts = await harness.translator.requests.map(\.text)
        #expect(texts == [words.joined(separator: " ")])
    }

    @Test("Nói liền rất lâu không ngưng: vẫn gửi đi dịch từng đoạn nhiều cụm, không mất từ")
    func longSpeechCapped() async throws {
        let harness = SessionHarness(targets: [.english]) { $0.stabilizer = .init() }
        harness.clock.set(1)
        let words = (1...24).map { "tiếng\($0)" }
        await harness.speak(words, from: 1, until: 12)
        await harness.settle()
        let texts = await harness.translator.requests.map(\.text)
        #expect(texts.count >= 2)
        #expect(texts.joined(separator: " ") == words.joined(separator: " "))
    }

    @Test("Hai chiều: nhãn bộ nhận dạng là tiếng Việt mà chữ rõ là tiếng Anh: dịch Anh → Việt")
    func clearTextOverridesLabel() async throws {
        let harness = SessionHarness(targets: [.vietnamese, .english])
        await harness.say("I will speak in Vietnamese and then in English.", at: 0, language: .vietnamese)
        await harness.settle()
        let request = try #require(await harness.request("I will speak in Vietnamese and then in English."))
        #expect(request.source == .english && request.target == .vietnamese)
        #expect(CaptionSession.clearLanguage("Amen.") == nil)
        #expect(CaptionSession.clearLanguage("Chúng ta hãy cùng cầu nguyện") == .vietnamese)
    }

    @Test("Cụm ngắn không nhãn, chữ rõ tiếng Anh, ngay sau câu tiếng Việt: theo chữ, không theo câu trước")
    func undeterminedClearEnglish() async throws {
        let harness = SessionHarness(targets: [.vietnamese, .english])
        await harness.say("Chúng ta hãy cùng nhau cầu nguyện.", at: 0)
        await harness.say("I will speak in.", at: 2, language: .undetermined)
        await harness.settle()
        let request = try #require(await harness.request("I will speak in."))
        #expect(request.source == .english && request.target == .vietnamese)
    }

    @Test("Người nói tiếng Việt chen tên tiếng Anh: cụm tên vẫn thuộc tiếng Việt; câu Anh thật thì đổi")
    func englishNameInsideVietnamese() async throws {
        let harness = SessionHarness(targets: [.vietnamese, .english])
        await harness.say("Chúng ta hãy cùng nhau cầu nguyện.", at: 0)
        await harness.say("Global Leadership Summit.", at: 2, language: .undetermined)
        await harness.settle()
        let name = try #require(await harness.request("Global Leadership Summit."))
        #expect(name.source == .vietnamese)
        #expect(!CaptionSession.switchesToEnglish("Church of God"))
        #expect(CaptionSession.switchesToEnglish("Thank you so much."))
        #expect(CaptionSession.switchesToEnglish("Thank you."))
        #expect(!CaptionSession.switchesToEnglish("Word of Life"))
        #expect(CaptionSession.switchesToEnglish("I will speak in."))
    }

    @Test("Lời đáp nói về đầu vào (\"Empty string.\") coi như rỗng; bản dịch ngắn thật thì giữ")
    func metaRepliesDropped() {
        for meta in ["Empty string.", "\"\"", "(no speech)", "[inaudible]", "N/A", "Chuỗi rỗng."] {
            #expect(ClaudeTranslator.isMetaReply(meta), "\(meta)")
        }
        for real in ["Nothing.", "Amen.", "Empty tomb.", "Yes", "Thank you."] {
            #expect(!ClaudeTranslator.isMetaReply(real), "\(real)")
        }
    }

    @Test("Ngoặc vuông giữa câu: chữ thêm thì giữ chữ bỏ ngoặc, ghi chú âm thanh thì bỏ hẳn")
    func editorialBracketsStripped() {
        #expect(
            ClaudeTranslator.strippingEditorialBrackets("We listen to the Word [of the] Lord in John 3:16.")
                == "We listen to the Word of the Lord in John 3:16.")
        #expect(ClaudeTranslator.strippingEditorialBrackets("Amen [sic], brothers.") == "Amen, brothers.")
        #expect(
            ClaudeTranslator.strippingEditorialBrackets("Praise God [applause] together.") == "Praise God together.")
        #expect(ClaudeTranslator.strippingEditorialBrackets("No brackets here.") == "No brackets here.")
    }

    @Test("Bản dịch tiếng Anh: bỏ cụm toàn tiếng Việt và câu lặp lại gần y câu trước")
    func tidiesTranslation() {
        #expect(
            ClaudeTranslator.tidied(
                "Please, everyone, be seated. Yes, please be seated, everyone. Chủ đề", target: .english)
                == "Please, everyone, be seated.")
        #expect(
            ClaudeTranslator.tidied("Pastor Nguyễn will preach. Amen.", target: .english)
                == "Pastor Nguyễn will preach. Amen.")
        #expect(ClaudeTranslator.tidied("Chủ đề hôm nay.", target: .vietnamese) == "Chủ đề hôm nay.")
        #expect(
            ClaudeTranslator.tidied("God is good. All the time.", target: .english) == "God is good. All the time.")
        // Câu Việt có từ không dấu vẫn bị bỏ khỏi bản tiếng Anh; toàn tiếng Việt thì ra rỗng.
        #expect(
            ClaudeTranslator.tidied("Praise the Lord. Chúa ban cho con bình an.", target: .english)
                == "Praise the Lord.")
        #expect(ClaudeTranslator.tidied("Chúa ban cho con bình an.", target: .english).isEmpty)
        #expect(ClaudeTranslator.isMostlyVietnamese("Răng là một") && !ClaudeTranslator.isMostlyVietnamese("Amen."))
        // Lời không nhãn: không từ nào có dấu thì là tiếng Anh; một từ đơn thì chưa đủ căn cứ.
        #expect(CaptionSession.unmarkedEnglish("North No."))
        #expect(!CaptionSession.unmarkedEnglish("Tại Tới luôn nè.") && !CaptionSession.unmarkedEnglish("Amen."))
    }
}
