import CoreModel
import Foundation
import NodeSync
import Testing
import os

@testable import TrinhChieu

/// TM.15 PR 2: bộ nén và giải mã thật của hệ thống, bộ gửi chỉ hỏi thiết bị khi có máy con nhận. Không mở thiết bị tiếng.
@Suite("TM.15: tiếng chương trình trên Mac")
struct NodeProgramAudioTests {
    /// Mẫu `index` của tín hiệu thử: hai tần số khác nhau ở hai kênh, để biết có lẫn kênh không.
    private static func value(_ index: Int, rate: Double, frequency: Double) -> Float {
        Float(0.5 * sin(2 * .pi * frequency * Double(index) / rate))
    }

    /// Nén `seconds` giây rồi giải mã; trả hai kênh theo vị trí mẫu của luồng, và cấu hình.
    private static func roundTrip(rate: Double, seconds: Double) throws -> (
        left: [Float], right: [Float], config: NodeProgramAudioConfig
    ) {
        let encoder = try #require(NodeProgramAudioEncoder(sourceRate: rate))
        let decoder = try #require(NodeProgramAudioDecoder(config: encoder.config))
        let total = Int(rate * seconds)
        var left: [Float] = []
        var right: [Float] = []
        var index: Int64 = 0
        var start = 0
        while start < total {
            let range = start..<min(start + 480, total)
            let packets = try #require(
                encoder.encode(
                    left: range.map { value($0, rate: rate, frequency: 440) },
                    right: range.map { value($0, rate: rate, frequency: 1000) }))
            for packet in packets {
                let frame = NodeProgramAudioFrame(sampleIndex: index, pts: 0, packet: packet)
                let decoded = decoder.decode(frame) { a, b, frames, sampleIndex in
                    #expect(Int(sampleIndex) == left.count)
                    left += Array(UnsafeBufferPointer(start: a, count: frames))
                    right += Array(UnsafeBufferPointer(start: b, count: frames))
                }
                #expect(decoded)
                index += 1024
            }
            start += 480
        }
        return (left, right, encoder.config)
    }

    /// Sai số lớn nhất giữa mẫu giải mã `i` và mẫu gốc `i − delay` (tính theo 48 kHz).
    private static func worst(_ samples: [Float], frequency: Double, delay: Int) -> Float {
        var result: Float = 0
        for index in 12_000..<36_000 {
            let expected = value(index - delay, rate: 48_000, frequency: frequency)
            result = max(result, abs(samples[index] - expected))
        }
        return result
    }

    @Test("Nén rồi giải mã: đủ mẫu, đúng kênh, lệch đúng codecDelaySamples")
    func codec() throws {
        let result = try Self.roundTrip(rate: 48_000, seconds: 1)
        #expect(result.config.sampleRate == 48_000)
        #expect((1...8192).contains(result.config.codecDelaySamples))
        try #require(result.left.count >= 40_000)
        #expect(result.left.count <= 48_000 + 4096)
        let delay = result.config.codecDelaySamples
        #expect(Self.worst(result.left, frequency: 440, delay: delay) < 0.05)
        #expect(Self.worst(result.right, frequency: 1000, delay: delay) < 0.05)
    }

    @Test("Thiết bị 44,1 kHz: đổi về 48 kHz, không mất mẫu")
    func resampled() throws {
        let result = try Self.roundTrip(rate: 44_100, seconds: 1)
        #expect((40_000...52_096).contains(result.left.count))
        let peak = result.left[12_000..<36_000].map { abs($0) }.max() ?? 0
        #expect((0.45...0.55).contains(peak))
    }

    @Test("Gói hỏng, gói rỗng: bỏ gói, không sập; gói sau vẫn giải mã được")
    func brokenPackets() throws {
        let encoder = try #require(NodeProgramAudioEncoder(sourceRate: 48_000))
        let silence = [Float](repeating: 0, count: 9600)
        let packets = try #require(encoder.encode(left: silence, right: silence))
        try #require(packets.count >= 3)
        let decoder = try #require(NodeProgramAudioDecoder(config: encoder.config))
        let garbage = Data((0..<200).map { UInt8(truncatingIfNeeded: $0 * 37 + 11) })
        for (index, packet) in [Data(), garbage, packets[0].prefix(3)].enumerated() {
            _ = decoder.decode(
                NodeProgramAudioFrame(sampleIndex: Int64(index) * 1024, pts: 0, packet: Data(packet))
            ) { _, _, _, _ in }
        }
        let good = decoder.decode(NodeProgramAudioFrame(sampleIndex: 90_000, pts: 0, packet: packets[2])) {
            _, _, _, _ in
        }
        #expect(good)
        #expect(NodeProgramAudioDecoder(config: NodeProgramAudioConfig(sampleRate: 44_100)) == nil)
        #expect(NodeProgramAudioEncoder(sourceRate: 0) == nil)
    }

    @Test("Bộ gửi: bật mà chưa có máy con thì không đụng thiết bị; có máy con mới hỏi; máy con đi thì thôi hỏi")
    func demand() async throws {
        let asked = OSAllocatedUnfairLock(initialState: 0)
        let sender = NodeProgramAudioSender(
            access: { true },
            open: { _, _ in
                asked.withLock { $0 += 1 }
                return .missing
            })
        var settings = NodeHostSettings()
        settings.programAudioDeviceUID = "khong-co"
        sender.setRoute(NodeProgramAudioSender.Route(settings: settings, zoom: (deviceUID: nil, firstChannel: 0)))
        let node = NodeID(UUID())
        guard case .notRunning = await sender.open(for: node) else {
            Issue.record("Công tắc tắt mà vẫn mở được đường")
            return
        }
        sender.setOn(true)
        try await Task.sleep(for: .milliseconds(700))
        #expect(asked.withLock { $0 } == 0)
        #expect(sender.status == .waiting)

        guard case .stream(let outbox) = await sender.open(for: node) else {
            Issue.record("Bật rồi mà không mở được đường")
            return
        }
        try await Task.sleep(for: .milliseconds(700))
        #expect(asked.withLock { $0 } > 0)
        #expect(sender.status == .noDevice)
        // Thiết bị vắng vẫn gửi nhịp để máy con giữ đường.
        let beat = try #require(await outbox.next())
        #expect(!beat.isEmpty)

        outbox.finish()
        try await Task.sleep(for: .seconds(3))
        let settled = asked.withLock { $0 }
        #expect(sender.status == .waiting)
        try await Task.sleep(for: .milliseconds(1500))
        #expect(asked.withLock { $0 } == settled)
        sender.setOn(false)
    }

    @Test("Nguồn thu: theo Tiếng gửi lên Zoom khi chưa đặt riêng; đặt riêng thì theo cài đặt")
    func route() {
        typealias Route = NodeProgramAudioSender.Route
        var settings = NodeHostSettings()
        let zoom: (deviceUID: String?, firstChannel: Int) = ("WING", 24)
        let followed = Route(settings: settings, zoom: zoom)
        #expect(followed.uid == "WING" && followed.pair == ChannelPair(first: 24))
        settings.programAudioPair = ChannelPair(first: 2)
        let pair = Route(settings: settings, zoom: zoom)
        #expect(pair.uid == "WING" && pair.pair == ChannelPair(first: 2))
        settings.programAudioDeviceUID = "KHAC"
        #expect(Route(settings: settings, zoom: zoom).uid == "KHAC")
        #expect(Route(settings: NodeHostSettings(), zoom: (nil, 0)).uid == nil)
    }

    @Test("Phát ra: chưa chọn thì theo khoá cũ, chọn rồi thì theo lựa chọn, chọn loa mặc định thì bỏ khoá cũ")
    @MainActor func outputDevice() throws {
        let suite = "NodeProgramAudioTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("LOA-CU", forKey: NodeProgramAudioOutput.deviceKey)
        let output = NodeProgramAudioOutput(renderer: NodeProgramAudioRenderer(), defaults: defaults)
        output.setDevice(nil)
        #expect(output.chosenDevice == "LOA-CU")
        output.setDevice("LOA-MOI", dropsLegacyKey: true)
        #expect(output.chosenDevice == "LOA-MOI")
        output.setDevice(nil, dropsLegacyKey: true)
        #expect(output.chosenDevice == nil)
        #expect(output.state == .stopped)
    }
}
