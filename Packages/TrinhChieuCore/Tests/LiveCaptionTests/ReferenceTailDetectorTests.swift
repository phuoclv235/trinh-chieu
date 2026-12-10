import Foundation
import Scripture
import Testing

@testable import LiveCaption

@Test func tailJoinsReferenceSplitAcrossUnits() {
    var tails = ReferenceTailDetector()
    #expect(tails.detect(in: "Xin Hội Thánh mở Kinh Thánh ra sách Giăng", language: .vietnamese).isEmpty)
    let text = "đoạn ba câu mười sáu"
    let found = tails.detect(in: text, language: .vietnamese)
    #expect(found.map(\.reference.canonical) == ["Giăng 3:16"])
    if let first = found.first {
        // Vị trí chỉ vào chữ của câu này.
        #expect(text[first.range] == "đoạn ba câu mười sáu")
    }
    // Câu sau không lặp lại địa chỉ đã nằm trọn trong phần nối.
    #expect(tails.detect(in: "Vì Đức Chúa Trời yêu thương", language: .vietnamese).isEmpty)
}

@Test func tailKeepsLanguagesApart() {
    var tails = ReferenceTailDetector()
    #expect(tails.detect(in: "turn to John", language: .english).isEmpty)
    #expect(tails.detect(in: "đoạn ba câu mười sáu", language: .vietnamese).isEmpty)
    let found = tails.detect(in: "chapter three verse sixteen", language: .english)
    #expect(found.map(\.reference.canonical) == ["Giăng 3:16"])
}

@Test func tailResetForgets() {
    var tails = ReferenceTailDetector()
    _ = tails.detect(in: "sách Giăng", language: .vietnamese)
    tails.reset()
    #expect(tails.detect(in: "đoạn ba câu mười sáu", language: .vietnamese).isEmpty)
}

@Test func tailWithoutContextIsPlainDetector() {
    var tails = ReferenceTailDetector(contextWords: 0)
    _ = tails.detect(in: "sách Giăng", language: .vietnamese)
    #expect(tails.detect(in: "đoạn ba câu mười sáu", language: .vietnamese).isEmpty)
    #expect(tails.detect(in: "Giăng 3:16", language: .vietnamese).map(\.reference.canonical) == ["Giăng 3:16"])
    #expect(tails.detect(in: "", language: .vietnamese).isEmpty)
}
