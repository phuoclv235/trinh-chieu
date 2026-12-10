import ComposeAssistant
import CorruptCorpus
import Foundation
import Importers
import Testing

/// Đầu vào hỏng: không sập, không treo, không ném lỗi; mọi giới hạn được giữ.
@Suite("Trợ lý soạn: đầu vào hỏng")
struct RobustnessTests {
    static let pathological: [(String, String)] = [
        ("1 MB chữ", String(repeating: "Sáng nay con đến trước mặt Ngài\n", count: 32_000)),
        ("một dòng 100 000 ký tự", String(repeating: "a", count: 100_000)),
        ("50 000 dòng trống", String(repeating: "\n", count: 50_000)),
        ("toàn //", String(repeating: "//\n", count: 2_000)),
        ("toàn [", String(repeating: "[", count: 30_000)),
        ("toàn chữ số", String(repeating: "1234567890 ", count: 3_000)),
        ("số tràn", "TC 99999999999999999999999999\n99999999999:99999999999 Giăng 99999999999999:9999999999\n"),
        ("giờ tràn", "99999999999h99999 Chào mừng\nChương trình 99999999999/99999999999/99999999999"),
        ("ngoặc lệch", "[[[Câu 1]]\n((Anh A\n\"Bài\n]]]\n(x99999999999)"),
    ]

    func checkLimits(_ text: String) {
        let lyrics = LyricsComposer.compose(text)
        let lines = lyrics.lyrics.sections.flatMap(\.slides).flatMap { $0.components(separatedBy: "\n") }
        #expect(lines.count <= ComposeLimits.maxLines * 2)
        #expect(lines.allSatisfy { $0.count <= ComposeLimits.maxLineCharacters })
        let draft = plan(text)
        #expect(draft.rows.count <= ComposeLimits.maxLines * 8)
        _ = ComposeReport.lyrics(lyrics)
        _ = ComposeReport.plan(draft)
        _ = draft.makeItems()
    }

    @Test("Văn bản bệnh lý")
    func pathologicalText() {
        for (_, text) in Self.pathological {
            checkLimits(text)
        }
    }

    @Test("Byte hỏng từ CorruptCorpus giải mã thành chữ")
    func corruptCorpus() throws {
        let sample = try Data(contentsOf: try fixtureURL("loi/13-day-du-doan.txt"))
        let plan = try Data(contentsOf: try fixtureURL("chuong-trinh/08-lon-xon.txt"))
        let variants =
            CorruptCorpus.variants(of: sample) + CorruptCorpus.variants(of: plan) + CorruptCorpus.pathologicalText()
        for variant in variants {
            checkLimits(PastedText.decode(variant.data))
        }
    }

    @Test("20 hạt giống byte ngẫu nhiên")
    func randomBytes() {
        for seed in 0..<20 {
            var random = SeededRandom(seed: UInt64(seed))
            let data = Data(random.bytes(count: 4_096))
            checkLimits(PastedText.decode(data))
            checkLimits(generatedLyrics(seed: UInt64(1_000 + seed)))
        }
    }

    @Test("Tuỳ chọn số 0, số âm, số rất lớn: kẹp về khoảng hợp lệ")
    func options() {
        let values = [Int.min, -1, 0, 1, 5, 11, 12, 13, 200, 201, Int.max]
        for value in values {
            let validated = LyricsComposeOptions(maxLinesPerSlide: value, maxCharactersPerLine: value).validated
            #expect((1...12).contains(validated.maxLinesPerSlide))
            #expect(validated.maxCharactersPerLine == 0 || (12...200).contains(validated.maxCharactersPerLine))
            let draft = LyricsComposer.compose("[Câu 1]\nMột hai ba bốn năm sáu bảy tám chín mười", options: validated)
            #expect(!draft.isEmpty)
        }
    }

    /// Lời gọi mạng 0 ngoài lớp AI, không ghi vào thư viện, không đồng hồ hay số ngẫu nhiên ẩn (mục 8, 9, 11). Lớp AI
    /// (PR 4) chỉ ở `BilingualArranger.swift` và chỉ gửi qua `HTTPTransport` truyền vào (không tự tạo phiên mạng).
    @Test("Mã nguồn ComposeAssistant chỉ chạm mạng ở lớp AI, không nhập LibraryStore, không đọc giờ hay số ngẫu nhiên")
    func sourceHasNoSideEffects() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/ComposeAssistant")
        let files = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        #expect(files.count >= 5)
        let forbidden = ["URLSession", "FoundationNetworking", "import LibraryStore", "Date()", ".random("]
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            let isNetworkLayer = file.lastPathComponent == "BilingualArranger.swift"
            for word in forbidden where !(isNetworkLayer && word == "FoundationNetworking") {
                #expect(!text.contains(word), "\(file.lastPathComponent) chứa \(word)")
            }
        }
    }
}
