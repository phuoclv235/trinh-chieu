import Foundation
import RenderEngine
import Testing

@testable import TrinhChieu

/// T1.16 (CPU lúc đứng yên) và TR.7 (đo dưới tải họp): lịch đồng hồ khớp mốc, tệp số đo khung hình.
@Suite("CPU lúc đứng yên")
struct IdleCPUTests {
    @Test("Lịch đồng hồ khớp mốc chung: hai đồng hồ bắt đầu lệch nhau vẫn đổi cùng lúc")
    func alignedScheduleSharesTicks() {
        let schedule = AlignedSchedule(interval: 1)
        let first = Array(
            schedule.entries(from: Date(timeIntervalSinceReferenceDate: 1_000.27), mode: .normal).prefix(3))
        let second = Array(
            schedule.entries(from: Date(timeIntervalSinceReferenceDate: 1_000.81), mode: .normal).prefix(3))
        #expect(first == second)
        #expect(first.map(\.timeIntervalSinceReferenceDate) == [1_000, 1_001, 1_002])
    }

    @Test("Lịch khớp mốc: mốc đầu không sau lúc bắt đầu; nhịp lẻ và nhịp hỏng")
    func alignedScheduleEdges() {
        let quarter = AlignedSchedule(interval: 0.25)
        let start = Date(timeIntervalSinceReferenceDate: 10.6)
        let entries = Array(quarter.entries(from: start, mode: .lowFrequency).prefix(2))
        #expect(entries[0] <= start)
        #expect(entries.map(\.timeIntervalSinceReferenceDate) == [10.5, 10.75])
        #expect(AlignedSchedule(interval: 0).interval == 1)
        #expect(AlignedSchedule(interval: -.infinity).interval == 1)
    }

    @Test("Số đo khung hình ra CSV: đủ cột, mili giây, mã đầu ra có dấu phẩy không vỡ cột")
    func frameCSVLines() {
        let statistics = RenderStatistics(
            outputs: [
                OutputStatistics(
                    id: OutputID("display,LED"), role: .program, refreshRate: 60, framesPresented: 15,
                    droppedFrames: 3, gpuTimeP95: 0.0021, pipelineLatencyP99: 0.04, sceneLatencyMax: nil,
                    notPresentedFrames: 1, lateFrames: 2, callbackP50: 0.0005, callbackP95: 0.0012)
            ],
            warnings: [])
        let lines = FrameStatsCSV.lines(statistics, time: Date(timeIntervalSince1970: 100))
        #expect(lines == ["100.000,display_LED,program,60,15,3,1,2,2.100,0.500,1.200,40.000,"])
        let columns = FrameStatsCSV.header.split(separator: ",").count
        #expect(lines[0].split(separator: ",", omittingEmptySubsequences: false).count == columns)
    }

    @Test("CSV chỉ bật khi có biến môi trường; tệp mở được thì có dòng đầu")
    func frameCSVFromEnvironment() throws {
        #expect(FrameStatsCSV.fromEnvironment([:]) == nil)
        #expect(FrameStatsCSV.fromEnvironment(["TC_DIAG_FRAME_CSV": ""]) == nil)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("khung-\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(FrameStatsCSV.fromEnvironment(["TC_DIAG_FRAME_CSV": url.path]) != nil)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text == FrameStatsCSV.header + "\n")
        let missing = URL(fileURLWithPath: "/khong-co-thu-muc-nay/\(UUID().uuidString)/a.csv")
        #expect(FrameStatsCSV(url: missing) == nil)
    }
}
