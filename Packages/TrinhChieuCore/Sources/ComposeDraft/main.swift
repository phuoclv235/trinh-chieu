// compose-draft: chạy trợ lý soạn (TA.2) trên một tệp văn bản, in bản nháp ra stdout.
//
//   swift run --package-path Packages/TrinhChieuCore compose-draft lyrics <tệp.txt> [--max-lines 4] [--max-chars 36]
//       [--english <tệp.txt>] [--ai-fixture <tra-loi.json>] [--expect <tệp>]
//   swift run --package-path Packages/TrinhChieuCore compose-draft plan <tệp.txt> --songs <danh-muc.json>
//       [--bounds <gioi-han.json>] [--today 2026-12-10] [--hymnal <tên>] [--expect <tệp>]
//
// Tệp đọc bằng `PastedText.decode` (UTF-8, UTF-16 có BOM, Windows-1258). Tệp thiếu, 0 byte, nhị phân: báo ra stderr,
// thoát mã 2. `--expect`: so stdout với tệp mong đợi, khác thì in chỗ khác đầu tiên và thoát mã 1. Stderr in thời gian
// chạy. `--songs` là mảng JSON các `SongCatalog.Entry`; `--bounds` là bảng mã OSIS tới số câu mỗi chương.
// `--repeat <n>`: soạn n lần (không tính đọc tệp, dựng danh mục), in trung vị và lần lâu nhất ra stderr, để đo.
// `--ai-fixture`: chạy lớp "Sắp song ngữ bằng AI" (TA.2 mục 8) với trả lời API ghi sẵn (thân JSON của trả lời Messages),
// không gọi mạng; `--english` là ô lời Anh riêng. In bản nháp AI và chi phí, hoặc câu lỗi khi trả lời bị bỏ.

import ComposeAssistant
import Foundation
import Importers
import LiveCaption

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

let usage = """
    Cách dùng: compose-draft lyrics <tệp.txt> [--max-lines 4] [--max-chars 36] [--expect <tệp>]
                             [--repeat <n>] [--english <tệp.txt>] [--ai-fixture <tra-loi.json>]
               compose-draft plan <tệp.txt> --songs <danh-muc.json> [--bounds <gioi-han.json>]
                             [--today yyyy-MM-dd] [--hymnal <tên>] [--expect <tệp>] [--repeat <n>]
    """

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

func readFile(_ path: String, allowEmpty: Bool = false) -> Data {
    guard FileManager.default.fileExists(atPath: path) else {
        fail("Không tìm thấy tệp “\(path)”.", code: 2)
    }
    guard let data = FileManager.default.contents(atPath: path) else {
        fail("Không đọc được tệp “\(path)”.", code: 2)
    }
    if data.isEmpty && !allowEmpty { fail("Tệp “\(path)” rỗng (0 byte).", code: 2) }
    return data
}

func readText(_ path: String) -> String {
    let data = readFile(path)
    if PastedText.looksBinary(data) { fail("Tệp “\(path)” không phải văn bản (trông như tệp nhị phân).", code: 2) }
    return PastedText.decode(data)
}

var arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 2 else { fail(usage, code: 64) }
let mode = arguments.removeFirst()
let input = arguments.removeFirst()
var options: [String: String] = [:]
while !arguments.isEmpty {
    let key = arguments.removeFirst()
    guard key.hasPrefix("--"), !arguments.isEmpty else { fail("Tham số lạ: \(key)\n\n\(usage)", code: 64) }
    options[String(key.dropFirst(2))] = arguments.removeFirst()
}

let repeatCount: Int = {
    guard let value = options["repeat"] else { return 1 }
    guard let number = Int(value), (1...10_000).contains(number) else {
        fail("--repeat cần số từ 1 đến 10000.", code: 64)
    }
    return number
}()

/// Chạy `body` `repeatCount` lần, in trung vị và lần lâu nhất (khi chạy nhiều lần), trả kết quả lần cuối.
func measured(_ body: () -> String) -> String {
    let clock = ContinuousClock()
    var samples: [Duration] = []
    var result = ""
    for _ in 0..<repeatCount {
        let start = clock.now
        result = body()
        samples.append(start.duration(to: clock.now))
    }
    if repeatCount > 1 {
        let sorted = samples.sorted()
        let line =
            "compose-draft \(mode) x\(repeatCount): trung vị \(sorted[sorted.count / 2]), lâu nhất \(sorted.last ?? .zero)\n"
        FileHandle.standardError.write(Data(line.utf8))
    }
    return result
}

let clock = ContinuousClock()
let started = clock.now
let output: String
switch mode {
case "lyrics":
    var settings = LyricsComposeOptions()
    if let value = options["max-lines"] {
        guard let number = Int(value) else { fail("--max-lines cần một số.", code: 64) }
        settings.maxLinesPerSlide = number
    }
    if let value = options["max-chars"] {
        guard let number = Int(value) else { fail("--max-chars cần một số.", code: 64) }
        settings.maxCharactersPerLine = number
    }
    let text = readText(input)
    if let fixturePath = options["ai-fixture"] {
        output = await arrangeWithFixture(text, english: options["english"].map(readText) ?? "", reply: fixturePath)
    } else {
        output = measured { ComposeReport.lyrics(LyricsComposer.compose(text, options: settings)) }
    }

    /// Bản nháp theo luật, rồi lớp AI với trả lời ghi sẵn.
    func arrangeWithFixture(_ text: String, english: String, reply path: String) async -> String {
        let pasted = english.isEmpty ? text : text + "\n\n//\n\n" + english
        let rules = LyricsComposer.compose(pasted, options: settings)
        let source =
            english.isEmpty
            ? BilingualSource(draft: rules) : BilingualSource(vietnamese: text, english: english, options: settings)
        let arranger = BilingualArranger(
            transport: FixtureTransport(body: readFile(path)), secrets: StaticSecrets(["anthropic": "ghi-san"]))
        do {
            let result = try await arranger.arrange(source, rules: rules, options: settings)
            let usage = result.usage
            let cost = String(format: "%.4f", usage.costUSD)
            return ComposeReport.lyrics(result.draft)
                + "Chi phí: \(usage.inputTokens) token vào, \(usage.outputTokens) token ra, khoảng \(cost) USD\n"
        } catch let error as BilingualArrangerError {
            return "AI: \(error.message) [\(error)]\n"
        } catch {
            return "AI: lỗi khác [\(error)]\n"
        }
    }
case "plan":
    guard let songsPath = options["songs"] else { fail("Thiếu --songs <danh-muc.json>.\n\n\(usage)", code: 64) }
    guard let entries = try? JSONDecoder().decode([SongCatalog.Entry].self, from: readFile(songsPath)) else {
        fail("Tệp danh mục “\(songsPath)” không đúng dạng (mảng JSON các bài).", code: 2)
    }
    var bounds: ScriptureBounds?
    if let boundsPath = options["bounds"] {
        guard let counts = try? JSONDecoder().decode([String: [Int]].self, from: readFile(boundsPath)) else {
            fail("Tệp giới hạn “\(boundsPath)” không đúng dạng (bảng mã sách tới số câu mỗi chương).", code: 2)
        }
        bounds = ScriptureBounds(verseCounts: counts)
    }
    let settings = PlanComposeOptions(today: options["today"] ?? "2026-12-10", defaultHymnal: options["hymnal"])
    let text = readText(input)
    let catalog = SongCatalog(entries: entries)
    output = measured {
        ComposeReport.plan(PlanComposer.compose(text, catalog: catalog, bounds: bounds, options: settings))
    }
default:
    fail(usage, code: 64)
}
let elapsed = clock.now - started
FileHandle.standardOutput.write(Data(output.utf8))
FileHandle.standardError.write(Data("compose-draft \(mode): \(elapsed)\n".utf8))

if let expectPath = options["expect"] {
    let expected = String(decoding: readFile(expectPath, allowEmpty: true), as: UTF8.self)
    guard expected != output else { exit(0) }
    let actualLines = output.components(separatedBy: "\n")
    let expectedLines = expected.components(separatedBy: "\n")
    let shared = min(actualLines.count, expectedLines.count)
    let line = (0..<shared).first { actualLines[$0] != expectedLines[$0] } ?? shared
    let actual = line < actualLines.count ? actualLines[line] : "(hết)"
    let wanted = line < expectedLines.count ? expectedLines[line] : "(hết)"
    fail("Khác tệp mong đợi ở dòng \(line + 1):\n  có:      \(actual)\n  mong đợi: \(wanted)", code: 1)
}

/// Trả lời ghi sẵn cho `--ai-fixture`: mọi yêu cầu nhận cùng một thân, mã 200.
struct FixtureTransport: HTTPTransport {
    let body: Data

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        HTTPResponse(status: 200, body: body)
    }
}
