import Scripture
import Testing

@testable import LiveCaption

let detector = SpokenReferenceDetector()

/// Ca có địa chỉ: lời nói, ngôn ngữ, chuỗi chuẩn hoá mong đợi.
let spokenCases: [(text: String, language: CaptionLanguage, canonical: String)] = [
    // Tiếng Việt
    ("Xin mở Kinh Thánh ra sách Giăng đoạn ba câu mười sáu", .vietnamese, "Giăng 3:16"),
    ("Giăng 3:16", .vietnamese, "Giăng 3:16"),
    ("Giăng ba mười sáu", .vietnamese, "Giăng 3:16"),
    ("Thi Thiên 23", .vietnamese, "Thi-thiên 23"),
    ("Thi Thiên hai mươi ba", .vietnamese, "Thi-thiên 23"),
    ("Thi thiên một trăm mười chín câu một trăm lẻ năm", .vietnamese, "Thi-thiên 119:105"),
    ("Rô-ma đoạn tám câu hai mươi tám", .vietnamese, "Rô-ma 8:28"),
    ("Ma-thi-ơ chương năm câu ba đến mười hai", .vietnamese, "Ma-thi-ơ 5:3-12"),
    ("I Cô-rinh-tô đoạn mười ba", .vietnamese, "I Cô-rinh-tô 13"),
    ("Cô-rinh-tô thứ nhất đoạn mười ba câu bốn", .vietnamese, "I Cô-rinh-tô 13:4"),
    ("Ê-phê-sô hai câu tám", .vietnamese, "Ê-phê-sô 2:8"),
    ("Khải Huyền hăm mốt câu bốn", .vietnamese, "Khải-huyền 21:4"),
    ("Sáng thế ký đoạn một câu một", .vietnamese, "Sáng-thế Ký 1:1"),
    ("Mác mười câu bốn mươi lăm", .vietnamese, "Mác 10:45"),
    ("Công vụ các sứ đồ đoạn hai câu ba mươi tám", .vietnamese, "Công-vụ các Sứ-đồ 2:38"),
    ("Hê-bơ-rơ mười một câu một", .vietnamese, "Hê-bơ-rơ 11:1"),
    ("Gia-cơ đoạn một câu năm", .vietnamese, "Gia-cơ 1:5"),
    ("Phi-líp bốn mười ba", .vietnamese, "Phi-líp 4:13"),
    ("Giăng 3:16-18", .vietnamese, "Giăng 3:16-18"),
    ("Ê-sai năm mươi ba câu năm", .vietnamese, "Ê-sai 53:5"),
    ("Giăng ba câu mười sáu tới mười tám", .vietnamese, "Giăng 3:16-18"),
    ("Giăng đoạn ba", .vietnamese, "Giăng 3"),
    // Tiếng Anh
    ("Turn with me to John chapter three verse sixteen", .english, "Giăng 3:16"),
    ("John 3:16", .english, "Giăng 3:16"),
    ("Psalm 23", .english, "Thi-thiên 23"),
    ("Psalms one hundred nineteen verse one hundred five", .english, "Thi-thiên 119:105"),
    ("Romans eight twenty-eight", .english, "Rô-ma 8:28"),
    ("First Corinthians thirteen", .english, "I Cô-rinh-tô 13"),
    ("1 John 1:9", .english, "I Giăng 1:9"),
    ("Romans 5, verse 8", .english, "Rô-ma 5:8"),
    ("Matthew chapter five verses three through twelve", .english, "Ma-thi-ơ 5:3-12"),
    ("Genesis 1", .english, "Sáng-thế Ký 1"),
    ("Second Timothy three sixteen", .english, "II Ti-mô-thê 3:16"),
    ("Acts 2:38", .english, "Công-vụ các Sứ-đồ 2:38"),
    ("Revelation chapter twenty-one", .english, "Khải-huyền 21"),
    ("Hebrews eleven one", .english, "Hê-bơ-rơ 11:1"),
    ("Song of Songs 2:4", .english, "Nhã-ca 2:4"),
    ("Isaiah fifty-three five", .english, "Ê-sai 53:5"),
]

/// Ca không được nhận nhầm.
let notReferences: [(text: String, language: CaptionLanguage)] = [
    ("anh Giăng đi chợ", .vietnamese),
    ("Mark said that he was tired", .english),
    ("the acts of kindness matter", .english),
    ("John 3 times called his mother", .english),
    ("Job one is to love your neighbor", .english),
    ("In Numbers we read about the wilderness", .english),
    ("ông ấy sống ở Rô-ma hai năm", .vietnamese),
    ("Giăng ba tuổi rồi", .vietnamese),
    ("Châm ngôn của ông bà ba đời", .vietnamese),
    ("Acts 29 is not in the Bible", .english),
    ("Daniel 3 people came", .english),
    ("chương ba nói về đức tin", .vietnamese),
    ("John and Mark went to Jerusalem", .english),
]

@Test("Nhận địa chỉ trong lời nói", arguments: spokenCases)
func detectsSpokenReference(_ item: (text: String, language: CaptionLanguage, canonical: String)) {
    let found = detector.detect(in: item.text, language: item.language)
    #expect(found.map(\.reference.canonical) == [item.canonical])
}

@Test("Không nhận nhầm từ thường hay tên người", arguments: notReferences)
func ignoresOrdinaryWords(_ item: (text: String, language: CaptionLanguage)) {
    #expect(detector.detect(in: item.text, language: item.language).isEmpty)
}

@Test("Vị trí địa chỉ trong chuỗi gốc")
func referenceRangeCoversAddress() throws {
    let text = "Hôm nay chúng ta mở Giăng 3:16 nhé"
    let found = try #require(detector.detect(in: text, language: .vietnamese).first)
    #expect(text[found.range] == "Giăng 3:16")
}

@Test("Vị trí địa chỉ đọc bằng chữ, có số thứ tự đứng trước")
func referenceRangeIncludesOrdinal() throws {
    let text = "Let us read First Corinthians thirteen together"
    let found = try #require(detector.detect(in: text, language: .english).first)
    #expect(text[found.range] == "First Corinthians thirteen")
}

@Test("Hai địa chỉ trong một đoạn")
func detectsTwoReferences() {
    let found = detector.detect(in: "Giăng 3:16 và Rô-ma 5:8 nói cùng một điều", language: .vietnamese)
    #expect(found.map(\.reference.canonical) == ["Giăng 3:16", "Rô-ma 5:8"])
}

let vietnameseNumbers: [(String, Int)] = [
    ("ba", 3), ("mười sáu", 16), ("hai mươi ba", 23), ("một trăm mười chín", 119), ("mười lăm", 15),
    ("hăm mốt", 21), ("tư", 4), ("hai mươi mốt", 21), ("một trăm lẻ năm", 105), ("chín mươi chín", 99),
]

@Test("Số đọc bằng chữ tiếng Việt", arguments: vietnameseNumbers)
func parsesVietnameseNumbers(_ item: (String, Int)) {
    let tokens = SpokenTokenizer.tokenize(item.0, language: .vietnamese)
    #expect(tokens.map(\.number) == [item.1])
}

let englishNumbers: [(String, Int)] = [
    ("three", 3), ("sixteen", 16), ("twenty-three", 23), ("one hundred nineteen", 119),
    ("a hundred and five", 105), ("ninety", 90),
]

@Test("Số đọc bằng chữ tiếng Anh", arguments: englishNumbers)
func parsesEnglishNumbers(_ item: (String, Int)) {
    let tokens = SpokenTokenizer.tokenize(item.0, language: .english)
    #expect(tokens.map(\.number) == [item.1])
}

@Test("Từ \"từ\" không bị đọc thành số bốn")
func vietnameseNumbersKeepDiacritics() {
    let tokens = SpokenTokenizer.tokenize("từ câu sau", language: .vietnamese)
    #expect(tokens.allSatisfy { $0.number == nil })
}
