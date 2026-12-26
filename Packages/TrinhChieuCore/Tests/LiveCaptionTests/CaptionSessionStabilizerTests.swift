import Foundation
import Scripture
import Testing

@testable import LiveCaption

extension SessionHarness {
    /// Bản nháp của một lời (cùng `id`), đưa vào lúc `time`, rồi `tick` theo nhịp 0,1 giây tới `until`.
    func draftThenTick(
        _ text: String, id: UUID, at time: TimeInterval, until: TimeInterval, final: Bool = false,
        language: CaptionLanguage = .undetermined
    ) async {
        clock.set(time)
        await session.ingest(
            TranscriptSegment(
                id: id, language: language, text: text, isFinal: final, startTime: 0, endTime: time))
        var step = 1
        while time + Double(step) * 0.1 <= until + 1e-9 {
            clock.set(time + Double(step) * 0.1)
            await session.tick()
            step += 1
        }
    }
}

@Suite("Phiên phụ đề với lớp chốt sớm")
struct CaptionSessionStabilizerTests {
    @Test("Bản nháp không nhãn: chốt sớm thành câu tiếng Việt và dịch trước khi bộ nhận dạng chốt câu")
    func draftsBecomeUnitsEarly() async throws {
        let harness = SessionHarness(targets: [.english]) { $0.stabilizer = .init() }
        let id = UUID()
        await harness.draftThenTick("Chúng ta hãy cùng cầu nguyện.", id: id, at: 1, until: 2)
        await harness.settle()
        let request = try #require(await harness.request("Chúng ta hãy cùng cầu nguyện."))
        #expect(request.source == .vietnamese)
        #expect(await harness.texts() == [EchoTranslator.echo(request)])
        // Đoạn chốt thật tới sau, giống hệt: không dịch lại, không thêm dòng.
        await harness.draftThenTick("Chúng ta hãy cùng cầu nguyện.", id: id, at: 12, until: 12.5, final: true)
        await harness.settle()
        #expect(await harness.translator.requests.count == 1)
        #expect(await harness.session.stats.units == 1)
    }

    @Test("Lời tiếng Anh không nhãn: nguồn tiếng Anh, dịch sang tiếng Việt")
    func englishDrafts() async throws {
        let harness = SessionHarness(targets: [.vietnamese]) { $0.stabilizer = .init() }
        await harness.draftThenTick("Let us pray for the church today.", id: UUID(), at: 1, until: 2)
        await harness.settle()
        let request = try #require(await harness.request("Let us pray for the church today."))
        #expect(request.source == .english)
        #expect(request.target == .vietnamese)
    }

    @Test("Cụm còn trên màn bị bộ nhận dạng đổi nhiều: lời gốc thay tại chỗ, bản dịch dịch lại một lần")
    func revisionReplacesInPlace() async throws {
        let harness = SessionHarness(targets: [.vietnamese, .english]) { $0.stabilizer = .init() }
        let id = UUID()
        await harness.draftThenTick("Chúng ta hãy cầu nguyện cho Hội Thánh.", id: id, at: 1, until: 2)
        await harness.settle()
        #expect(await harness.texts(.vietnamese) == ["Chúng ta hãy cầu nguyện cho Hội Thánh."])
        let firstLine = try #require(await harness.lines(.english).first)
        await harness.draftThenTick("Chúng ta hãy cầu xin cho đất nước.", id: id, at: 3, until: 3.2, final: true)
        await harness.settle()
        #expect(await harness.texts(.vietnamese) == ["Chúng ta hãy cầu xin cho đất nước."])
        let expected = EchoTranslator.echo(
            TranslationRequest(text: "Chúng ta hãy cầu xin cho đất nước.", source: .vietnamese, target: .english))
        let replaced = await eventually { await harness.texts(.english) == [expected] }
        #expect(replaced)
        #expect(await harness.lines(.english).map(\.id) == [firstLine.id])
        #expect(await harness.session.stats.revised == 1)
        #expect(await harness.translator.requests.count == 2)
    }

    @Test("Cụm đã trôi khỏi màn: bỏ sự kiện sửa, không dịch lại")
    func revisionAfterLineGone() async {
        let harness = SessionHarness(targets: [.english]) { $0.stabilizer = .init(reviseWindow: 60) }
        let id = UUID()
        await harness.draftThenTick("Chúng ta hãy cầu nguyện cho Hội Thánh.", id: id, at: 1, until: 2)
        await harness.settle()
        // Dòng lên màn ở lần dựng khung kế tiếp, rồi tự tắt sau `clearAfterSilence` không có dòng mới.
        harness.clock.set(2.5)
        #expect(await !harness.texts().isEmpty)
        harness.clock.set(15)
        #expect(await harness.texts().isEmpty)
        await harness.draftThenTick("Chúng ta hãy cầu xin cho đất nước.", id: id, at: 20, until: 20.2, final: true)
        await harness.settle()
        #expect(await harness.session.stats.revisionsSkipped == 1)
        #expect(await harness.translator.requests.count == 1)
    }

    @Test("Tắt lớp chốt sớm: bản nháp bị bỏ qua như TP.3a, đoạn chốt không nhãn vẫn được gắn ngôn ngữ")
    func disabledKeepsOldBehaviour() async throws {
        let harness = SessionHarness(targets: [.vietnamese])
        let id = UUID()
        await harness.draftThenTick("Let us pray for the church.", id: id, at: 1, until: 3)
        await harness.settle()
        #expect(await harness.session.stats.units == 0)
        await harness.draftThenTick("Let us pray for the church.", id: id, at: 4, until: 4.2, final: true)
        await harness.settle()
        let request = try #require(await harness.request("Let us pray for the church."))
        #expect(request.source == .english)
    }

    @Test("Nghỉ (đang chiếu bài hát) rồi đặt lại: bỏ bản nháp đang dở, không sập")
    func restingDropsDrafts() async {
        let harness = SessionHarness(targets: [.english]) { $0.stabilizer = .init() }
        let id = UUID()
        await harness.draftThenTick("Chúng ta hãy cùng", id: id, at: 1, until: 1.2)
        await harness.session.setResting(true)
        await harness.draftThenTick("Chúng ta hãy cùng cầu nguyện.", id: id, at: 1.3, until: 3)
        await harness.session.setResting(false)
        await harness.session.reset()
        await harness.draftThenTick("Amen.", id: UUID(), at: 4, until: 5)
        await harness.settle()
        #expect(await harness.request("Chúng ta hãy cùng cầu nguyện.") == nil)
    }

    @Test("K9: nghỉ ngắn giữa lời đang nói dở: chữ nói tiếp sau lúc nghỉ lên phụ đề ngay, chữ trong lúc nghỉ bị bỏ")
    func restingResumesSameUtterance() async {
        let harness = SessionHarness(targets: [.english]) { $0.stabilizer = .init() }
        let id = UUID()
        await harness.draftThenTick("Chúng ta hãy cùng", id: id, at: 1, until: 1.2)
        await harness.session.setResting(true)
        await harness.draftThenTick("Chúng ta hãy cùng hát bài thánh ca", id: id, at: 1.3, until: 3)
        await harness.session.setResting(false)
        await harness.draftThenTick("Chúng ta hãy cùng hát bài thánh ca này", id: id, at: 3.1, until: 3.2)
        await harness.draftThenTick(
            "Chúng ta hãy cùng hát bài thánh ca này. Bây giờ mời Hội Thánh ngồi xuống.", id: id, at: 3.3, until: 8)
        await harness.settle()
        let texts = await harness.translator.requests.map(\.text)
        #expect(texts.contains { $0.contains("mời Hội Thánh ngồi xuống") }, "\(texts)")
        #expect(!texts.contains { $0.contains("thánh ca") }, "\(texts)")
    }

    @Test("Địa chỉ Kinh Thánh bị cắt sang cụm sau: vẫn nhận nhờ các từ cuối của cụm trước, phát một lần")
    func referenceAcrossChunks() async {
        let scripture = FakeScripture(texts: ["Giăng 3:16": [.vietnamese: "Vì Đức Chúa Trời yêu thương thế gian."]])
        let harness = SessionHarness(targets: [.english], scripture: scripture) { $0.stabilizer = .init() }
        await harness.draftThenTick("Chúng ta cùng đọc sách Giăng", id: UUID(), at: 1, until: 1.2, final: true)
        await harness.draftThenTick("3:16 nhé.", id: UUID(), at: 2, until: 2.2, final: true)
        await harness.draftThenTick("Amen, cảm tạ Chúa.", id: UUID(), at: 3, until: 3.2, final: true)
        await harness.settle()
        let detected = await harness.events().filter { event in
            if case .scriptureDetected(let reference, _) = event { return reference.canonical == "Giăng 3:16" }
            return false
        }
        #expect(detected.count == 1)
    }

    @Test("Sự kiện sửa từ bộ chốt sớm chạy ngoài phiên: áp như sự kiện trong phiên; id lạ thì bỏ")
    func externalRevise() async throws {
        let harness = SessionHarness(targets: [.vietnamese]) { $0.stabilizer = .init() }
        let id = UUID()
        await harness.draftThenTick("Chúng ta hãy cầu nguyện.", id: id, at: 1, until: 1.2, final: true)
        await harness.settle()
        #expect(await harness.texts(.vietnamese) == ["Chúng ta hãy cầu nguyện."])
        await harness.session.revise(id: id, text: "Chúng ta hãy cùng hát.")
        #expect(await harness.texts(.vietnamese) == ["Chúng ta hãy cùng hát."])
        await harness.session.revise(id: UUID(), text: "Không có dòng này.")
        #expect(await harness.session.stats.revisionsSkipped == 1)
        #expect(await harness.session.stats.revised == 1)
    }

    @Test("Sửa tới khi bản dịch đầu còn đang chạy: chờ dòng vào khung rồi mới dịch lại, chỉ áp bản sửa sau cùng")
    func revisionWhileFirstTranslationRunning() async throws {
        let harness = SessionHarness(targets: [.english]) { $0.stabilizer = .init() }
        await harness.translator.setDefault(.hold)
        let id = UUID()
        await harness.draftThenTick("Chúng ta hãy cầu nguyện cho Hội Thánh.", id: id, at: 1, until: 2)
        let chunk = DraftStabilizer.chunkID(utterance: id, firstWord: 0)
        await harness.session.revise(id: chunk, text: "Chúng ta hãy cầu xin cho đất nước.")
        await harness.session.revise(id: chunk, text: "Chúng ta hãy cầu xin cho Hội Thánh.")
        #expect(await harness.session.stats.revisionsSkipped == 0)
        await harness.translator.setDefault(.echo)
        await harness.translator.release("Chúng ta hãy cầu nguyện cho Hội Thánh.")
        await harness.settle()
        harness.clock.set(2.5)
        await harness.session.tick()
        _ = await harness.texts()
        await harness.settle()
        harness.clock.set(3)
        await harness.session.tick()
        let expected = EchoTranslator.echo(
            TranslationRequest(text: "Chúng ta hãy cầu xin cho Hội Thánh.", source: .vietnamese, target: .english))
        let replaced = await eventually { await harness.texts() == [expected] }
        #expect(replaced)
        #expect(await harness.session.stats.revised == 1)
        #expect(await harness.translator.requests.count == 2)
    }
}

@Suite("Phiên phụ đề với lớp chốt sớm: đổi cấu hình và sửa liên tiếp")
struct CaptionSessionStabilizerUpdateTests {
    @Test("Tắt lớp chốt sớm khi đang giữ bản nháp rồi bật lại: bản nháp cũ không chốt ra")
    func disableDropsHeldDrafts() async {
        let harness = SessionHarness(targets: [.english]) { $0.stabilizer = .init() }
        await harness.draftThenTick("Chúng ta hãy", id: UUID(), at: 1, until: 1)
        var configuration = CaptionSessionConfiguration(targets: [.english])
        configuration.stabilizer = nil
        await harness.session.update(configuration)
        configuration.stabilizer = .init()
        await harness.session.update(configuration)
        for step in 1...40 {
            harness.clock.set(1 + Double(step) * 0.1)
            await harness.session.tick()
        }
        await harness.settle()
        #expect(await harness.session.stats.units == 0)
        #expect(await harness.translator.requests.isEmpty)
    }

    @Test("Hai lần sửa liên tiếp khi dòng đã trên màn: bản dịch của lần sửa cũ về sau không đè lần mới")
    func olderRetranslationLoses() async throws {
        let harness = SessionHarness(targets: [.english]) { $0.stabilizer = .init() }
        let id = UUID()
        await harness.draftThenTick("Chúng ta hãy cầu nguyện cho Hội Thánh.", id: id, at: 1, until: 2)
        await harness.settle()
        harness.clock.set(2.5)
        _ = await harness.texts()
        await harness.translator.setDefault(.hold)
        let chunk = DraftStabilizer.chunkID(utterance: id, firstWord: 0)
        await harness.session.revise(id: chunk, text: "Chúng ta hãy cầu xin cho đất nước.")
        await harness.session.revise(id: chunk, text: "Chúng ta hãy cầu xin cho Hội Thánh.")
        let started = await eventually { await harness.translator.requests.count == 3 }
        #expect(started)
        await harness.translator.release("Chúng ta hãy cầu xin cho Hội Thánh.")
        await harness.translator.release("Chúng ta hãy cầu xin cho đất nước.")
        await harness.settle()
        let expected = EchoTranslator.echo(
            TranslationRequest(text: "Chúng ta hãy cầu xin cho Hội Thánh.", source: .vietnamese, target: .english))
        let replaced = await eventually { await harness.texts() == [expected] }
        #expect(replaced)
        #expect(await harness.texts() == [expected])
        #expect(await harness.session.stats.revised == 2)
    }

    @Test("Nhắc lại trọn địa chỉ Kinh Thánh ở cụm ngay sau: vẫn nhận là lần nhắc mới")
    func repeatedReferenceDetected() async {
        let scripture = FakeScripture(texts: ["Giăng 3:16": [.vietnamese: "Vì Đức Chúa Trời yêu thương thế gian."]])
        let harness = SessionHarness(targets: [.english], scripture: scripture) { $0.stabilizer = .init() }
        await harness.draftThenTick("Mở Kinh Thánh Giăng 3:16.", id: UUID(), at: 1, until: 1.2, final: true)
        await harness.draftThenTick("Giăng 3:16 chép rằng.", id: UUID(), at: 2, until: 2.2, final: true)
        await harness.settle()
        let detected = await harness.events().filter { event in
            if case .scriptureDetected(let reference, _) = event { return reference.canonical == "Giăng 3:16" }
            return false
        }
        #expect(detected.count == 2)
    }

    @Test("Sự kiện sửa tới khi câu còn chờ nguồn Kinh Thánh: giữ lại, áp sau khi câu xử lý xong")
    func revisionDuringScriptureLookup() async throws {
        let scripture = GatedScripture()
        let clock = FakeCaptionClock()
        let session = CaptionSession(
            configuration: CaptionSessionConfiguration(targets: [.english], stabilizer: .init()),
            translator: ScriptedTranslator(), scripture: scripture, glossary: .standard, clock: clock,
            origin: Clock.origin)
        let id = UUID()
        clock.set(1)
        let first = Task {
            await session.ingest(
                TranscriptSegment(
                    id: id, language: .vietnamese, text: "Hôm nay đọc Giăng 3:16 với nhau.", isFinal: true,
                    startTime: 0, endTime: 1))
        }
        let waiting = await eventually { await scripture.waiting > 0 }
        #expect(waiting)
        // Đoạn chốt tới thẳng (không có bản nháp trước): cụm giữ nguyên `id` của đoạn.
        await session.revise(id: id, text: "Hôm nay đọc Giăng 3:17 với nhau.")
        await scripture.open()
        await first.value
        clock.set(1.5)
        let expected = EchoTranslator.echo(
            TranslationRequest(text: "Hôm nay đọc Giăng 3:17 với nhau.", source: .vietnamese, target: .english))
        let replaced = await eventually {
            await session.tick()
            return (await session.frame().lines[.english] ?? []).map(\.text) == [expected]
        }
        #expect(replaced)
        #expect(await session.stats.revised == 1)
        #expect(await session.stats.revisionsSkipped == 0)
    }
}

/// Nguồn Kinh Thánh giữ mọi lời hỏi tới khi mở (giả lập tra cứu chậm).
actor GatedScripture: ScriptureTextProviding {
    private var continuations: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false
    var waiting: Int { continuations.count }

    func text(for reference: ScriptureReference, language: CaptionLanguage) async -> String? {
        if !isOpen {
            await withCheckedContinuation { continuations.append($0) }
        }
        return nil
    }

    nonisolated func translationCode(for language: CaptionLanguage) -> String { "vi1925" }

    func open() {
        isOpen = true
        for continuation in continuations { continuation.resume() }
        continuations = []
    }
}
