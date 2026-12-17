import Testing

@testable import CoreModel

@Suite("Ghi hình (TG.1 PR 2): dòng thời gian tiếng")
struct RecordingAudioTimelineTests {
    private let rate = Double(RecordingAudioTimeline.sampleRate)

    @Test("Chưa bắt đầu: bỏ gói; gói đều nối tiếp, rung nhỏ không chèn không bỏ")
    func contiguous() {
        var line = RecordingAudioTimeline()
        #expect(line.audio(at: 10, frames: 480).isEmpty)
        line.begin(at: 10)
        #expect(line.audio(at: 10, frames: 480) == [.samples(skip: 0, count: 480)])
        // Tới muộn 5 ms, rồi sớm 5 ms: vẫn nối tiếp.
        #expect(line.audio(at: 10 + 0.015, frames: 480) == [.samples(skip: 0, count: 480)])
        #expect(line.audio(at: 10 + 0.015, frames: 480) == [.samples(skip: 0, count: 480)])
        #expect(line.written == 1_440 && line.insertedSilence == 0)
    }

    @Test("Gói tới muộn 100 ms: chèn tiếng im đúng độ dài; gói chồng 100 ms: bỏ phần chồng")
    func gapAndOverlap() {
        var line = RecordingAudioTimeline()
        line.begin(at: 0)
        _ = line.audio(at: 0, frames: 4_800)
        #expect(line.audio(at: 0.2, frames: 480) == [.silence(4_800), .samples(skip: 0, count: 480)])
        let before = line.written
        #expect(line.audio(at: Double(before) / rate - 0.1, frames: 9_600) == [.samples(skip: 4_800, count: 4_800)])
        #expect(line.audio(at: 0, frames: 100).isEmpty)
    }

    @Test("Mất thiết bị: khung hình tự chèn tiếng im, cắm lại thì nối đúng chỗ, tổng độ dài khớp đồng hồ")
    func deviceLost() {
        var line = RecordingAudioTimeline()
        line.begin(at: 100)
        _ = line.audio(at: 100, frames: 48_000)
        #expect(line.video(at: 101.2) == 0)
        let filled = line.video(at: 102)
        #expect(filled == 96_000 - RecordingAudioTimeline.lagFrames - 48_000)
        #expect(line.video(at: 102.01) == 0)
        #expect(line.audio(at: 103, frames: 480) == [.silence(60_000), .samples(skip: 0, count: 480)])
        #expect(line.written == 144_480)
    }

    @Test("Gói trước mốc đầu: chỉ ghi phần sau mốc")
    func beforeOrigin() {
        var line = RecordingAudioTimeline()
        line.begin(at: 1)
        #expect(line.audio(at: 0.99, frames: 960) == [.samples(skip: 480, count: 480)])
    }
}
