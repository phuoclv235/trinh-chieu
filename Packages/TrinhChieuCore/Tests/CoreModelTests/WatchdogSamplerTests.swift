import Foundation
import Testing

@testable import CoreModel

/// TR.4 PR 2: phần thuần của bộ canh luồng chính và lời báo ở màn điều khiển.
@Suite("Chẩn đoán: bộ canh luồng chính và lời báo (TR.4)")
struct WatchdogSamplerTests {
    /// Lấy mẫu mỗi 50 ms từ `from` tới `to` (gồm cả hai đầu), luồng chính bận từ `busySince`.
    private func run(
        _ sampler: inout WatchdogSampler, busySince: TimeInterval?, from: TimeInterval, to: TimeInterval,
        sleptBy: TimeInterval = 0
    ) -> [WatchdogFinding] {
        var findings: [WatchdogFinding] = []
        var step = 0
        while from + Double(step) * 0.05 <= to + 1e-9 {
            let now = from + Double(step) * 0.05
            findings += sampler.sample(
                busySince: busySince, lastBusyEnded: nil, uptime: now, continuous: now + sleptBy)
            step += 1
        }
        return findings
    }

    @Test("Nghẽn 3 giây: một dòng lúc vượt 2 giây, một dòng lúc hết, cùng mã")
    func stallBeganAndEnded() throws {
        var sampler = WatchdogSampler()
        var findings = run(&sampler, busySince: 10, from: 10, to: 13)
        findings += sampler.sample(busySince: nil, lastBusyEnded: 13, uptime: 13.05, continuous: 13.05)
        #expect(findings.count == 2)
        let began = try #require(findings.first)
        let ended = try #require(findings.last)
        #expect(began.kind == .stall && began.duration == nil && began.startedAt == 10)
        #expect(ended.kind == .stall && ended.id == began.id)
        #expect(abs((ended.duration ?? 0) - 3) < 1e-9)
    }

    @Test("Đã ghi bắt đầu nghẽn rồi máy ngủ: dòng kết thúc vẫn có, cùng mã, thời lượng tới mẫu hợp lệ cuối (R10)")
    func announcedStallClosedOnGap() throws {
        var sampler = WatchdogSampler()
        var findings = run(&sampler, busySince: 10, from: 10, to: 12.5)
        // Máy ngủ 60 giây giữa lúc luồng chính còn nghẽn.
        findings += sampler.sample(busySince: 10, lastBusyEnded: nil, uptime: 12.55, continuous: 72.55)
        #expect(findings.count == 2)
        let began = try #require(findings.first)
        let ended = try #require(findings.last)
        #expect(began.duration == nil && ended.id == began.id && ended.kind == began.kind)
        #expect(abs((ended.duration ?? 0) - 2.5) < 1e-9)
    }

    @Test("Khựng 300 ms: một hitch khi hết, mỗi lần một mã riêng")
    func hitch() {
        var sampler = WatchdogSampler()
        var findings: [WatchdogFinding] = []
        for index in 0..<2 {
            let start = 10 + Double(index)
            findings += run(&sampler, busySince: start, from: start, to: start + 0.3)
            findings += sampler.sample(
                busySince: nil, lastBusyEnded: start + 0.3, uptime: start + 0.35, continuous: start + 0.35)
        }
        #expect(findings.map(\.kind) == [.hitch, .hitch])
        #expect(Set(findings.map(\.id)).count == 2)
        #expect(findings.allSatisfy { abs(($0.duration ?? 0) - 0.3) < 1e-9 })
    }

    @Test("Bận ngắn hơn 100 ms và nghỉ: không ghi gì")
    func quiet() {
        var sampler = WatchdogSampler()
        var findings = run(&sampler, busySince: nil, from: 0, to: 5)
        findings += run(&sampler, busySince: 5, from: 5, to: 5.05)
        findings += sampler.sample(busySince: nil, lastBusyEnded: 5.08, uptime: 5.1, continuous: 5.1)
        #expect(findings.isEmpty)
    }

    @Test("Máy ngủ giữa hai mẫu (đồng hồ liên tục chạy, đồng hồ thức không): không có nghẽn giả")
    func sleepIsNotAStall() {
        var sampler = WatchdogSampler()
        var findings = run(&sampler, busySince: nil, from: 0, to: 1)
        // Luồng chính vừa nhận việc lúc 1,0 thì máy ngủ 60 giây; thức dậy, việc đó chạy tiếp 3 giây theo đồng hồ thức.
        findings += sampler.sample(busySince: 1, lastBusyEnded: nil, uptime: 1.05, continuous: 61.05)
        findings += run(&sampler, busySince: 1, from: 1.1, to: 4, sleptBy: 60)
        findings += sampler.sample(busySince: nil, lastBusyEnded: 4, uptime: 4.05, continuous: 64.05)
        #expect(findings.isEmpty)
        #expect(sampler.discardedSamples == 1)
    }

    @Test("Luồng canh bị dừng quá 1 giây (trình gỡ lỗi): bỏ lần bận đó; lần bận sau vẫn đo bình thường")
    func debuggerPause() {
        var sampler = WatchdogSampler()
        var findings = run(&sampler, busySince: 1, from: 1, to: 1.2)
        // Trình gỡ lỗi dừng mọi luồng 30 giây.
        findings += sampler.sample(busySince: 1, lastBusyEnded: nil, uptime: 31.2, continuous: 31.2)
        findings += run(&sampler, busySince: 1, from: 31.25, to: 32)
        findings += sampler.sample(busySince: nil, lastBusyEnded: 32, uptime: 32.05, continuous: 32.05)
        #expect(findings.isEmpty)
        findings += run(&sampler, busySince: nil, from: 32.1, to: 39.95)
        findings += run(&sampler, busySince: 40, from: 40, to: 40.5)
        findings += sampler.sample(busySince: nil, lastBusyEnded: 40.5, uptime: 40.55, continuous: 40.55)
        #expect(findings.map(\.kind) == [.hitch])
    }

    @Test("Treo không bao giờ hết: vẫn có dòng ghi ngay lúc vượt 2 giây")
    func neverEnds() {
        var sampler = WatchdogSampler()
        let findings = run(&sampler, busySince: 0, from: 0, to: 30)
        #expect(findings.count == 1)
        #expect(findings.first?.kind == .stall)
        #expect(findings.first?.hasEnded == false)
    }

    // MARK: - Lời báo

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .current
        return calendar
    }()

    /// 10:42 ngày 01/12/2026 giờ Việt Nam.
    private static let morning = Date(timeIntervalSince1970: 1_796_096_520)

    private func record(_ kind: IncidentKind, duration: Double? = nil, activity: String? = nil, count: Int = 1)
        -> IncidentRecord
    {
        IncidentRecord(kind: kind, startedAt: Self.morning, duration: duration, activity: activity, count: count)
    }

    @Test("Lời báo lúc mở: lần đứng nặng nhất, giờ, nhãn việc")
    func previousRunStall() {
        let text = IncidentNotice.previousRun(
            [record(.hitch, duration: 0.4, count: 5), record(.stall, duration: 3.04, activity: "lưu bài hát")],
            recoveryShown: false, now: Self.morning.addingTimeInterval(3_600), calendar: Self.calendar)
        #expect(text == "Lần chạy trước Hệ thống bị đứng 3 giây lúc 10:42 khi đang lưu bài hát.")
    }

    @Test("Chỉ có hitch: không báo gì")
    func onlyHitches() {
        let text = IncidentNotice.previousRun(
            [record(.hitch, duration: 0.4, count: 9)], recoveryShown: false, now: Self.morning,
            calendar: Self.calendar)
        #expect(text == nil)
    }

    @Test("Thoát không sạch: dải khôi phục đã báo thì không báo lại; chưa báo thì báo, kèm số sự cố khác")
    func uncleanExit() {
        let records = [record(.uncleanExit)]
        #expect(
            IncidentNotice.previousRun(records, recoveryShown: true, now: Self.morning, calendar: Self.calendar)
                == nil)
        let text = IncidentNotice.previousRun(
            records + [record(.crashReport)], recoveryShown: false,
            now: Self.morning.addingTimeInterval(86_400), calendar: Self.calendar)
        #expect(text?.hasPrefix("Lần chạy trước Hệ thống") == true)
        #expect(text?.contains("10:42 ngày 01/12") == true)
        #expect(text?.hasSuffix(", cùng 1 sự cố khác.") == true)
    }

    @Test("Treo chưa hết thì không có thời lượng; báo ngay sau khi hết có thời lượng lẻ")
    func wording() {
        let hung = IncidentNotice.previousRun(
            [record(.stall)], recoveryShown: false, now: Self.morning, calendar: Self.calendar)
        #expect(hung == "Lần chạy trước Hệ thống bị đứng lúc 10:42 và không chạy lại được.")
        #expect(
            IncidentNotice.stallEnded(duration: 2.5, activity: "mở thư viện")
                == "Hệ thống vừa bị đứng 2,5 giây khi đang mở thư viện; nay đã chạy lại.")
        #expect(
            IncidentNotice.stallEnded(duration: 12.4, activity: nil)
                == "Hệ thống vừa bị đứng 12 giây; nay đã chạy lại.")
    }
}
