import Foundation
import Testing

@testable import CoreModel

private let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("Fixtures/schema-v1")

/// Tệp mẫu `name` sau khi chèn các dòng `extra` (JSON) ngay sau dấu `{` đầu.
private func patched(_ name: String, _ extra: String) throws -> Data {
    let text = try String(contentsOf: fixtures.appendingPathComponent(name), encoding: .utf8)
    guard let brace = text.firstIndex(of: "{") else { throw CocoaError(.fileReadCorruptFile) }
    return Data((String(text[...brace]) + "\n  " + extra + "," + String(text[text.index(after: brace)...])).utf8)
}

@Suite("T1.26: trường category, pinned cộng thêm vào schema 1")
struct PresentationCategoryCodingTests {
    @Test("Ghi rồi đọc lại giữ loại và Giữ lâu dài; chỉ ghi khi có")
    func roundTrip() throws {
        var presentation = Presentation.newGeneric(title: "Thông báo", now: Date(timeIntervalSince1970: 0))
        let plain = String(decoding: try DocumentCoding.encode(presentation), as: UTF8.self)
        #expect(!plain.contains("\"category\"") && !plain.contains("\"pinned\""))
        presentation.category = .announcement
        presentation.pinned = true
        let data = try DocumentCoding.encode(presentation)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("\"category\" : \"announcement\"") && text.contains("\"pinned\" : true"))
        let read = try DocumentCoding.decode(Presentation.self, from: data)
        #expect(read == presentation)
    }

    @Test(
        "Giá trị lạ hoặc sai kiểu đọc thành Khác, không Giữ lâu dài; bộ vẫn đọc được",
        arguments: [
            "\"category\" : \"prayer\", \"pinned\" : \"yes\"",
            "\"category\" : 3, \"pinned\" : 1",
            "\"category\" : null, \"pinned\" : null",
            "\"category\" : {\"x\" : 1}, \"pinned\" : []",
        ])
    func lenient(extra: String) throws {
        let read = try DocumentCoding.decode(Presentation.self, from: patched("presentation-generic.json", extra))
        #expect(read.category == nil)
        #expect(read.pinned == false)
        #expect(!read.groups.isEmpty)
    }

    @Test("Loại đọc được từ tệp; bài hát có loại thì bỏ khi đọc và không ghi")
    func songDropsCategory() throws {
        let content = try DocumentCoding.decode(
            Presentation.self, from: patched("presentation-generic.json", "\"category\" : \"sermon\""))
        #expect(content.category == .sermon)
        let song = try DocumentCoding.decode(
            Presentation.self, from: patched("presentation-song.json", "\"category\" : \"sermon\""))
        #expect(song.category == nil)
        var forced = song
        forced.category = .talk
        let written = String(decoding: try DocumentCoding.encode(forced), as: UTF8.self)
        #expect(!written.contains("\"category\""))
    }
}
