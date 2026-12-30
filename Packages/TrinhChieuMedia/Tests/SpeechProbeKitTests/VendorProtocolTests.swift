import Foundation
import Testing

@testable import SpeechProbeKit

/// Đọc lại tin nhắn JSON công cụ dựng, để so từng trường.
func decoded(_ data: Data) throws -> [String: Any] {
    try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@Suite("Giao thức các dịch vụ nhận dạng")
struct VendorProtocolTests {
    @Test("Tổ hợp không hợp lệ bị từ chối trước khi kết nối")
    func validation() {
        #expect(throws: ProbeError.self) {
            try RecognizerConfig(vendor: .deepgram, language: .vi, vendorTranslation: true).validate()
        }
        #expect(throws: ProbeError.self) {
            try RecognizerConfig(vendor: .deepgram, language: .auto).validate()
        }
        #expect(throws: ProbeError.self) {
            try RecognizerConfig(vendor: .speechmatics, language: .auto).validate()
        }
        #expect(throws: Never.self) {
            try RecognizerConfig(vendor: .soniox, language: .auto, vendorTranslation: true).validate()
            try RecognizerConfig(vendor: .gemini, language: .auto).validate()
        }
        #expect(RecognizerConfig.target(of: "vi") == "en" && RecognizerConfig.target(of: "en") == "vi")
    }

    // MARK: - Soniox

    @Test("Soniox: tin cấu hình PCM 16 kHz, gợi ý ngôn ngữ, từ riêng, dịch hai chiều")
    func sonioxStart() throws {
        let config = RecognizerConfig(
            vendor: .soniox, language: .auto, vendorTranslation: true, terms: ["Hội Thánh"])
        let message = try decoded(SonioxProtocol.startMessage(config))
        #expect(message["model"] as? String == "stt-rt-v6")
        #expect(message["audio_format"] as? String == "s16le")
        #expect(message["sample_rate"] as? Int == 16_000)
        #expect(message["language_hints"] as? [String] == ["vi", "en"])
        #expect((message["context"] as? [String: Any])?["terms"] as? [String] == ["Hội Thánh"])
        let translation = try #require(message["translation"] as? [String: String])
        #expect(translation == ["type": "two_way", "language_a": "vi", "language_b": "en"])
        #expect(message["api_key"] == nil)
    }

    @Test("Soniox: token chốt, nháp, dịch tách thành ba sự kiện; bản dịch mang mốc đoạn chốt")
    func sonioxParse() throws {
        let json = """
            {"tokens":[
              {"text":"Ân","start_ms":1000,"end_ms":1200,"confidence":0.9,"is_final":true,"language":"vi"},
              {"text":" điển","start_ms":1200,"end_ms":1500,"confidence":0.8,"is_final":true,"language":"vi"},
              {"text":"<end>","is_final":true},
              {"text":" của","start_ms":1600,"end_ms":1700,"is_final":false,"language":"vi"},
              {"text":"Grace","is_final":true,"language":"en","translation_status":"translation"}
            ],"final_audio_proc_ms":1500,"total_audio_proc_ms":1700}
            """
        var parser = SonioxProtocol.Parser()
        let output = try parser.parse(Data(json.utf8), at: 2)
        #expect(output.events.map(\.kind) == [.final, .partial, .translation])
        let final = output.events[0]
        #expect(final.text == "Ân điển" && final.language == "vi" && final.confidence == 0.8)
        #expect(final.audioStart == 1 && final.audioEnd == 1.5 && final.latency == 0.5)
        #expect(output.events[1].text == "của")
        #expect(output.events[2].text == "Grace" && output.events[2].audioEnd == 1.5)
        #expect(!output.finished)
        let done = try parser.parse(Data(#"{"tokens":[],"finished":true}"#.utf8), at: 3)
        #expect(done.finished && done.events.isEmpty)
    }

    @Test("M26: Soniox chốt nửa từ ở tin này, nửa sau ở tin sau: gộp thành một từ, không tách đôi")
    func sonioxSplitWord() throws {
        var parser = SonioxProtocol.Parser()
        let first = """
            {"tokens":[
              {"text":"Xin","start_ms":0,"end_ms":200,"confidence":0.9,"is_final":true,"language":"vi"},
              {"text":" chà","start_ms":200,"end_ms":350,"confidence":0.7,"is_final":true,"language":"vi"}
            ]}
            """
        let held = try parser.parse(Data(first.utf8), at: 1)
        #expect(held.events.map(\.text) == ["Xin"])
        let second = """
            {"tokens":[
              {"text":"o","start_ms":350,"end_ms":400,"confidence":0.8,"is_final":true,"language":"vi"},
              {"text":" bạn","start_ms":450,"end_ms":600,"is_final":false,"language":"vi"}
            ]}
            """
        let output = try parser.parse(Data(second.utf8), at: 2)
        let final = try #require(output.events.first { $0.kind == .final })
        #expect(final.text == "chào" && final.audioStart == 0.2 && final.audioEnd == 0.4 && final.confidence == 0.7)
        #expect(output.events.contains { $0.kind == .partial && $0.text == "bạn" })
        let done = try parser.parse(Data(#"{"tokens":[],"finished":true}"#.utf8), at: 3)
        #expect(done.events.isEmpty)
    }

    @Test("M26: hết phiên thì đưa ra nốt từ đang giữ")
    func sonioxFlushOnFinish() throws {
        var parser = SonioxProtocol.Parser()
        let first = #"{"tokens":[{"text":" Amen","start_ms":0,"end_ms":300,"is_final":true,"language":"vi"}]}"#
        #expect(try parser.parse(Data(first.utf8), at: 1).events.isEmpty)
        let done = try parser.parse(Data(#"{"tokens":[],"finished":true}"#.utf8), at: 2)
        #expect(done.events.map(\.text) == ["Amen"] && done.finished)
    }

    @Test("Soniox: tin lỗi ném lỗi dịch vụ")
    func sonioxError() {
        var parser = SonioxProtocol.Parser()
        let json = #"{"tokens":[],"error_code":401,"error_type":"unauthenticated","error_message":"bad key"}"#
        #expect(throws: ProbeError.self) {
            try parser.parse(Data(json.utf8), at: 0)
        }
    }

    // MARK: - Deepgram

    @Test("Deepgram: địa chỉ có mô hình, ngôn ngữ, PCM 16 kHz, từ khoá")
    func deepgramURL() throws {
        let config = RecognizerConfig(vendor: .deepgram, language: .vi, terms: ["Hội Thánh", "ân điển"])
        let url = try DeepgramProtocol.url(config)
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(url.host == "api.deepgram.com")
        #expect(value("model") == "nova-3" && value("language") == "vi")
        #expect(value("encoding") == "linear16" && value("sample_rate") == "16000")
        #expect(value("interim_results") == "true")
        #expect(items.filter { $0.name == "keyterm" }.compactMap(\.value) == ["Hội Thánh", "ân điển"])
    }

    @Test("Deepgram: kết quả chốt và nháp, Metadata là xong")
    func deepgramParse() throws {
        let final = """
            {"type":"Results","start":2.0,"duration":1.5,"is_final":true,"speech_final":true,
             "channel":{"alternatives":[{"transcript":"Xin chào Hội Thánh","confidence":0.93}]}}
            """
        let output = try DeepgramProtocol.parse(Data(final.utf8), at: 4, language: .vi)
        let event = try #require(output.events.first)
        #expect(event.kind == .final && event.text == "Xin chào Hội Thánh" && event.language == "vi")
        #expect(event.audioStart == 2 && event.audioEnd == 3.5 && event.confidence == 0.93)
        let partial = #"{"type":"Results","is_final":false,"channel":{"alternatives":[{"transcript":"Xin"}]}}"#
        #expect(try DeepgramProtocol.parse(Data(partial.utf8), at: 1, language: .vi).events.first?.kind == .partial)
        let empty = #"{"type":"Results","is_final":true,"channel":{"alternatives":[{"transcript":""}]}}"#
        #expect(try DeepgramProtocol.parse(Data(empty.utf8), at: 1, language: .vi).events.isEmpty)
        #expect(try DeepgramProtocol.parse(Data(#"{"type":"Metadata"}"#.utf8), at: 5, language: .vi).finished)
    }

    // MARK: - Speechmatics

    @Test("Speechmatics: StartRecognition có ngôn ngữ, từ riêng, dịch sang tiếng kia; EndOfStream có số khối")
    func speechmaticsMessages() throws {
        let config = RecognizerConfig(vendor: .speechmatics, language: .vi, vendorTranslation: true, terms: ["Mục sư"])
        let start = try decoded(SpeechmaticsProtocol.startMessage(config))
        #expect(start["message"] as? String == "StartRecognition")
        let format = try #require(start["audio_format"] as? [String: Any])
        #expect(format["encoding"] as? String == "pcm_s16le" && format["sample_rate"] as? Int == 16_000)
        let transcription = try #require(start["transcription_config"] as? [String: Any])
        #expect(transcription["language"] as? String == "vi")
        #expect(transcription["additional_vocab"] as? [[String: String]] == [["content": "Mục sư"]])
        let translation = try #require(start["translation_config"] as? [String: Any])
        #expect(translation["target_languages"] as? [String] == ["en"])
        let end = try decoded(SpeechmaticsProtocol.endMessage(lastSequence: 42))
        #expect(end["message"] as? String == "EndOfStream" && end["last_seq_no"] as? Int == 42)
    }

    @Test("Speechmatics: sẵn sàng, chữ chốt, bản dịch, kết thúc, lỗi")
    func speechmaticsParse() throws {
        let started = #"{"message":"RecognitionStarted","id":"x"}"#
        #expect(try SpeechmaticsProtocol.parse(Data(started.utf8), at: 0, language: .en).setupComplete)
        let transcript = """
            {"message":"AddTranscript","metadata":{"start_time":1.0,"end_time":2.2,"transcript":"Grace and peace. "},
             "results":[{"type":"word","start_time":1.0,"end_time":1.4,
               "alternatives":[{"content":"Grace","confidence":0.7,"language":"en"}]}]}
            """
        let final = try #require(
            try SpeechmaticsProtocol.parse(Data(transcript.utf8), at: 3, language: .en).events.first)
        #expect(final.kind == .final && final.text == "Grace and peace." && final.language == "en")
        #expect(final.audioEnd == 2.2 && final.confidence == 0.7)
        let translation = """
            {"message":"AddTranslation","language":"vi","results":[
              {"content":"Ân điển và bình an.","start_time":1.0,"end_time":2.2}]}
            """
        let translated = try #require(
            try SpeechmaticsProtocol.parse(Data(translation.utf8), at: 4, language: .en).events.first)
        #expect(translated.kind == .translation && translated.text == "Ân điển và bình an.")
        #expect(translated.audioEnd == 2.2)
        let end = #"{"message":"EndOfTranscript"}"#
        #expect(try SpeechmaticsProtocol.parse(Data(end.utf8), at: 5, language: .en).finished)
        let error = #"{"message":"Error","type":"not_authorised","reason":"bad key"}"#
        #expect(throws: ProbeError.self) {
            try SpeechmaticsProtocol.parse(Data(error.utf8), at: 0, language: .en)
        }
    }

    // MARK: - Gemini

    @Test("Gemini: khoá trong tham số key, tin setup chỉ lấy chữ của âm thanh vào")
    func geminiSetup() throws {
        let config = RecognizerConfig(vendor: .gemini, language: .vi, terms: ["Tiệc Thánh"])
        let url = try GeminiProtocol.url(config, key: "k")
        #expect(url.absoluteString.hasSuffix("BidiGenerateContent?key=k"))
        let message = try decoded(GeminiProtocol.setupMessage(config, vocabulary: true, resumption: nil))
        let setup = try #require(message["setup"] as? [String: Any])
        #expect(setup["model"] as? String == "models/gemini-3.5-transcribe-live")
        #expect((setup["generationConfig"] as? [String: Any])?["responseModalities"] as? [String] == ["TEXT"])
        let transcription = try #require(setup["inputAudioTranscription"] as? [String: Any])
        #expect(transcription["languageCodes"] as? [String] == ["vi-VN"])
        #expect(transcription["customVocabulary"] as? [String] == ["Tiệc Thánh"])
        let resumed = try decoded(GeminiProtocol.setupMessage(config, vocabulary: false, resumption: "h1"))
        let resumedSetup = try #require(resumed["setup"] as? [String: Any])
        #expect((resumedSetup["sessionResumption"] as? [String: String])?["handle"] == "h1")
        #expect((resumedSetup["inputAudioTranscription"] as? [String: Any])?["customVocabulary"] == nil)
        let audio = try decoded(GeminiProtocol.audioMessage(Data([1, 2, 3])))
        let blob = try #require((audio["realtimeInput"] as? [String: Any])?["audio"] as? [String: String])
        #expect(blob == ["data": "AQID", "mimeType": "audio/pcm;rate=16000"])
    }

    @Test("Gemini: sẵn sàng, chữ nháp và chốt cộng mốc đầu phiên, mã nối phiên, goAway")
    func geminiParse() throws {
        let ready = try GeminiProtocol.parse(Data(#"{"setupComplete":{}}"#.utf8), at: 0, offset: 0, language: .vi)
        #expect(ready.setupComplete)
        let final = """
            {"serverContent":{"inputTranscription":{"text":"Hallelujah","languageCode":"en-US",
             "startOffset":"1.5s","endOffset":"2.250s"}}}
            """
        let output = try GeminiProtocol.parse(Data(final.utf8), at: 603, offset: 600, language: .auto)
        let event = try #require(output.events.first)
        #expect(event.kind == .final && event.language == "en")
        #expect(event.audioStart == 601.5 && event.audioEnd == 602.25)
        let interim = #"{"serverContent":{"interimInputTranscription":{"text":"Halle"}}}"#
        let partial = try GeminiProtocol.parse(Data(interim.utf8), at: 1, offset: 0, language: .vi)
        #expect(partial.events.first?.kind == .partial && partial.events.first?.language == "vi")
        let update = #"{"sessionResumptionUpdate":{"newHandle":"abc","resumable":true}}"#
        let handle = try GeminiProtocol.parse(Data(update.utf8), at: 1, offset: 0, language: .vi).resumptionHandle
        #expect(handle == "abc")
        let goAway = Data(#"{"goAway":{"timeLeft":"5s"}}"#.utf8)
        let away = try GeminiProtocol.parse(goAway, at: 1, offset: 0, language: .vi)
        #expect(away.goAway && away.events.first?.kind == .error)
        #expect(GeminiProtocol.duration("0.5s") == 0.5 && GeminiProtocol.duration("x") == nil)
    }
}
