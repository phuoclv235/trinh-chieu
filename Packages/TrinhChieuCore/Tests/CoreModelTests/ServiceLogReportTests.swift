import Foundation
import Testing

@testable import CoreModel

/// TS.1: báo cáo nhật ký buổi nhóm. Tên bài, tên mục tự đặt.
@Suite("Nhật ký buổi nhóm: báo cáo và xuất")
struct ServiceLogReportTests {
    let t0 = Date(timeIntervalSince1970: 1_795_000_000)
    let songA = UUID()
    let songB = UUID()
    let songC = UUID()
    let deck = UUID()
    let video = MediaID("abcdef012345")

    func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

    var catalog: ServiceLogCatalog {
        let titles = [songA: "Bài thử Một", songB: "Bài, \"Hai\"", songC: "=Bài Ba", deck: "Thông báo"]
        let kinds: [UUID: PresentationKind] = [songA: .song, songB: .song, songC: .song, deck: .generic]
        let songs = [songA: SongInfo(number: "12", hymnal: "Tập thử", authors: ["Tác giả A"], ccli: "1234567")]
        let video = video
        return ServiceLogCatalog(
            presentationTitle: { titles[$0] }, presentationKind: { kinds[$0] }, song: { songs[$0] },
            mediaName: { $0 == video ? "clip-thu.mp4" : nil })
    }

    func sample() -> (ServiceLog, ServicePlan) {
        let items: [ServicePlanItem] = [
            .presentation(PlanPresentationItem(id: fixedID(1), presentationID: songA, plannedDuration: 200)),
            .presentation(PlanPresentationItem(id: fixedID(2), presentationID: songB)),
            .scripture(
                PlanScriptureItem(id: fixedID(3), reference: "Giăng 3:16", translation: "vi1925", plannedDuration: 60)),
            .presentation(PlanPresentationItem(id: fixedID(4), presentationID: songC)),
        ]
        let plan = ServicePlan(title: "Buổi nhóm thử", date: "2026-12-20", items: items)
        let events: [ServiceLogEvent] = [
            .init(at: at(0), type: .goLive, itemID: fixedID(1), presentationID: songA),
            .init(at: at(30), type: .goLive, itemID: fixedID(1), presentationID: songA),
            .init(at: at(240), type: .goLive, itemID: fixedID(2), presentationID: songB),
            .init(at: at(400), type: .clearLayer, layer: .slide),
            .init(at: at(410), type: .goLive, itemID: fixedID(3)),
            .init(at: at(420), type: .mediaEnd, layer: .background, mediaID: video),
            .init(at: at(450), type: .goLive, itemID: fixedID(4), presentationID: songC),
            .init(at: at(460), type: .goLive, itemID: fixedID(4), presentationID: songC),
            .init(at: at(470), type: .clearAll),
        ]
        var log = ServiceLog(planID: plan.id, startedAt: t0, events: events)
        log.events[5].failed = true
        return (log, plan)
    }

    @Test("Buổi mẫu: đoạn, thời lượng, lệch giờ, bài hát, sự cố")
    func sampleService() {
        let (log, plan) = sample()
        let report = ServiceLogReport.build(log, plan: plan, catalog: catalog)
        #expect(report.planTitle == "Buổi nhóm thử")
        #expect(report.segments.map(\.title) == ["Bài thử Một", "Bài, \"Hai\"", "Giăng 3:16", "=Bài Ba"])
        #expect(report.segments.map(\.kind) == [.song, .song, .scripture, .song])
        #expect(report.segments.map(\.duration) == [240, 160, 40, 20])
        #expect(report.segments[0].slideChanges == 2)
        #expect(report.segments[0].drift == 40)
        #expect(report.segments[2].drift == -20)
        #expect(report.segments[1].drift == nil)
        #expect(report.songs.map(\.title) == ["Bài thử Một", "Bài, \"Hai\"", "=Bài Ba"])
        #expect(report.songs[0].info?.ccli == "1234567")
        #expect(report.incidents.count == 1)
        #expect(report.incidents.first?.kind == .mediaFailed)
        #expect(report.incidents.first?.detail.contains("clip-thu.mp4") == true)
        #expect(report.blankSeconds == 10)
        #expect(report.endedAt == at(470))
    }

    @Test("Xoá rồi chiếu lại trong 5 giây gộp một đoạn; cách 6 giây thành hai đoạn")
    func mergeGap() {
        func report(gap: Double) -> ServiceLogReport {
            let events: [ServiceLogEvent] = [
                .init(at: at(0), type: .goLive, itemID: fixedID(1), presentationID: songA),
                .init(at: at(30), type: .clearLayer, layer: .slide),
                .init(at: at(30 + gap), type: .goLive, itemID: fixedID(1), presentationID: songA),
                .init(at: at(90), type: .clearAll),
            ]
            return ServiceLogReport.build(ServiceLog(startedAt: t0, events: events), plan: nil, catalog: catalog)
        }
        let merged = report(gap: 4)
        #expect(merged.segments.count == 1)
        #expect(merged.segments[0].duration == 90)
        #expect(merged.blankSeconds == 0)
        #expect(merged.songs.first?.count == 1)
        let split = report(gap: 6)
        #expect(split.segments.count == 2)
        #expect(split.blankSeconds == 6)
        #expect(split.songs.first?.count == 2)
    }

    @Test("Sự kiện do trang gây ra không mở đoạn; goLive cùng mục tăng số lần chuyển trang")
    func fromSlide() {
        let events: [ServiceLogEvent] = [
            .init(at: at(0), type: .goLive, itemID: fixedID(1), presentationID: songA),
            .init(at: at(5), type: .goLive, presentationID: deck, fromSlide: true),
            .init(at: at(10), type: .goLive, itemID: fixedID(1), presentationID: songA),
            .init(at: at(30), type: .clearAll),
        ]
        let report = ServiceLogReport.build(ServiceLog(startedAt: t0, events: events), plan: nil, catalog: catalog)
        #expect(report.segments.count == 1)
        #expect(report.segments[0].slideChanges == 3)
    }

    @Test("L6: Kinh Thánh chiếu nhanh và media chiếu thẳng là hai đoạn riêng, có tên, không phải \"Không còn\"")
    func outOfPlanSources() {
        var scripture = ServiceLogEvent(at: at(0), type: .goLive)
        scripture.reference = "Giăng 3:16"
        var verse2 = ServiceLogEvent(at: at(20), type: .goLive)
        verse2.reference = "Giăng 3:16"
        let media = ServiceLogEvent(at: at(40), type: .goLive, mediaID: video)
        let events = [scripture, verse2, media, ServiceLogEvent(at: at(60), type: .clearAll)]
        let report = ServiceLogReport.build(ServiceLog(startedAt: t0, events: events), plan: nil, catalog: catalog)
        #expect(report.segments.map(\.title) == ["Giăng 3:16", "clip-thu.mp4"])
        #expect(report.segments.map(\.kind) == [.scripture, .media])
        #expect(report.segments[0].slideChanges == 2)
    }

    @Test("Thiếu captionsStop, thiếu tắt đóng băng: tính tới cuối, không âm")
    func unpairedToggles() {
        let events: [ServiceLogEvent] = [
            .init(at: at(0), type: .captionsStart),
            .init(at: at(10), type: .captionsPause, enabled: true),
            .init(at: at(20), type: .captionsPause, enabled: false),
            .init(at: at(30), type: .freeze, enabled: true),
            .init(at: at(50), type: .rehearsal, enabled: true),
        ]
        let report = ServiceLogReport.build(ServiceLog(startedAt: t0, events: events), plan: nil, catalog: catalog)
        #expect(report.captionSeconds == 40)
        #expect(report.frozenSeconds == 20)
        #expect(report.rehearsal)
        #expect(report.incidents.map(\.kind) == [.freeze])
    }

    @Test("Mốc giờ lùi, hai sự kiện cùng mốc: không sập, thời lượng không âm")
    func clockGoesBack() {
        let events: [ServiceLogEvent] = [
            .init(at: at(100), type: .goLive, itemID: fixedID(1), presentationID: songA),
            .init(at: at(50), type: .goLive, itemID: fixedID(2), presentationID: songB),
            .init(at: at(50), type: .clearAll),
            .init(at: at(-10), type: .freeze, enabled: false),
        ]
        let report = ServiceLogReport.build(ServiceLog(startedAt: t0, events: events), plan: nil, catalog: catalog)
        #expect(report.segments.allSatisfy { $0.duration >= 0 })
        #expect(report.endedAt >= report.startedAt)
        #expect(report.frozenSeconds == 0)
    }

    @Test("Bộ trình chiếu đã xoá: tên \"Không còn trong thư viện\", vẫn tính đoạn")
    func missingDocument() {
        let events: [ServiceLogEvent] = [
            .init(at: at(0), type: .goLive, presentationID: UUID()),
            .init(at: at(40), type: .clearAll),
        ]
        let report = ServiceLogReport.build(ServiceLog(startedAt: t0, events: events), plan: nil, catalog: .empty)
        #expect(report.segments.count == 1)
        #expect(report.segments[0].title == ServiceLogReport.missingTitle)
        #expect(report.segments[0].kind == .unknown)
        #expect(report.songs.isEmpty)
    }

    @Test("L17: bài kết một trang còn trên màn tới cuối nhật ký vẫn vào danh sách bài đã dùng")
    func closingSongCounts() {
        let log = ServiceLog(
            startedAt: t0,
            events: [
                .init(at: at(0), type: .goLive, presentationID: deck),
                .init(at: at(60), type: .goLive, presentationID: songA),
            ])
        let report = ServiceLogReport.build(log, plan: nil, catalog: catalog)
        #expect(report.segments.last?.reachedEnd == true)
        #expect(report.songs.map(\.presentationID) == [songA])
    }

    @Test("Nhật ký rỗng: báo cáo rỗng")
    func emptyLog() {
        let report = ServiceLogReport.build(ServiceLog(startedAt: t0), plan: nil, catalog: .empty)
        #expect(report.segments.isEmpty)
        #expect(report.startedAt == t0)
        #expect(report.endedAt == t0)
        #expect(ServiceLogExport.text(report, timeZone: .gmt).contains("(không có)"))
    }

    @Test("CSV: dấu phẩy, nháy kép, xuống dòng, ô bắt đầu bằng =; đọc lại ra đúng")
    func csvRoundTrip() {
        let (log, plan) = sample()
        let report = ServiceLogReport.build(log, plan: plan, catalog: catalog)
        let csv = ServiceLogExport.songsCSV(report, timeZone: TimeZone(secondsFromGMT: 7 * 3_600)!)
        #expect(csv.hasPrefix("\u{FEFF}"))
        let rows = parseCSV(String(csv.dropFirst()))
        #expect(rows.count == 4)
        #expect(rows[0] == ["Ngày", "Tên", "Số", "Tập", "Tác giả", "CCLI", "Số lần"])
        #expect(rows[1] == ["2026-11-18", "Bài thử Một", "12", "Tập thử", "Tác giả A", "1234567", "1"])
        #expect(rows[2][1] == "Bài, \"Hai\"")
        #expect(rows[3][1] == "'=Bài Ba")
        #expect(ServiceLogExport.csvField("a\nb") == "\"a\nb\"")
    }

    @Test("Mốc chương: mốc đầu 00:00:00, bỏ mốc gần, buổi dài trên 1 giờ")
    func chapters() {
        let events: [ServiceLogEvent] = [
            .init(at: at(0), type: .goLive, itemID: fixedID(1), presentationID: songA),
            .init(at: at(600), type: .goLive, itemID: fixedID(2), presentationID: songB),
            .init(at: at(603), type: .goLive, itemID: fixedID(3)),
            .init(at: at(3_723), type: .goLive, itemID: fixedID(4), presentationID: songC),
            .init(at: at(4_000), type: .clearAll),
        ]
        let (_, plan) = sample()
        let report = ServiceLogReport.build(
            ServiceLog(planID: plan.id, startedAt: t0, events: events), plan: plan, catalog: catalog)
        let text = ServiceLogExport.chapters(report, origin: at(0))
        #expect(text == "00:00:00 Bài thử Một\n00:10:03 Giăng 3:16\n01:02:03 =Bài Ba")
        // Bản ghi bắt đầu giữa mục 1: mục 1 là mốc đầu.
        let late = ServiceLogExport.chapters(report, origin: at(300))
        #expect(late.hasPrefix("00:00:00 Bài thử Một\n00:05:03 Giăng 3:16"))
    }

    /// Bộ tách CSV tối giản cho test (RFC 4180).
    func parseCSV(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var chars = Array(text)[...]
        while let char = chars.popFirst() {
            if quoted {
                if char == "\"" {
                    if chars.first == "\"" {
                        field.append("\"")
                        chars.removeFirst()
                    } else {
                        quoted = false
                    }
                } else {
                    field.append(char)
                }
            } else if char == "\"" {
                quoted = true
            } else if char == "," {
                row.append(field)
                field = ""
            } else if char == "\r\n" || char == "\n" {
                row.append(field)
                rows.append(row)
                row = []
                field = ""
            } else {
                field.append(char)
            }
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }
}

/// TS.1: dựng báo cáo nhật ký lớn. Chạy riêng (tên có "PerformanceTests").
@Suite("Nhật ký buổi nhóm: hiệu năng", .serialized)
struct ServiceLogReportPerformanceTests {
    @Test("Nhật ký 5 000 sự kiện dựng báo cáo dưới 50 ms")
    func fiveThousandEvents() {
        let t0 = Date(timeIntervalSince1970: 1_795_000_000)
        let ids = (0..<40).map { _ in UUID() }
        var events: [ServiceLogEvent] = []
        for index in 0..<5_000 {
            let time = t0.addingTimeInterval(Double(index))
            if index % 25 == 24 {
                events.append(ServiceLogEvent(at: time, type: .clearLayer, layer: .slide))
            } else {
                let id = ids[(index / 25) % 40]
                events.append(ServiceLogEvent(at: time, type: .goLive, itemID: id, presentationID: id))
            }
        }
        let log = ServiceLog(startedAt: t0, events: events)
        let clock = ContinuousClock()
        var best = Duration.seconds(10)
        for _ in 0..<5 {
            let start = clock.now
            let report = ServiceLogReport.build(log, plan: nil, catalog: .empty)
            best = min(best, start.duration(to: clock.now))
            #expect(report.segments.count == 200)
        }
        let milliseconds = Double(best.components.attoseconds) / 1e15 + Double(best.components.seconds) * 1_000
        FileHandle.standardError.write(
            Data(String(format: "ĐO HIỆU NĂNG: báo cáo nhật ký 5000 sự kiện %.1f ms\n", milliseconds).utf8))
        #expect(best < .milliseconds(50))
    }
}
