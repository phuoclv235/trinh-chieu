import Foundation
import Testing

@testable import CoreModel

/// Mã module trong nhật ký và bản ghi sự cố (`docs/ban-do-ma.md` mục 3).
@Suite("Nhật ký chỉ thẳng vào module")
struct LogModuleTests {
    @Test("Mục nhật ký có dạng <mã>.<tên> và đọc ngược được mã")
    func categoryRoundTrip() {
        #expect(LogModule.zoom.category("ZoomFeed") == "zoom.ZoomFeed")
        #expect(LogModule.importer.category("Lyrics") == "import.Lyrics")
        for module in LogModule.allCases {
            #expect(LogModule(category: module.category("X")) == module)
        }
        #expect(LogModule(category: "LibraryStore") == nil)
        #expect(LogModule(category: "khong.Biet") == nil)
    }

    @Test("Mã module khớp bảng mục 3 của bản đồ mã")
    func codesMatchMap() throws {
        let map = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/ban-do-ma.md")
        let text = try String(contentsOf: map, encoding: .utf8)
        for module in LogModule.allCases {
            #expect(text.contains("| `\(module.rawValue)` |"), "thiếu mã \(module.rawValue) ở docs/ban-do-ma.md mục 3")
        }
    }

    @Test("Dòng log của lõi mang module")
    func logEntryModule() {
        let sink = InMemoryLogSink()
        sink.log(.warning, "a", category: "LibraryStore", module: .lib)
        sink.log(.info, "b", category: "Khac")
        #expect(sink.entries.map(\.module) == [.lib, nil])
    }

    @Test("Nhãn việc mang module; nhãn trong cùng thắng, đóng nhãn thì về nhãn ngoài")
    func activityModule() {
        let marker = ActivityMarker()
        #expect(marker.currentModule == nil)
        let outer = marker.begin("mở thư viện", module: .lib)
        #expect(marker.currentModule == .lib)
        marker.run("áp cảnh đầu ra", module: .output) {
            #expect(marker.currentModule == .output)
            #expect(marker.current == "áp cảnh đầu ra")
        }
        #expect(marker.currentModule == .lib)
        let plain = marker.begin("không ghi module")
        #expect(marker.currentModule == nil)
        marker.end(plain)
        marker.end(outer)
        #expect(marker.currentModule == nil)
    }

    @Test("Bản ghi sự cố suy module từ loại khi không có nhãn")
    func incidentInference() {
        let now = Date(timeIntervalSince1970: 0)
        #expect(IncidentRecord(kind: .renderStall, startedAt: now).module == .render)
        #expect(IncidentRecord(kind: .deviceLost, startedAt: now, device: .audioOutput).module == .audio)
        #expect(IncidentRecord(kind: .deviceLost, startedAt: now, device: .display).module == .output)
        #expect(IncidentRecord(kind: .stall, startedAt: now).module == nil)
        #expect(IncidentRecord(kind: .stall, startedAt: now, module: .zoom).module == .zoom)
    }

    @Test("Đọc bản ghi cũ không có module, mã lạ, và ghi đọc lại giữ nguyên")
    func incidentCoding() throws {
        let old = Data(#"{"kind":"renderStall","startedAt":0}"#.utf8)
        #expect(try JSONDecoder().decode(IncidentRecord.self, from: old).module == .render)
        let unknown = Data(#"{"kind":"stall","startedAt":0,"module":"chua-co"}"#.utf8)
        let decoded = try JSONDecoder().decode(IncidentRecord.self, from: unknown)
        #expect(decoded.kind == .stall && decoded.module == nil)
        let record = IncidentRecord(kind: .stall, startedAt: Date(timeIntervalSince1970: 5), module: .media)
        let again = try JSONDecoder().decode(IncidentRecord.self, from: JSONEncoder().encode(record))
        #expect(again == record)
    }
}
