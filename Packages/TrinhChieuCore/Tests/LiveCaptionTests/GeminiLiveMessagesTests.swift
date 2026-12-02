import Foundation
import Testing

@testable import LiveCaption

private func object(_ data: Data) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func segments(_ events: [GeminiLiveEvent]) -> [TranscriptSegment] {
    events.compactMap {
        if case .segment(let segment) = $0 { return segment }
        return nil
    }
}

@Suite("Thông điệp Gemini Live")
struct GeminiLiveMessagesTests {
    @Test("Tin cấu hình: chỉ lấy chữ của âm thanh vào, gắn mã mọi ngôn ngữ trong cặp")
    func setupMessage() throws {
        let single = try object(
            GeminiLiveMessages.setup(languages: [.vietnamese], hints: ["Tiệc Thánh", "  ", "Giăng"]))
        let setup = try #require(single["setup"] as? [String: Any])
        #expect(setup["model"] as? String == "models/gemini-3.5-transcribe-live")
        #expect((setup["generationConfig"] as? [String: Any])?["responseModalities"] as? [String] == ["TEXT"])
        let transcription = try #require(setup["inputAudioTranscription"] as? [String: Any])
        #expect(transcription["languageCodes"] as? [String] == ["vi-VN"])
        #expect(transcription["customVocabulary"] as? [String] == ["Tiệc Thánh", "Giăng"])
        #expect((setup["sessionResumption"] as? [String: String])?.isEmpty == true)

        let both = try object(GeminiLiveMessages.setup(languages: [.vietnamese, .english], hints: []))
        let bothTranscription = try #require(
            (both["setup"] as? [String: Any])?["inputAudioTranscription"] as? [String: Any])
        #expect(bothTranscription["languageCodes"] as? [String] == ["vi-VN", "en-US"])
        let open = try object(
            GeminiLiveMessages.setup(languages: [.vietnamese, .english], hints: [], restrictLanguages: false))
        let openTranscription = (open["setup"] as? [String: Any])?["inputAudioTranscription"] as? [String: Any]
        #expect(openTranscription?["languageCodes"] as? [String] == [])
        #expect(bothTranscription["customVocabulary"] == nil)

        let resumed = try object(
            GeminiLiveMessages.setup(model: "m", languages: [.english], hints: ["x"], resumption: "h1"))
        let resumedSetup = try #require(resumed["setup"] as? [String: Any])
        #expect(resumedSetup["model"] as? String == "models/m")
        #expect((resumedSetup["sessionResumption"] as? [String: String])?["handle"] == "h1")
        #expect((resumedSetup["inputAudioTranscription"] as? [String: Any])?["customVocabulary"] == nil)

        let many = (0..<1_000).map { "từ \($0)" }
        let capped = try object(GeminiLiveMessages.setup(languages: [.vietnamese], hints: many))
        let cappedSetup = capped["setup"] as? [String: Any]
        let cappedTranscription = cappedSetup?["inputAudioTranscription"] as? [String: Any]
        let vocabulary = cappedTranscription?["customVocabulary"] as? [String]
        #expect(vocabulary?.count == GeminiLiveMessages.maxHints)
    }

    @Test("Tin âm thanh: PCM little-endian base64, khung dài chia nhiều tin, khung rỗng không gửi")
    func audioMessages() throws {
        let messages = GeminiLiveMessages.audio([1, -2])
        #expect(messages.count == 1)
        let input = try object(messages[0])["realtimeInput"] as? [String: Any]
        let blob = try #require(input?["audio"] as? [String: String])
        #expect(blob == ["data": "AQD+/w==", "mimeType": "audio/pcm;rate=16000"])
        #expect(GeminiLiveMessages.audio([]).isEmpty)
        #expect(GeminiLiveMessages.audio([Int16](repeating: 0, count: 40_000)).count == 3)
        let end = try object(GeminiLiveMessages.audioStreamEnd)
        #expect((end["realtimeInput"] as? [String: Any])?["audioStreamEnd"] as? Bool == true)
    }

    @Test("Địa chỉ: khoá trong tham số key; khoá rỗng thì không dựng")
    func address() {
        #expect(GeminiLiveMessages.url(key: "k")?.absoluteString.hasSuffix("BidiGenerateContent?key=k") == true)
        #expect(GeminiLiveMessages.url(key: "") == nil)
    }

    @Test("Bản nháp của một lời cùng id, đoạn chốt dùng id đó, lời sau id mới; không nhãn thì chưa rõ ngôn ngữ")
    func draftsAndFinals() {
        var decoder = GeminiLiveDecoder(session: "s")
        let first = segments(
            decoder.decode(Data(#"{"serverContent":{"interimInputTranscription":{"text":"Sáng nay"}}}"#.utf8), at: 1))
        let second = segments(
            decoder.decode(
                Data(#"{"serverContent":{"interimInputTranscription":{"text":" Sáng nay chúng ta "}}}"#.utf8), at: 1.1))
        let final = segments(
            decoder.decode(
                Data(#"{"serverContent":{"inputTranscription":{"text":"Sáng nay chúng ta cầu nguyện."}}}"#.utf8),
                at: 12))
        let next = segments(
            decoder.decode(
                Data(#"{"serverContent":{"interimInputTranscription":{"text":"Amen","languageCode":"en-US"}}}"#.utf8),
                at: 13))
        #expect(first.count == 1 && second.count == 1 && final.count == 1 && next.count == 1)
        #expect(first[0].id == second[0].id && second[0].id == final[0].id && next[0].id != final[0].id)
        #expect(second[0].text == "Sáng nay chúng ta" && !second[0].isFinal)
        #expect(final[0].isFinal && final[0].startTime == 1 && final[0].endTime == 12)
        #expect(first[0].language == .undetermined)
        #expect(next[0].language == .english && next[0].startTime == 13)
        // Cùng phiên, cùng dữ liệu: cùng id (chạy lại được).
        var again = GeminiLiveDecoder(session: "s")
        let replay = segments(
            again.decode(Data(#"{"serverContent":{"interimInputTranscription":{"text":"x"}}}"#.utf8), at: 0))
        #expect(replay.first?.id == first[0].id)
    }

    @Test("Nối phiên mới: lời dở bỏ, lời sau id mới")
    func newConnection() {
        var decoder = GeminiLiveDecoder()
        let before = segments(
            decoder.decode(Data(#"{"serverContent":{"interimInputTranscription":{"text":"Chúng ta"}}}"#.utf8), at: 1))
        decoder.startNewConnection()
        let after = segments(
            decoder.decode(Data(#"{"serverContent":{"interimInputTranscription":{"text":"Chúng ta"}}}"#.utf8), at: 2))
        #expect(before.first?.id != after.first?.id)
        #expect(after.first?.startTime == 2)
    }

    @Test("Sẵn sàng, mã nối phiên, goAway, lỗi dịch vụ")
    func controlMessages() {
        var decoder = GeminiLiveDecoder()
        #expect(decoder.decode(Data(#"{"setupComplete":{}}"#.utf8), at: 0) == [.ready])
        let update = #"{"sessionResumptionUpdate":{"newHandle":"abc","resumable":true}}"#
        #expect(decoder.decode(Data(update.utf8), at: 0) == [.resumption(handle: "abc")])
        let notResumable = #"{"sessionResumptionUpdate":{"newHandle":"abc","resumable":false}}"#
        #expect(decoder.decode(Data(notResumable.utf8), at: 0).isEmpty)
        #expect(decoder.decode(Data(#"{"goAway":{"timeLeft":"5s"}}"#.utf8), at: 0) == [.goAway(timeLeft: 5)])
        #expect(decoder.decode(Data(#"{"goAway":{}}"#.utf8), at: 0) == [.goAway(timeLeft: nil)])
        let long = String(repeating: "a", count: 5_000)
        let error = decoder.decode(Data(#"{"error":{"code":429,"message":"\#(long)"}}"#.utf8), at: 0)
        #expect(error == [.serviceError(code: 429, message: String(repeating: "a", count: 200))])
        // Tin của mô hình không phải chữ của âm thanh vào: bỏ qua.
        let model = #"{"serverContent":{"modelTurn":{"parts":[{"text":"Xin chào"}]},"turnComplete":true}}"#
        #expect(decoder.decode(Data(model.utf8), at: 0).isEmpty)
        #expect(decoder.malformed == 0)
    }

    @Test("Tin hỏng, cụt, lạ, rất dài, thời gian NaN: không sập, đếm tin hỏng")
    func malformedMessages() {
        var decoder = GeminiLiveDecoder()
        let broken: [Data] = [
            Data(), Data("{".utf8), Data(#"{"serverContent":{"inputTrans"#.utf8), Data("[1,2]".utf8), Data("{}".utf8),
            Data("null".utf8), Data([0xFF, 0xFE, 0x00]),
            Data(repeating: 0x20, count: GeminiLiveDecoder.maxMessageBytes + 1),
        ]
        for data in broken {
            #expect(decoder.decode(data, at: 0) == [.malformed])
        }
        #expect(decoder.malformed == broken.count)
        let odd = [
            #"{"serverContent":{"inputTranscription":{"text":42}}}"#,
            #"{"serverContent":{"inputTranscription":{"text":"   "}}}"#,
            #"{"serverContent":"x"}"#, #"{"goAway":"soon"}"#, #"{"error":"x"}"#,
            #"{"sessionResumptionUpdate":{"newHandle":7,"resumable":true}}"#,
        ]
        for text in odd {
            _ = decoder.decode(Data(text.utf8), at: .nan)
        }
        let huge = String(repeating: "chữ ", count: 3_000)
        let cut = segments(
            decoder.decode(Data(#"{"serverContent":{"inputTranscription":{"text":"\#(huge)x"}}}"#.utf8), at: .nan))
        #expect(cut.first?.text.count == GeminiLiveDecoder.maxTextLength)
        #expect(cut.first?.endTime == 0)
        #expect(GeminiLiveDecoder.duration("0.5s") == 0.5 && GeminiLiveDecoder.duration("xs") == nil)
        #expect(GeminiLiveDecoder.duration(2) == 2 && GeminiLiveDecoder.duration(nil) == nil)
    }
}
