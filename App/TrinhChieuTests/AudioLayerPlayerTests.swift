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

    @Test("G10: tệp thiếu lặp một bản: lần hỏng thứ hai liền thì dừng lớp, không mở lại mãi; lần nào cũng báo")
    func repeatedFailureGivesUp() async throws {
        let player = AudioLayerPlayer()
        player.setMuted(true)
        player.url = { _ in nil }
        var ended: [UUID] = []
        var gaveUp: [UUID] = []
        var failed: [MediaID] = []
        player.onEnded = { ended.append($0) }
        player.onGiveUp = { gaveUp.append($0) }
        player.onFailed = { failed.append($0) }
        let media = MediaID("cccccccccccc")
        let first = AudioLayerState(mediaID: media, startedAt: Date(), loop: true)
        player.audioDidChange(first, crossfade: 0)
        for _ in 0..<50 where ended.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        // Bộ điều khiển lặp lại chính bản đó (lần phát mới).
        let second = AudioLayerState(mediaID: media, startedAt: Date(), loop: true)
        player.audioDidChange(second, crossfade: 0)
        for _ in 0..<50 where gaveUp.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(ended == [first.playbackID])
        #expect(gaveUp == [second.playbackID])
        #expect(failed == [media, media])
        player.audioDidChange(nil, crossfade: 0)
    }

    @Test("Rút loa: bộ phát hỏng trước, báo vắng sau 0,3 giây; không tính là tệp hỏng, cắm lại thì phát tiếp")
    func deviceLossBeforeSilence() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("tone.caf")
        try Self.writeTone(to: file)

        // Hai cách lõi đi sau khi mất loa: gửi lại trạng thái tạm dừng (AppEnvironment), hay không gửi gì.
        for resendsPaused in [true, false] {
            let player = AudioLayerPlayer()
            player.setMuted(true)
            player.url = { _ in file }
            var ended: [UUID] = []
            var gaveUp: [UUID] = []
            var failed: [MediaID] = []
            player.onEnded = { ended.append($0) }
            player.onGiveUp = { gaveUp.append($0) }
            player.onFailed = { failed.append($0) }
            var audio = AudioLayerState(mediaID: MediaID("dddddddddddd"), startedAt: Date(), loop: true)
            player.audioDidChange(audio, crossfade: 0)
            #expect(player.isPlaying)

            player.failed(audio.playbackID)  // AVPlayer hỏng vì mất thiết bị
            try await Task.sleep(for: .milliseconds(300))
            player.setSilenced(true)  // DeviceWatcher báo vắng
            if resendsPaused {
                audio.isPaused = true
                player.audioDidChange(audio, crossfade: 0)
            }
            try await Task.sleep(for: .seconds(2))
            #expect(ended.isEmpty)
            #expect(gaveUp.isEmpty)
            #expect(failed.isEmpty)

            player.setSilenced(false)  // cắm lại
            if resendsPaused {
                audio.isPaused = false
                player.audioDidChange(audio, crossfade: 0)
            }
            #expect(player.isPlaying)
            player.audioDidChange(nil, crossfade: 0)
        }
    }

    @Test("Tệp hỏng giữa chừng khi loa vẫn có mặt: sau thời gian chờ mới báo hết bản như cũ")
    func midwayFailureWithoutDeviceLoss() async throws {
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
        let audio = AudioLayerState(mediaID: MediaID("eeeeeeeeeeee"), startedAt: Date())
        player.audioDidChange(audio, crossfade: 0)
        player.failed(audio.playbackID)
        try await Task.sleep(for: .milliseconds(500))
        #expect(ended.isEmpty)
        for _ in 0..<40 where ended.isEmpty {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(ended == [audio.playbackID])
        player.audioDidChange(nil, crossfade: 0)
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
