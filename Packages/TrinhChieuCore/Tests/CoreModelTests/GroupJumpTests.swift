import Foundation
import Testing

@testable import CoreModel

@Suite("Phím theo đoạn")
struct GroupJumpTests {
    /// Thứ tự hát: Câu 1 (2 trang) · ĐK (2) · Câu 2 (2) · ĐK (2) · Cầu nối (1) · ĐK (2) · Kết (1).
    static func song(disabledBridge: Bool = false) -> SlideSequence {
        let verse1 = (GroupLabel(kind: .verse, number: 1), 2)
        let chorus = (GroupLabel(kind: .chorus), 2)
        let verse2 = (GroupLabel(kind: .verse, number: 2), 2)
        let bridge = (GroupLabel(kind: .bridge), 1)
        let ending = (GroupLabel(kind: .ending), 1)
        var slides: [SequencedSlide] = []
        for (label, count) in [verse1, chorus, verse2, chorus, bridge, chorus, ending] {
            for index in 0..<count {
                let enabled = !(disabledBridge && label.kind == .bridge)
                slides.append(
                    SequencedSlide(
                        slide: Slide(enabled: enabled), groupID: UUID(), groupLabel: label, indexInGroup: index,
                        presentationID: nil))
            }
        }
        let source = LiveSource.scripture(translation: "vi1925", reference: "Thi 23")
        return SlideSequence(source: source, title: "Mẫu", slides: slides)
    }

    @Test("C đi tới lần Điệp khúc kế tiếp theo thứ tự hát, hết thì quay về lần đầu")
    func chorusCycles() {
        let song = Self.song()
        #expect(song.groupJumpTarget(.chorus, from: nil) == 2)
        #expect(song.groupJumpTarget(.chorus, from: 0) == 2)
        #expect(song.groupJumpTarget(.chorus, from: 2) == 6)
        #expect(song.groupJumpTarget(.chorus, from: 3) == 6)
        #expect(song.groupJumpTarget(.chorus, from: 6) == 9)
        #expect(song.groupJumpTarget(.chorus, from: 11) == 2)
    }

    @Test("V tới câu kế tiếp; B, E tới Cầu nối, Kết")
    func otherKinds() {
        let song = Self.song()
        #expect(song.groupJumpTarget(.verse, from: 2) == 4)
        #expect(song.groupJumpTarget(.verse, from: 5) == 0)
        #expect(song.groupJumpTarget(.bridge, from: 0) == 8)
        #expect(song.groupJumpTarget(.ending, from: 0) == 11)
    }

    @Test("Bài không có đoạn, hay đoạn chỉ có trang tắt: không nhảy")
    func missing() {
        #expect(Self.song().groupJumpTarget(.prechorus, from: 0) == nil)
        #expect(Self.song(disabledBridge: true).groupJumpTarget(.bridge, from: 0) == nil)
    }

    @Test("Hành động mới mã hoá và giải mã đúng, có phím mặc định")
    func actionCoding() throws {
        let action = ControlAction.goToGroup(.chorus)
        let data = try JSONEncoder().encode(action)
        #expect(String(decoding: data, as: UTF8.self).contains("\"group\":\"chorus\""))
        #expect(try JSONDecoder().decode(ControlAction.self, from: data) == action)
        #expect(KeyBindingResolver.action(for: KeyChord(KeyCode.c, [])) == .goToGroup(.chorus))
        #expect(KeyBindingResolver.action(for: KeyChord(KeyCode.c, []), typing: true) == nil)
        #expect(action.isRemoteSafe)
    }
}
