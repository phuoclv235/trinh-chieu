import Foundation
import Testing

@testable import LiveCaption

private func message(_ field: String, _ text: String, language: String? = nil) -> Data {
    var fields: [String: Any] = ["text": text]
    if let language { fields["languageCode"] = language }
    let object: [String: Any] = ["serverContent": [field: fields]]
    return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
}

private func segment(
    _ decoder: inout GeminiLiveDecoder, _ field: String, _ text: String, at time: TimeInterval,
    language: String? = nil
) -> TranscriptSegment? {
    for event in decoder.decode(message(field, text, language: language), at: time) {
        if case .segment(let segment) = event { return segment }
    }
    return nil
}

@Suite("Làm liền mạch chữ Gemini Live (Hai chiều: cụm vụn, lặp, mất đầu câu)")
struct TranscriptContinuityTests {
    @Test("Bản nháp nối tiếp bình thường: giữ nguyên văn")
    func cumulativeUnchanged() {
        var continuity = TranscriptContinuity()
        #expect(continuity.interim("Quyền", language: .vietnamese, at: 1)?.text == "Quyền")
        #expect(continuity.interim("Quyền năng của", language: .vietnamese, at: 1.2)?.text == "Quyền năng của")
        #expect(continuity.final("Quyền năng của Chúa.", language: .vietnamese, at: 2)?.text == "Quyền năng của Chúa.")
    }

    @Test("Bản nháp bắt đầu lại giữa lời: nối vào phần đã nghe, bỏ phần chồng, không mất đầu câu")
    func restartMerged() {
        var continuity = TranscriptContinuity()
        _ = continuity.interim("Chúng ta cảm tạ quyền năng", language: .vietnamese, at: 1)
        let restarted = continuity.interim("năng của Chúa", language: .vietnamese, at: 1.4)
        #expect(restarted?.text == "Chúng ta cảm tạ quyền năng của Chúa")
        let grown = continuity.interim("năng của Chúa thật lớn", language: .vietnamese, at: 1.6)
        #expect(grown?.text == "Chúng ta cảm tạ quyền năng của Chúa thật lớn")
        let final = continuity.final("năng của Chúa thật lớn lao.", language: .vietnamese, at: 2)
        #expect(final?.text == "Chúng ta cảm tạ quyền năng của Chúa thật lớn lao.")
        // Lời sau mở sạch.
        #expect(continuity.interim("Xin", language: .vietnamese, at: 9)?.text == "Xin")
    }

    @Test("Lời mới lặp đuôi lời vừa chốt: bỏ phần lặp; bản nháp còn nằm trọn trong đuôi thì chờ")
    func overlapDropped() {
        var continuity = TranscriptContinuity()
        _ = continuity.final("I will speak in Vietnamese and then in English", language: .english, at: 1)
        #expect(continuity.interim("then in", language: .english, at: 1.3) == nil)
        #expect(continuity.interim("then in English", language: .english, at: 1.5) == nil)
        let next = continuity.interim("then in English so everyone", language: .english, at: 1.8)
        #expect(next?.text == "so everyone")
        let final = continuity.final("then in English so everyone understands.", language: .english, at: 3)
        #expect(final?.text == "so everyone understands.")
    }

    @Test("Lặp tu từ ngắn hai từ, hay lời tới sau lâu: giữ nguyên")
    func shortRepeatKept() {
        var continuity = TranscriptContinuity()
        _ = continuity.final("Praise the Lord.", language: .english, at: 1)
        #expect(continuity.final("The Lord is good.", language: .english, at: 1.5)?.text == "The Lord is good.")
        _ = continuity.final("and then in English", language: .english, at: 2)
        let later = continuity.final("then in English again", language: .english, at: 9)
        #expect(later?.text == "then in English again")
    }

    @Test("Nhãn lật một tin giữa lời: giữ nhãn cũ; nói hẳn sang ngôn ngữ kia thì đổi theo")
    func labelSmoothed() {
        var continuity = TranscriptContinuity()
        #expect(continuity.interim("Chúng ta", language: .vietnamese, at: 1)?.language == .vietnamese)
        #expect(continuity.interim("Chúng ta hãy", language: .vietnamese, at: 1.1)?.language == .vietnamese)
        #expect(continuity.interim("Chúng ta hãy cùng", language: .english, at: 1.2)?.language == .vietnamese)
        let unlabelled = continuity.interim("Chúng ta hãy cùng nhau", language: .undetermined, at: 1.3)
        #expect(unlabelled?.language == .vietnamese)
        _ = continuity.interim("Chúng ta hãy cùng nhau and", language: .english, at: 1.4)
        _ = continuity.interim("Chúng ta hãy cùng nhau and now", language: .english, at: 1.5)
        let switched = continuity.interim("Chúng ta hãy cùng nhau and now we", language: .english, at: 1.6)
        #expect(switched?.language == .english)
    }

    @Test("Bộ đọc tin: bản nháp bắt đầu lại ra cả lời, cùng id; lời sau lặp đuôi bị bỏ phần lặp")
    func decoderUsesContinuity() {
        var decoder = GeminiLiveDecoder(session: "s")
        let first = segment(&decoder, "interimInputTranscription", "Hôm nay chúng ta đọc sách", at: 1, language: "vi")
        let restart = segment(&decoder, "interimInputTranscription", "sách Giăng", at: 1.5, language: "en-US")
        #expect(restart?.id == first?.id && restart?.text == "Hôm nay chúng ta đọc sách Giăng")
        #expect(restart?.language == .vietnamese && restart?.startTime == 1 && restart?.isFinal == false)
        let final = segment(&decoder, "inputTranscription", "sách Giăng đoạn ba", at: 2, language: "vi")
        #expect(final?.text == "Hôm nay chúng ta đọc sách Giăng đoạn ba" && final?.isFinal == true)
        #expect(segment(&decoder, "interimInputTranscription", "Giăng đoạn ba", at: 2.2, language: "vi") == nil)
        let next = segment(&decoder, "interimInputTranscription", "Giăng đoạn ba câu mười sáu", at: 2.5)
        #expect(next?.text == "câu mười sáu" && next?.id != final?.id && next?.startTime == 2.5)
    }

    @Test("Hàm so khớp: chồng một từ chỉ ở từ cuối; nằm trọn trong đuôi thì giữ đầu")
    func mergeRules() {
        #expect(TranscriptContinuity.merge(["a", "the", "b"], ["the", "c"]) == ["a", "the", "b", "the", "c"])
        #expect(TranscriptContinuity.merge(["a", "b"], ["b", "c"]) == ["a", "b", "c"])
        #expect(TranscriptContinuity.merge(["a", "b", "c", "d"], ["b", "c"]) == ["a", "b", "c", "d"])
        #expect(TranscriptContinuity.merge([], ["x"]) == ["x"])
        #expect(TranscriptContinuity.isRestart(old: ["Sáng", "nay"], new: ["sáng", "nay", "chúng"]) == false)
        #expect(TranscriptContinuity.isRestart(old: ["Quyền", "năng"], new: ["năng", "của"]))
        #expect(TranscriptContinuity.overlap(carry: ["x", "y"], words: []) == 0)
    }

    @Test("Bộ gom câu: cụm chốt sớm dưới 4 từ chưa hết câu thì gộp với cụm sau")
    func shortChunkJoinsNext() {
        var assembler = SentenceAssembler()
        func chunk(_ text: String, _ start: TimeInterval) -> TranscriptSegment {
            TranscriptSegment(
                id: UUID(), language: .vietnamese, text: text, isFinal: true, startTime: start, endTime: start + 0.5)
        }
        _ = assembler.add(chunk("năng của", 1))
        #expect(assembler.closeChunk(minWords: 4).isEmpty)
        _ = assembler.add(chunk("Chúa thật lớn lao", 1.6))
        #expect(assembler.closeChunk(minWords: 4).map(\.text) == ["năng của Chúa thật lớn lao"])
        let amen = assembler.add(chunk("Amen.", 3)) + assembler.closeChunk(minWords: 4)
        #expect(amen.map(\.text) == ["Amen."])
        _ = assembler.add(chunk("xin", 5))
        #expect(assembler.closeChunk(minWords: 4).isEmpty)
        #expect(assembler.flush(at: 7).map(\.text) == ["xin"])
    }
}
