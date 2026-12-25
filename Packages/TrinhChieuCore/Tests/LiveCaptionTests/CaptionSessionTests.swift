import Foundation
import Scripture
import Testing

@testable import LiveCaption

@Suite("Phiên phụ đề")
struct CaptionSessionTests {
    static let john316vi = "Vì Đức Chúa Trời yêu thương thế gian, đến nỗi đã ban Con một của Ngài"
    static let john316en = "For God so loved the world, that he gave his only begotten Son"
    static let scripture = FakeScripture(texts: ["Giăng 3:16": [.vietnamese: john316vi, .english: john316en]])

    // MARK: Nhận lời gốc

    @Test("Đoạn nháp chỉ phát sự kiện, không gọi bộ dịch, không lên khung")
    func partialOnlyEmitsEvent() async {
        let harness = SessionHarness()
        let draft = segment("Chúa yêu", 0, 1, isFinal: false)
        await harness.session.ingest(draft)
        #expect(await harness.translator.started == 0)
        #expect(await harness.session.frame().isEmpty)
        #expect(await harness.events() == [.partial(draft)])
    }

    @Test("Câu tiếng Việt, đích tiếng Anh: gọi dịch một lần, dòng mang id câu, nguồn dịch máy")
    func translatesSentence() async throws {
        let harness = SessionHarness()
        let id = UUID()
        harness.clock.set(2)
        await harness.session.ingest(segment("Chúa yêu thương anh em.", 0, 2, id: id))
        await harness.settle()
        let line = try #require(await harness.lines().first)
        #expect(line.id == id)
        #expect(line.text == "[en] Chua yeu thuong anh em.")
        #expect(line.origin == .machine)
        #expect(await harness.translator.started == 1)
        let stats = await harness.session.stats
        #expect(stats.units == 1 && stats.translated == 1)
        #expect(stats.latencies == [0])
    }

    @Test("Phát sự kiện câu cho mỗi câu gom được")
    func emitsUnitEvents() async {
        let harness = SessionHarness()
        await harness.say("Một. Hai.", at: 0)
        await harness.settle()
        let units = await harness.events().compactMap { event -> String? in
            if case .unit(let unit) = event { return unit.text }
            return nil
        }
        #expect(units == ["Một.", "Hai."])
    }

    @Test("Câu chưa xong được cắt khi lặng, ở nhịp tick")
    func tickFlushesOpenSentence() async {
        let harness = SessionHarness()
        harness.clock.set(1)
        await harness.session.ingest(segment("Chúng ta cùng cầu nguyện", 0, 1))
        #expect(await harness.translator.started == 0)
        harness.clock.set(2.5)
        await harness.session.tick()
        await harness.settle()
        #expect(await harness.texts() == ["[en] Chung ta cung cau nguyen"])
    }

    // MARK: Ngữ cảnh và bảng thuật ngữ

    @Test("Ngữ cảnh là tối đa 8 câu nguồn liền trước cùng ngôn ngữ")
    func contextIsPreviousSentences() async {
        let harness = SessionHarness()
        let texts = ["Một.", "Hai.", "Ba.", "Bốn.", "Năm.", "Sáu.", "Bảy.", "Tám.", "Chín.", "Mười."]
        for (index, text) in texts.enumerated() {
            await harness.say(text, at: Double(index))
        }
        await harness.settle()
        #expect(await harness.request("Một.")?.context == [])
        #expect(await harness.request("Ba.")?.context == ["Một.", "Hai."])
        #expect(await harness.request("Bốn.")?.context == ["Một.", "Hai.", "Ba."])
        #expect(await harness.request("Chín.")?.context == Array(texts[0..<8]))
        #expect(await harness.request("Mười.")?.context == Array(texts[1..<9]))
    }

    @Test("Người nói mới: câu sau không mang ngữ cảnh, phong cách của người trước")
    func newSpeakerClearsContext() async {
        let harness = SessionHarness()
        await harness.say("Câu của Mục sư.", at: 0)
        await harness.settle()
        await harness.session.newSpeaker()
        await harness.say("Câu của khách.", at: 2)
        await harness.say("Câu tiếp của khách.", at: 4)
        await harness.settle()
        #expect(await harness.request("Câu của khách.")?.context == [])
        #expect(await harness.request("Câu tiếp của khách.")?.context == ["Câu của khách."])
    }

    @Test("Ngữ cảnh bỏ câu đã cách quá 180 giây")
    func contextDropsOldSentences() async {
        let harness = SessionHarness()
        await harness.say("Câu cũ.", at: 0)
        await harness.say("Câu vừa.", at: 150)
        await harness.say("Câu mới.", at: 200)
        await harness.settle()
        #expect(await harness.request("Câu mới.")?.context == ["Câu vừa."])
    }

    @Test("Ngữ cảnh không lấy câu khác ngôn ngữ nguồn")
    func contextSameLanguageOnly() async {
        let harness = SessionHarness(targets: [.english, .vietnamese])
        await harness.say("Câu tiếng Việt.", at: 0)
        await harness.say("An English sentence.", at: 1, language: .english)
        await harness.say("Câu thứ hai.", at: 2)
        await harness.settle()
        #expect(await harness.request("Câu thứ hai.")?.context == ["Câu tiếng Việt."])
        let toVietnamese = await harness.translator.requests.filter { $0.target == .vietnamese }
        #expect(toVietnamese.map(\.context) == [[]])
    }

    @Test("Yêu cầu dịch mang các mục bảng thuật ngữ có trong câu")
    func requestCarriesGlossary() async {
        let harness = SessionHarness()
        await harness.say("Đức Thánh Linh ban ân điển cho Hội Thánh.", at: 0)
        await harness.settle()
        let glossary = await harness.translator.requests.first?.glossary.map(\.vi)
        #expect(glossary == ["Đức Thánh Linh", "ân điển", "Hội Thánh"])
    }

    @Test("Bản dịch không dùng đúng chữ đích của bảng thuật ngữ: đếm, không sửa")
    func countsGlossaryMisses() async {
        let harness = SessionHarness()
        await harness.translator.set(.text("The Holy Ghost gives grace."), for: "Đức Thánh Linh")
        await harness.say("Đức Thánh Linh ban ân điển.", at: 0)
        await harness.settle()
        #expect(await harness.session.stats.glossaryMisses == 1)
        #expect(await harness.texts() == ["The Holy Ghost gives grace."])
    }

    // MARK: Chọn cách làm

    @Test("Lời gốc đúng ngôn ngữ đích: giữ nguyên, không gọi dịch cho ngôn ngữ đó")
    func passthroughSameLanguage() async {
        let harness = SessionHarness(targets: [.english, .vietnamese])
        await harness.say("Chúa ban bình an.", at: 0)
        await harness.settle()
        let vietnamese = await harness.lines(.vietnamese)
        #expect(vietnamese.map(\.text) == ["Chúa ban bình an."])
        #expect(vietnamese.first?.origin == .passthrough)
        #expect(await harness.texts(.english) == ["[en] Chua ban binh an."])
        #expect(await harness.translator.requests.map(\.target) == [.english])
        #expect(await harness.session.stats.passthrough == 1)
    }

    @Test("Chính sách ẩn: lời gốc đúng ngôn ngữ đích không hiện")
    func hideSameLanguage() async {
        let harness = SessionHarness(targets: [.english, .vietnamese]) { $0.sameLanguagePolicy = .hide }
        await harness.say("Chúa ban bình an.", at: 0)
        await harness.settle()
        #expect(await harness.lines(.vietnamese).isEmpty)
        #expect(await harness.texts(.english) == ["[en] Chua ban binh an."])
    }

    @Test("Thông dịch xen kẽ: không gọi bộ dịch lần nào, mỗi tiếng chỉ hiện lời nói bằng tiếng đó")
    func interleavedNeverTranslates() async {
        let harness = SessionHarness(targets: [.english, .vietnamese], mode: .interleaved)
        await harness.say("Chúa yêu thương anh em.", at: 0)
        await harness.say("God loves you all.", at: 1, language: .english)
        await harness.say("Hãy cùng cầu nguyện.", at: 2)
        await harness.settle()
        #expect(await harness.translator.started == 0)
        #expect(await harness.texts(.vietnamese) == ["Chúa yêu thương anh em.", "Hãy cùng cầu nguyện."])
        #expect(await harness.texts(.english) == ["God loves you all."])
    }

    // MARK: Kinh Thánh

    @Test("Đọc câu Kinh Thánh vừa nêu: lấy nguyên văn bản dịch đích, không gọi bộ dịch cho câu đó")
    func scriptureReading() async throws {
        let harness = SessionHarness(scripture: Self.scripture) {
            $0.layout = CaptionLayout(maxCharactersPerLine: 200)
        }
        await harness.say("Chúng ta cùng đọc Giăng 3:16.", at: 0, 2)
        await harness.say(Self.john316vi + ".", at: 3, 8)
        await harness.settle()
        let requests = await harness.translator.requests.map(\.text)
        #expect(requests == ["Chúng ta cùng đọc Giăng 3:16."])
        let line = try #require(await harness.lines().last)
        #expect(line.text == Self.john316en)
        #expect(line.origin == .scripture(translation: "kjv", reference: "Giăng 3:16"))
        #expect(await harness.session.stats.scripture == 1)
    }

    @Test("K1: lời đọc cắt thành ba cụm chỉ hiện nguyên văn một lần, các cụm sau không gọi bộ dịch")
    func scriptureReadingInChunksShownOnce() async throws {
        let harness = SessionHarness(scripture: Self.scripture) {
            $0.layout = CaptionLayout(maxCharactersPerLine: 200)
        }
        await harness.say("Chúng ta cùng đọc Giăng 3:16.", at: 0, 2)
        await harness.say("Vì Đức Chúa Trời yêu thương thế gian.", at: 3, 5)
        await harness.say("Đến nỗi đã ban Con một.", at: 5, 7)
        await harness.say("Đã ban Con một của Ngài.", at: 7, 9)
        await harness.settle()
        let requests = await harness.translator.requests.map(\.text)
        #expect(requests == ["Chúng ta cùng đọc Giăng 3:16."])
        let scriptureLines = await harness.lines().filter { $0.text == Self.john316en }
        #expect(scriptureLines.count == 1)
        #expect(await harness.session.stats.scripture == 1)
        #expect(await harness.session.stats.scriptureCovered == 2)
    }

    @Test("K1: nêu lại cùng địa chỉ sau khi ứng viên cũ hết hạn thì hiện lại nguyên văn")
    func scriptureShownAgainAfterNewMention() async throws {
        let harness = SessionHarness(scripture: Self.scripture) {
            $0.layout = CaptionLayout(maxCharactersPerLine: 200)
        }
        await harness.say("Chúng ta cùng đọc Giăng 3:16.", at: 0, 2)
        await harness.say(Self.john316vi + ".", at: 3, 8)
        await harness.say("Xin đọc lại Giăng 3:16.", at: 40, 42)
        await harness.say(Self.john316vi + ".", at: 43, 48)
        await harness.settle()
        #expect(await harness.session.stats.scripture == 2)
        #expect(await harness.session.stats.scriptureCovered == 0)
    }

    @Test("K1: nguyên văn quá dài (cả chương) không hiện thành một khối, cụm đọc được dịch máy")
    func longScriptureFallsBackToMachine() async {
        let chapterVi = Array(repeating: Self.john316vi, count: 12).joined(separator: " ")
        let chapterEn = Array(repeating: Self.john316en, count: 12).joined(separator: " ")
        let scripture = FakeScripture(texts: ["Giăng 3:16": [.vietnamese: chapterVi, .english: chapterEn]])
        let harness = SessionHarness(scripture: scripture)
        await harness.say("Chúng ta cùng đọc Giăng 3:16.", at: 0, 2)
        await harness.say(Self.john316vi + ".", at: 3, 8)
        await harness.settle()
        #expect(await harness.translator.requests.count == 2)
        #expect(await harness.session.stats.scripture == 0)
    }

    @Test("Nhận địa chỉ: phát sự kiện kèm thời điểm nêu")
    func scriptureDetectedEvent() async throws {
        let harness = SessionHarness(scripture: Self.scripture)
        await harness.say("Chúng ta cùng đọc Giăng 3:16.", at: 4, 6)
        await harness.settle()
        let detected = await harness.events().compactMap { event -> TimeInterval? in
            if case .scriptureDetected(let reference, let time) = event, reference.canonical == "Giăng 3:16" {
                return time
            }
            return nil
        }
        #expect(detected == [4])
    }

    @Test("Thiếu bản dịch Kinh Thánh của ngôn ngữ đích: rơi về dịch máy")
    func scriptureFallsBackToMachine() async {
        let scripture = FakeScripture(texts: ["Giăng 3:16": [.vietnamese: Self.john316vi]])
        let harness = SessionHarness(scripture: scripture)
        await harness.say("Chúng ta cùng đọc Giăng 3:16.", at: 0, 2)
        await harness.say(Self.john316vi + ".", at: 3, 8)
        await harness.settle()
        #expect(await harness.translator.requests.count == 2)
        #expect(await harness.lines().last?.origin == .machine)
        #expect(await harness.session.stats.scripture == 0)
    }

    @Test("Đọc câu quá 20 giây sau khi nêu: dịch máy như thường")
    func scriptureCandidateExpires() async {
        let harness = SessionHarness(scripture: Self.scripture)
        await harness.say("Chúng ta cùng đọc Giăng 3:16.", at: 0, 2)
        await harness.say(Self.john316vi + ".", at: 25, 30)
        await harness.settle()
        #expect(await harness.translator.requests.count == 2)
    }

    @Test("Không có nguyên văn nguồn: không nhận ứng viên, không phát sự kiện")
    func noSourceTextNoCandidate() async {
        let harness = SessionHarness()
        await harness.say("Chúng ta cùng đọc Giăng 3:16.", at: 0, 2)
        await harness.say(Self.john316vi + ".", at: 3, 8)
        await harness.settle()
        #expect(await harness.translator.requests.count == 2)
        let events = await harness.events()
        #expect(!events.contains { if case .scriptureDetected = $0 { return true } else { return false } })
    }

    // MARK: Thứ tự

    @Test("Bản dịch về ngược thứ tự vẫn lên đúng thứ tự câu")
    func outOfOrderReplies() async {
        let harness = SessionHarness()
        await harness.translator.set(.hold, for: "Câu một")
        await harness.say("Câu một.", at: 0)
        await harness.say("Câu hai.", at: 1)
        await harness.settle(held: 1)
        #expect(await harness.texts().isEmpty)
        await harness.translator.release("Câu một")
        await harness.settle()
        #expect(await harness.texts() == ["[en] Cau mot.", "[en] Cau hai."])
    }

    @Test("Câu trước lỗi: câu sau lên ngay, không chờ")
    func failureReleasesLaterLines() async {
        let harness = SessionHarness()
        await harness.translator.set(.hold, for: "Câu một")
        await harness.say("Câu một.", at: 0)
        await harness.say("Câu hai.", at: 1)
        await harness.settle(held: 1)
        await harness.translator.release("Câu một", with: .failure)
        await harness.settle()
        #expect(await harness.texts() == ["[en] Cau hai."])
        #expect(await harness.session.stats.failed == 1)
    }

    @Test("Hai ngôn ngữ đích độc lập: tiếng này chờ không giữ tiếng kia")
    func targetsAreIndependent() async {
        let harness = SessionHarness(targets: [.english, CaptionLanguage(rawValue: "ko")])
        await harness.translator.set(.hold, for: "Câu một")
        await harness.say("Câu một.", at: 0)
        await harness.settle(held: 2)
        await harness.translator.release("Câu một", target: .english)
        await harness.settle(held: 1)
        #expect(await harness.texts() == ["[en] Cau mot."])
        #expect(await harness.lines(CaptionLanguage(rawValue: "ko")).isEmpty)
    }

    // MARK: Hết giờ, quá trễ, kết quả không hợp lệ

    @Test("Hết giờ: huỷ lời gọi, câu đó không có dòng, câu sau không bị kẹt, không thử lại")
    func timeoutDoesNotBlock() async {
        let harness = SessionHarness()
        await harness.translator.set(.hold, for: "Câu một")
        await harness.say("Câu một.", at: 0)
        await harness.say("Câu hai.", at: 1)
        await harness.settle(held: 1)
        harness.clock.set(1 + 4)
        await harness.session.tick()
        await harness.settle()
        #expect(await harness.texts() == ["[en] Cau hai."])
        #expect(await harness.session.stats.timedOut == 1)
        #expect(await harness.translator.requests.filter { $0.text == "Câu một." }.count == 1)
        #expect(await eventually { await harness.translator.allFinished })
    }

    @Test("Chưa tới giờ: lời gọi vẫn chạy")
    func beforeTimeoutKeepsWaiting() async {
        let harness = SessionHarness()
        await harness.translator.set(.hold, for: "Câu một")
        await harness.say("Câu một.", at: 0)
        harness.clock.set(4.9)
        await harness.session.tick()
        #expect(await harness.session.runningCalls == 1)
        #expect(await harness.session.stats.timedOut == 0)
    }

    @Test("Bản dịch về quá trễ: bỏ, không lên khung")
    func lateReplyDropped() async {
        let harness = SessionHarness { $0.translationTimeout = 30 }
        await harness.translator.set(.hold, for: "Câu một")
        await harness.say("Câu một.", at: 0, 1)
        await harness.settle(held: 1)
        harness.clock.set(1 + 8.5)
        await harness.translator.release("Câu một")
        await harness.settle()
        #expect(await harness.session.frame().isEmpty)
        #expect(await harness.session.stats.droppedLate == 1)
    }

    @Test("Câu đã quá trễ trước khi kịp gửi: không gọi bộ dịch")
    func lateBeforeSending() async {
        let harness = SessionHarness()
        harness.clock.set(20)
        await harness.session.ingest(segment("Câu cũ.", 0, 1))
        await harness.settle()
        #expect(await harness.translator.started == 0)
        #expect(await harness.session.stats.droppedLate == 1)
    }

    @Test("Kết quả trùng nguồn hay sai ngôn ngữ: bỏ, không bao giờ đưa chữ nguồn lên chỗ tiếng đích")
    func invalidReplyDropped() async {
        let harness = SessionHarness()
        await harness.translator.set(.text("Chúa yêu thương anh em lắm."), for: "Chúa yêu")
        await harness.say("Chúa yêu thương anh em lắm.", at: 0)
        await harness.settle()
        #expect(await harness.session.frame().isEmpty)
        #expect(await harness.session.stats.droppedInvalid == 1)
    }

    @Test("Kết quả rỗng: bỏ qua lặng lẽ, không tính là không hợp lệ")
    func emptyReplySilent() async {
        let harness = SessionHarness()
        await harness.translator.set(.text("  "), for: "Khụ khụ")
        await harness.say("Khụ khụ.", at: 0)
        await harness.settle()
        #expect(await harness.session.frame().isEmpty)
        let stats = await harness.session.stats
        #expect(stats.droppedInvalid == 0 && stats.failed == 0 && stats.translated == 0)
    }

    @Test("Câu chỉ có tiếng đệm: không gửi bộ dịch, không lên khung")
    func fillerNotTranslated() async {
        let harness = SessionHarness()
        await harness.say("Ừm, ờ...", at: 0)
        await harness.say("Uh, um.", at: 1)
        await harness.settle()
        #expect(await harness.translator.requests.isEmpty)
        #expect(await harness.session.frame().isEmpty)
        #expect(CaptionSession.isFiller("Ờ à"))
        #expect(!CaptionSession.isFiller("Amen.") && !CaptionSession.isFiller("A-men"))
    }

    @Test("Bộ dịch ném lỗi liên tục: phiên không dừng, câu sau vẫn dịch khi bộ dịch hết lỗi")
    func survivesTranslatorErrors() async {
        let harness = SessionHarness()
        await harness.translator.setDefault(.failure)
        for index in 0..<5 { await harness.say("Câu lỗi \(index).", at: Double(index)) }
        await harness.settle()
        await harness.translator.setDefault(.echo)
        await harness.say("Câu tốt.", at: 6)
        await harness.settle()
        #expect(await harness.texts() == ["[en] Cau tot."])
        #expect(await harness.session.stats.failed == 5)
    }

    // MARK: Dồn ứ

    @Test("Dồn ứ: từ 3 câu chưa gửi thì gộp thành một yêu cầu, dòng mang id câu đầu")
    func backlogMerged() async throws {
        let harness = SessionHarness { $0.maxConcurrentTranslations = 1 }
        await harness.translator.set(.hold, for: "Câu một")
        let ids = (0..<4).map { _ in UUID() }
        for (index, text) in ["Câu một.", "Câu hai.", "Câu ba.", "Câu bốn."].enumerated() {
            harness.clock.set(Double(index) + 1)
            await harness.session.ingest(segment(text, Double(index), Double(index) + 1, id: ids[index]))
        }
        await harness.settle(held: 1)
        await harness.translator.release("Câu một")
        await harness.settle()
        let requests = await harness.translator.requests.map(\.text)
        #expect(requests == ["Câu một.", "Câu hai. Câu ba. Câu bốn."])
        #expect(await harness.session.stats.merged == 2)
        let lines = await harness.lines()
        #expect(lines.map(\.id).contains(ids[1]))
        #expect(lines.last?.text == "[en] Cau hai. Cau ba. Cau bon.")
    }

    @Test("Dồn ứ qua một lần đổi trang: không gộp câu khác bối cảnh trang (TP.8)")
    func backlogKeepsSlides() async {
        // Chỉ xét gộp câu: tắt dịch sẵn dòng của trang (TP.8 lớp 2) để danh sách yêu cầu chỉ có câu nói.
        let harness = SessionHarness {
            $0.maxConcurrentTranslations = 1
            $0.usePreparedLines = false
        }
        let first = SlideContext(current: ["Ân điển của Đức Chúa Trời"], language: .vietnamese, revision: 1)
        let second = SlideContext(current: ["Đức tin và việc làm"], language: .vietnamese, revision: 2)
        await harness.translator.set(.hold, for: "Câu một")
        await harness.session.update(slideContext: first)
        for (index, text) in ["Câu một.", "Câu hai.", "Câu ba.", "Câu bốn.", "Câu năm."].enumerated() {
            if index == 3 { await harness.session.update(slideContext: second) }
            harness.clock.set(Double(index) + 1)
            await harness.session.ingest(segment(text, Double(index), Double(index) + 1))
        }
        await harness.settle(held: 1)
        await harness.translator.release("Câu một")
        await harness.settle()
        let requests = await harness.translator.requests
        // Lúc thả: bốn câu chờ, gộp "hai, ba"; "bốn" khác trang nên đứng riêng, sau đó dưới ngưỡng thì không gộp.
        #expect(requests.map(\.text) == ["Câu một.", "Câu hai. Câu ba.", "Câu bốn.", "Câu năm."])
        #expect(requests.map(\.slide?.revision) == [1, 1, 2, 2])
    }

    @Test("Dồn ứ dưới ngưỡng: không gộp")
    func backlogBelowThreshold() async {
        let harness = SessionHarness { $0.maxConcurrentTranslations = 1 }
        await harness.translator.set(.hold, for: "Câu một")
        await harness.say("Câu một.", at: 0)
        await harness.say("Câu hai.", at: 1)
        await harness.say("Câu ba.", at: 2)
        await harness.settle(held: 1)
        await harness.translator.release("Câu một")
        await harness.settle()
        #expect(await harness.translator.requests.map(\.text) == ["Câu một.", "Câu hai.", "Câu ba."])
        #expect(await harness.session.stats.merged == 0)
    }

    @Test("Dồn ứ không gộp quá backlogMergeWords từ")
    func backlogWordLimit() async {
        let harness = SessionHarness {
            $0.maxConcurrentTranslations = 1
            $0.backlogMergeWords = 4
        }
        await harness.translator.set(.hold, for: "Câu một")
        for (index, text) in ["Câu một.", "Câu hai.", "Câu ba.", "Câu bốn."].enumerated() {
            await harness.say(text, at: Double(index))
        }
        await harness.settle(held: 1)
        await harness.translator.release("Câu một")
        await harness.settle()
        #expect(await harness.translator.requests.map(\.text) == ["Câu một.", "Câu hai. Câu ba.", "Câu bốn."])
    }

    @Test("Giới hạn lời gọi đồng thời chung cho mọi ngôn ngữ đích")
    func concurrencyLimit() async {
        let ko = CaptionLanguage(rawValue: "ko")
        let harness = SessionHarness(targets: [.english, ko])
        await harness.translator.setDefault(.hold)
        await harness.say("Câu một.", at: 0)
        await harness.say("Câu hai.", at: 1)
        await harness.settle(held: 2)
        #expect(await harness.translator.started == 2)
        #expect(await harness.translator.heldTexts == ["Câu một.", "Câu một."])
    }

    // MARK: Sức khoẻ

    func healthEvents(_ events: [CaptionSessionEvent]) -> [CaptionSessionHealth] {
        events.compactMap { event in
            if case .health(let health) = event { return health }
            return nil
        }
    }

    @Test("3 câu liên tiếp lỗi: failing; 3 câu liên tiếp thành công: về ok; chỉ phát khi đổi")
    func healthFailingAndRecovering() async {
        let harness = SessionHarness()
        await harness.translator.setDefault(.failure)
        for index in 0..<4 { await harness.say("Lỗi \(index).", at: Double(index)) }
        await harness.settle()
        await harness.translator.setDefault(.echo)
        for index in 0..<2 { await harness.say("Tốt \(index).", at: Double(10 + index)) }
        await harness.settle()
        await harness.say("Tốt 2.", at: 12)
        await harness.settle()
        #expect(healthEvents(await harness.events()) == [.failing, .ok])
    }

    @Test("Hết giờ cũng tính là lỗi cho sức khoẻ")
    func healthCountsTimeouts() async {
        let harness = SessionHarness { $0.maxLateness = 100 }
        await harness.translator.setDefault(.hold)
        for index in 0..<3 { await harness.say("Treo \(index).", at: Double(index)) }
        await harness.settle(held: 2)
        harness.clock.set(10)
        await harness.session.tick()
        await harness.settle(held: 1)
        harness.clock.set(20)
        await harness.session.tick()
        await harness.settle()
        #expect(await harness.session.stats.timedOut == 3)
        #expect(healthEvents(await harness.events()) == [.failing])
    }

    @Test("Trung vị độ trễ dịch vượt 3 giây: slow")
    func healthSlow() async {
        let harness = SessionHarness { $0.maxLateness = 100 }
        await harness.translator.setDefault(.hold)
        await harness.say("Chậm.", at: 0)
        await harness.settle(held: 1)
        harness.clock.advance(3.5)
        await harness.translator.release("Chậm")
        await harness.settle()
        #expect(healthEvents(await harness.events()) == [.slow])
    }

    // MARK: Nghỉ, chặn, đặt lại

    @Test("Đang nghỉ: bỏ mọi đoạn tới, không gọi bộ dịch")
    func restingIgnoresInput() async {
        let harness = SessionHarness()
        await harness.session.setResting(true)
        await harness.say("Câu khi đang hát.", at: 0)
        await harness.settle()
        #expect(await harness.translator.started == 0)
        #expect(await harness.session.stats.units == 0)
    }

    @Test("Bắt đầu nghỉ: huỷ lời gọi đang chạy, giữ ngữ cảnh cho câu sau")
    func restingCancelsButKeepsContext() async {
        let harness = SessionHarness()
        await harness.say("Câu trước.", at: 0)
        await harness.settle()
        await harness.translator.set(.hold, for: "Câu treo")
        await harness.say("Câu treo.", at: 1)
        await harness.settle(held: 1)
        await harness.session.setResting(true)
        await harness.settle()
        #expect(await eventually { await harness.translator.allFinished })
        await harness.session.setResting(false)
        await harness.say("Câu sau.", at: 10)
        await harness.settle()
        #expect(await harness.translator.requests.last?.context == ["Câu trước.", "Câu treo."])
    }

    @Test("Chặn một dòng: không lên khung")
    func blockLine() async {
        let harness = SessionHarness()
        let id = UUID()
        await harness.session.block(lineID: id)
        harness.clock.set(1)
        await harness.session.ingest(segment("Câu bị chặn.", 0, 1, id: id))
        await harness.settle()
        #expect(await harness.session.frame().isEmpty)
    }

    @Test("Giữ dòng lại trước khi hiện: dòng nằm trong pending")
    func pendingWhileHeld() async {
        let harness = SessionHarness { $0.layout = CaptionLayout(holdBeforeShow: 2) }
        await harness.say("Câu chờ.", at: 0)
        await harness.settle()
        #expect(await harness.session.pending()[.english]?.map(\.text) == ["[en] Cau cho."])
        #expect(await harness.session.frame().isEmpty)
    }

    @Test("Đặt lại: huỷ lời gọi đang chạy, xoá khung và ngữ cảnh")
    func resetCancelsAndClears() async {
        let harness = SessionHarness()
        await harness.say("Câu đầu.", at: 0)
        await harness.settle()
        await harness.translator.set(.hold, for: "Câu treo")
        await harness.say("Câu treo.", at: 1)
        await harness.settle(held: 1)
        await harness.session.reset()
        await harness.settle()
        #expect(await harness.session.frame().isEmpty)
        #expect(await eventually { await harness.translator.allFinished })
        await harness.say("Câu mới.", at: 2)
        await harness.settle()
        #expect(await harness.translator.requests.last?.context == [])
    }

    @Test("Bỏ một ngôn ngữ đích: huỷ lời gọi của tiếng đó")
    func removeTarget() async {
        let ko = CaptionLanguage(rawValue: "ko")
        let harness = SessionHarness(targets: [.english, ko])
        await harness.translator.set(.hold, for: "Câu")
        await harness.say("Câu một.", at: 0)
        await harness.settle(held: 2)
        await harness.session.update(CaptionSessionConfiguration(targets: [.english]))
        await harness.settle(held: 1)
        await harness.translator.release("Câu")
        await harness.settle()
        #expect(await harness.texts() == ["[en] Cau mot."])
        #expect(await harness.lines(ko).isEmpty)
    }

    @Test("Cấu hình mặc định đúng đặc tả và mã hoá JSON hai chiều")
    func configurationDefaults() throws {
        let configuration = CaptionSessionConfiguration(targets: [.english])
        #expect(configuration.mode == .machine && configuration.sameLanguagePolicy == .showOriginal)
        #expect(configuration.translationTimeout == 4 && configuration.maxLateness == 8)
        #expect(configuration.maxConcurrentTranslations == 2)
        #expect(configuration.backlogMergeThreshold == 3 && configuration.backlogMergeWords == 60)
        let data = try JSONEncoder().encode(configuration)
        #expect(try JSONDecoder().decode(CaptionSessionConfiguration.self, from: data) == configuration)
    }
}
