import CoreModel
import Foundation
import Scripture
import Testing

@testable import LiveCaption

struct NotAReference: Error {}

@Suite("Định tuyến phụ đề")
struct CaptionRoutingTests {
    static let john316 =
        "Vì Đức Chúa Trời yêu thương thế gian, đến nỗi đã ban Con một của Ngài, hầu cho hễ ai tin Con ấy không bị hư "
        + "mất mà được sự sống đời đời."
    static let romans58 =
        "Nhưng Đức Chúa Trời tỏ lòng yêu thương Ngài đối với chúng ta, khi chúng ta còn là người có tội, "
        + "thì Đấng Christ vì chúng ta chịu chết."

    func reference(_ text: String) throws -> ScriptureReference {
        guard case .reference(let found) = ReferenceParser().parse(text) else {
            throw NotAReference()
        }
        return found
    }

    func segment(_ text: String, at time: TimeInterval, language: CaptionLanguage = .vietnamese) -> TranscriptSegment {
        TranscriptSegment(language: language, text: text, isFinal: true, startTime: time, endTime: time + 4)
    }

    func candidate(_ ref: String, at time: TimeInterval, text: String = john316) throws -> ScriptureCandidate {
        ScriptureCandidate(reference: try reference(ref), spokenAt: time, sourceText: text)
    }

    static let policies: [(SameLanguagePolicy, CaptionPlan)] = [(.showOriginal, .passthrough), (.hide, .skip)]

    @Test("Lời gốc đã đúng ngôn ngữ đích: theo chính sách", arguments: policies)
    func sameLanguage(_ item: (SameLanguagePolicy, CaptionPlan)) {
        let result = plan(for: segment("Xin chào", at: 0), target: .vietnamese, policy: item.0, references: [])
        #expect(result == item.1)
    }

    @Test("Cùng ngôn ngữ thì giữ nguyên, dù đoạn có nêu địa chỉ")
    func sameLanguageWinsOverReferences() {
        let text = "Chúng ta mở Giăng 3:16"
        let found = SpokenReferenceDetector().detect(in: text, language: .vietnamese)
        let result = plan(for: segment(text, at: 0), target: .vietnamese, policy: .showOriginal, references: found)
        #expect(result == .passthrough)
    }

    @Test("Đoạn thường: dịch máy")
    func ordinarySegmentTranslates() {
        let result = plan(for: segment("Hôm nay trời đẹp", at: 0), target: .english, policy: .hide, references: [])
        #expect(result == .translate)
    }

    @Test("Đoạn chỉ nêu địa chỉ: dịch máy, không lấy Kinh Thánh")
    func referenceOnlyTranslates() throws {
        let text = "Chúng ta mở Giăng 3:16"
        let found = SpokenReferenceDetector().detect(in: text, language: .vietnamese)
        #expect(!found.isEmpty)
        let result = plan(
            for: segment(text, at: 1), target: .english, policy: .hide, references: found,
            candidates: [try candidate("Giăng 3:16", at: 0)])
        #expect(result == .translate)
    }

    @Test("Đọc nguyên văn câu vừa nêu trong 20 giây: lấy Kinh Thánh")
    func readingTakesScripture() throws {
        let reading = "Vì Đức Chúa Trời yêu thương thế gian đến nỗi đã ban Con một của Ngài"
        let result = plan(
            for: segment(reading, at: 8), target: .english, policy: .hide, references: [],
            candidates: [try candidate("Giăng 3:16", at: 2)])
        let expected = try reference("Giăng 3:16")
        #expect(result == .scripture(expected))
    }

    @Test("Đọc không dấu, khác dấu câu vẫn nhận")
    func readingIgnoresDiacritics() throws {
        let reading = "vi duc chua troi yeu thuong the gian, den noi da ban con mot cua ngai"
        let result = plan(
            for: segment(reading, at: 3), target: .english, policy: .hide, references: [],
            candidates: [try candidate("Giăng 3:16", at: 0)])
        let expected = try reference("Giăng 3:16")
        #expect(result == .scripture(expected))
    }

    @Test("Ranh giới cửa sổ 20 giây", arguments: [(19.9, true), (20.0, true), (20.1, false), (-0.5, false)])
    func readingWindow(_ item: (TimeInterval, Bool)) throws {
        let reading = "hầu cho hễ ai tin Con ấy không bị hư mất"
        let result = plan(
            for: segment(reading, at: 10 + item.0), target: .english, policy: .hide, references: [],
            candidates: [try candidate("Giăng 3:16", at: 10)])
        let expected = try reference("Giăng 3:16")
        #expect((result == .scripture(expected)) == item.1)
    }

    @Test("Trùng dưới 70%: dịch máy")
    func lowOverlapTranslates() throws {
        let speech = "Đức Chúa Trời yêu thương anh chị em hôm nay rất nhiều và mãi mãi"
        #expect(syllableOverlap(speech, with: Self.john316) < CaptionRouting.readingOverlap)
        let result = plan(
            for: segment(speech, at: 5), target: .english, policy: .hide, references: [],
            candidates: [try candidate("Giăng 3:16", at: 0)])
        #expect(result == .translate)
    }

    @Test("Đoạn quá ngắn (dưới 4 từ) không nhận là lời đọc")
    func shortSegmentTranslates() throws {
        let result = plan(
            for: segment("được sự sống", at: 2), target: .english, policy: .hide, references: [],
            candidates: [try candidate("Giăng 3:16", at: 0)])
        #expect(result == .translate)
        #expect(syllableOverlap("A-men", with: "A-men") == 0)
    }

    @Test("Nhiều câu vừa nêu: lấy câu khớp, câu mới hơn được ưu tiên")
    func latestMatchingCandidate() throws {
        let candidates = [
            try candidate("Giăng 3:16", at: 0), try candidate("Rô-ma 5:8", at: 5, text: Self.romans58),
        ]
        let readJohn = plan(
            for: segment("hầu cho hễ ai tin Con ấy không bị hư mất", at: 9), target: .english, policy: .hide,
            references: [], candidates: candidates)
        let john = try reference("Giăng 3:16")
        #expect(readJohn == .scripture(john))
        let readRomans = plan(
            for: segment("khi chúng ta còn là người có tội thì Đấng Christ vì chúng ta chịu chết", at: 9),
            target: .english, policy: .hide, references: [], candidates: candidates)
        let romans = try reference("Rô-ma 5:8")
        #expect(readRomans == .scripture(romans))
    }

    @Test("Độ trùng âm tiết tính cả số lần lặp")
    func overlapCountsRepeats() {
        #expect(syllableOverlap("yêu yêu yêu thương", with: "yêu thương") == 0.5)
        #expect(syllableOverlap("chúng ta yêu Ngài", with: "Chúng ta yêu Ngài.") == 1)
        #expect(syllableOverlap("một hai ba bốn", with: "") == 0)
    }

    @Test("Các nơi phụ đề có thể hiện là đầu ra đích của lõi")
    func captionTargets() {
        #expect(OutputTarget.allCases.map(\.rawValue) == ["program", "broadcast", "stage"])
    }

    @Test("Khung phụ đề chuyển sang dạng của lõi: mã ngôn ngữ tới chữ các dòng, giữ thứ tự cũ trước")
    func frameSnapshot() {
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let frame = CaptionFrame(lines: [
            .vietnamese: [
                CaptionLine(id: UUID(), text: "Chúa ở cùng anh em", readyAt: at),
                CaptionLine(id: UUID(), text: "Hãy vui mừng", readyAt: at),
            ],
            .english: [CaptionLine(id: UUID(), text: "The Lord be with you", readyAt: at)],
        ])
        let snapshot = frame.snapshot
        #expect(snapshot.lines == ["vi": ["Chúa ở cùng anh em", "Hãy vui mừng"], "en": ["The Lord be with you"]])
        #expect(CaptionFrame().snapshot.isEmpty)
    }
}
