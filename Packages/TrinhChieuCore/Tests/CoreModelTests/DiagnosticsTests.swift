import Foundation
import Testing

@testable import CoreModel

/// TR.4 PR 1: bộ phát hiện nghẽn, giới hạn tần suất, dấu việc, 20 lệnh gần nhất.
@Suite("Chẩn đoán: phát hiện nghẽn và nhật ký sự cố (TR.4)")
struct DiagnosticsTests {
    /// Một lần bận dài `duration` bắt đầu ở mốc 0, lấy mẫu mỗi 50 ms như bộ canh (PR 2), rồi một mẫu khi đã nghỉ.
    private func episode(_ duration: TimeInterval, limits: StallLimits = .standard) -> [StallEvent] {
        var detector = StallDetector(limits: limits)
        var events: [StallEvent] = []
        var step = 0
        while Double(step) * 0.05 <= duration {
            events += detector.observe(busySince: 0, now: Double(step) * 0.05)
            step += 1
        }
        events += detector.observe(busySince: nil, lastBusyEnded: duration, now: Double(step) * 0.05)
        return events
    }

    @Test("Ngưỡng đúng biên: 99 ms không ghi, 100 ms và 1.999 ms là hitch, 2.000 ms là stall")
    func thresholds() {
        #expect(episode(0.099).isEmpty)
        #expect(episode(0.1) == [.ended(kind: .hitch, startedAt: 0, duration: 0.1)])
        let almost = episode(1.999)
        #expect(almost.count == 1)
        if case .ended(let kind, _, let duration) = almost.first {
            #expect(kind == .hitch)
            #expect(abs(duration - 1.999) < 1e-9)
        }
        let stall = episode(2.0)
        #expect(stall.count == 2)
        #expect(stall.first == .began(kind: .stall, startedAt: 0))
        if case .ended(let kind, _, let duration) = stall.last {
            #expect(kind == .stall)
            #expect(abs(duration - 2.0) < 1e-9)
        }
    }

    @Test("Treo không bao giờ hết vẫn có đúng một began, phát ngay khi vượt 2 giây")
    func neverEndingStall() {
        var detector = StallDetector()
        var began: [StallEvent] = []
        var now = 100.0
        while now < 130 {
            began += detector.observe(busySince: 100, now: now)
            now += 0.05
        }
        #expect(began == [.began(kind: .stall, startedAt: 100)])
    }

    @Test("Không có mốc kết thúc thì lấy lúc lấy mẫu; lần bận mới liền sau thì tách đúng hai lần")
    func episodesWithoutEndMark() {
        var detector = StallDetector()
        #expect(detector.observe(busySince: 0, now: 0.05).isEmpty)
        let events = detector.observe(busySince: nil, now: 0.3)
        #expect(events == [.ended(kind: .hitch, startedAt: 0, duration: 0.3)])
        #expect(detector.observe(busySince: 1, now: 1.2).isEmpty)
        // Lần bận thứ hai bắt đầu ở 1,4: lần thứ nhất hết ở mốc kết thúc 1,25.
        let split = detector.observe(busySince: 1.4, lastBusyEnded: 1.25, now: 1.5)
        #expect(split.count == 1)
        if case .ended(let kind, let start, let duration) = split.first {
            #expect(kind == .hitch && start == 1)
            #expect(abs(duration - 0.25) < 1e-9)
        }
    }

    @Test("Mốc lạ (đồng hồ lùi, bận từ tương lai) không làm sập, không phát sự cố giả")
    func oddSamples() {
        var detector = StallDetector()
        #expect(detector.observe(busySince: 50, now: 10).isEmpty)
        #expect(detector.observe(busySince: nil, lastBusyEnded: -5, now: 10).isEmpty)
        #expect(detector.observe(busySince: .infinity, now: 10).isEmpty)
        #expect(detector.observe(busySince: .nan, now: 10).isEmpty)
    }

    @Test("Vòng dựng hình: không khung mới 500 ms khi đang cần vẽ thì began; khung tới thì ended; cảnh tĩnh không tính")
    func renderStall() {
        var detector = RenderStallDetector()
        #expect(detector.observe(lastFrameAt: 1, isExpectingFrames: true, now: 1.49).isEmpty)
        #expect(detector.observe(lastFrameAt: 1, isExpectingFrames: false, now: 5).isEmpty)
        let began = detector.observe(lastFrameAt: 1, isExpectingFrames: true, now: 1.5)
        #expect(began == [.began(kind: .renderStall, startedAt: 1)])
        #expect(detector.observe(lastFrameAt: 1, isExpectingFrames: true, now: 3).isEmpty)
        #expect(
            detector.observe(lastFrameAt: 3.2, isExpectingFrames: true, now: 3.25)
                == [.ended(kind: .renderStall, startedAt: 1, duration: 2.2)])
        #expect(detector.observe(lastFrameAt: 3.2, isExpectingFrames: true, now: 3.3).isEmpty)
    }

    // MARK: - Giới hạn tần suất

    private func hitch(at seconds: TimeInterval, _ activity: String? = "lưu bài hát", duration: Double = 0.2)
        -> IncidentRecord
    {
        IncidentRecord(
            kind: .hitch, startedAt: Date(timeIntervalSince1970: seconds), duration: duration, activity: activity)
    }

    @Test("hitch cùng nhãn trong 10 giây gộp một bản ghi: count cộng dồn, duration lớn nhất")
    func mergesHitches() {
        var throttle = IncidentThrottle()
        var written: [IncidentRecord] = []
        for (index, offset) in [0.0, 1, 2, 3, 9.9].enumerated() {
            let time = 1_000 + offset
            written += throttle.admit(
                hitch(at: time, duration: 0.1 + Double(index) / 10), now: Date(timeIntervalSince1970: time))
        }
        #expect(written.isEmpty)
        // Nhãn khác không gộp; stall ghi ngay.
        written += throttle.admit(hitch(at: 1_001, "mở thư viện"), now: Date(timeIntervalSince1970: 1_001))
        let stall = IncidentRecord(kind: .stall, startedAt: Date(timeIntervalSince1970: 1_002), duration: 3)
        written += throttle.admit(stall, now: Date(timeIntervalSince1970: 1_002))
        #expect(written.map(\.kind) == [.stall])
        written += throttle.due(now: Date(timeIntervalSince1970: 1_011.5))
        let merged = written.first { $0.activity == "lưu bài hát" }
        #expect(merged?.count == 5)
        #expect(merged?.duration == 0.5)
        #expect(written.contains { $0.activity == "mở thư viện" })
        // hitch thứ sáu ngoài cửa sổ mở một bản ghi mới.
        #expect(throttle.admit(hitch(at: 1_012), now: Date(timeIntervalSince1970: 1_012)).isEmpty)
        #expect(throttle.drain().count == 1)
    }

    @Test("Trần 200 bản ghi mỗi lần chạy: sau đó chỉ ghi stall trở lên")
    func capsRecords() {
        var throttle = IncidentThrottle()
        var written: [IncidentRecord] = []
        for index in 0..<250 {
            // Mỗi hitch cách nhau 11 giây nên không gộp.
            let time = Double(index) * 11
            written += throttle.admit(hitch(at: time), now: Date(timeIntervalSince1970: time))
        }
        written += throttle.drain()
        #expect(written.count == IncidentThrottle.maxRecordsPerRun)
        #expect(throttle.droppedCount == 50)
        let stall = IncidentRecord(kind: .stall, startedAt: Date(timeIntervalSince1970: 10_000), duration: 2.5)
        #expect(throttle.admit(stall, now: Date(timeIntervalSince1970: 10_000)) == [stall])
    }

    @Test("Quá trần 200 bản ghi: dòng có lại của thiết bị đã ghi rớt vẫn được ghi; rớt mới thì bỏ (R17)")
    func regainAfterCap() {
        var throttle = IncidentThrottle()
        let start = Date(timeIntervalSince1970: 1_000)
        let lost = IncidentRecord(kind: .deviceLost, startedAt: start, device: .audioOutput)
        #expect(throttle.admit(lost, now: start) == [lost])
        for index in 0..<IncidentThrottle.maxRecordsPerRun {
            let other = IncidentRecord(kind: .deviceLost, startedAt: start, device: .display)
            _ = throttle.admit(other, now: start.addingTimeInterval(Double(index) * 0.001))
        }
        var regained = lost
        regained.duration = 30
        #expect(throttle.admit(regained, now: start.addingTimeInterval(30)) == [regained])
        let late = IncidentRecord(kind: .deviceLost, startedAt: start.addingTimeInterval(31), device: .display)
        #expect(throttle.admit(late, now: start.addingTimeInterval(31)).isEmpty)
    }

    @Test("Tóm tắt: lần treo hẳn (không có thời lượng) nặng hơn lần đứng 3 giây đã hồi phục (R11)")
    func summaryOpenStallIsWorst() {
        let recovered = IncidentRecord(kind: .stall, startedAt: Date(timeIntervalSince1970: 5), duration: 3)
        let hung = IncidentRecord(kind: .stall, startedAt: Date(timeIntervalSince1970: 9))
        #expect(IncidentSummary(records: [hung, recovered]).worst == hung)
        #expect(IncidentSummary(records: [recovered, hung]).worst == hung)
        // Hitch không bao giờ thắng loại nghiêm trọng, dù dài.
        #expect(IncidentSummary(records: [hitch(at: 0, duration: 1.9), recovered]).worst == recovered)
    }

    @Test("Tóm tắt: đếm theo loại, sự cố nặng nhất ưu tiên loại nghiêm trọng, nhãn hay gặp nhất")
    func summary() {
        var big = hitch(at: 0, duration: 1.9)
        big.count = 4
        let stall = IncidentRecord(kind: .stall, startedAt: Date(timeIntervalSince1970: 5), duration: 2.1)
        let summary = IncidentSummary(records: [big, stall, hitch(at: 9, "mở thư viện")])
        #expect(summary.counts == [.hitch: 5, .stall: 1])
        #expect(summary.worst == stall)
        #expect(summary.commonActivity == "lưu bài hát")
        #expect(summary.hasSerious)
        #expect(!IncidentSummary(records: [big]).hasSerious)
        #expect(IncidentSummary(records: []).worst == nil)
    }

    @Test("Bản ghi thiếu trường vẫn đọc được với giá trị mặc định")
    func lenientDecoding() throws {
        let json = #"{"kind":"stall","startedAt":0}"#
        let record = try JSONDecoder().decode(IncidentRecord.self, from: Data(json.utf8))
        #expect(record.kind == .stall)
        #expect(record.count == 1)
        #expect(record.recentCommands.isEmpty)
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(IncidentRecord.self, from: Data(#"{"kind":"khac","startedAt":0}"#.utf8))
        }
    }

    // MARK: - Dấu việc và lệnh gần nhất

    @Test("Dấu việc: lồng nhau, đóng sai thứ tự, đóng hai lần đều không sập")
    func activityMarker() {
        let marker = ActivityMarker()
        #expect(marker.current == nil)
        let outer = marker.begin("mở thư viện")
        let inner = marker.begin("lập chỉ mục")
        #expect(marker.current == "lập chỉ mục")
        marker.end(outer)
        #expect(marker.current == "lập chỉ mục")
        marker.end(inner)
        marker.end(inner)
        #expect(marker.current == nil)
        #expect(marker.depth == 0)
        let value = marker.run("lưu bài hát") { marker.current }
        #expect(value == "lưu bài hát")
        #expect(marker.current == nil)
    }

    @Test("Dấu việc và bộ đệm lệnh: đọc ghi từ 8 luồng cùng lúc")
    func concurrentAccess() async {
        let marker = ActivityMarker()
        let crumbs = CommandBreadcrumbs()
        await withTaskGroup(of: Void.self) { group in
            for worker in 0..<8 {
                group.addTask {
                    for step in 0..<2_000 {
                        if worker.isMultiple(of: 2) {
                            let token = marker.begin("việc thử")
                            crumbs.record(step.isMultiple(of: 2) ? .next : .previous)
                            marker.end(token)
                        } else {
                            _ = marker.current
                            _ = crumbs.names()
                        }
                    }
                }
            }
        }
        #expect(marker.depth == 0)
        #expect(crumbs.names().count == CommandBreadcrumbs.capacity)
    }

    @Test("Bộ đệm lệnh: giữ 20 lệnh mới nhất, chỉ tên loại, không kèm tham số")
    func breadcrumbs() {
        let crumbs = CommandBreadcrumbs()
        #expect(crumbs.names().isEmpty)
        crumbs.record(.goLive(.presentation(id: fixedID(1), arrangementID: nil), slideIndex: 3))
        crumbs.record(.next)
        crumbs.record(.clearLayer(.slide, fade: 0.5))
        #expect(crumbs.names() == ["goLive", "next", "clearLayer"])
        for _ in 0..<25 {
            crumbs.record(.previous)
        }
        let names = crumbs.names()
        #expect(names.count == 20)
        #expect(names.allSatisfy { $0 == "previous" })
    }

    @Test("Dò lỗi B3: nhạc lặp sang vòng liên tục chỉ để lại một dấu advanceAudio, lệnh trước đó còn")
    func breadcrumbsCollapseAudioLoops() {
        let crumbs = CommandBreadcrumbs()
        crumbs.record(.next)
        for _ in 0..<50 {
            crumbs.record(.advanceAudio(playbackID: UUID()))
        }
        crumbs.record(.previous)
        crumbs.record(.advanceAudio(playbackID: UUID()))
        #expect(crumbs.names() == ["next", "advanceAudio", "previous", "advanceAudio"])
    }

    @Test("ShowController báo mọi lệnh cho bộ nhận trước khi xử lý, trừ chữ phụ đề")
    @MainActor func controllerReportsCommands() {
        let library = SampleLibrary()
        let crumbs = CommandBreadcrumbs()
        let controller = ShowController(
            provider: library.provider, sink: RecordingSink(), resolver: FakeResolver(), log: InMemoryServiceLog(),
            clock: FakeClock(), commandObserver: crumbs)
        controller.send(.goLive(library.planItem(202), slideIndex: 0))
        controller.send(.next)
        controller.send(.clearCaptions)
        // Lệnh bị bỏ qua vẫn được ghi: người trực đã bấm nó.
        controller.send(.setLocked(true))
        controller.send(.next)
        #expect(crumbs.names() == ["goLive", "next", "setLocked", "next"])
    }

    @Test("Lời báo khi một đầu ra hết đứng hình")
    func renderStallEndedNotice() {
        #expect(IncidentNotice.renderStallEnded(duration: 1.2) == "Một đầu ra vừa đứng hình 1,2 giây; nay đã chạy lại.")
        #expect(IncidentNotice.renderStallEnded(duration: 12.4) == "Một đầu ra vừa đứng hình 12 giây; nay đã chạy lại.")
    }
}
