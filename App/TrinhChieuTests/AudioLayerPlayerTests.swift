import AVFoundation
import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Bộ phát lớp Âm thanh (T1.18)")
@MainActor struct AudioLayerPlayerTests {
    @Test("Tệp thiếu, tệp hỏng: báo hết bản để lớp sang bản kế, không treo")
    func brokenFiles() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let broken = folder.appendingPathComponent("hong.mp3")
        try Data("không phải nhạc".utf8).write(to: broken)

        for url in [nil, broken] as [URL?] {
            let player = AudioLayerPlayer()
            player.setMuted(true)
            player.url = { _ in url }
            var ended: [UUID] = []
            player.onEnded = { ended.append($0) }
            let audio = AudioLayerState(mediaID: MediaID("aaaaaaaaaaaa"), startedAt: Date())
            player.audioDidChange(audio, crossfade: 0)
            for _ in 0..<100 where ended.isEmpty {
                try await Task.sleep(for: .milliseconds(100))
            }
            #expect(ended == [audio.playbackID])
            player.audioDidChange(nil, crossfade: 0)
        }
    }

    @Test("Tệp tốt: phát, tạm dừng, dừng hẳn")
    func playPause() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("tone.caf")
        try Self.writeTone(to: file)

        let player = AudioLayerPlayer()
        player.setMuted(true)
        player.url = { _ in file }
        var ended: [UUID] = []
        player.onEnded = { ended.append($0) }
        var audio = AudioLayerState(mediaID: MediaID("bbbbbbbbbbbb"), startedAt: Date())
        player.audioDidChange(audio, crossfade: 0)
        #expect(player.isPlaying)
        audio.isPaused = true
        player.audioDidChange(audio, crossfade: 0)
        #expect(!player.isPlaying)
        player.audioDidChange(nil, crossfade: 0)
        #expect(!player.isPlaying)
        #expect(ended.isEmpty)
    }

    private static func writeTone(to url: URL) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100)!
        buffer.frameLength = 44_100
        for i in 0..<44_100 {
            buffer.floatChannelData![0][i] = 0.2 * sin(Float(i) * 2 * .pi * 440 / 44_100)
        }
        try file.write(from: buffer)
    }
}
