import Foundation
import Testing

@testable import LiveCaption

@Suite("Đoán ngôn ngữ")
struct LanguageGuesserTests {
    /// Các cụm 5 từ liên tiếp của mọi câu trong tệp mẫu.
    static func chunks(_ name: String) throws -> [String] {
        var result: [String] = []
        for line in try fixtureLines(name) {
            let words = TextWords.pieces(line)
            guard words.count >= 5 else {
                result.append(words.joined(separator: " "))
                continue
            }
            for start in 0...(words.count - 5) {
                result.append(words[start..<(start + 5)].joined(separator: " "))
            }
        }
        return result
    }

    @Test(
        "200 câu mỗi tiếng: cụm 5 từ đoán đúng từ 97% trở lên",
        arguments: [("ngon-ngu-vi", CaptionLanguage.vietnamese), ("ngon-ngu-en", CaptionLanguage.english)])
    func accuracy(name: String, language: CaptionLanguage) throws {
        #expect(try fixtureLines(name).count == 200)
        let chunks = try Self.chunks(name)
        let wrong = chunks.filter {
            LanguageGuesser.guess($0, among: [.vietnamese, .english], previous: nil) != language
        }
        let accuracy = 1 - Double(wrong.count) / Double(chunks.count)
        print("\(name): đúng \(String(format: "%.2f", accuracy * 100))% trên \(chunks.count) cụm")
        #expect(accuracy >= 0.97, "Sai: \(wrong.prefix(10))")
    }

    @Test("Câu Việt lẫn tên riêng, từ tiếng Anh vẫn là tiếng Việt")
    func vietnameseWithForeignWords() {
        let cases = [
            "Thành Giê-ru-sa-lem nơi Chúa sống lại", "anh chị em đang xem qua Zoom",
            "cả Hội Thánh cùng nói amen", "buổi nhóm phát livestream trên YouTube",
        ]
        for text in cases {
            #expect(LanguageGuesser.guess(text, among: [.vietnamese, .english], previous: .english) == .vietnamese)
        }
    }

    @Test("Cụm ngắn, toàn tên riêng hay số: giữ ngôn ngữ trước")
    func insufficientEvidenceKeepsPrevious() {
        for text in ["Amen", "Zoom", "3:16", "", "John 3:16", "Okay"] {
            #expect(LanguageGuesser.guess(text, among: [.vietnamese, .english], previous: .english) == .english)
            #expect(LanguageGuesser.guess(text, among: [.vietnamese, .english], previous: .vietnamese) == .vietnamese)
        }
        #expect(LanguageGuesser.guess("Amen", among: [.vietnamese, .english], previous: nil) == nil)
    }

    @Test("Chỉ đoán trong danh sách ngôn ngữ cho phép")
    func respectsCandidates() {
        let english = "the Lord is my shepherd"
        #expect(LanguageGuesser.guess(english, among: [.vietnamese, .english], previous: nil) == .english)
        #expect(LanguageGuesser.guess(english, among: [.vietnamese], previous: nil) == .vietnamese)
        let psalm = "Chúa là Đấng chăn giữ tôi"
        let vietnamese = LanguageGuesser.guess(psalm, among: [.english, .vietnamese], previous: nil)
        #expect(vietnamese == .vietnamese)
    }

    @Test("Mã chưa rõ là und")
    func undeterminedCode() {
        #expect(CaptionLanguage.undetermined.rawValue == "und")
    }

    @Test("Âm tiết có thể là tiếng Việt viết không dấu")
    func syllableShape() {
        for word in ["anh", "nghieng", "khuya", "em", "chung", "qua", "giang"] {
            #expect(LanguageGuesser.isPossibleVietnameseSyllable(word), "\(word)")
        }
        for word in ["street", "loved", "faith", "zoom", "jesus", "worship", "christ", "bless"] {
            #expect(!LanguageGuesser.isPossibleVietnameseSyllable(word), "\(word)")
        }
    }

    @Test("Chữ rất dài, ký tự lạ: không sập")
    func robustness() {
        let long = String(repeating: "ab ", count: 50_000)
        _ = LanguageGuesser.guess(long, among: [.vietnamese, .english], previous: nil)
        _ = LanguageGuesser.guess("\u{0}\u{202E}🙏🏽 ...", among: [.vietnamese, .english], previous: nil)
        _ = LanguageGuesser.guess("xin chào", among: [], previous: nil)
    }
}

@Suite("Theo dõi ngôn ngữ chống giật")
struct LanguageTrackerTests {
    @Test("Một cụm ngắn tiếng khác chưa đổi; hai cụm liên tiếp thì đổi")
    func twoChunksSwitch() {
        var tracker = LanguageTracker()
        #expect(tracker.label("Chúng ta cùng cầu nguyện") == .vietnamese)
        #expect(tracker.label("the Lord is good") == .vietnamese)
        #expect(tracker.label("all the time") == .english)
        #expect(tracker.current == .english)
    }

    @Test("Một cụm tiếng khác lẻ loi rồi trở lại: không đổi")
    func isolatedChunkIgnored() {
        var tracker = LanguageTracker()
        _ = tracker.label("Hôm nay chúng ta học Lời Chúa")
        #expect(tracker.label("praise the Lord") == .vietnamese)
        #expect(tracker.label("anh chị em hãy đứng dậy") == .vietnamese)
        #expect(tracker.label("thank you so much") == .vietnamese)
    }

    @Test("Cụm từ 6 từ trở lên có điểm áp đảo: đổi ngay")
    func decisiveChunkSwitchesImmediately() {
        var tracker = LanguageTracker()
        _ = tracker.label("Xin chào anh chị em trong Hội Thánh")
        #expect(tracker.label("Good morning to all of you who are joining us") == .english)
    }

    @Test("Không đủ căn cứ: giữ ngôn ngữ hiện tại, ban đầu chưa có thì nil")
    func insufficientEvidence() {
        var tracker = LanguageTracker()
        #expect(tracker.label("Amen") == nil)
        _ = tracker.label("Chúng ta cùng cầu nguyện")
        #expect(tracker.label("Amen") == .vietnamese)
    }

    @Test("Dấu chung với tiếng khác (café, José) không phải bằng chứng tiếng Việt; tên Việt hoá vẫn tính")
    func genericAccents() {
        #expect(!LanguageGuesser.hasVietnameseMark("café"))
        #expect(!LanguageGuesser.hasVietnameseMark("josé"))
        #expect(LanguageGuesser.hasVietnameseMark("là"))
        #expect(LanguageGuesser.hasVietnameseMark("đi"))
        #expect(LanguageGuesser.hasVietnameseMark("người"))
        let english = LanguageGuesser.score("we met José at the café")
        #expect(english.vietnamese == 0)
        #expect(LanguageGuesser.guess("we met at the café", among: [.vietnamese, .english], previous: nil) == .english)
        #expect(LanguageGuesser.score("Áp-ra-ham").vietnamese == 2)
    }
}
