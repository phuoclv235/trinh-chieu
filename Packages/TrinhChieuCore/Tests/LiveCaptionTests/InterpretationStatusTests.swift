import CoreModel
import Foundation
import Testing

@testable import LiveCaption

/// Đầu vào làm đúng đúng các trạng thái `states` (cộng `listening`, luôn đúng).
private func inputs(_ states: Set<InterpretationPanelState>) -> InterpretationInputs {
    var result = InterpretationInputs()
    for state in states {
        switch state {
        case .setup: result.setup = SetupCheck(missing: [.translationKey])
        case .off: result.running = false
        case .blocked: result.speech = .rejected
        case .inputLost: result.input = .lost
        case .paused: result.paused = true
        case .resting: result.shouldRest = true
        case .offline: result.translation = .reconnecting(attempt: 2, retryIn: 4.2)
        case .holding: result.pendingLines = 1
        case .listening: break
        }
    }
    return result
}

@Suite("Trạng thái bảng Phiên dịch")
struct InterpretationStatusTests {
    @Test("Bảng ưu tiên: mọi cặp trạng thái cùng đúng, trạng thái đứng trước thắng")
    func priorityPairs() {
        let order = InterpretationStatus.priority
        #expect(Set(order) == Set(InterpretationPanelState.allCases))
        #expect(order.count == InterpretationPanelState.allCases.count)
        for (index, first) in order.enumerated() {
            #expect(InterpretationStatus.conditions(inputs([first])) == [first, .listening])
            #expect(InterpretationStatus.resolve(inputs([first])) == first)
            for second in order[(index + 1)...] {
                let both = inputs([first, second])
                #expect(InterpretationStatus.conditions(both) == [first, second, .listening])
                #expect(InterpretationStatus.resolve(both) == first, "\(first) phải thắng \(second)")
            }
        }
        #expect(InterpretationStatus.resolve(inputs(Set(order))) == .setup)
    }

    @Test("Tự nghỉ chỉ khi bật; mỗi trạng thái một mã riêng")
    func restingNeedsAutoRest() {
        var value = inputs([.resting])
        value.autoRestEnabled = false
        #expect(InterpretationStatus.resolve(value) == .listening)
        let raw = InterpretationPanelState.allCases.map(\.rawValue)
        #expect(Set(raw).count == raw.count)
    }

    @Test("Ghi chú: mất tiếng vào, mất kết nối có lần thử và số giây, khoá bị từ chối, im lặng quá 10 giây, vỡ tiếng")
    func notes() {
        func note(_ value: InterpretationInputs) -> InterpretationNote? {
            InterpretationStatus.note(for: InterpretationStatus.resolve(value), inputs: value)
        }
        #expect(note(inputs([.inputLost])) == .inputLost)
        #expect(note(inputs([.offline])) == .offline(service: .translation, attempt: 2, retryIn: 5))
        var both = InterpretationInputs(
            speech: .reconnecting(attempt: 0, retryIn: .nan), translation: .reconnecting(attempt: 3, retryIn: 1))
        #expect(note(both) == .offline(service: .speech, attempt: 1, retryIn: 0))
        both.speech = .reconnecting(attempt: 1, retryIn: 1e12)
        #expect(note(both) == .offline(service: .speech, attempt: 1, retryIn: 3_600))
        #expect(note(inputs([.blocked])) == .keyRejected(.speech))
        #expect(note(InterpretationInputs(translation: .rejected)) == .keyRejected(.translation))
        #expect(note(InterpretationInputs(input: .silent(seconds: 9))) == nil)
        #expect(note(InterpretationInputs(input: .silent(seconds: 10))) == .silentInput)
        #expect(note(InterpretationInputs(input: .silent(seconds: 12), pendingLines: 2)) == .silentInput)
        #expect(note(InterpretationInputs(input: .clipping)) == .clipping)
        #expect(note(InterpretationInputs()) == nil)
        #expect(note(inputs([.off])) == nil && note(inputs([.paused])) == nil && note(inputs([.resting])) == nil)
        // Không đang nối lại thì trạng thái `offline` không có ghi chú (gọi lệch).
        #expect(InterpretationStatus.note(for: .offline, inputs: InterpretationInputs()) == nil)
    }

    @Test("Thiếu thiết lập: liệt kê đúng từng thứ, thứ tự cố định")
    func setupCheck() {
        let none = SetupCheck(hasInputDevice: true, hasSpeechKey: true, hasTranslationKey: true, hasLanguages: true)
        #expect(none.isComplete)
        #expect(InterpretationStatus.note(for: .setup, inputs: InterpretationInputs(setup: none)) == nil)
        let all = SetupCheck(hasInputDevice: false, hasSpeechKey: false, hasTranslationKey: false, hasLanguages: false)
        #expect(all.ordered == [.inputDevice, .speechKey, .translationKey, .languages])
        var cases: [(SetupCheck, [SetupItem])] = [(all, all.ordered)]
        for item in SetupItem.allCases {
            let check = SetupCheck(
                hasInputDevice: item != .inputDevice, hasSpeechKey: item != .speechKey,
                hasTranslationKey: item != .translationKey, hasLanguages: item != .languages)
            cases.append((check, [item]))
        }
        for (check, missing) in cases {
            let value = InterpretationInputs(setup: check)
            #expect(InterpretationStatus.resolve(value) == .setup)
            #expect(InterpretationStatus.note(for: .setup, inputs: value) == .setupMissing(missing))
        }
    }
}

@Suite("Thiết lập phiên dịch")
struct InterpretationSettingsTests {
    @Test("Khứ hồi giữ nguyên mọi trường")
    func roundTrip() {
        let settings = InterpretationSettings(
            inputDeviceID: "AppleUSBAudioEngine:Behringer:WING:1", channels: .pair(4, 5),
            spokenLanguages: [.english, .vietnamese], outputLanguages: [.program: .english, .stage: .vietnamese],
            mode: .interleaved, sameLanguagePolicy: .hide, autoRest: false, holdSeconds: 2.5,
            scriptureTranslations: [.vietnamese: "vi1925", .english: "kjv"],
            translationModel: ClaudeTranslatorConfiguration.sonnet,
            stabilizer: DraftStabilizer.Limits(stableFor: 0.8), useSlideContext: false, suggestScripture: false,
            suggestQuotes: false)
        let decoded = InterpretationSettings.decoded(from: settings.encoded())
        #expect(decoded == settings)
        #expect(InterpretationSettings.decoded(from: InterpretationSettings().encoded()) == InterpretationSettings())
    }

    @Test("Tệp hỏng, cụt, rỗng, sai kiểu: về mặc định, không sập")
    func corruptFiles() {
        let broken: [Data] = [
            Data(), Data("{".utf8), Data("null".utf8), Data("[1,2]".utf8), Data([0xFF, 0xFE]),
            Data(#"{"holdSeconds":"#.utf8),
        ]
        for data in broken {
            #expect(InterpretationSettings.decoded(from: data) == InterpretationSettings())
        }
        let full = InterpretationSettings(holdSeconds: 3).encoded()
        let cut = full.prefix(full.count / 2)
        #expect(InterpretationSettings.decoded(from: Data(cut)) == InterpretationSettings())
    }

    @Test("Thiếu trường dùng mặc định, ngoài khoảng bị kẹp, trường sai kiểu bị bỏ qua")
    func lenientFields() {
        let text = """
            {"holdSeconds": 99, "spokenLanguages": ["fr", "en", "en"], "mode": "unknown",
             "outputLanguages": {"program": "en", "moon": "vi", "stage": "xx"},
             "channels": {"single": {"_0": 5000}}, "autoRest": "yes", "translationModel": "   ",
             "scriptureTranslations": {"vi": "  vi1925 ", "fr": "lsg", "en": ""},
             "inputDeviceID": "", "stabilizer": {"stableFor": -1}}
            """
        let settings = InterpretationSettings.decoded(from: Data(text.utf8))
        let defaults = InterpretationSettings()
        #expect(settings.holdSeconds == 5)
        #expect(settings.spokenLanguages == [.english])
        #expect(settings.mode == defaults.mode)
        #expect(settings.outputLanguages == [.program: .english])
        #expect(settings.channels == defaults.channels)
        #expect(settings.autoRest == defaults.autoRest)
        #expect(settings.translationModel == ClaudeTranslatorConfiguration.haiku)
        #expect(settings.scriptureTranslations == [.vietnamese: "vi1925"])
        #expect(settings.inputDeviceID == nil)
        #expect(settings.stabilizer == defaults.stabilizer)
        // Kênh lớn của card tiếng nhiều kênh (Dante, MADI) vẫn hợp lệ.
        #expect(InterpretationSettings(channels: .pair(100, 101)).channels == .pair(100, 101))
        #expect(InterpretationSettings(holdSeconds: -3).holdSeconds == 0)
        #expect(InterpretationSettings(holdSeconds: .nan).holdSeconds == 0)
        #expect(InterpretationSettings(spokenLanguages: []).spokenLanguages == InterpretationSettings.defaultLanguages)
        let broken = InterpretationSettings(stabilizer: DraftStabilizer.Limits(stableFor: .infinity))
        #expect(broken.stabilizer == DraftStabilizer.Limits())
        #expect(InterpretationSettings.decoded(from: Data("{}".utf8)) == defaults)
    }

    @Test("Cấu hình phiên: đủ ngôn ngữ của các nơi và của buổi nhóm, giữ dòng, lớp chốt sớm bật")
    func sessionConfiguration() {
        let settings = InterpretationSettings(
            spokenLanguages: [.vietnamese], outputLanguages: [.program: .english], mode: .interleaved,
            sameLanguagePolicy: .hide, holdSeconds: 2, stabilizer: DraftStabilizer.Limits(maxHold: 2))
        let configuration = settings.configuration()
        #expect(configuration.targets == [.vietnamese, .english])
        #expect(configuration.mode == .interleaved)
        #expect(configuration.sameLanguagePolicy == .hide)
        #expect(configuration.layout.holdBeforeShow == 2)
        #expect(configuration.stabilizer == DraftStabilizer.Limits(maxHold: 2))
        #expect(configuration.useSlideContext)
        #expect(!InterpretationSettings(useSlideContext: false).configuration().useSlideContext)
        // Tệp lưu trước TP.8 không có trường này: bật như mặc định.
        #expect(InterpretationSettings.decoded(from: Data(#"{"autoRest":false}"#.utf8)).useSlideContext)
    }

    @Test("Gợi ý câu (TA.1): tệp cũ không có trường thì bật; trường sai kiểu thì về mặc định")
    func suggestionFlags() {
        let old = InterpretationSettings.decoded(from: Data(#"{"autoRest":false}"#.utf8))
        #expect(old.suggestScripture && old.suggestQuotes)
        let off = InterpretationSettings.decoded(
            from: Data(#"{"suggestScripture":false,"suggestQuotes":"không"}"#.utf8))
        #expect(!off.suggestScripture)
        #expect(off.suggestQuotes)
        #expect(off.autoRest)
    }
}
