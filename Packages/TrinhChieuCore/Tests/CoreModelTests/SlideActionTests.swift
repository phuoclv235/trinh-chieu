import Foundation
import Testing

@testable import CoreModel

@Suite("Hành động theo trang và Thao tác nhanh (TD.4): định dạng tệp")
struct SlideActionTests {
    static let all: [SlideAction] = [
        .setLook(.broadcast, lookID: fixedID(70)), .clearLayer(.overlay), .setLayerMedia(.background, "abcdef012345"),
        .setLayerMedia(.overlay, nil), .playAudio("fedcba987654", loop: true), .stopAudio(fade: 1.5),
        .setTimer(2, .countdownTo(hour: 9, minute: 30)), .startTimer(2), .pauseTimer(2), .resetTimer(2),
        .runMacro(fixedID(71)), .autoAdvance(after: 8, then: .firstSlideOfItem),
    ]

    @Test("Khứ hồi mọi loại hành động trên trang")
    func roundTrip() throws {
        let slide = Slide(id: fixedID(1), elements: [], actions: Self.all)
        #expect(slide.actions == Self.all)
        let data = try DocumentCoding.encode(slide)
        let decoded = try DocumentCoding.decode(Slide.self, from: data)
        #expect(decoded == slide)
        #expect(try DocumentCoding.encode(decoded) == data)
        #expect(decoded.autoAdvance?.after == 8)
        #expect(decoded.autoAdvance?.then == .firstSlideOfItem)
    }

    @Test("Trang không có hành động: không ghi trường actions, tệp cũ đọc và ghi lại y nguyên")
    func oldFilesUnchanged() throws {
        let json = #"""
            {"id":"00000000-0000-4000-8000-000000000001","enabled":true,"notes":"Chậm lại",
             "background":{"kind":"none"},"elements":[]}
            """#
        let slide = try DocumentCoding.decode(Slide.self, from: Data(json.utf8))
        #expect(slide.actions.isEmpty)
        #expect(slide.autoAdvance == nil)
        let encoded = try DocumentCoding.encode(slide)
        #expect(!String(decoding: encoded, as: UTF8.self).contains("actions"))
        #expect(try DocumentCoding.decode(Slide.self, from: encoded) == slide)
    }

    @Test("Phần tử lạ hoặc hỏng bị bỏ từng cái, phần còn lại vẫn đọc")
    func tolerantDecoding() throws {
        let json = #"""
            {"id":"00000000-0000-4000-8000-000000000001","enabled":true,"notes":"","background":{"kind":"none"},
             "elements":[],
             "actions":[{"type":"sendOSC","address":"/go"},{"type":"startTimer","slot":1},17,
                        {"type":"setLook","target":"moon","look":"00000000-0000-4000-8000-000000000009"},
                        {"type":"autoAdvance","after":5},{"type":"stopAudio"}]}
            """#
        let slide = try DocumentCoding.decode(Slide.self, from: Data(json.utf8))
        #expect(slide.actions == [.startTimer(1), .autoAdvance(after: 5, then: .next), .stopAudio(fade: 0)])
    }

    nonisolated static let wrongActions = [
        #""actions":5"#, #""actions":{"type":"startTimer","slot":1}"#, #""actions":null"#, #""actions":"x""#,
    ]

    @Test("Trường actions sai kiểu: trang vẫn đọc, không hành động", arguments: wrongActions)
    func wrongActionsField(field: String) throws {
        let json = """
            {"id":"00000000-0000-4000-8000-000000000001","enabled":true,"notes":"","background":{"kind":"none"},
             "elements":[],\(field)}
            """
        let slide = try DocumentCoding.decode(Slide.self, from: Data(json.utf8))
        #expect(slide.id == fixedID(1))
        #expect(slide.actions.isEmpty)
    }

    @Test("Giá trị biên và sai kiểu trong từng hành động: kẹp hoặc bỏ từng cái")
    func hostileValues() throws {
        let json = #"""
            {"id":"00000000-0000-4000-8000-000000000001","enabled":true,"notes":"","background":{"kind":"none"},
             "elements":[],
             "actions":[{"type":"autoAdvance","after":1e308,"then":"firstSlideOfItem"},
                        {"type":"autoAdvance","after":"5"},{"type":"setTimer","slot":999,"setup":{"type":"countUp"}},
                        {"type":"startTimer","slot":-1},{"type":"stopAudio","fade":1e9},
                        {"type":"setLayerMedia","layer":"slide","media":"abcdef012345"},
                        {"type":"runMacro","macro":"không phải mã"},{"type":"playAudio","media":42},
                        {"type":"clearLayer","layer":"message"}]}
            """#
        let slide = try DocumentCoding.decode(Slide.self, from: Data(json.utf8))
        let longest = SlideAction.autoAdvanceRange.upperBound
        let expected: [SlideAction] = [
            .autoAdvance(after: longest, then: .firstSlideOfItem), .stopAudio(fade: SlideAction.maxFade),
            .clearLayer(.message),
        ]
        #expect(slide.actions == expected)
    }

    @Test("Thao tác nhanh: steps hay name sai kiểu vẫn đọc được, không bước")
    func macroWrongFields() throws {
        let id = fixedID(5).uuidString
        let json = #"{"schemaVersion":1,"id":"\#(id)","name":17,"steps":{"type":"startTimer","slot":1}}"#
        let macro = try JSONDecoder().decode(Macro.self, from: Data(json.utf8))
        #expect(macro.id == fixedID(5))
        #expect(macro.name.isEmpty)
        #expect(macro.steps.isEmpty)
    }

    @Test("Chuẩn hoá trang: tối đa 16, một tự sang trang, kẹp thời gian, bỏ giá trị không hữu hạn")
    func normalizeSlide() {
        let many = (0..<20).map { SlideAction.startTimer($0 % 4 + 1) }
        var slide = Slide(id: fixedID(1), actions: many)
        #expect(slide.actions.count == SlideAction.maxPerSlide)
        let dropped = slide.setActions([
            .autoAdvance(after: 0.2, then: .next), .autoAdvance(after: 30, then: .next),
            .autoAdvance(after: .nan, then: .next), .stopAudio(fade: 999), .stopAudio(fade: -.infinity),
            .autoAdvance(after: 1e9, then: .next),
        ])
        #expect(slide.actions == [.autoAdvance(after: 1, then: .next), .stopAudio(fade: SlideAction.maxFade)])
        #expect(dropped == 4)
        // Việc không dùng được bị bỏ trước khi cắt, không đẩy việc dùng được ra khỏi giới hạn 16.
        let broken: [SlideAction] =
            [.startTimer(9), .setTimer(0, .countUp), .setTimer(1, .countdown(duration: .nan))]
            + Array(repeating: SlideAction.pauseTimer(-1), count: 20) + [.setLayerMedia(.slide, "abcdef012345")]
        var withBroken = Slide(id: fixedID(2))
        let removed = withBroken.setActions(broken + [.resetTimer(4), .clearLayer(.overlay)])
        #expect(withBroken.actions == [.resetTimer(4), .clearLayer(.overlay)])
        #expect(removed == broken.count)
        #expect(SlideAction.setTimer(3, .countdown(duration: 0)).validated == .setTimer(3, .countdown(duration: 1)))
        let long = SlideAction.autoAdvance(after: 1e9, then: .next)
        #expect(long.validated == .autoAdvance(after: 3_600, then: .next))
    }

    @Test("Ánh xạ sang lệnh: đúng lệnh sẵn có; Thao tác nhanh và tự sang trang không thành lệnh")
    func commands() {
        let commands = Self.all.map { $0.command() }
        let expected: [ShowCommand?] = [
            .setLook(.broadcast, lookID: fixedID(70)), .clearLayer(.overlay),
            .setLayerMedia(.background, "abcdef012345"), .setLayerMedia(.overlay, nil),
            .playAudio("fedcba987654", loop: true), .stopAudio(fade: 1.5),
            .setTimer(2, .countdownTo(hour: 9, minute: 30)), .startTimer(2), .pauseTimer(2), .resetTimer(2), nil, nil,
        ]
        #expect(commands == expected)
        // Không hành động nào thành lệnh điều hướng: không tạo được vòng lặp.
        for command in commands.compactMap({ $0 }) {
            switch command {
            case .goLive, .next, .previous, .loadPlan, .selectItem:
                Issue.record("Hành động thành lệnh điều hướng: \(command)")
            default:
                break
            }
        }
    }

    @Test("Thao tác nhanh: khứ hồi; bỏ runMacro và autoAdvance; tối đa 32 bước; bước lạ bỏ từng cái")
    func macro() throws {
        let macro = Macro(id: fixedID(80), name: "Bắt đầu giảng", steps: Self.all)
        #expect(macro.steps == Array(Self.all.prefix(10)))
        let data = try DocumentCoding.encode(macro)
        #expect(try DocumentCoding.decode(Macro.self, from: data) == macro)

        var long = Macro(name: "Dài")
        let dropped = long.setSteps((0..<40).map { _ in SlideAction.resetTimer(1) })
        #expect(long.steps.count == Macro.maxSteps && dropped == 8)

        let json = #"""
            {"schemaVersion":1,"id":"00000000-0000-4000-8000-000000000050","name":"Lồng",
             "steps":[{"type":"runMacro","macro":"00000000-0000-4000-8000-000000000050"},{"type":"warp"},
                      {"type":"clearLayer","layer":"overlay"},{"type":"autoAdvance","after":3,"then":"next"}]}
            """#
        let decoded = try DocumentCoding.decode(Macro.self, from: Data(json.utf8))
        #expect(decoded.steps == [.clearLayer(.overlay)])
        #expect(decoded.name == "Lồng")
    }
}
