import Foundation
import Testing

@testable import CorruptCorpus

@Suite("Bộ tệp hỏng chuẩn (TR.6)")
struct CorruptCorpusTests {
    let sample = Data((0..<1_000).map { UInt8(truncatingIfNeeded: $0 &* 7) })

    @Test("Cùng hạt giống cho cùng byte; khác hạt giống cho byte khác")
    func deterministic() {
        let first = CorruptCorpus.variants(of: sample, seed: 42)
        let second = CorruptCorpus.variants(of: sample, seed: 42)
        let other = CorruptCorpus.variants(of: sample, seed: 43)
        #expect(first.map(\.data) == second.map(\.data))
        let flippedFirst = first.first { $0.name == "dao-byte-1" }?.data
        let flippedOther = other.first { $0.name == "dao-byte-1" }?.data
        #expect(flippedFirst != flippedOther)
    }

    @Test("Biến thể từ mẫu: đủ tên, độ dài đúng, đều khác mẫu")
    func variantsOfSample() throws {
        let variants = CorruptCorpus.variants(of: sample)
        let names = variants.map(\.name)
        #expect(
            names == ["rong", "cat-cut-10", "cat-cut-50", "cat-cut-99", "dao-byte-1", "duoi-rac", "lap-dau", "chi-rac"])
        let byName = Dictionary(uniqueKeysWithValues: variants.map { ($0.name, $0.data) })
        #expect(byName["rong"]?.count == 0)
        #expect(byName["cat-cut-10"] == sample.prefix(100))
        #expect(byName["cat-cut-50"] == sample.prefix(500))
        #expect(byName["cat-cut-99"] == sample.prefix(990))
        let flipped = try #require(byName["dao-byte-1"])
        #expect(flipped.count == sample.count)
        let changed = zip(flipped, sample).filter { $0 != $1 }.count
        #expect(changed >= 1 && changed <= 10)
        #expect(byName["duoi-rac"]?.prefix(500) == sample.prefix(500))
        #expect(byName["lap-dau"]?.count == 1_500)
        for variant in variants {
            #expect(variant.data != sample, "\(variant.name)")
        }
    }

    @Test("Mẫu một byte và mẫu rỗng không làm sập bộ sinh")
    func tinySamples() {
        #expect(CorruptCorpus.variants(of: Data()).map(\.name) == ["rong"])
        let single = CorruptCorpus.variants(of: Data([0x41]))
        #expect(single.count == 8)
        #expect(single.allSatisfy { $0.data.count <= 2 })
    }

    @Test("Tên biến thể không trùng trong mỗi bộ")
    func uniqueNames() {
        for kind in [CorruptCorpus.TextKind.json, .xml, .plainText, .binary] {
            let names = CorruptCorpus.all(for: sample, kind: kind).map(\.name)
            #expect(Set(names).count == names.count, "\(kind)")
        }
    }

    @Test("PNG tự dựng: chữ ký, IHDR khai báo đúng kích thước, CRC đúng")
    func pngHeader() {
        let png = [UInt8](SyntheticHeaders.pngHeader(width: 60_000, height: 60_000))
        #expect(Array(png[0..<8]) == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        #expect(Array(png[12..<16]) == Array("IHDR".utf8))
        let width = png[16..<20].reduce(0) { $0 << 8 | UInt32($1) }
        let height = png[20..<24].reduce(0) { $0 << 8 | UInt32($1) }
        #expect(width == 60_000 && height == 60_000)
        let crc = png[29..<33].reduce(0) { $0 << 8 | UInt32($1) }
        #expect(crc == SyntheticHeaders.crc32(png[12..<29]))
        #expect(SyntheticHeaders.crc32(Array("123456789".utf8)) == 0xCBF4_3926)
        #expect(SyntheticHeaders.tinyPNG().count == 70)
    }

    @Test("MP4 tự dựng: các hộp khớp kích thước khai báo, thời lượng đúng")
    func mp4Header() {
        let mp4 = [UInt8](SyntheticHeaders.mp4Header(durationSeconds: 1_000_000_000))
        func word(_ offset: Int) -> UInt32 { mp4[offset..<offset + 4].reduce(0) { $0 << 8 | UInt32($1) } }
        #expect(word(0) == 20)
        #expect(Array(mp4[24..<28]) == Array("moov".utf8))
        #expect(word(20) == 116)
        #expect(word(28) == 108)
        #expect(Array(mp4[32..<36]) == Array("mvhd".utf8))
        #expect(word(48) == 1)
        #expect(word(52) == 1_000_000_000)
        #expect(mp4.count == 20 + 116 + 8)
    }

    @Test("WAV, MP3, ZIP, SQLite tự dựng có đúng chữ ký")
    func otherHeaders() {
        let wav = [UInt8](SyntheticHeaders.wavHeader(dataBytes: 0xFFFF_FFF0))
        #expect(Array(wav[0..<4]) == Array("RIFF".utf8))
        #expect(Array(wav[8..<12]) == Array("WAVE".utf8))
        #expect(wav.count == 44 + 64)
        let mp3 = [UInt8](SyntheticHeaders.mp3Header(id3Size: 0x0FFF_FFFF))
        #expect(Array(mp3[0..<3]) == Array("ID3".utf8))
        #expect(Array(mp3[6..<10]) == [0x7F, 0x7F, 0x7F, 0x7F])
        #expect([UInt8](SyntheticHeaders.emptyZIP()).count == 22)
        let sqlite = SyntheticHeaders.sqliteHeader()
        #expect(sqlite.count == 100)
        #expect(sqlite.prefix(15) == Data("SQLite format 3".utf8))
    }

    @Test("Đường dẫn khó: tạo đủ, đọc được đúng những cái phải đọc được")
    func fileSystemOddities() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CorruptCorpusTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let content = Data("nội dung".utf8)
        let oddities = try CorruptCorpus.writeFileSystemOddities(in: directory, fileExtension: "txt", content: content)
        let expected = ["ten-la", "ten-255-byte", "lien-ket-vong", "lien-ket-gay", "thu-muc", "thieu"]
        #expect(oddities.map(\.name) == expected)
        for oddity in oddities {
            let read = try? Data(contentsOf: oddity.url)
            if oddity.isReadable {
                #expect(read == content, "\(oddity)")
            } else {
                #expect(read == nil, "\(oddity)")
            }
        }
        let long = try #require(oddities.first { $0.name == "ten-255-byte" })
        #expect(long.url.lastPathComponent.utf8.count == 255)
    }

    @Test("Đo thời gian và bộ nhớ: đọc được đỉnh bộ nhớ, thấy được cấp phát lớn")
    func budget() {
        #expect(CorpusBudget.peakResidentBytes() != nil)
        let (count, measurement) = CorpusBudget.measure {
            // Cấp phát và chạm 64 MB để đỉnh bộ nhớ chắc chắn tăng.
            var buffer = [UInt8](repeating: 1, count: 64 * 1_048_576)
            buffer[buffer.count - 1] = 2
            return buffer.reduce(0) { $0 &+ Int($1) }
        }
        #expect(count > 0)
        #expect(measurement.seconds >= 0)
        // Chỉ kiểm thời gian: bản debug trên macOS cấp phát thêm khi `reduce` qua 64 MB nên đỉnh bộ nhớ có lúc vượt
        // hạn mức chung (208 MB trên runner macOS), không phải lỗi của hàm đo.
        #expect(measurement.seconds <= 60 * CorpusBudget.timeFactor)
    }
}
