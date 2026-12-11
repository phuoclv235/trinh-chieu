import Foundation
import Testing

@testable import TrinhChieu

struct HangSamplerTests {
    @Test("Chụp tối đa một lần mỗi phút")
    func throttles() {
        let sampler = HangSampler(directory: FileManager.default.temporaryDirectory)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(sampler.claim(at: start))
        #expect(!sampler.claim(at: start.addingTimeInterval(30)))
        #expect(sampler.claim(at: start.addingTimeInterval(HangSampler.minimumInterval + 1)))
    }

    @Test("Giữ các tệp treo mới nhất, không đụng tệp khác")
    func prunesOldest() {
        let names = [
            "treo-2026-12-11_09-31-18.txt", "treo-2026-12-10_08-00-00.txt", "treo-2026-12-11_10-00-00.txt",
            "incidents.jsonl", "treo-ghi-chu.md",
        ]
        #expect(HangSampler.filesToPrune(names, keep: 2) == ["treo-2026-12-10_08-00-00.txt"])
        #expect(HangSampler.filesToPrune(names, keep: 10).isEmpty)
    }

    @Test("Tên tệp theo giờ, sắp được theo tên")
    func fileName() {
        let name = HangSampler.fileName(startedAt: Date())
        #expect(name.hasPrefix(HangSampler.filePrefix))
        #expect(name.hasSuffix(".txt"))
    }

    @Test("Công cụ không có thì bỏ qua, không lỗi")
    func missingTool() {
        let sampler = HangSampler(
            directory: FileManager.default.temporaryDirectory,
            tool: URL(fileURLWithPath: "/khong-co/sample"))
        sampler.capture(startedAt: Date())
    }
}
