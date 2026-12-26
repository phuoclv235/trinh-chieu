import Foundation
import Testing

@testable import CoreModel

/// TR.9 PR 1: mã sự kiện, bảng mã và `docs/ma-su-kien.md`, Sổ sự kiện (gộp, đọc khoan dung, luật giữ tệp).
@Suite("Chẩn đoán: Sổ sự kiện và bảng mã (TR.9)")
struct EventJournalTests {
    private let t0 = Date(timeIntervalSince1970: 1_798_000_000)

    @Test("Mã sự kiện: dạng <module>-<ba số>, đọc lại đúng, mã sai dạng bị từ chối")
    func codeFormat() {
        #expect(EventCode(.audio, 12).rawValue == "audio-012")
        #expect(EventCode(.importer, 3).rawValue == "import-003")
        #expect(EventCode(rawValue: "import-003") == EventCode(.importer, 3))
        #expect(EventCode(rawValue: "audio-12") == nil)
        #expect(EventCode(rawValue: "khong-001") == nil)
        #expect(EventCode(rawValue: "audio-01x") == nil)
        #expect(EventCode(rawValue: "") == nil)
        #expect(EventCode(.diag, 5_000).number == 999)
    }

    @Test("Bảng mã: không trùng mã, mọi câu có chữ, sự kiện lỗi phải có việc nên làm")
    func catalogIsComplete() {
        var seen = Set<EventCode>()
        for definition in EventCatalog.definitions {
            #expect(seen.insert(definition.code).inserted, "mã trùng \(definition.code)")
            #expect(!definition.vietnamese.isEmpty && !definition.english.isEmpty, "\(definition.code) thiếu câu")
            #expect(!definition.vietnamese.contains("|") && !definition.actionVietnamese.contains("|"))
            if definition.severity == .error {
                #expect(!definition.actionVietnamese.isEmpty, "\(definition.code) là lỗi mà thiếu việc nên làm")
            }
            #expect(definition.actionVietnamese.isEmpty == definition.actionEnglish.isEmpty, "\(definition.code)")
        }
        // Năm lỗi im lặng ngày 25/12 đều có mã (mục 1.1).
        for code in [
            EventCode.libDriveMissing, .mediaUnreadable, .remoteServerStopped, .audienceStopped, .diagMemoryGrowth,
            .agentConnectionRefused,
        ] {
            #expect(EventCatalog.definition(for: code) != nil, "\(code)")
        }
    }

    @Test("docs/ma-su-kien.md khớp bảng mã (sửa bằng scripts/ma-su-kien.sh --sync)")
    func generatedDocMatches() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("docs/ma-su-kien.md")
        let expected = EventCatalog.markdown()
        if ProcessInfo.processInfo.environment["TRINHCHIEU_GHI_MA_SU_KIEN"] == "1" {
            try Data(expected.utf8).write(to: url, options: .atomic)
        }
        let actual = try String(contentsOf: url, encoding: .utf8)
        #expect(actual == expected, "docs/ma-su-kien.md lệch bảng mã: chạy scripts/ma-su-kien.sh --sync")
    }

    @Test("Sự kiện ghi rồi đọc lại đúng; mức lấy từ bảng mã khi không nêu")
    func roundTrip() {
        let event = DiagnosticEvent(at: t0, code: .audioOpenFailed, role: .audioOutput, duration: 1.5, status: -66_680)
        #expect(event.severity == .error)
        let data = EventJournalCodec.lines([event, DiagnosticEvent(at: t0, code: .diagMark)])
        let decoded = EventJournalCodec.decode(data)
        #expect(decoded.skipped == 0)
        #expect(decoded.events.count == 2)
        #expect(decoded.events.first == event)
        #expect(decoded.events.last?.severity == .info)
    }

    @Test("Đọc khoan dung: dòng hỏng, dòng cụt, mã lạ thì bỏ dòng; vai lạ, số hỏng thì bỏ trường")
    func lenientDecode() throws {
        let good = try #require(EventJournalCodec.line(DiagnosticEvent(at: t0, code: .outputDisplayLost)))
        var data = good
        data += Data("{không phải json}\n".utf8)
        data += Data(
            #"{"at":"2026-12-25T10:00:00Z","code":"zoom-999","level":"error","role":"projector","count":"x"}"#.utf8)
        data += Data("\n\n   \n".utf8)
        data += Data(#"{"at":"2026-12-25T10:00:01Z","code":"tuong-lai-001"}"#.utf8)
        data += Data("\n".utf8)
        data += good.prefix(good.count / 2)  // app sập lúc đang ghi
        let decoded = EventJournalCodec.decode(data)
        #expect(decoded.events.count == 2)
        #expect(decoded.skipped == 3)
        let future = try #require(decoded.events.last)
        #expect(future.code.rawValue == "zoom-999")
        #expect(future.role == nil)
        #expect(future.count == 1)
        #expect(future.severity == .error)
        #expect(future.text().contains("zoom-999"))
    }

    @Test("Số hỏng (NaN, vô hạn) không vào sổ")
    func nonFiniteNumbers() {
        let event = DiagnosticEvent(at: t0, code: .diagMemoryGrowth, duration: .nan, count: -3, value: .infinity)
        #expect(event.duration == nil && event.value == nil && event.count == 1)
        #expect(EventJournalCodec.line(event) != nil)
    }

    @Test("Gộp: cùng mã cùng vai trong 10 giây thành một dòng có số lần; khác vai thì riêng")
    func merging() {
        var merger = EventJournalMerger()
        var written: [DiagnosticEvent] = []
        for second in 0..<6 {
            written += merger.admit(
                DiagnosticEvent(
                    at: t0.addingTimeInterval(Double(second)), code: .audioOutputLost, role: .audioOutput,
                    duration: Double(second)))
        }
        written += merger.admit(DiagnosticEvent(at: t0.addingTimeInterval(3), code: .audioOutputLost, role: .display))
        #expect(written.isEmpty)
        written += merger.due(now: t0.addingTimeInterval(9.9))
        #expect(written.isEmpty)
        written += merger.due(now: t0.addingTimeInterval(13))
        #expect(written.count == 2)
        #expect(written.first?.count == 6)
        #expect(written.first?.duration == 5)
        #expect(written.last?.role == .display)
        // Sau cửa sổ là dòng mới.
        written += merger.admit(
            DiagnosticEvent(at: t0.addingTimeInterval(14), code: .audioOutputLost, role: .audioOutput))
        #expect(merger.drain().count == 1)
    }

    @Test("Trần mỗi lần chạy: quá trần chỉ bỏ tin thường, báo một lần; lỗi vẫn ghi")
    func runCap() {
        var merger = EventJournalMerger()
        var written: [DiagnosticEvent] = []
        for index in 0..<(EventJournalMerger.maxEventsPerRun + 50) {
            // Mỗi sự kiện cách nhau 11 giây nên không gộp.
            let at = t0.addingTimeInterval(Double(index) * 11)
            written += merger.admit(DiagnosticEvent(at: at, code: .outputDisplayBack))
        }
        written += merger.admit(DiagnosticEvent(at: t0.addingTimeInterval(1e6), code: .diagStall))
        written += merger.drain()
        #expect(written.filter { $0.code == .diagJournalCapped }.count == 1)
        #expect(written.contains { $0.code == .diagStall })
        #expect(merger.droppedCount > 0)
        #expect(written.filter { $0.code == .outputDisplayBack }.count == EventJournalMerger.maxEventsPerRun)
    }

    @Test("Dòng thời gian giữ sự kiện mới nhất, lọc theo mức và module")
    func timeline() {
        var timeline = EventTimeline(capacity: 3)
        timeline.append([
            DiagnosticEvent(at: t0, code: .diagMark), DiagnosticEvent(at: t0, code: .audioOutputLost),
            DiagnosticEvent(at: t0, code: .inputCameraLost), DiagnosticEvent(at: t0, code: .audioOutputBack),
        ])
        #expect(timeline.events.count == 3)
        #expect(timeline.filtered(minimum: .warning).map(\.code) == [.inputCameraLost, .audioOutputLost])
        #expect(timeline.filtered(module: .audio).map(\.code) == [.audioOutputBack, .audioOutputLost])
    }

    @Test("Tên tệp theo ngày và luật giữ 14 ngày, 20 MB; hôm nay và tên lạ không bao giờ xoá")
    func retention() throws {
        let zone = try #require(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        let now = try #require(ISO8601DateFormatter().date(from: "2026-12-25T20:00:00Z"))  // 26/12 03:00 giờ VN
        #expect(EventJournalFiles.fileName(for: now, timeZone: zone) == "2026-12-26.jsonl")
        let small: Int64 = 1_000
        var entries = (0..<20).map { offset -> EventJournalFiles.Entry in
            let day = now.addingTimeInterval(Double(-offset) * 86_400)
            return .init(name: EventJournalFiles.fileName(for: day, timeZone: zone), bytes: small)
        }
        entries.append(.init(name: "ghi-chu.txt", bytes: 1))
        let old = EventJournalFiles.filesToDelete(entries, now: now, timeZone: zone)
        #expect(old.count == 6)
        #expect(old.contains("2026-12-12.jsonl"))
        #expect(!old.contains("2026-12-13.jsonl"))

        let big = [
            EventJournalFiles.Entry(name: "2026-12-26.jsonl", bytes: 30 * 1_048_576),
            .init(name: "2026-12-25.jsonl", bytes: 1), .init(name: "2026-12-24.jsonl", bytes: 1),
        ]
        let trimmed = EventJournalFiles.filesToDelete(big, now: now, timeZone: zone)
        #expect(Set(trimmed) == ["2026-12-25.jsonl", "2026-12-24.jsonl"])
        #expect(EventJournalFiles.day(of: "abc.jsonl") == nil)
    }
}
