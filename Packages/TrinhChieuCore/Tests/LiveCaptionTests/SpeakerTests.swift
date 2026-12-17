import Foundation
import Testing

@testable import LiveCaption

/// Dòng mức tiếng tổng hợp: mỗi kênh một hàm mức (dBFS) theo thời gian; khung 20 ms.
struct LevelScript {
    static let frame: TimeInterval = 0.02

    var channels: [Int: (TimeInterval) -> Double]

    func run(
        _ detector: inout SpeakerSwitchDetector, until end: TimeInterval, from start: TimeInterval = 0
    ) -> [(time: TimeInterval, event: SpeakerSwitchDetector.Event)] {
        var events: [(TimeInterval, SpeakerSwitchDetector.Event)] = []
        var time = start
        while time <= end {
            var levels: [Int: AudioLevel] = [:]
            for (channel, level) in channels {
                let rms = level(time)
                levels[channel] = AudioLevel(peak: rms + 3, rms: rms, clipping: false, absoluteSilence: false)
            }
            for event in detector.update(levels: levels, at: time) {
                events.append((time, event))
            }
            time += Self.frame
        }
        return events
    }

    /// Mức `on` trong các khoảng, ngoài ra `noise`.
    static func bursts(_ ranges: [ClosedRange<TimeInterval>], on: Double = -20, noise: Double = -70)
        -> (TimeInterval) -> Double
    {
        { time in ranges.contains { $0.contains(time) } ? on : noise }
    }
}

@Suite("TA.4: bộ phát hiện đổi người nói theo kênh")
struct SpeakerSwitchDetectorTests {
    @Test("Hai kênh nói lần lượt cách 1 giây im: hai sự kiện đúng kênh, trễ dưới 0,35 giây")
    func turnTaking() {
        var detector = SpeakerSwitchDetector(channels: [0, 1])
        let script = LevelScript(channels: [
            0: LevelScript.bursts([1...4]), 1: LevelScript.bursts([5...8]),
        ])
        let events = script.run(&detector, until: 9)
        let speakers = events.filter { if case .speaker = $0.event { true } else { false } }
        #expect(speakers.map(\.event) == [.speaker(channel: 0, previous: nil), .speaker(channel: 1, previous: 0)])
        #expect(speakers[0].time - 1 < 0.35)
        #expect(speakers[1].time - 5 < 0.35)
        #expect(detector.activeChannel == 1 || events.last?.event == .silence)
    }

    @Test("Lọt tiếng nhỏ hơn 10 dB sang mic bên cạnh: không đổi lượt")
    func bleed() {
        var detector = SpeakerSwitchDetector(channels: [0, 1])
        let script = LevelScript(channels: [
            0: LevelScript.bursts([1...6], on: -20), 1: LevelScript.bursts([1...6], on: -30),
        ])
        let events = script.run(&detector, until: 6)
        #expect(events.map(\.event) == [.speaker(channel: 0, previous: nil)])
    }

    @Test("Chen ngang lớn hơn 8 dB trong 1 giây: đổi; lớn hơn 3 dB: không đổi")
    func takeover() {
        var detector = SpeakerSwitchDetector(channels: [0, 1])
        let loud = LevelScript(channels: [
            0: LevelScript.bursts([1...8], on: -20), 1: LevelScript.bursts([4...5], on: -12),
        ])
        let events = loud.run(&detector, until: 5)
        #expect(events.map(\.event).contains(.speaker(channel: 1, previous: 0)))

        var quiet = SpeakerSwitchDetector(channels: [0, 1])
        let soft = LevelScript(channels: [
            0: LevelScript.bursts([1...8], on: -20), 1: LevelScript.bursts([4...5], on: -17),
        ])
        #expect(soft.run(&quiet, until: 6).map(\.event) == [.speaker(channel: 0, previous: nil)])
    }

    @Test("Hai người đổi nhau mỗi 0,5 giây: không đổi nhanh hơn 2 giây")
    func minHold() {
        var detector = SpeakerSwitchDetector(channels: [0, 1])
        let a = stride(from: 1.0, to: 12, by: 1).map { $0...($0 + 0.48) }
        let b = stride(from: 1.5, to: 12, by: 1).map { $0...($0 + 0.48) }
        let script = LevelScript(channels: [0: LevelScript.bursts(a), 1: LevelScript.bursts(b)])
        let times = script.run(&detector, until: 12).compactMap { item -> TimeInterval? in
            if case .speaker = item.event { return item.time }
            return nil
        }
        #expect(times.count >= 2)
        for (first, second) in zip(times, times.dropFirst()) {
            #expect(second - first >= 2 - 1e-6)
        }
    }

    @Test("Tiếng nền tăng dần (quạt, nhạc nền nhỏ): ngưỡng bám theo, không tự lấy lượt")
    func risingNoise() {
        var detector = SpeakerSwitchDetector(channels: [0, 1])
        let script = LevelScript(channels: [0: { -70 + 25 * min($0 / 60, 1) }, 1: { _ in -75 }])
        #expect(script.run(&detector, until: 70).isEmpty)
        #expect((detector.noiseFloors[0] ?? -120) > -50)
    }

    @Test("Kênh thiếu, levels rỗng, kênh âm, 64 kênh, thời gian lùi: không sập")
    func robustness() {
        var detector = SpeakerSwitchDetector(channels: [-1, 3, 3, 7])
        #expect(detector.update(levels: [:], at: 0).isEmpty)
        #expect(
            detector.update(levels: [9: AudioLevel(peak: 0, rms: 0, clipping: true, absoluteSilence: false)], at: 1)
                .isEmpty)
        #expect(detector.update(levels: [:], at: 0.5).isEmpty)
        #expect(detector.update(levels: [:], at: .nan).isEmpty)
        var wide = SpeakerSwitchDetector(channels: Array(0..<100))
        var levels: [Int: AudioLevel] = [:]
        for channel in 0..<100 {
            levels[channel] = AudioLevel(peak: -10, rms: .infinity, clipping: false, absoluteSilence: false)
        }
        _ = wide.update(levels: levels, at: 0)
        #expect(wide.noiseFloors.count == SpeakerSwitchDetector.maxChannels)
        var empty = SpeakerSwitchDetector(channels: [])
        #expect(empty.update(levels: levels, at: 0).isEmpty)
    }

    @Test("Mọi kênh im lặng tuyệt đối quá 10 giây: giữ nguyên lượt")
    func unplugged() {
        var detector = SpeakerSwitchDetector(channels: [0, 1])
        _ = LevelScript(channels: [0: LevelScript.bursts([0...2]), 1: { _ in -70 }]).run(&detector, until: 2)
        #expect(detector.activeChannel == 0)
        var time = 2.02
        var events: [SpeakerSwitchDetector.Event] = []
        let silent = AudioLevel(peak: LevelMeter.floor, rms: LevelMeter.floor, clipping: false, absoluteSilence: true)
        while time < 30 {
            events += detector.update(levels: [0: silent, 1: silent], at: time)
            time += 0.02
        }
        // Lượt có thể nhả trong 10 giây đầu (im bình thường), sau đó không còn sự kiện nào.
        #expect(events.count <= 1)
        detector.reset()
        #expect(detector.activeChannel == nil)
    }
}

@Suite("TA.4: bộ chọn tiếng theo người nói")
struct SpeakerAudioRouterTests {
    static let rate = 16_000.0
    static let frame = 320

    static func sine(_ frequency: Double, _ amplitude: Float, _ ranges: [Range<Double>]) -> (Int) -> Float {
        { sample in
            let time = Double(sample) / rate
            guard ranges.contains(where: { $0.contains(time) }) else { return 0 }
            return amplitude * Float(sin(2 * Double.pi * frequency * time))
        }
    }

    @Test("Âm đầu của kênh mới có trong đầu ra; nối không nổ; độ lệch không quá 0,35 giây và về 0")
    func switching() {
        var router = SpeakerAudioRouter(channels: [0, 1], sampleRate: Self.rate)
        let a = Self.sine(300, 0.3, [0..<1])
        let b = Self.sine(500, 0.3, [1..<3, 3.5..<4.5])
        var output: [Float] = []
        var switchOffset = 0
        var switchSample = 0
        var maxLag = 0
        let frames = Int(6 * Self.rate) / Self.frame
        for index in 0..<frames {
            let start = index * Self.frame
            let frameA = (start..<start + Self.frame).map(a)
            let frameB = (start..<start + Self.frame).map(b)
            let time = Double(start) / Self.rate
            let active = time < 1.25 ? 0 : 1
            if active == 1, switchOffset == 0 {
                switchOffset = output.count
                switchSample = start
            }
            output += router.route(frames: [0: frameA, 1: frameB], active: active)
            maxLag = max(maxLag, router.lag)
        }
        // Phần phát bù là 0,3 giây trước khung đổi lượt của kênh B: có âm đầu lúc 1,0 giây.
        let fade = router.crossfadeSamples
        let preRollStart = switchSample - router.preRollSamples
        for offset in fade..<router.preRollSamples {
            #expect(abs(output[switchOffset + offset] - b(preRollStart + offset)) < 1e-6)
        }
        let onset = switchOffset + (Int(Self.rate) - preRollStart)
        #expect(output[onset..<onset + 400].contains { abs($0) > 0.2 })
        // Không có bước nhảy lớn hơn bước tự nhiên của sóng 500 Hz.
        var jump: Float = 0
        for index in 1..<output.count { jump = max(jump, abs(output[index] - output[index - 1])) }
        #expect(jump < 0.1)
        #expect(Double(maxLag) / Self.rate <= 0.35)
        #expect(router.lag == 0)
    }

    @Test("Không đổi lượt: đầu ra từng mẫu bằng kênh đã chọn")
    func passthrough() {
        var router = SpeakerAudioRouter(channels: [0, 1], sampleRate: Self.rate)
        let a = Self.sine(300, 0.3, [0..<10])
        for index in 0..<50 {
            let frame = (index * Self.frame..<(index + 1) * Self.frame).map(a)
            let out = router.route(frames: [0: frame, 1: [Float](repeating: 0.1, count: Self.frame)], active: 0)
            #expect(out == frame)
        }
    }

    @Test("Chưa ai giữ lượt: trộn đều; kênh thiếu, độ dài lệch, NaN: không sập")
    func noSpeakerAndOddInput() {
        var router = SpeakerAudioRouter(channels: [0, 1, 1, -2], sampleRate: .nan, preRoll: .infinity)
        let mixed = router.route(frames: [0: [1, 1], 1: [0, 0]], active: nil)
        #expect(mixed == [0.5, 0.5])
        let odd = router.route(frames: [0: [.nan, 1, 2], 1: [1]], active: 5)
        #expect(odd.count == 3)
        #expect(router.route(frames: [:], active: 0).isEmpty)
        router.reset()
        #expect(router.routedChannel == nil)
    }
}

@Suite("TA.4: chính sách và thiết lập người nói")
struct SpeakerPolicyTests {
    let pastor = SpeakerProfile(name: "Mục sư", channel: 0, language: .vietnamese, contextNote: "Giảng về đức tin")
    let interpreter = SpeakerProfile(name: "Thông dịch", channel: 1, language: .english)

    @Test("Cùng hồ sơ quay lại trong 20 giây không đặt lại; hồ sơ khác thì có; có ngôn ngữ thì ép")
    func actions() {
        let first = SpeakerTurn(profile: pastor, channel: 0, at: 10)
        let back = SpeakerPolicy.actions(
            from: first, to: SpeakerTurn(profile: pastor, channel: 0, at: 30), silenceSince: 15)
        #expect(!back.resetContext)
        let late = SpeakerPolicy.actions(
            from: first, to: SpeakerTurn(profile: pastor, channel: 0, at: 60), silenceSince: 15)
        #expect(late.resetContext)
        let other = SpeakerPolicy.actions(from: first, to: SpeakerTurn(profile: interpreter, channel: 1, at: 12))
        #expect(other.resetContext)
        #expect(other.forcedLanguage == .english)
        #expect(other.contextNote == nil)
        #expect(other.transcriptMark == "Người nói: Thông dịch")
        let pastorActions = SpeakerPolicy.actions(from: nil, to: first)
        #expect(pastorActions.contextNote == "Giảng về đức tin")
        let unknown = SpeakerPolicy.actions(from: nil, to: SpeakerTurn(profile: nil, channel: 3, at: 0))
        #expect(unknown.transcriptMark == "Người nói: Kênh 4")
        #expect(unknown.forcedLanguage == nil)
        let manual = SpeakerPolicy.actions(
            from: first, to: SpeakerTurn(profile: interpreter, channel: 1, at: 13), manualResetAt: 10)
        #expect(!manual.resetContext)
    }

    @Test("Thiết lập giải mã khoan dung: thiếu khoá, 20 hồ sơ cắt còn 8, kênh trùng, ghi chú 5 000 ký tự")
    func lenientSettings() throws {
        let empty = try JSONDecoder().decode(SpeakerSettings.self, from: Data("{}".utf8))
        #expect(empty == SpeakerSettings())
        #expect(!empty.isActive)
        var profiles: [[String: Any]] = []
        for index in 0..<20 {
            profiles.append([
                "name": "Vai \(index)", "channel": index % 12, "contextNote": String(repeating: "x", count: 5_000),
                "language": "vi",
            ])
        }
        profiles.insert(["name": "hỏng"], at: 3)
        profiles.insert(["channel": 99], at: 4)
        let json = try JSONSerialization.data(withJSONObject: [
            "autoDetect": true, "profiles": profiles, "thresholds": ["attack": -5, "takeoverMargin": 9],
        ])
        let settings = try JSONDecoder().decode(SpeakerSettings.self, from: json)
        #expect(settings.profiles.count == SpeakerSettings.maxProfiles)
        #expect(Set(settings.profiles.map(\.channel)).count == settings.profiles.count)
        #expect(settings.profiles.allSatisfy { $0.contextNote.count == SpeakerProfile.maxNote })
        #expect(settings.thresholds.attack == SpeakerSwitchDetector.Limits().attack)
        #expect(settings.thresholds.takeoverMargin == 9)
        #expect(settings.isActive)
        #expect(settings.channels(available: 4) == ([0, 1, 2, 3], 4))

        let interpretation = InterpretationSettings.decoded(from: Data(#"{"speakers":"hong"}"#.utf8))
        #expect(interpretation.speakers == SpeakerSettings())
        var withSpeakers = InterpretationSettings()
        withSpeakers.speakers = settings
        #expect(InterpretationSettings.decoded(from: withSpeakers.encoded()).speakers == settings)
    }
}

@Suite("TA.4: gợi ý người nói trong phiên phụ đề")
struct SpeakerHintSessionTests {
    @Test("Ngôn ngữ ép dùng cho câu kế; ghi chú đi kèm yêu cầu dịch; bỏ gợi ý thì như cũ")
    func hint() async {
        let harness = SessionHarness(targets: [.vietnamese, .english])
        await harness.session.setSpeakerHint(language: .english, contextNote: "  Khách mời nói tiếng Anh  ")
        await harness.say("Cảm ơn quý vị.", at: 0, language: .undetermined)
        await harness.settle()
        let forced = await harness.request("Cảm ơn quý vị.")
        #expect(forced?.source == .english)
        #expect(forced?.speakerNote == "Khách mời nói tiếng Anh")
        await harness.session.setSpeakerHint(language: nil, contextNote: nil)
        await harness.say("Chúng ta cùng cầu nguyện.", at: 3, language: .undetermined)
        await harness.settle()
        let plain = await harness.request("Chúng ta cùng cầu nguyện.")
        #expect(plain?.source == .vietnamese)
        #expect(plain?.speakerNote == nil)
    }

    @Test("Khối SPEAKER chỉ có khi có ghi chú")
    func prompt() {
        let request = TranslationRequest(text: "Xin chào", source: .vietnamese, target: .english)
        #expect(!TranslationPrompt.user(request).contains(TranslationPrompt.speakerLabel))
        var noted = request
        noted.speakerNote = "Thông dịch viên"
        #expect(TranslationPrompt.user(noted).contains("SPEAKER"))
        #expect(TranslationPrompt.user(noted).contains("Thông dịch viên"))
    }
}

@Suite("TA.4: SpeakerPerformanceTests (chỉ cảnh báo)")
struct SpeakerPerformanceTests {
    @Test("update + route 4 kênh, khung 480 mẫu, dưới 20 micro giây (bản debug nới 50 lần)")
    func budget() {
        var detector = SpeakerSwitchDetector(channels: [0, 1, 2, 3])
        var router = SpeakerAudioRouter(channels: [0, 1, 2, 3], sampleRate: 48_000)
        let frame = (0..<480).map { Float(sin(Double($0) / 10)) * 0.2 }
        let frames = [0: frame, 1: frame, 2: frame, 3: frame]
        let level = AudioLevel(peak: -12, rms: -15, clipping: false, absoluteSilence: false)
        let levels = [0: level, 1: level, 2: level, 3: level]
        let rounds = 2_000
        let start = ContinuousClock.now
        for index in 0..<rounds {
            let events = detector.update(levels: levels, at: Double(index) * 0.01)
            _ = events
            _ = router.route(frames: frames, active: detector.activeChannel)
        }
        let each = (ContinuousClock.now - start) / rounds
        #if DEBUG
            let limit: Duration = .microseconds(1_000)
        #else
            let limit: Duration = .microseconds(20)
        #endif
        #expect(each < limit, "mỗi khung \(each)")
    }
}
