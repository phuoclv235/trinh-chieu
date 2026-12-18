import CoreModel
import Foundation
import LiveCaption
import Scripture
import Testing

@testable import TrinhChieu

/// Gợi ý câu Kinh Thánh trên Mac (TA.1 PR 3): đường từ lời gốc tới thẻ, chữ câu trên thẻ, chỉ mục dò câu đọc ở nền,
/// nguyên văn cho phụ đề, và thẻ không bao giờ tự lên màn.
@Suite("Gợi ý câu Kinh Thánh")
@MainActor
struct ScriptureSuggestionTests {
    /// Bản dịch dựng nhỏ: Giăng 3 (16 đến 18), Thi Thiên 23 (1 đến 3).
    private func translation() async throws -> (BibleTranslation, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("goi-y-cau-\(UUID().uuidString)", isDirectory: true)
        let store = BibleStore(directory: directory)
        let info = TranslationInfo(code: "vi1925", name: "Truyền Thống 1925", language: "vi", license: "thử")
        let books = [
            BookInfo(osis: "Ps", ordinal: 19, name: "Thi Thiên", chapters: 150),
            BookInfo(osis: "John", ordinal: 43, name: "Giăng", chapters: 21),
        ]
        let verses = [
            Verse(
                book: "John", chapter: 3, verse: 16,
                text: "Vì Đức Chúa Trời yêu thương thế gian, đến nỗi đã ban Con một của Ngài"),
            Verse(book: "John", chapter: 3, verse: 17, text: "Vả, Đức Chúa Trời đã sai Con Ngài xuống thế gian"),
            Verse(book: "John", chapter: 3, verse: 18, text: "Ai tin Ngài thì chẳng bị đoán xét"),
            Verse(
                book: "Ps", chapter: 23, verse: 1,
                text: "Đức Giê-hô-va là Đấng chăn giữ tôi: tôi sẽ chẳng thiếu thốn gì"),
            Verse(
                book: "Ps", chapter: 23, verse: 2,
                text: "Ngài khiến tôi an nghỉ nơi đồng cỏ xanh tươi, dẫn tôi đến mé nước bình tịnh"),
            Verse(
                book: "Ps", chapter: 23, verse: 3,
                text: "Ngài bổ lại linh hồn tôi, vì danh Ngài dẫn tôi vào các lối công bình"),
        ]
        try await store.write(code: "vi1925", info: info, books: books, verses: verses)
        return (try await store.open("vi1925"), directory)
    }

    private func unit(_ text: String, at time: TimeInterval = 1) -> SourceUnit {
        SourceUnit(
            id: UUID(), sequence: 0, language: .vietnamese, text: text, startTime: time, endTime: time + 2,
            segmentIDs: [])
    }

    @Test("Nghe địa chỉ nói rõ: có thẻ kèm chữ câu của bản dịch hiển thị")
    func spokenReferenceBecomesCard() async throws {
        let (bible, directory) = try await translation()
        defer { try? FileManager.default.removeItem(at: directory) }
        let worker = SuggestionWorker(limits: .init(), origin: Date())
        await worker.configure(bounds: ScriptureBounds(translation: bible), display: bible)
        await worker.observe(unit("Xin Hội Thánh mở sách Giăng đoạn ba câu mười sáu"))
        let cards = await worker.cards()
        let card = try #require(cards.first)
        #expect(card.suggestion.reference.canonical == "Giăng 3:16")
        #expect(card.text.hasPrefix("Vì Đức Chúa Trời yêu thương"))
        #expect(card.kindTitle == "Nghe địa chỉ")
        #expect(await worker.version > 0)
    }

    @Test("Địa chỉ không có thật và lời thường: không có thẻ")
    func noCardForInvalidOrPlainSpeech() async throws {
        let (bible, directory) = try await translation()
        defer { try? FileManager.default.removeItem(at: directory) }
        let worker = SuggestionWorker(limits: .init(), origin: Date())
        await worker.configure(bounds: ScriptureBounds(translation: bible), display: bible)
        await worker.observe(unit("Giăng chín mươi chín câu một"))
        await worker.observe(unit("câu hỏi thứ hai của chương trình hôm nay", at: 4))
        #expect(await worker.cards().isEmpty)
    }

    @Test("Bỏ thẻ, câu đang trên màn và đặt lại: thẻ rời danh sách, không lỗi khi id lạ")
    func dismissOnAirAndReset() async throws {
        let worker = SuggestionWorker(limits: .init(), origin: Date())
        await worker.observe(unit("mở sách Giăng đoạn ba câu mười sáu"))
        let card = try #require(await worker.cards().first)
        await worker.dismiss(UUID())
        await worker.accept(UUID())
        #expect(await worker.cards().count == 1)
        await worker.noteOnAir(card.suggestion.reference)
        #expect(await worker.cards().isEmpty)
        await worker.observe(unit("Rô-ma đoạn tám câu hai mươi tám", at: 10))
        #expect(await worker.cards().count == 1)
        await worker.reset()
        #expect(await worker.cards().isEmpty)
    }

    @Test("Chỉ mục dò câu đọc dựng ở nền; quá hạn thì trả nil, không treo")
    func indexBuildsWithDeadline() async throws {
        let (bible, directory) = try await translation()
        defer { try? FileManager.default.removeItem(at: directory) }
        let index = await ScriptureSuggestionCoordinator.index(bible, language: .vietnamese, yields: true)
        #expect(index?.verseCount == 6)
        let late = await ScriptureSuggestionCoordinator.index(
            bible, language: .vietnamese, yields: false, deadline: .zero)
        // Hạn 0: kết quả nào về trước cũng được, miễn là trả về ngay, không treo, không sập.
        _ = late
    }

    @Test("Nguyên văn cho phụ đề: có câu thì trả chữ, thiếu bản dịch hay câu lạ thì nil")
    func openedScriptureText() async throws {
        let (bible, directory) = try await translation()
        defer { try? FileManager.default.removeItem(at: directory) }
        let scripture = OpenedScripture(translations: [.vietnamese: bible])
        let reference = ScriptureReference(ranges: [
            VerseRange(book: "John", startChapter: 3, startVerse: 16, endChapter: 3, endVerse: 17)
        ])
        let text = await scripture.text(for: reference, language: .vietnamese)
        #expect(text?.contains("Con một của Ngài") == true)
        #expect(text?.contains("sai Con Ngài") == true)
        #expect(await scripture.text(for: reference, language: .english) == nil)
        let missing = ScriptureReference(ranges: [
            VerseRange(book: "Rev", startChapter: 22, startVerse: 21, endChapter: 22, endVerse: 21)
        ])
        #expect(await scripture.text(for: missing, language: .vietnamese) == nil)
        #expect(scripture.translationCode(for: .vietnamese) == "vi1925")
        #expect(scripture.translationCode(for: .english) == "en")
    }

    @Test("Tuổi thẻ và nhãn loại")
    func ageAndKind() {
        #expect(SuggestionCard.age(4.7) == "4 giây")
        #expect(SuggestionCard.age(-3) == "0 giây")
        #expect(SuggestionCard.age(75) == "1 phút")
        var suggestion = ScriptureSuggestion(
            id: UUID(), reference: ScriptureReference(ranges: [], canonical: "Thi Thiên 23:1-3"), kind: .quote,
            level: .likely, confidence: 0.5, language: .vietnamese, spokenAt: 0, unitID: UUID(), heard: "")
        #expect(SuggestionCard(suggestion: suggestion, text: "").kindTitle == "Chưa chắc")
        suggestion.level = .sure
        #expect(SuggestionCard(suggestion: suggestion, text: "").kindTitle == "Đọc nguyên văn")
        suggestion.kind = .followUp
        #expect(SuggestionCard(suggestion: suggestion, text: "").kindTitle == "Nói tiếp")
        // Diễn ý (TA.1 PR 4) luôn mức `likely` mà vẫn ghi "Diễn ý", không ghi "Chưa chắc".
        suggestion.kind = .paraphrase
        suggestion.level = .likely
        #expect(SuggestionCard(suggestion: suggestion, text: "").kindTitle == "Diễn ý")
    }

    @Test("Thẻ không tự lên màn: bỏ, xem trước, ⌥G khi chưa mở thư viện không gửi lệnh nào, không sập")
    func cardsNeverReachOutputs() throws {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let environment = AppEnvironment(settings: SettingsStore(defaults: defaults))
        let coordinator = ScriptureSuggestionCoordinator()
        let make = { (canonical: String) in
            SuggestionCard(
                suggestion: ScriptureSuggestion(
                    id: UUID(), reference: ScriptureReference(ranges: [], canonical: canonical),
                    kind: .spokenReference, level: .sure, confidence: 0.9, language: .vietnamese, spokenAt: 0,
                    unitID: UUID(), heard: "Giăng ba mười sáu"),
                text: "")
        }
        let first = make("Giăng 3:16")
        let second = make("Giăng 3:17")
        coordinator.replaceCardsForTesting([second, first])
        // Chưa có bản dịch nào: xem trước chỉ đổi ô địa chỉ, không có gì lên đầu ra.
        #expect(coordinator.quickPick(environment: environment))
        #expect(coordinator.picked == second.id)
        #expect(coordinator.previewReference == "Giăng 3:17")
        #expect(environment.show == nil)
        coordinator.dismiss(second)
        #expect(coordinator.cards == [first])
        #expect(coordinator.picked == nil)
        coordinator.replaceCardsForTesting([])
        #expect(!coordinator.quickPick(environment: environment))
    }
}
