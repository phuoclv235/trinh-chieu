import Foundation
import Testing

@testable import LiveCaption

/// Câu mẫu tự soạn cho bộ đoán ngôn ngữ, mỗi dòng một câu.
func languageSamples(_ name: String) throws -> [String] {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "txt", subdirectory: "Fixtures"))
    return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init).filter {
        !$0.isEmpty
    }
}

@Suite("Bộ đoán ngôn ngữ")
struct LanguageGuesserTests {
    let both: [CaptionLanguage] = [.vietnamese, .english]

    @Test("200 câu mẫu mỗi tiếng: cụm 5 từ đầu và cả câu đúng từ 97% trở lên")
    func sampleAccuracy() throws {
        for (name, language) in [("ngon-ngu-vi", CaptionLanguage.vietnamese), ("ngon-ngu-en", .english)] {
            let sentences = try languageSamples(name)
            #expect(sentences.count == 200)
            var fiveRight = 0
            var fiveTotal = 0
            var fullRight = 0
            var misses: [String] = []
            for sentence in sentences {
                let words = TextWords.pieces(sentence)
                if words.count >= 5 {
                    let five = words.prefix(5).joined(separator: " ")
                    fiveTotal += 1
                    if LanguageGuesser.guess(five, among: both, previous: nil) == language {
                        fiveRight += 1
                    } else {
                        misses.append(five)
                    }
                }
                if LanguageGuesser.guess(sentence, among: both, previous: nil) == language { fullRight += 1 }
            }
            let fiveRate = Double(fiveRight) / Double(max(1, fiveTotal))
            let fullRate = Double(fullRight) / Double(sentences.count)
            #expect(fiveRate >= 0.97, "\(name): \(misses.prefix(10))")
            #expect(fullRate >= 0.97)
        }
    }

    @Test("Mọi cụm 5 từ liên tiếp trong câu mẫu: đúng từ 97% trở lên")
    func slidingWindows() throws {
        for (name, language) in [("ngon-ngu-vi", CaptionLanguage.vietnamese), ("ngon-ngu-en", .english)] {
            var right = 0
            var total = 0
            for sentence in try languageSamples(name) {
                let words = TextWords.pieces(sentence)
                guard words.count >= 5 else { continue }
                for start in 0...(words.count - 5) {
                    total += 1
                    let chunk = words[start..<(start + 5)].joined(separator: " ")
                    if LanguageGuesser.guess(chunk, among: both, previous: nil) == language { right += 1 }
                }
            }
            #expect(Double(right) / Double(max(1, total)) >= 0.97, "\(name): \(right)/\(total)")
        }
    }

    @Test("Tên riêng tiếng Anh trong câu Việt không làm đổi tiếng")
    func englishNamesInVietnamese() {
        for text in [
            "Chúng ta kết nối qua Zoom với Hội Thánh bạn", "Thành Giê-ru-sa-lem amen",
            "Xin mời mở Facebook của Hội Thánh",
            "amen, ha-lê-lu-gia, cảm tạ Chúa",
        ] {
            #expect(LanguageGuesser.guess(text, among: both, previous: .english) == .vietnamese, "\(text)")
        }
    }

    @Test("Cụm ngắn, toàn tên riêng hay số: giữ ngôn ngữ trước")
    func shortKeepsPrevious() {
        for text in ["Amen", "Zoom", "3:16", "John", "", "   ", "OK"] {
            #expect(LanguageGuesser.guess(text, among: both, previous: .english) == .english, "\(text)")
            #expect(LanguageGuesser.guess(text, among: both, previous: .vietnamese) == .vietnamese, "\(text)")
        }
        #expect(LanguageGuesser.guess("Zoom", among: both, previous: nil) == nil)
    }

    @Test("Chỉ một tiếng được chọn thì luôn là tiếng đó; tiếng không có trong danh sách thì không trả")
    func amongIsRespected() {
        #expect(LanguageGuesser.guess("the Lord is good", among: [.vietnamese], previous: nil) == .vietnamese)
        let korean = CaptionLanguage(rawValue: "ko")
        let french = CaptionLanguage(rawValue: "fr")
        #expect(LanguageGuesser.guess("the Lord is good", among: [.vietnamese, korean], previous: nil) == nil)
        #expect(LanguageGuesser.guess("Chúa yêu thương", among: [.english, french], previous: nil) == nil)
    }

    @Test("Chống giật: một cụm tiếng khác chưa đổi, hai cụm liên tiếp thì đổi")
    func trackerNeedsTwoChunks() {
        var tracker = LanguageGuesser.Tracker(languages: both, initial: .vietnamese)
        #expect(tracker.assign("Chúng ta cùng cầu nguyện") == .vietnamese)
        #expect(tracker.assign("the Lord is good") == .vietnamese)
        #expect(tracker.assign("all the time") == .english)
        #expect(tracker.current == .english)
        // Một cụm Việt lạc giữa tiếng Anh rồi trở lại tiếng Anh: không đổi.
        #expect(tracker.assign("xin chào") == .english)
        #expect(tracker.assign("and God is good") == .english)
        #expect(tracker.assign("Chúa thương") == .english)
    }

    @Test("Chống giật: một cụm 6 từ áp đảo đổi ngay")
    func trackerOverwhelming() {
        var tracker = LanguageGuesser.Tracker(languages: both, initial: .vietnamese)
        #expect(tracker.assign("For God so loved the world that he gave") == .english)
    }

    @Test("Cụm không đủ căn cứ giữ tiếng hiện tại; chưa có căn cứ thì nil")
    func trackerKeepsCurrent() {
        var tracker = LanguageGuesser.Tracker(languages: both)
        #expect(tracker.assign("Amen") == nil)
        #expect(tracker.assign("Hôm nay chúng ta") == .vietnamese)
        #expect(tracker.assign("Zoom") == .vietnamese)
        tracker.reset(to: .english)
        #expect(tracker.current == .english)
    }

    @Test("Âm tiết tiếng Việt viết không dấu được nhận đúng")
    func syllables() {
        for word in ["nguyen", "nghieng", "khuya", "quan", "gia", "trong", "anh", "oan", "chuyen"] {
            #expect(LanguageGuesser.isVietnameseSyllable(Substring(word)), "\(word)")
        }
        for word in ["street", "blessed", "shepherd", "love", "world", "Zoom", "faith", "amen", "christ"] {
            #expect(!LanguageGuesser.isVietnameseSyllable(Substring(word.lowercased())), "\(word)")
        }
    }

    @Test("Dữ liệu lạ: chữ không phải Latin, ký hiệu, chuỗi rất dài: không sập")
    func strangeInput() {
        #expect(LanguageGuesser.guess("你好 世界 🙏 ### ...", among: both, previous: nil) == nil)
        let long = String(repeating: "chúa ", count: 20_000)
        #expect(LanguageGuesser.guess(long, among: both, previous: nil) == .vietnamese)
        #expect(LanguageGuesser.guess("", among: [], previous: .english) == nil)
        #expect(CaptionLanguage.undetermined.rawValue == "und")
    }
}
