import Foundation
import Testing

@testable import CoreModel

/// Công tắc song ngữ của bài hát (Phuoc 2026-12-20: "1 bài, có công tắc on off song ngữ").
@Suite("Công tắc song ngữ")
struct BilingualSwitchTests {
    private static let bilingual = "Ân điển lạ lùng\n//\nAmazing grace"

    private static func song(hidden: Bool, texts: [String] = [bilingual, "Chỉ tiếng Việt"]) -> Presentation {
        let slides = texts.map { Slide(elements: [.text(TextElement(slot: .body, text: $0))]) }
        let group = SlideGroup(label: GroupLabel(kind: .verse, number: 1), slides: slides)
        return Presentation(
            kind: .song, title: "Ân điển", createdAt: Date(timeIntervalSince1970: 0),
            modifiedAt: Date(timeIntervalSince1970: 0), song: SongInfo(), groups: [group],
            translationHidden: hidden)
    }

    private static func texts(_ sequence: SlideSequence) -> [String] {
        sequence.slides.flatMap { entry in
            entry.slide.elements.compactMap { element -> String? in
                guard case .text(let text) = element else { return nil }
                return text.text
            }
        }
    }

    @Test("Tắt song ngữ: chuỗi trang chỉ còn lời chính, giữ mã trang; bật: như cũ")
    func sequence() {
        let off = Self.song(hidden: true)
        let sequence = SlideSequence(
            presentation: off, source: .presentation(id: off.id, arrangementID: nil), arrangementID: nil, themeID: nil)
        #expect(Self.texts(sequence) == ["Ân điển lạ lùng", "Chỉ tiếng Việt"])
        #expect(sequence.slides.map(\.slide.id) == off.groups[0].slides.map(\.id))
        // Tệp bài vẫn giữ lời dịch để bật lại.
        #expect(
            off.groups[0].slides[0].elements.contains { element in
                if case .text(let text) = element { return text.text == Self.bilingual }
                return false
            })

        let on = Self.song(hidden: false)
        let full = SlideSequence(
            presentation: on, source: .presentation(id: on.id, arrangementID: nil), arrangementID: nil, themeID: nil)
        #expect(Self.texts(full) == [Self.bilingual, "Chỉ tiếng Việt"])
    }

    @Test("Chỉ bài hát có công tắc; bộ Nội dung luôn chiếu đủ")
    func onlySongs() {
        let generic = Presentation(
            kind: .generic, title: "Thông báo", createdAt: Date(), modifiedAt: Date(), translationHidden: true)
        #expect(!generic.translationHidden)
    }

    @Test("Lưu tệp: chỉ ghi khi tắt; tệp cũ đọc là bật; giá trị lạ đọc là bật")
    func coding() throws {
        let on = Self.song(hidden: false)
        let onJSON = String(decoding: try DocumentCoding.encode(on), as: UTF8.self)
        #expect(!onJSON.contains("translationHidden"))

        let off = Self.song(hidden: true)
        let data = try DocumentCoding.encode(off)
        #expect(String(decoding: data, as: UTF8.self).contains("\"translationHidden\""))
        #expect(try DocumentCoding.decode(Presentation.self, from: data).translationHidden)

        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["translationHidden"] = "lạ"
        let odd = try JSONSerialization.data(withJSONObject: object)
        let decoded = try DocumentCoding.decode(Presentation.self, from: odd)
        #expect(!decoded.translationHidden)
        #expect(decoded.groups == off.groups)
    }

    @Test("Nhận ra bài có lời song ngữ; bỏ lời dịch không đụng chữ thường")
    func helpers() {
        #expect(BilingualLyrics.hasTranslation(Self.song(hidden: false)))
        #expect(!BilingualLyrics.hasTranslation(Self.song(hidden: false, texts: ["Chỉ tiếng Việt", "a // b"])))
        #expect(BilingualLyrics.mainOnly(Self.bilingual) == "Ân điển lạ lùng")
        #expect(BilingualLyrics.mainOnly("Lời // giữa dòng") == "Lời // giữa dòng")
    }
}
