import Foundation
import Testing

@testable import LiveCaption

/// Sóng sin xen kẽ kênh: kênh `channel` có tiếng, các kênh khác im.
private func sine(
    frequency: Double, rate: Double, seconds: Double, amplitude: Double = 0.5, channels: Int = 1, channel: Int = 0
) -> [Float] {
    let frames = Int(rate * seconds)
    var samples = [Float](repeating: 0, count: frames * channels)
    for frame in 0..<frames {
        samples[frame * channels + channel] = Float(amplitude * sin(2 * Double.pi * frequency * Double(frame) / rate))
    }
    return samples
}

/// Đổi theo từng khung `chunk` mẫu mỗi kênh, như thiết bị gửi tới.
private func convertInChunks(
    _ samples: [Float], converter: inout AudioFormatConverter, channels: Int = 1, chunk: Int = 480
) -> [Int16] {
    var output = [Int16]()
    var offset = 0
    while offset < samples.count {
        let end = min(offset + chunk * channels, samples.count)
        output += converter.convert(interleaved: Array(samples[offset..<end]), channelCount: channels)
        offset = end
    }
    return output
}

/// Tỉ số tín hiệu trên sai số (dB) so với sóng sin lý tưởng ở 16 kHz, bỏ hai đầu.
private func snr(_ output: [Int16], frequency: Double, amplitude: Double = 0.5) -> Double {
    var signal = 0.0
    var noise = 0.0
    for index in 200..<(output.count - 200) {
        let expected = amplitude * sin(2 * Double.pi * frequency * Double(index) / 16_000)
        let actual = Double(output[index]) / 32_767
        signal += expected * expected
        noise += (actual - expected) * (actual - expected)
    }
    return 10 * log10(signal / max(noise, 1e-20))
}

private func rmsDecibels(_ samples: ArraySlice<Int16>) -> Double {
    let energy = samples.reduce(0.0) { $0 + pow(Double($1) / 32_768, 2) }
    return LevelMeter.decibels((energy / Double(max(samples.count, 1))).squareRoot())
}

@Suite("Thu tiếng: đổi định dạng, đo mức, cổng tiếng nói, nối lại")
struct AudioPipelineTests {
    // MARK: - AudioFormatConverter

    @Test(
        "Lấy mẫu lại 44,1, 48, 96 kHz: sóng sin 1 kHz và 3 kHz ít méo, đúng số mẫu",
        arguments: [44_100.0, 48_000, 96_000])
    func resampleSines(rate: Double) {
        for frequency in [1_000.0, 3_000] {
            var converter = AudioFormatConverter(inputRate: rate)
            let output = convertInChunks(sine(frequency: frequency, rate: rate, seconds: 1), converter: &converter)
            #expect(output.count > 15_900 && output.count <= 16_000)
            let ratio = snr(output, frequency: frequency)
            #expect(ratio > 40, "\(rate) Hz, sin \(frequency) Hz: SNR \(ratio) dB")
        }
    }

    @Test("Chống gập phổ: sin 12 kHz ở 48 kHz gần như mất hẳn sau khi hạ về 16 kHz")
    func antiAliasing() {
        var converter = AudioFormatConverter(inputRate: 48_000)
        let output = convertInChunks(sine(frequency: 12_000, rate: 48_000, seconds: 1), converter: &converter)
        #expect(rmsDecibels(output[200..<(output.count - 200)]) < -40 - 9)
    }

    @Test("Chia khung kiểu gì cũng ra cùng kết quả (ghép liền mạch)")
    func chunkingIsSeamless() {
        let input = sine(frequency: 1_000, rate: 48_000, seconds: 0.5)
        var whole = AudioFormatConverter(inputRate: 48_000)
        let once = whole.convert(interleaved: input, channelCount: 1)
        for chunk in [1, 7, 480, 1_024] {
            var converter = AudioFormatConverter(inputRate: 48_000)
            #expect(convertInChunks(input, converter: &converter, chunk: chunk) == once)
        }
    }

    @Test("16 kHz đi thẳng; Int16 vào cũng được; nâng tần từ 8 kHz")
    func passthroughAndInt16() {
        var direct = AudioFormatConverter(inputRate: 16_000)
        let direct16 = direct.convert(interleaved: [0, 0.5, -0.5, 2, -2], channelCount: 1)
        #expect(direct16 == [0, 16_384, -16_384, 32_767, -32_767])
        var fromInt = AudioFormatConverter(inputRate: 48_000)
        let ints = sine(frequency: 1_000, rate: 48_000, seconds: 1).map { Int16($0 * 32_767) }
        let output = fromInt.convert(interleaved: ints, channelCount: 1)
        #expect(snr(output, frequency: 1_000) > 40)
        var up = AudioFormatConverter(inputRate: 8_000)
        let raised = convertInChunks(sine(frequency: 1_000, rate: 8_000, seconds: 1), converter: &up, chunk: 160)
        #expect(raised.count > 15_900 && snr(raised, frequency: 1_000) > 30)
    }

    @Test("Chọn kênh: đúng kênh có tiếng, cặp kênh lấy trung bình, kênh thiếu thì báo")
    func channelSelection() {
        let input = sine(frequency: 1_000, rate: 48_000, seconds: 1, channels: 48, channel: 17)
        var right = AudioFormatConverter(inputRate: 48_000, selection: .single(17))
        let picked = convertInChunks(input, converter: &right, channels: 48)
        #expect(snr(picked, frequency: 1_000) > 40)
        var wrong = AudioFormatConverter(inputRate: 48_000, selection: .single(3))
        #expect(convertInChunks(input, converter: &wrong, channels: 48).allSatisfy { $0 == 0 })
        var pair = AudioFormatConverter(inputRate: 48_000, selection: .pair(17, 18))
        let mixed = convertInChunks(input, converter: &pair, channels: 48)
        #expect(snr(mixed, frequency: 1_000, amplitude: 0.25) > 40)
        var missing = AudioFormatConverter(inputRate: 48_000, selection: .single(48))
        #expect(missing.convert(interleaved: input, channelCount: 48).isEmpty)
        #expect(missing.lastIssue == .channelMissing)
        #expect(ChannelSelection.pair(2, 5).highestChannel == 5)
    }

    @Test("Định dạng lạ không sập: khung rỗng, 0 kênh, tần số 0, âm, NaN, mẫu NaN, khung 10 triệu mẫu")
    func strangeInput() {
        for rate in [0.0, -48_000, .nan, .infinity, 10, 5_000_000] {
            var converter = AudioFormatConverter(inputRate: rate)
            #expect(converter.convert(interleaved: [Float](repeating: 0.1, count: 100), channelCount: 1).isEmpty)
            #expect(converter.lastIssue == .invalidFormat)
        }
        var converter = AudioFormatConverter(inputRate: 48_000)
        #expect(converter.convert(interleaved: [Float](), channelCount: 1).isEmpty)
        #expect(converter.convert(interleaved: [Float](repeating: 0.1, count: 10), channelCount: 0).isEmpty)
        #expect(converter.convert(interleaved: [Float](repeating: 0.1, count: 10), channelCount: -2).isEmpty)
        #expect(converter.lastIssue == .invalidFormat)
        var negative = AudioFormatConverter(inputRate: 48_000, selection: .single(-1))
        #expect(negative.convert(interleaved: [Float](repeating: 0.1, count: 10), channelCount: 1).isEmpty)
        // Mẫu hỏng coi là 0, không lan sang mẫu khác.
        var clean = AudioFormatConverter(inputRate: 16_000)
        #expect(clean.convert(interleaved: [.nan, .infinity, -.infinity, 0.5], channelCount: 1) == [0, 0, 0, 16_384])
        // Khung 10 triệu mẫu (thiết bị trả dồn sau khi treo): chỉ giữ 2 giây cuối.
        var huge = AudioFormatConverter(inputRate: 48_000)
        let output = huge.convert(interleaved: [Float](repeating: 0.25, count: 10_000_000), channelCount: 1)
        #expect(output.count <= 32_000 && output.count > 31_000)
        // Khung lẻ mẫu (không chia hết cho số kênh): bỏ phần lẻ.
        var stereo = AudioFormatConverter(inputRate: 16_000, selection: .pair(0, 1))
        #expect(stereo.convert(interleaved: [0.5, 0.5, 0.5], channelCount: 2) == [16_384])
    }

    // MARK: - LevelMeter

    @Test("Đồng hồ mức: đỉnh và RMS của sin, kẹt đỉnh, im lặng tuyệt đối sau 2 giây")
    func levelMeter() {
        var meter = LevelMeter()
        let tone = (0..<16_000).map { Int16(16_384 * sin(2 * Double.pi * 1_000 * Double($0) / 16_000)) }
        let level = meter.measure(tone)
        #expect(abs(level.peak - -6.02) < 0.1)
        #expect(abs(level.rms - -9.03) < 0.1)
        #expect(!level.clipping && !level.absoluteSilence)
        #expect(meter.measure([0, 32_767, 32_767, 32_767, 0]).clipping)
        #expect(!meter.measure([32_767, 32_767, 0, -32_768, -32_768]).clipping)
        // Đoạn kẹt đỉnh vắt qua hai khung vẫn được nhận; đặt lại thì đếm lại từ đầu.
        var split = LevelMeter()
        #expect(!split.measure([0, 32_767, 32_767]).clipping)
        #expect(split.measure([32_767, 0]).clipping)
        #expect(!split.measure([32_767, 32_767]).clipping)
        split.reset()
        #expect(!split.measure([32_767]).clipping)
        #expect(!meter.measure([Int16](repeating: 0, count: 16_000)).absoluteSilence)
        let silent = meter.measure([Int16](repeating: 0, count: 16_000))
        #expect(silent.absoluteSilence && silent.peak == LevelMeter.floor && silent.rms == LevelMeter.floor)
        // Tiếng nền thật (vài mẫu khác 0) thì không phải im lặng tuyệt đối.
        #expect(!meter.measure([Int16](repeating: 1, count: 40_000)).absoluteSilence)
        // Khung rỗng không đổi trạng thái, không sập.
        #expect(meter.measure([]).peak == LevelMeter.floor)
        #expect(LevelMeter.decibels(.nan) == LevelMeter.floor && LevelMeter.decibels(-1) == LevelMeter.floor)
    }

    // MARK: - SpeechGate

    /// 1 giây tiếng nền, `speech` giây tiếng nói (sin 300 Hz), 2 giây tiếng nền.
    private func gateScenario(speech: Double = 1, speechAmplitude: Double = 0.1) -> [Int16] {
        var random = SplitMix64(seed: 7)
        func noise() -> Int16 { Int16(Int(random.next() % 21) - 10) }
        var samples = (0..<16_000).map { _ in noise() }
        let speechCount = Int(speech * 16_000)
        samples += (0..<speechCount).map {
            Int16(speechAmplitude * 32_767 * sin(2 * Double.pi * 300 * Double($0) / 16_000)) &+ noise()
        }
        samples += (0..<32_000).map { _ in noise() }
        return samples
    }

    private func runGate(_ gate: inout SpeechGate, _ samples: [Int16], chunk: Int = 160) -> [Int16] {
        var output = [Int16]()
        var offset = 0
        while offset < samples.count {
            let end = min(offset + chunk, samples.count)
            output += gate.process(Array(samples[offset..<end]))
            offset = end
        }
        return output
    }

    @Test("Cổng tiếng nói: chỉ gửi lúc có tiếng nói, kèm 300 ms trước và 500 ms sau")
    func gateSendsOnlySpeech() {
        var gate = SpeechGate()
        let samples = gateScenario()
        let sent = runGate(&gate, samples)
        let seconds = Double(sent.count) / 16_000
        #expect(seconds > 1.7 && seconds < 1.95, "gửi \(seconds) giây")
        // Phần gửi kèm đầu là tiếng nền ngay trước tiếng nói: không mất từ đầu câu.
        #expect(sent.prefix(4_000).allSatisfy { abs(Int($0)) <= 10 })
        #expect(!gate.isOpen)
        #expect(gate.noiseFloor < -60)
    }

    @Test("Cổng tiếng nói: chỉ tiếng nền thì không gửi gì; tắt cổng thì gửi hết; tiếng tách ngắn không mở")
    func gateQuietAndDisabled() {
        var gate = SpeechGate()
        let quiet = gateScenario(speech: 0)
        #expect(runGate(&gate, quiet).isEmpty)
        var off = SpeechGate(limits: .init(enabled: false))
        #expect(runGate(&off, quiet) == quiet)
        var click = SpeechGate()
        var samples = [Int16](repeating: 0, count: 16_000)
        for index in 8_000..<8_100 { samples[index] = 20_000 }
        #expect(runGate(&click, samples).isEmpty)
    }

    @Test("Cổng tiếng nói: tiếng ù đều to (quạt, máy lạnh) được học thành tiếng nền và cổng tự đóng")
    func gateLearnsSteadyHum() {
        var gate = SpeechGate()
        let hum = (0..<(16_000 * 30)).map { Int16(1_000 * sin(2 * Double.pi * 120 * Double($0) / 16_000)) }
        _ = runGate(&gate, Array(hum.prefix(16_000 * 10)))
        let tail = runGate(&gate, Array(hum.suffix(16_000 * 20)))
        #expect(tail.isEmpty, "cổng còn mở với tiếng ù đều sau 10 giây")
        #expect(gate.noiseFloor > -40)
    }

    @Test("Cổng tiếng nói: khung lẻ, khung rỗng, khung rất dài, giới hạn hỏng không sập")
    func gateStrangeInput() {
        var gate = SpeechGate(limits: .init(preRoll: .nan, hangover: -1, margin: .infinity, attackFrames: 0))
        #expect(gate.limits == SpeechGate.Limits())
        #expect(gate.process([]).isEmpty)
        #expect(gate.process([1, 2, 3]).isEmpty)
        let long = gateScenario(speech: 600)
        let sent = gate.process(long)
        #expect(sent.count > 16_000 && sent.count <= long.count)
        gate.update(.init(enabled: false))
        #expect(gate.process([5, 6]) == [5, 6])
    }

    // MARK: - ReconnectPolicy, AudioRingBuffer

    @Test("Nối lại: 0,5, 1, 2, 5 rồi mỗi 5 giây; nối được thì về đầu; nhiễu có hạt giống lặp lại được")
    func reconnectPolicy() {
        var exact = ReconnectPolicy(jitter: 0)
        #expect((0..<7).map { _ in exact.nextDelay() } == [0.5, 1, 2, 5, 5, 5, 5])
        exact.succeeded()
        #expect(exact.nextDelay() == 0.5)
        var first = ReconnectPolicy(seed: 42)
        var second = ReconnectPolicy(seed: 42)
        let a = (0..<50).map { _ in first.nextDelay() }
        let b = (0..<50).map { _ in second.nextDelay() }
        #expect(a == b)
        #expect(a[0] >= 0.4 && a[0] <= 0.6)
        #expect(a.suffix(40).allSatisfy { $0 >= 4 && $0 <= 6 })
        #expect(Set(a.suffix(40)).count > 30)
        var broken = ReconnectPolicy(delays: [.nan, -1], jitter: .nan)
        #expect(broken.delays == ReconnectPolicy.defaultDelays && broken.jitter == 0.2)
        #expect(broken.nextDelay() > 0)
    }

    @Test("Bộ đệm vòng giữ 5 giây gần nhất, bỏ phần cũ, gửi chồng không xoá")
    func ringBuffer() {
        var buffer = AudioRingBuffer()
        #expect(buffer.capacity == 80_000 && buffer.isEmpty)
        let six = (0..<96_000).map { Int16(truncatingIfNeeded: $0) }
        for start in stride(from: 0, to: six.count, by: 1_600) {
            buffer.append(Array(six[start..<(start + 1_600)]))
        }
        #expect(buffer.count == 80_000 && buffer.dropped == 16_000)
        #expect(buffer.latest(3) == Array(six.suffix(3)))
        #expect(buffer.latest(-1).isEmpty && buffer.latest(1_000_000).count == 80_000)
        let drained = buffer.drain()
        #expect(drained == Array(six.suffix(80_000)))
        #expect(buffer.isEmpty && buffer.drain().isEmpty)
        buffer.append(Array(repeating: 1, count: 10_000_000))
        #expect(buffer.count == 80_000)
        let tiny = AudioRingBuffer(seconds: .nan)
        #expect(tiny.capacity == 1)
    }
}
