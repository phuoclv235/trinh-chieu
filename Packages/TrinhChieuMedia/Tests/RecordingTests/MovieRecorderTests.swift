@preconcurrency import AVFoundation
import CoreMedia
import CoreModel
import CoreVideo
import Foundation
import Testing

@testable import Recording

/// Bộ ghi (TG.1 PR 2): ghi tệp thật ngắn bằng khung, tiếng tổng hợp, rồi đọc lại.
@Suite("Ghi hình: bộ ghi tệp .mov")
struct MovieRecorderTests {
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("rec-\(UUID().uuidString).mov")
    }

    private func frame(_ size: PixelSize) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let attributes: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]]
        CVPixelBufferCreate(
            kCFAllocatorDefault, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA,
            attributes as CFDictionary, &buffer
        )
        return try #require(buffer)
    }

    @Test("Hai giây hình 30 khung kèm tiếng có một lỗ 0,6 giây: tệp mở được, đủ hai rãnh, dài khoảng 2 giây")
    func writesPlayableFile() async throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let size = PixelSize(width: 640, height: 360)
        let recorder = try MovieRecorder(
            config: .init(
                url: url, pixelSize: size, frameRate: 30, codec: .h264, videoBitsPerSecond: 2_000_000, audio: true,
                audioOffset: 0))
        try await recorder.start()
        let buffer = try frame(size)
        let base = 1_000.0
        let tone = (0..<960).flatMap { index -> [Float] in
            let value = Float(sin(Double(index) * 2 * .pi * 440 / 48_000)) * 0.2
            return [value, value]
        }
        for index in 0..<60 {
            let time = base + Double(index) / 30
            recorder.appendVideo(buffer, time: CMTime(seconds: time, preferredTimescale: 600))
            // Tiếng 20 ms mỗi gói, bỏ trống từ giây 0,6 tới 1,2 (như rút thiết bị).
            if !(18..<36).contains(index) {
                recorder.appendAudio(tone, frames: 960, hostTime: time)
                recorder.appendAudio(tone, frames: 960, hostTime: time + 0.02)
            }
            // Đưa khung đúng nhịp thật 30 k/g như vòng vẽ (CI-31): nhồi nhanh hơn thì bộ mã hoá thời gian thực
            // trên máy CI dùng chung chưa sẵn sàng và bộ ghi bỏ khung đúng thiết kế.
            try await Task.sleep(for: .milliseconds(33))
        }
        #expect(await recorder.finish())
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        #expect(duration > 1.8 && duration < 2.3)
        #expect(try await asset.loadTracks(withMediaType: .video).count == 1)
        #expect(try await asset.loadTracks(withMediaType: .audio).count == 1)
        // Mọi khung được đếm: ghi hoặc bỏ, không mất lặng lẽ; ở nhịp thật phần lớn được ghi.
        #expect(recorder.stats.framesWritten + recorder.stats.framesDropped == 60)
        #expect(recorder.stats.framesWritten >= 45)
    }

    @Test("Thư mục không ghi được: đóng tệp trả false, không treo, không sập")
    func unwritableFolder() async throws {
        let url = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)/a.mov")
        let recorder = try? MovieRecorder(
            config: .init(
                url: url, pixelSize: PixelSize(width: 320, height: 180), frameRate: 30, codec: .h264,
                videoBitsPerSecond: 1_000_000, audio: false, audioOffset: 0))
        guard let recorder else { return }
        do {
            try await recorder.start()
            recorder.appendVideo(try frame(PixelSize(width: 320, height: 180)), time: CMTime(value: 1, timescale: 1))
            #expect(await recorder.finish(timeout: 3) == false)
        } catch {
            // Mở không được cũng là kết quả đúng.
        }
    }

    @Test("Không bắt đầu thì không nhận khung, đóng trả false")
    func notStarted() async throws {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let recorder = try MovieRecorder(
            config: .init(
                url: url, pixelSize: PixelSize(width: 320, height: 180), frameRate: 25, codec: .hevc,
                videoBitsPerSecond: 1_000_000, audio: true, audioOffset: 0.1))
        recorder.appendVideo(try frame(PixelSize(width: 320, height: 180)), time: CMTime(value: 1, timescale: 1))
        #expect(recorder.stats.framesWritten == 0)
        #expect(await recorder.finish(timeout: 2) == false)
    }
}
