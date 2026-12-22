import CoreModel
import Foundation
import Testing

@testable import AudienceWeb

@Suite("TI.1: trạng thái công khai của trang hội chúng")
struct AudienceStateTests {
    static let all = AudienceSettings(enabled: true, showOtherSlides: true, showProgram: true)

    @Test("Bài hát, Kinh Thánh, trang thường ra đúng loại; trang thường ẩn khi tắt")
    func kinds() {
        let song = AudienceStateBuilder.build(
            AudienceInput(itemKind: .song, title: "Chúa Là Tình Yêu", text: "Dòng một\nDòng hai"),
            settings: Self.all, previous: nil)
        #expect(song.kind == .song)
        #expect(song.title == "Chúa Là Tình Yêu")
        #expect(song.lines == ["Dòng một", "Dòng hai"])

        let verse = AudienceStateBuilder.build(
            AudienceInput(itemKind: .scripture, title: "Giăng 3:16", text: "Vì Đức Chúa Trời yêu thương thế gian"),
            settings: Self.all, previous: nil)
        #expect(verse.kind == .scripture)

        let other = AudienceInput(itemKind: .other, text: "Thông báo tuần này")
        #expect(AudienceStateBuilder.build(other, settings: Self.all, previous: nil).kind == .text)
        let hidden = AudienceStateBuilder.build(
            other, settings: AudienceSettings(enabled: true), previous: nil)
        #expect(hidden.kind == .blank)
        #expect(hidden.lines.isEmpty)

        var noSongs = Self.all
        noSongs.showSongs = false
        #expect(
            AudienceStateBuilder.build(AudienceInput(itemKind: .song, text: "a"), settings: noSongs, previous: nil)
                .kind == .blank)
    }

    @Test("Đóng băng, lớp trống, tập dượt: blank; tập dượt không có cả tên mục và chương trình")
    func blanks() {
        let base = AudienceInput(
            itemKind: .song, title: "Bài", text: "Lời", itemTitle: "Thờ phượng", program: ["Mở đầu", "Thờ phượng"],
            programIndex: 1)
        var frozen = base
        frozen.frozen = true
        let frozenState = AudienceStateBuilder.build(frozen, settings: Self.all, previous: nil)
        #expect(frozenState.kind == .blank)
        #expect(frozenState.title == nil)
        #expect(frozenState.itemTitle == "Thờ phượng")

        var empty = base
        empty.slideLayerEmpty = true
        #expect(AudienceStateBuilder.build(empty, settings: Self.all, previous: nil).kind == .blank)

        var rehearsal = base
        rehearsal.rehearsal = true
        let state = AudienceStateBuilder.build(rehearsal, settings: Self.all, previous: nil)
        #expect(state.sameContent(as: .empty))
    }

    @Test("revision chỉ tăng khi nội dung đổi")
    func revision() {
        let input = AudienceInput(itemKind: .song, text: "Lời")
        let first = AudienceStateBuilder.build(input, settings: Self.all, previous: nil)
        #expect(first.revision == 1)
        let same = AudienceStateBuilder.build(input, settings: Self.all, previous: first)
        #expect(same.revision == 1)
        var changed = input
        changed.text = "Lời khác"
        #expect(AudienceStateBuilder.build(changed, settings: Self.all, previous: same).revision == 2)
        // Rỗng lúc đầu: không đổi gì so với `.empty`.
        let blank = AudienceStateBuilder.build(
            AudienceInput(rehearsal: true), settings: Self.all, previous: nil)
        #expect(blank.revision == 0)
    }

    @Test("Song ngữ tách theo dòng //, chữ dài cắt ở 1 200 ký tự, ký tự điều khiển bị bỏ")
    func bilingualAndLimits() {
        let bilingual = AudienceStateBuilder.build(
            AudienceInput(itemKind: .song, text: "Ngợi khen Chúa\n//\nPraise the Lord"),
            settings: Self.all, previous: nil)
        #expect(bilingual.lines == ["Ngợi khen Chúa"])
        #expect(bilingual.secondary == ["Praise the Lord"])

        let long = String(repeating: "a", count: 900) + "\n" + String(repeating: "b", count: 900)
        let state = AudienceStateBuilder.build(
            AudienceInput(itemKind: .song, text: long), settings: Self.all, previous: nil)
        #expect(state.lines.reduce(0) { $0 + $1.count } == AudienceStateBuilder.maxCharacters)

        let odd = AudienceStateBuilder.build(
            AudienceInput(itemKind: .song, title: "Tên\u{202E}lạ", text: "Lời\u{0007} có\u{200B} chuông"),
            settings: Self.all, previous: nil)
        #expect(odd.lines == ["Lời có chuông"])
        #expect(odd.title == "Tênlạ")
    }

    @Test("Không rò: ghi chú trang và chữ Màn hình nhắc không vào JSON")
    func noLeak() {
        let secret = "GHI-CHU-BI-MAT-123"
        let slide = Slide(
            notes: secret,
            elements: [.text(TextElement(slot: .body, text: "Lời công khai"))])
        let input = AudienceInput(slide: slide, itemKind: .song, title: "Bài")
        let state = AudienceStateBuilder.build(input, settings: Self.all, previous: nil)
        #expect(state.lines == ["Lời công khai"])
        #expect(!state.json.contains(secret))
        #expect(!String(describing: input).contains(secret))
    }

    @Test("Chương trình chỉ có khi bật; đường dẫn phụ đề lạ bị bỏ")
    func programAndCaptions() {
        let input = AudienceInput(
            itemKind: .song, text: "Lời", program: ["A", "B"], programIndex: 5, captionsPath: "//ngoai.example/x")
        let state = AudienceStateBuilder.build(input, settings: Self.all, previous: nil)
        #expect(state.program == ["A", "B"])
        #expect(state.programIndex == nil)
        #expect(state.captionsPath == nil)
        let off = AudienceStateBuilder.build(input, settings: AudienceSettings(enabled: true), previous: nil)
        #expect(off.program == nil)
        var good = input
        good.captionsPath = "/?lang=vi"
        #expect(AudienceStateBuilder.build(good, settings: Self.all, previous: nil).captionsPath == "/?lang=vi")
    }

    @Test("Cài đặt giải mã khoan dung")
    func lenientSettings() throws {
        let decoded = try JSONDecoder().decode(
            AudienceSettings.self, from: Data(#"{"enabled":true,"showSongs":"x","maxViewers":99999}"#.utf8))
        #expect(decoded.enabled)
        #expect(decoded.showSongs)
        #expect(decoded.maxViewers == AudienceSettings.viewerRange.upperBound)
        let junk = try JSONDecoder().decode(AudienceSettings.self, from: Data("[1,2]".utf8))
        #expect(junk == AudienceSettings())
        // Bản lưu trước TP.7 không có tên: về trống.
        #expect(decoded.churchName.isEmpty)
        #expect(decoded.displayChurchName == nil)
    }

    @Test("Tên Hội Thánh (TP.7): làm sạch, cắt 80 ký tự, đi theo mọi trạng thái kể cả lúc trống, lưu và đọc lại")
    func churchName() throws {
        var settings = Self.all
        settings.churchName = "  Hội Thánh\tTin Lành \n Đồi   Xanh  "
        #expect(settings.displayChurchName == "Hội Thánh Tin Lành Đồi Xanh")
        let long = AudienceSettings(churchName: String(repeating: "Ân điển ", count: 20))
        #expect(long.churchName.count == AudienceSettings.churchNameLimit)
        #expect(AudienceSettings(churchName: "   ").displayChurchName == nil)

        let song = AudienceStateBuilder.build(
            AudienceInput(itemKind: .song, title: "Ngợi khen", text: "Dòng một"), settings: settings, previous: nil)
        #expect(song.church == "Hội Thánh Tin Lành Đồi Xanh")
        #expect(song.json.contains(#""church":"Hội Thánh Tin Lành Đồi Xanh""#))
        let rehearsal = AudienceStateBuilder.build(
            AudienceInput(itemKind: .song, text: "a", rehearsal: true), settings: settings, previous: song)
        #expect(rehearsal.church == "Hội Thánh Tin Lành Đồi Xanh")
        #expect(rehearsal.lines.isEmpty)
        // Đổi tên là đổi nội dung: revision tăng để trang tải lại.
        var renamed = settings
        renamed.churchName = "Hội Thánh Bờ Sông"
        let again = AudienceStateBuilder.build(
            AudienceInput(itemKind: .song, title: "Ngợi khen", text: "Dòng một"), settings: renamed, previous: song)
        #expect(again.revision == song.revision + 1)
        // Không đặt tên: không có khoá church trong JSON.
        let plain = AudienceStateBuilder.build(
            AudienceInput(itemKind: .song, text: "a"), settings: Self.all, previous: nil)
        #expect(!plain.json.contains("church"))

        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(AudienceSettings.self, from: data) == settings)
    }
}
