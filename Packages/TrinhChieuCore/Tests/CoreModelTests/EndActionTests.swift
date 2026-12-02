import Foundation
import Testing

@testable import CoreModel

@Suite("Khi phát hết (T1.19): định dạng tệp và mặc định gợi ý")
struct EndActionTests {
    static let created = Date(timeIntervalSince1970: 1_764_151_200)

    static func video(
        _ id: MediaID = "abcdef012345", duration: Double? = 20, endAction: EndAction? = nil, hasAudio: Bool? = nil
    ) -> MediaAssetInfo {
        MediaAssetInfo(
            id: id, kind: .video, originalName: "Nen.mp4", fileExtension: "mp4", byteCount: 2048, pixelSize: .fullHD,
            duration: duration, tags: ["nền"], importedAt: created, endAction: endAction, hasAudio: hasAudio)
    }

    @Test("Khứ hồi bốn chế độ; JSON có khoá phân biệt type")
    func roundTrip() throws {
        let all: [EndAction] = [.loop, .hold, .clear, .cue("fedcba987654")]
        for action in all {
            let data = try DocumentCoding.encode(action)
            #expect(try DocumentCoding.decode(EndAction.self, from: data) == action)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        #expect(String(decoding: try encoder.encode(EndAction.loop), as: UTF8.self) == #"{"type":"loop"}"#)
        #expect(String(decoding: try encoder.encode(EndAction.hold), as: UTF8.self) == #"{"type":"hold"}"#)
        #expect(String(decoding: try encoder.encode(EndAction.clear), as: UTF8.self) == #"{"type":"clear"}"#)
        let cue = String(decoding: try encoder.encode(EndAction.cue("fedcba987654")), as: UTF8.self)
        #expect(cue == #"{"mediaID":"fedcba987654","type":"cue"}"#)
        #expect(EndAction.cue("fedcba987654").cueTarget == "fedcba987654")
        #expect(EndAction.loop.cueTarget == nil)
    }

    @Test("Media có hai trường mới: khứ hồi giữ nguyên")
    func mediaWithFields() throws {
        let info = Self.video(endAction: .cue("fedcba987654"), hasAudio: true)
        let data = try DocumentCoding.encode(info)
        let decoded = try DocumentCoding.decode(MediaAssetInfo.self, from: data)
        #expect(decoded == info)
        #expect(decoded.endAction == .cue("fedcba987654"))
        #expect(decoded.hasAudio == true)
        #expect(try DocumentCoding.encode(decoded) == data)
    }

    @Test("Tệp media cũ (không có hai trường): đọc ra nil, ghi lại y nguyên từng byte")
    func oldMediaUnchanged() throws {
        let json = #"""
            {"schemaVersion":1,"id":"abcdef012345","kind":"video","originalName":"Nen.mp4","fileExtension":"mp4",
             "byteCount":2048,"duration":20,"tags":["nền"],"importedAt":"2025-11-26T10:00:00Z",
             "origin":{"kind":"copied"}}
            """#
        let info = try DocumentCoding.decode(MediaAssetInfo.self, from: Data(json.utf8))
        #expect(info.endAction == nil)
        #expect(info.hasAudio == nil)
        #expect(info.effectiveEndAction == .loop)
        let encoded = try DocumentCoding.encode(info)
        let text = String(decoding: encoded, as: UTF8.self)
        #expect(!text.contains("endAction"))
        #expect(!text.contains("hasAudio"))
        // Bản ghi bởi Hệ thống trước T1.19 (cùng bộ mã hoá, cùng trường) giữ nguyên từng byte khi đọc rồi ghi lại.
        let reread = try DocumentCoding.decode(MediaAssetInfo.self, from: encoded)
        #expect(try DocumentCoding.encode(reread) == encoded)
        #expect(reread == info)
    }

    @Test("Giá trị lạ hoặc hỏng: endAction và hasAudio thành nil, tệp media vẫn đọc")
    func tolerantDecoding() throws {
        let unknownType = #"""
            {"schemaVersion":1,"id":"abcdef012345","kind":"video","originalName":"A.mp4","fileExtension":"mp4",
             "tags":[],"importedAt":"2025-11-26T10:00:00Z","origin":{"kind":"copied"},
             "endAction":{"type":"pingPong","times":3},"hasAudio":"có"}
            """#
        let info = try DocumentCoding.decode(MediaAssetInfo.self, from: Data(unknownType.utf8))
        #expect(info.endAction == nil)
        #expect(info.hasAudio == nil)
        #expect(info.originalName == "A.mp4")
        let missingTarget = #"""
            {"schemaVersion":1,"id":"abcdef012345","kind":"video","originalName":"A.mp4","fileExtension":"mp4",
             "tags":[],"importedAt":"2025-11-26T10:00:00Z","origin":{"kind":"copied"},"endAction":{"type":"cue"}}
            """#
        #expect(try DocumentCoding.decode(MediaAssetInfo.self, from: Data(missingTarget.utf8)).endAction == nil)
        let notObject = #"""
            {"schemaVersion":1,"id":"abcdef012345","kind":"video","originalName":"A.mp4","fileExtension":"mp4",
             "tags":[],"importedAt":"2025-11-26T10:00:00Z","origin":{"kind":"copied"},"endAction":17}
            """#
        #expect(try DocumentCoding.decode(MediaAssetInfo.self, from: Data(notObject.utf8)).endAction == nil)
    }

    @Test("Phát tiếp trỏ về chính nó là Lặp, cả khi đọc tệp lẫn khi tạo")
    func selfCueIsLoop() throws {
        let made = Self.video(endAction: .cue("abcdef012345"))
        #expect(made.endAction == .loop)
        let json = #"""
            {"schemaVersion":1,"id":"abcdef012345","kind":"video","originalName":"A.mp4","fileExtension":"mp4",
             "tags":[],"importedAt":"2025-11-26T10:00:00Z","origin":{"kind":"copied"},
             "endAction":{"type":"cue","mediaID":"abcdef012345"}}
            """#
        let decoded = try DocumentCoding.decode(MediaAssetInfo.self, from: Data(json.utf8))
        #expect(decoded.endAction == .loop)
        var edited = Self.video()
        edited.endAction = .cue("abcdef012345")
        #expect(edited.effectiveEndAction == .loop)
        #expect(EndAction.cue("abcdef012345").normalized(for: "fedcba987654") == .cue("abcdef012345"))
    }

    @Test("Mặc định gợi ý: có tiếng hoặc dài hơn 90 giây thì dừng ở khung cuối, còn lại lặp")
    func suggestedDefaults() {
        let limit = EndAction.backgroundLoopMaxDuration
        #expect(limit == 90)
        #expect(EndAction.suggested(kind: .video, duration: 30, hasAudio: true) == .hold)
        #expect(EndAction.suggested(kind: .video, duration: nil, hasAudio: true) == .hold)
        #expect(EndAction.suggested(kind: .video, duration: 300, hasAudio: false) == .hold)
        #expect(EndAction.suggested(kind: .video, duration: limit + 0.5, hasAudio: nil) == .hold)
        #expect(EndAction.suggested(kind: .video, duration: limit, hasAudio: false) == .loop)
        #expect(EndAction.suggested(kind: .video, duration: 20, hasAudio: false) == .loop)
        #expect(EndAction.suggested(kind: .video, duration: 20, hasAudio: nil) == .loop)
        #expect(EndAction.suggested(kind: .video, duration: nil, hasAudio: nil) == .loop)
        #expect(EndAction.suggested(kind: .video, duration: nil, hasAudio: false) == .loop)
        // Thời lượng không dùng được (vô hạn, âm, không phải số) coi như chưa biết.
        #expect(EndAction.suggested(kind: .video, duration: .infinity, hasAudio: nil) == .loop)
        #expect(EndAction.suggested(kind: .video, duration: -5, hasAudio: false) == .loop)
        #expect(EndAction.suggested(kind: .video, duration: .nan, hasAudio: nil) == .loop)
        #expect(EndAction.suggested(kind: .image, duration: nil, hasAudio: nil) == .hold)
        #expect(Self.video(duration: 120).effectiveEndAction == .hold)
        #expect(Self.video(duration: 120, endAction: .loop).effectiveEndAction == .loop)
        #expect(Self.video(duration: 10, hasAudio: true).effectiveEndAction == .hold)
    }

    @Test("Tự sang trang khi video hết: khứ hồi; chỉ ghi onMediaEnd khi bật; thiếu là tắt")
    func autoAdvanceOnMediaEnd() throws {
        let onEnd = Slide(id: fixedID(1), actions: [.autoAdvance(after: 600, then: .next, onMediaEnd: true)])
        let data = try DocumentCoding.encode(onEnd)
        #expect(String(decoding: data, as: UTF8.self).contains("onMediaEnd"))
        let decoded = try DocumentCoding.decode(Slide.self, from: data)
        #expect(decoded == onEnd)
        #expect(decoded.advancesOnMediaEnd)
        #expect(decoded.autoAdvance?.after == 600)

        let plain = Slide(id: fixedID(2), actions: [.autoAdvance(after: 8, then: .next)])
        let plainData = try DocumentCoding.encode(plain)
        #expect(!String(decoding: plainData, as: UTF8.self).contains("onMediaEnd"))
        #expect(!plain.advancesOnMediaEnd)
        #expect(Slide(id: fixedID(3)).advancesOnMediaEnd == false)

        let json = #"""
            {"id":"00000000-0000-4000-8000-000000000001","enabled":true,"notes":"","background":{"kind":"none"},
             "elements":[],"actions":[{"type":"autoAdvance","after":5,"onMediaEnd":"có"}]}
            """#
        let tolerant = try DocumentCoding.decode(Slide.self, from: Data(json.utf8))
        #expect(tolerant.actions == [.autoAdvance(after: 5, then: .next, onMediaEnd: false)])

        let clamped = SlideAction.autoAdvance(after: 1e9, then: .firstSlideOfItem, onMediaEnd: true).validated
        #expect(clamped == .autoAdvance(after: 3_600, then: .firstSlideOfItem, onMediaEnd: true))
        #expect(SlideAction.autoAdvance(after: 5, then: .next, onMediaEnd: true).command() == nil)
        let macro = Macro(name: "x", steps: [.autoAdvance(after: 5, then: .next, onMediaEnd: true), .startTimer(1)])
        #expect(macro.steps == [.startTimer(1)])
    }

    @Test("Nguồn nội dung trả thông tin media; nguồn không giữ thông tin trả nil")
    @MainActor func providerMediaInfo() {
        let provider = InMemoryContentProvider()
        #expect(provider.mediaInfo("abcdef012345") == nil)
        provider.mediaInfos["abcdef012345"] = Self.video(endAction: .clear)
        #expect(provider.mediaInfo("abcdef012345")?.endAction == .clear)
    }
}
