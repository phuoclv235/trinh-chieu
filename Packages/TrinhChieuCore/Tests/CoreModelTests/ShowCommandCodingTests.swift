import Foundation
import Testing

@testable import CoreModel

/// Hợp đồng JSON của lệnh cho remote và nhật ký: mỗi case một chuỗi cố định.
@Suite("ShowCommand: chuỗi JSON cố định")
struct ShowCommandCodingTests {
    static let plan = "00000000-0000-4000-8000-000000000001"
    static let item = "00000000-0000-4000-8000-000000000002"
    static let presentation = "00000000-0000-4000-8000-000000000003"

    static let cases: [(ShowCommand, String)] = [
        (.loadPlan(planID: fixedID(1)), #"{"planID":"\#(plan)","type":"loadPlan"}"#),
        (.loadPlan(planID: nil), #"{"type":"loadPlan"}"#),
        (
            .selectItem(.planItem(planID: fixedID(1), itemID: fixedID(2))),
            #"{"source":{"itemID":"\#(item)","planID":"\#(plan)","type":"planItem"},"type":"selectItem"}"#
        ),
        (
            .goLive(.presentation(id: fixedID(3), arrangementID: nil), slideIndex: 2),
            #"{"slideIndex":2,"source":{"id":"\#(presentation)","type":"presentation"},"type":"goLive"}"#
        ),
        (
            .goLive(.presentation(id: fixedID(3), arrangementID: fixedID(2)), slideIndex: 0),
            #"{"slideIndex":0,"source":{"arrangementID":"\#(item)","id":"\#(presentation)","type":"presentation"},"type":"goLive"}"#
        ),
        (
            .goLive(.scripture(translation: "vi1925", reference: "Giăng 3:16-18"), slideIndex: 1),
            #"{"slideIndex":1,"source":{"reference":"Giăng 3:16-18","translation":"vi1925","type":"scripture"},"type":"goLive"}"#
        ),
        (
            .goLive(.media("a1b2c3d4e5f6"), slideIndex: 0),
            #"{"slideIndex":0,"source":{"mediaID":"a1b2c3d4e5f6","type":"media"},"type":"goLive"}"#
        ),
        (.next, #"{"type":"next"}"#),
        (.previous, #"{"type":"previous"}"#),
        (.clearLayer(.slide), #"{"layer":"slide","type":"clearLayer"}"#),
        (.clearLayer(.background), #"{"layer":"background","type":"clearLayer"}"#),
        (.clearAll, #"{"type":"clearAll"}"#),
        (.setFreeze(true), #"{"enabled":true,"type":"setFreeze"}"#),
        (.setRehearsal(false), #"{"enabled":false,"type":"setRehearsal"}"#),
        (
            .contentDidChange(ids: [fixedID(3), fixedID(1)]),
            #"{"ids":["\#(plan)","\#(presentation)"],"type":"contentDidChange"}"#
        ),
        (
            .setLook(.program, lookID: fixedID(3)),
            #"{"lookID":"\#(presentation)","target":"program","type":"setLook"}"#
        ),
        (
            .setLook(.broadcast, lookID: fixedID(1)),
            #"{"lookID":"\#(plan)","target":"broadcast","type":"setLook"}"#
        ),
        (.setCaptionsRunning(true), #"{"enabled":true,"type":"setCaptionsRunning"}"#),
        (.setCaptionsPaused(false), #"{"enabled":false,"type":"setCaptionsPaused"}"#),
        (.setCaptionsVisible(.broadcast, true), #"{"enabled":true,"target":"broadcast","type":"setCaptionsVisible"}"#),
        (.setCaptionLanguage(.stage, "en"), #"{"language":"en","target":"stage","type":"setCaptionLanguage"}"#),
        (.setCaptionStyle(.program, .block), #"{"style":"block","target":"program","type":"setCaptionStyle"}"#),
        (
            .updateCaptions(CaptionFrameSnapshot(lines: ["vi": ["Ân điển của Chúa"], "en": ["Grace of the Lord"]])),
            #"{"frame":{"en":["Grace of the Lord"],"vi":["Ân điển của Chúa"]},"type":"updateCaptions"}"#
        ),
        (.clearCaptions, #"{"type":"clearCaptions"}"#),
        (.setInputLive(.zoomWindow, true), #"{"enabled":true,"input":"zoom-window","type":"setInputLive"}"#),
        (.setInputLive(InputSourceID("cam-1"), false), #"{"enabled":false,"input":"cam-1","type":"setInputLive"}"#),
        (.setMediaMuted(true), #"{"enabled":true,"type":"setMediaMuted"}"#),
        (.setMediaMuted(false), #"{"enabled":false,"type":"setMediaMuted"}"#),
        (.setLocked(true), #"{"enabled":true,"type":"setLocked"}"#),
        (.setLocked(false), #"{"enabled":false,"type":"setLocked"}"#),
        (.playAudio("a1b2c3d4e5f6", loop: true), #"{"loop":true,"mediaID":"a1b2c3d4e5f6","type":"playAudio"}"#),
        (.setAudioPaused(true), #"{"enabled":true,"type":"setAudioPaused"}"#),
        (.stopAudio(fade: 1.5), #"{"fade":1.5,"type":"stopAudio"}"#),
        (.stopAudio(fade: 0), #"{"fade":0,"type":"stopAudio"}"#),
        (.seekAudio(to: 42.5), #"{"position":42.5,"type":"seekAudio"}"#),
        (
            .setAudioQueue(["a1b2c3d4e5f6", "0f0e0d0c0b0a"]),
            #"{"queue":["a1b2c3d4e5f6","0f0e0d0c0b0a"],"type":"setAudioQueue"}"#
        ),
        (.setAudioQueue([]), #"{"queue":[],"type":"setAudioQueue"}"#),
        (.advanceAudio(playbackID: fixedID(1)), #"{"playbackID":"\#(plan)","type":"advanceAudio"}"#),
        (
            .setLayerMedia(.overlay, "a1b2c3d4e5f6"),
            #"{"layer":"overlay","media":"a1b2c3d4e5f6","type":"setLayerMedia"}"#
        ),
        (.setLayerMedia(.background, nil), #"{"layer":"background","type":"setLayerMedia"}"#),
        (
            .goLive(.media("a1b2c3d4e5f6"), slideIndex: 0, runActions: false),
            #"{"runActions":false,"slideIndex":0,"source":{"mediaID":"a1b2c3d4e5f6","type":"media"},"type":"goLive"}"#
        ),
        (.runMacro(fixedID(1)), #"{"macroID":"\#(plan)","type":"runMacro"}"#),
        (.setAutoAdvancePaused(true), #"{"enabled":true,"type":"setAutoAdvancePaused"}"#),
        (.cancelAutoAdvance, #"{"type":"cancelAutoAdvance"}"#),
        (.mediaDidEnd(playbackID: fixedID(1)), #"{"playbackID":"\#(plan)","type":"mediaDidEnd"}"#),
        (
            .mediaDidEnd(playbackID: fixedID(2), failed: true),
            #"{"failed":true,"playbackID":"\#(item)","type":"mediaDidEnd"}"#
        ),
        (
            .setLayerEndAction(.overlay, .cue("a1b2c3d4e5f6")),
            #"{"endAction":{"mediaID":"a1b2c3d4e5f6","type":"cue"},"layer":"overlay","type":"setLayerEndAction"}"#
        ),
        (.setLayerEndAction(.background, nil), #"{"layer":"background","type":"setLayerEndAction"}"#),
        (
            .setLayerMediaPaused(.background, true),
            #"{"enabled":true,"layer":"background","type":"setLayerMediaPaused"}"#
        ),
        (.setLayerMediaPaused(.clip, false), #"{"enabled":false,"layer":"clip","type":"setLayerMediaPaused"}"#),
        (.seekLayerMedia(.clip, to: 91.5), #"{"layer":"clip","position":91.5,"type":"seekLayerMedia"}"#),
        (.setPageTiming(trackID: fixedID(1)), #"{"trackID":"\#(plan)","type":"setPageTiming"}"#),
        (.setPageTiming(trackID: nil), #"{"type":"setPageTiming"}"#),
        (.resumePageTiming, #"{"type":"resumePageTiming"}"#),
        (.setLedCountdown(slot: 2, style: fixedID(1)), #"{"slot":2,"style":"\#(plan)","type":"setLedCountdown"}"#),
        (.setLedCountdown(slot: nil, style: nil), #"{"type":"setLedCountdown"}"#),
    ]

    @Test("Mỗi case mã hoá đúng chuỗi JSON cố định", arguments: 0..<cases.count)
    func encodesFixedJSON(index: Int) throws {
        let (command, json) = Self.cases[index]
        let data = try ShowCommand.makeEncoder().encode(command)
        #expect(String(decoding: data, as: UTF8.self) == json)
    }

    @Test("Mỗi chuỗi JSON cố định giải mã ra đúng lệnh", arguments: 0..<cases.count)
    func decodesFixedJSON(index: Int) throws {
        let (command, json) = Self.cases[index]
        let decoded = try JSONDecoder().decode(ShowCommand.self, from: Data(json.utf8))
        #expect(decoded == command)
    }

    @Test("Bảng test phủ đủ mọi case lệnh")
    func coversEveryCommand() throws {
        var types = Set<String>()
        for (_, json) in Self.cases {
            let object = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
            types.insert(try #require(object?["type"] as? String))
        }
        let expected: Set<String> = [
            "loadPlan", "selectItem", "goLive", "next", "previous", "clearLayer", "clearAll", "setFreeze",
            "setRehearsal", "contentDidChange", "setLook", "setCaptionsRunning", "setCaptionsPaused",
            "setCaptionsVisible", "setCaptionLanguage", "setCaptionStyle", "updateCaptions", "clearCaptions",
            "setInputLive", "setMediaMuted", "setLocked", "playAudio", "setAudioPaused", "stopAudio", "seekAudio",
            "setAudioQueue", "advanceAudio", "setLayerMedia", "runMacro", "setAutoAdvancePaused", "cancelAutoAdvance",
            "mediaDidEnd", "setLayerEndAction", "setLayerMediaPaused", "seekLayerMedia", "setPageTiming",
            "resumePageTiming", "setLedCountdown",
        ]
        #expect(types == expected)
    }

    @Test("Ba kiểu phụ đề giữ đúng chuỗi JSON (hợp đồng của lệnh)")
    func captionStyleRawValues() {
        #expect(CaptionStyle.allCases.map(\.rawValue) == ["band", "outline", "block", "columns", "overlay"])
    }

    @Test("playAudio thiếu `loop` thì không lặp")
    func playAudioDefaultsLoop() throws {
        let json = #"{"mediaID":"a1b2c3d4e5f6","type":"playAudio"}"#
        let decoded = try JSONDecoder().decode(ShowCommand.self, from: Data(json.utf8))
        #expect(decoded == .playAudio("a1b2c3d4e5f6", loop: false))
    }

    @Test("Loại lệnh lạ thì báo lỗi")
    func unknownTypeFails() {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(ShowCommand.self, from: Data(#"{"type":"explode"}"#.utf8))
        }
    }
}
