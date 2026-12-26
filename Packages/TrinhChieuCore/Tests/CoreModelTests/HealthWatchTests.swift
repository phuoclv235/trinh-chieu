import Foundation
import Testing

@testable import CoreModel

/// TR.9 PR 3: luật của bộ đo sức khoẻ và bản tóm tắt của gói chẩn đoán.
@Suite("Chẩn đoán: bộ đo sức khoẻ và tóm tắt gói (TR.9)")
struct HealthWatchTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let utc = TimeZone(identifier: "UTC") ?? .current

    private func sample(_ offset: TimeInterval, mb: Double = 500, disk: Double? = nil, thermal: ThermalLevel? = nil)
        -> HealthSample
    {
        HealthSample(at: Self.start.addingTimeInterval(offset), footprintMB: mb, thermal: thermal, diskFreeGB: disk)
    }

    @Test("Ổ gần đầy báo một lần mỗi đợt; nhiệt từ serious báo một lần, critical là lỗi")
    func diskAndThermal() {
        var watch = HealthWatch(physicalMemory: 16 << 30)
        #expect(watch.observe(sample(0, disk: 30, thermal: .nominal)).isEmpty)
        #expect(watch.observe(sample(10, disk: 4.04)).map(\.code) == [.diagDiskLow])
        #expect(watch.observe(sample(20, disk: 3)).isEmpty)
        #expect(watch.observe(sample(30, disk: 6)).isEmpty)  // chưa quá ngưỡng trống lại
        #expect(watch.observe(sample(40, disk: 4)).isEmpty)
        #expect(watch.observe(sample(50, disk: 9)).isEmpty)
        let again = watch.observe(sample(60, disk: 2))
        #expect(again.map(\.code) == [.diagDiskLow])
        #expect(again.first?.value == 2)

        let hot = watch.observe(sample(70, thermal: .serious))
        #expect(hot.map(\.code) == [.diagThermal])
        #expect(hot.first?.severity == .warning)
        #expect(watch.observe(sample(80, thermal: .critical)).isEmpty)
        #expect(watch.observe(sample(90, thermal: .fair)).isEmpty)
        #expect(watch.observe(sample(100, thermal: .critical)).first?.severity == .error)
    }

    @Test("Bộ nhớ tăng đều qua HealthWatch: báo diag-020 sau 20 phút tăng 5,3 MB mỗi phút")
    func memoryGrowth() {
        var watch = HealthWatch(physicalMemory: 16 << 30)
        var codes: [EventCode] = []
        for step in 0...130 {
            let offset = Double(step) * 10
            codes += watch.observe(sample(offset, mb: 600 + 5.3 * offset / 60)).map(\.code)
        }
        #expect(codes == [.diagMemoryGrowth])
    }

    @Test("Mẫu hỏng (NaN, âm) bị kẹp khi tạo và khi đọc; JSON thiếu bộ nhớ thì bỏ dòng")
    func sampleSanitizes() {
        let odd = HealthSample(
            at: Self.start, footprintMB: .nan, cpuPercent: -.infinity, diskFreeGB: -3, droppedFrames: [:])
        #expect(odd.footprintMB == 0)
        #expect(odd.cpuPercent == nil)
        #expect(odd.diskFreeGB == 0)
        #expect(odd.droppedFrames == nil)
        var data = HealthSampleCodec.line(sample(0, mb: 512.345)) ?? Data()
        data.append(Data(#"{"at":"2027-01-15T08:00:10Z"}"#.utf8))
        data.append(0x0A)
        data.append(Data(#"{"at":"2027-01-15T08:00:20Z","mem":700,"thermal":"la","cpu":"x"}"#.utf8))
        let decoded = HealthSampleCodec.decode(data)
        #expect(decoded.skipped == 1)
        #expect(decoded.samples.map(\.footprintMB) == [512.3, 700])
        #expect(decoded.samples.last?.thermal == nil)
    }

    @Test("Khoảng của gói: Buổi này từ lúc mở app, 24 giờ, 7 ngày")
    func ranges() {
        let now = Self.start.addingTimeInterval(3_600)
        #expect(DiagnosticBundleRange.session.start(now: now, launchedAt: Self.start) == Self.start)
        #expect(DiagnosticBundleRange.day.start(now: now, launchedAt: Self.start) == now.addingTimeInterval(-86_400))
        #expect(DiagnosticBundleRange.week.start(now: now, launchedAt: Self.start) == now.addingTimeInterval(-604_800))
    }

    @Test("Tóm tắt: mã nhiều nhất, thiết bị rớt, bộ nhớ, che dữ liệu; không lộ chữ tự do ngoài bảng mã")
    func summary() {
        let events = [
            DiagnosticEvent(at: Self.start, code: .audioOutputLost, role: .audioOutput, count: 3),
            DiagnosticEvent(at: Self.start, code: .outputDisplayLost, role: .display),
            DiagnosticEvent(at: Self.start, code: .diagHitch, count: 9),
            DiagnosticEvent(at: Self.start, code: .diagMemoryGrowth, value: 5.3),
        ]
        let samples = [sample(0, mb: 600), sample(600, mb: 653), sample(1_200, mb: 706)]
        let incidents = [
            IncidentRecord(
                kind: .stall, startedAt: Self.start, duration: 3.25, activity: "mở | thư viện", recentCommands: [],
                isShowing: true, appVersion: "1", osVersion: "15"),
            IncidentRecord(
                kind: .deviceLost, startedAt: Self.start, recentCommands: [], isShowing: true, appVersion: "1",
                osVersion: "15", device: .display),
        ]
        let summary = DiagnosticSummary(
            machine: .init(appVersion: "1.0 (1)", osVersion: "15.2"), range: .session, start: Self.start,
            end: Self.start.addingTimeInterval(1_200), incidents: incidents, events: events, samples: samples,
            redactions: [.apiKey: 2, .homePath: 14], skippedLines: 2)
        #expect(summary.topCodes.map(\.code) == [.diagHitch, .audioOutputLost, .diagMemoryGrowth, .outputDisplayLost])
        #expect(summary.drops.map(\.role) == [.audioOutput, .display])
        #expect(summary.drops.map(\.count) == [3, 1])
        let text = summary.markdown(timeZone: Self.utc)
        #expect(text.hasPrefix("# Tóm tắt chẩn đoán TrinhChieu"))
        #expect(text.contains("| 2027-01-15 08:00:00 | stall | 3,3 giây | mở / thư viện |"))
        #expect(text.contains("trung bình +5,3 MB mỗi phút"))
        #expect(text.contains("`diag-020`"))
        #expect(text.contains("Đã che 16 chỗ"))
        #expect(text.contains("Đã bỏ 2 dòng hỏng"))
    }
}
