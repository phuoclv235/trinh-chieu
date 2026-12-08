import Foundation
import Testing

@testable import LiveCaption

@Suite("Dịch sẵn dòng của trang (TP.8 lớp 2)")
struct SlidePhraseBookTests {
    static let grace = "Ân điển của Đức Chúa Trời ban cho mọi người"
    static let notByWorks = "Không phải bởi việc làm mà được cứu"

    static func slide(_ current: [String], next: [String] = [], revision: Int = 1) -> SlideContext {
        SlideContext(current: current, next: next, language: .vietnamese, revision: revision)
    }

    /// Sổ đã dịch xong mọi dòng của trang `context` (bản dịch = "EN: " + dòng).
    static func readyBook(
        _ context: SlideContext, targets: Set<CaptionLanguage> = [.english], limits: SlidePhraseBook.Limits = .init()
    ) -> SlidePhraseBook {
        var book = SlidePhraseBook(limits: limits)
        book.prepare(context, targets: targets)
        while let line = book.nextRequest() {
            book.complete(line.id, text: "EN: " + line.source)
        }
        return book
    }

    // MARK: Sổ dịch sẵn (thuần)

    @Test("Đọc đúng dòng (khác dấu câu, hoa thường) thì khớp; đọc một nửa dòng thì không")
    func matchWholeLineOnly() {
        let book = Self.readyBook(Self.slide([Self.grace]))
        let whole = book.match(
            "ân điển của Đức Chúa Trời ban cho mọi người!", language: .vietnamese, target: .english, mode: .following)
        #expect(whole?.text == "EN: " + Self.grace)
        let half = book.match("Ân điển của Đức Chúa Trời.", language: .vietnamese, target: .english, mode: .following)
        #expect(half == nil)
        let otherTarget = book.match(Self.grace, language: .vietnamese, target: .vietnamese, mode: .following)
        #expect(otherTarget == nil)
        let otherLanguage = book.match(Self.grace, language: .english, target: .english, mode: .following)
        #expect(otherLanguage == nil)
    }

    @Test("Phần lệch có từ phủ định: không khớp dù trùng gần hết")
    func negationBlocksMatch() {
        let book = Self.readyBook(Self.slide([Self.notByWorks]))
        let swapped = book.match(
            "Chẳng phải bởi việc làm mà được cứu.", language: .vietnamese, target: .english, mode: .following)
        #expect(swapped == nil)
        let exact = book.match(
            "Không phải bởi việc làm mà được cứu.", language: .vietnamese, target: .english, mode: .following)
        #expect(exact != nil)
        #expect(SlidePhraseBook.negationDiffers("Bởi ân điển mà được cứu", "Không bởi ân điển mà được cứu"))
        #expect(SlidePhraseBook.negationDiffers("We can do it", "We can't do it"))
        #expect(SlidePhraseBook.negationDiffers("We do it", "We do not do it"))
        // "Chúa" và "chưa" cùng khoá bỏ dấu nhưng chỉ "chưa" là phủ định.
        #expect(SlidePhraseBook.negationDiffers("Chúa đến", "chưa đến"))
        #expect(!SlidePhraseBook.negationDiffers("Không ai cả.", "không ai cả"))
    }

    @Test("Nói tự do dùng ngưỡng chặt hơn khi bám trang")
    func freeModeStricter() {
        let line = "Hãy yêu thương nhau như Ta đã yêu thương các con vậy"
        let book = Self.readyBook(Self.slide([line]))
        // 11 trên 12 âm tiết: 0,917 (dưới 0,92, trên 0,8).
        let spoken = "Hãy yêu thương nhau như Ta đã yêu thương các con."
        #expect(book.match(spoken, language: .vietnamese, target: .english, mode: .following) != nil)
        #expect(book.match(spoken, language: .vietnamese, target: .english, mode: .free) == nil)
        #expect(book.match(line, language: .vietnamese, target: .english, mode: .free) != nil)
    }

    @Test("Bỏ dòng ngắn, dòng trùng, ngôn ngữ đích trùng ngôn ngữ trang; trang hiện tại trước trang kế")
    func prepareSelectsLines() {
        var book = SlidePhraseBook()
        let context = Self.slide(
            ["Chúa yêu", Self.grace, Self.grace.uppercased() + "."], next: [Self.notByWorks])
        book.prepare(context, targets: [.english, .vietnamese])
        #expect(book.count == 2)
        let first = book.nextRequest()
        #expect(first?.source == Self.grace && first?.target == .english)
        let second = book.nextRequest()
        #expect(second?.source == Self.notByWorks)
        #expect(book.nextRequest() == nil)
        #expect(!book.hasPending)
    }

    @Test("Dòng đã dịch được nhớ: trang lặp lại không dịch lại; dòng chờ của trang cũ bị bỏ")
    func cacheAndDropPending() throws {
        var book = SlidePhraseBook()
        book.prepare(Self.slide([Self.grace]), targets: [.english])
        let next = book.nextRequest()
        let line = try #require(next)
        book.complete(line.id, text: "Grace")
        book.prepare(Self.slide([Self.notByWorks], revision: 2), targets: [.english])
        #expect(book.count == 2 && book.hasPending)
        // Đổi trang trước khi dòng kịp dịch: dòng chờ bị bỏ, dòng đã dịch còn.
        book.prepare(Self.slide([Self.grace], revision: 3), targets: [.english])
        #expect(book.count == 1 && !book.hasPending && book.readyCount == 1)
        #expect(book.match(Self.grace, language: .vietnamese, target: .english, mode: .following)?.text == "Grace")
    }

    @Test("Dòng không còn trên trang không khớp nữa")
    func onlyActiveLinesMatch() {
        var book = Self.readyBook(Self.slide([Self.grace]))
        book.prepare(Self.slide([Self.notByWorks], revision: 2), targets: [.english])
        #expect(book.match(Self.grace, language: .vietnamese, target: .english, mode: .following) == nil)
        book.prepare(nil, targets: [.english])
        #expect(book.readyCount == 1)
        #expect(book.match(Self.grace, language: .vietnamese, target: .english, mode: .following) == nil)
    }

    @Test("Lỗi thì không dùng; quay lại trang thì thử lại; nhường chỗ thì về hàng chờ")
    func failureAndRequeue() throws {
        var book = SlidePhraseBook()
        book.prepare(Self.slide([Self.grace]), targets: [.english])
        let first = book.nextRequest()
        let line = try #require(first)
        book.requeue(line.id)
        #expect(book.hasPending)
        let second = book.nextRequest()
        let again = try #require(second)
        #expect(again.id == line.id)
        book.complete(again.id, text: "")
        #expect(!book.hasPending && book.readyCount == 0)
        #expect(book.match(Self.grace, language: .vietnamese, target: .english, mode: .following) == nil)
        book.prepare(Self.slide([Self.grace], revision: 2), targets: [.english])
        #expect(book.hasPending)
    }

    @Test("100 lần đổi trang: không vượt trần số dòng nhớ")
    func capHolds() {
        var book = SlidePhraseBook(limits: .init(maxLines: 20))
        for page in 0..<100 {
            let lines = (0..<3).map { "Dòng số \(page) phần \($0) của bài giảng hôm nay" }
            let next = ["Trang kế số \(page) có bốn từ trở lên"]
            book.prepare(Self.slide(lines, next: next, revision: page), targets: [.english])
            while let line = book.nextRequest() {
                book.complete(line.id, text: "line \(page)")
            }
            #expect(book.count <= 20)
        }
        let last = book.match(
            "Dòng số 99 phần 2 của bài giảng hôm nay", language: .vietnamese, target: .english, mode: .following)
        #expect(last != nil)
    }

    @Test("Giới hạn giải mã khoan dung: thiếu trường dùng mặc định, giá trị hỏng bị kẹp")
    func limitsDecoding() throws {
        let empty = try JSONDecoder().decode(SlidePhraseBook.Limits.self, from: Data("{}".utf8))
        #expect(empty == SlidePhraseBook.Limits())
        let broken = try JSONDecoder().decode(
            SlidePhraseBook.Limits.self,
            from: Data(#"{"matchOverlap": 3, "freeModeOverlap": 0.1, "maxLines": -5, "prepareTimeout": -1}"#.utf8))
        #expect(broken.matchOverlap == 1 && broken.freeModeOverlap == 1)
        #expect(broken.maxLines == 1 && broken.prepareTimeout == 8)
    }

    // MARK: Trong phiên

    /// Phiên đã nhận trang `context` và dịch sẵn xong `lines` dòng.
    func preparedHarness(_ context: SlideContext, lines: Int = 1) async -> SessionHarness {
        let harness = SessionHarness()
        await harness.session.update(slideContext: context)
        let ready = await eventually {
            let stats = await harness.session.stats
            let running = await harness.session.runningPreparations
            return stats.preparedLines + stats.preparedFailed == lines && running == 0
        }
        #expect(ready, "Dịch sẵn chưa xong")
        return harness
    }

    @Test("Đọc đúng dòng của trang: dùng bản dịch sẵn, không gọi bộ dịch")
    func sessionUsesPreparedLine() async throws {
        let harness = SessionHarness()
        await harness.translator.set(.text("God's grace is given to all people"), for: "Ân điển")
        await harness.session.update(slideContext: Self.slide([Self.grace]))
        #expect(await eventually { await harness.session.stats.preparedLines == 1 })
        #expect(await harness.translator.requests.first?.slide?.revision == 1)
        await harness.say(Self.grace + ".", at: 0)
        await harness.settle()
        let line = try #require(await harness.lines().first)
        #expect(line.origin == .prepared)
        #expect(line.text == "God's grace is given to all people")
        #expect(await harness.translator.started == 1)
        let stats = await harness.session.stats
        #expect(stats.preparedUsed == 1 && stats.preparedRequests == 1)
        #expect(stats.preparedCharactersSent > Self.grace.count)
    }

    @Test("Đọc một phần dòng: dịch máy như thường")
    func sessionPartialLineIsMachine() async throws {
        let harness = await preparedHarness(Self.slide([Self.grace]))
        await harness.say("Ân điển của Đức Chúa Trời.", at: 0)
        await harness.settle()
        let line = try #require(await harness.lines().first)
        #expect(line.origin == .machine)
        #expect(line.text == "[en] An dien cua Duc Chua Troi.")
        #expect(await harness.session.stats.preparedUsed == 0)
    }

    @Test("Dịch sẵn lỗi: không ảnh hưởng sức khoẻ, câu đọc đúng dòng dịch máy")
    func sessionPreparationFailure() async throws {
        let harness = SessionHarness()
        await harness.translator.set(.failure, for: "Ân điển")
        await harness.session.update(slideContext: Self.slide([Self.grace]))
        #expect(await eventually { await harness.session.stats.preparedFailed == 1 })
        await harness.translator.set(.echo, for: "Ân điển")
        await harness.say(Self.grace + ".", at: 0)
        await harness.settle()
        let line = try #require(await harness.lines().first)
        #expect(line.origin == .machine)
        let stats = await harness.session.stats
        #expect(stats.preparedUsed == 0 && stats.failed == 0)
    }

    @Test("Câu đang nói không chờ dịch sẵn: lời gọi dịch sẵn nhường chỗ")
    func sessionPreparationYields() async throws {
        let harness = SessionHarness { $0.maxConcurrentTranslations = 1 }
        await harness.translator.set(.hold, for: "Ân điển")
        await harness.session.update(slideContext: Self.slide([Self.grace]))
        #expect(await eventually { await harness.translator.heldCount == 1 })
        await harness.say("Chúng ta cùng cầu nguyện.", at: 0)
        #expect(await eventually { await harness.texts() == ["[en] Chung ta cung cau nguyen."] })
        // Câu xong: dòng được dịch sẵn lại (lời gọi cũ đã huỷ).
        // Thả lặp lại: lời gọi cũ bị huỷ có thể còn trong danh sách giữ một lúc trước lời gọi mới.
        let prepared = await eventually {
            await harness.translator.release("Ân điển")
            return await harness.session.stats.preparedLines == 1
        }
        #expect(prepared)
        await harness.say(Self.grace + ".", at: 2)
        await harness.settle()
        #expect(await harness.lines().last?.origin == .prepared)
    }

    @Test("Tắt bối cảnh trang hoặc tắt dịch sẵn: không gửi yêu cầu dịch sẵn")
    func sessionDisabled() async {
        for configure in [
            { (config: inout CaptionSessionConfiguration) in config.useSlideContext = false },
            { (config: inout CaptionSessionConfiguration) in config.usePreparedLines = false },
        ] {
            let harness = SessionHarness(configure: configure)
            await harness.session.update(slideContext: Self.slide([Self.grace]))
            await harness.say(Self.grace + ".", at: 0)
            await harness.settle()
            #expect(await harness.translator.started == 1)
            #expect(await harness.session.stats.preparedRequests == 0)
            #expect(await harness.lines().first?.origin == .machine)
        }
    }

    @Test("Bật dịch sẵn giữa chừng: dịch sẵn trang đang chiếu")
    func sessionEnableLater() async {
        let harness = SessionHarness { $0.usePreparedLines = false }
        await harness.session.update(slideContext: Self.slide([Self.grace]))
        var configuration = CaptionSessionConfiguration(targets: [.english])
        configuration.usePreparedLines = true
        await harness.session.update(configuration)
        #expect(await eventually { await harness.session.stats.preparedLines == 1 })
    }

    @Test("Sửa câu thành chữ khác dòng: rút bản dịch sẵn, dịch máy lại")
    func sessionRevisionRetracts() async throws {
        let harness = await preparedHarness(Self.slide([Self.grace]))
        let id = UUID()
        harness.clock.set(1)
        await harness.session.ingest(segment(Self.grace + ".", 0, 1, id: id))
        await harness.settle()
        #expect(await harness.lines().first?.origin == .prepared)
        await harness.session.revise(id: id, text: "Chúng ta cùng cầu nguyện.")
        #expect(await eventually { await harness.texts() == ["[en] Chung ta cung cau nguyen."] })
        #expect(await harness.session.stats.preparedRetracted == 1)
    }

    @Test("Cấu hình cũ không có trường dịch sẵn: dùng mặc định")
    func configurationDecodesOldData() throws {
        let configuration = CaptionSessionConfiguration(targets: [.english])
        let data = try JSONEncoder().encode(configuration)
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["usePreparedLines"] = nil
        object["phraseBook"] = nil
        let old = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(CaptionSessionConfiguration.self, from: old)
        #expect(decoded.usePreparedLines && decoded.phraseBook == SlidePhraseBook.Limits())
    }
}
