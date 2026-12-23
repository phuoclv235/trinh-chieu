import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Trình soạn khối màn nhắc (TB.7)")
@MainActor struct StageBlockEditorTests {
    private let canvas = PixelSize(width: 1920, height: 1080)

    @Test("Kéo thân dời khối, không ra ngoài khung vẽ")
    func move() {
        let frame = UnitRect(x: 0.1, y: 0.1, width: 0.3, height: 0.2)
        let moved = StageBlockText.moved(frame, dx: 192, dy: 108, canvas: canvas)
        #expect(abs(moved.x - 0.2) < 0.0001 && abs(moved.y - 0.2) < 0.0001)
        #expect(moved.width == frame.width && moved.height == frame.height)
        let far = StageBlockText.moved(frame, dx: 10_000, dy: -10_000, canvas: canvas)
        #expect(abs(far.x - 0.7) < 0.0001 && far.y == 0)
    }

    @Test("Kéo góc đổi cỡ, góc trên trái đứng yên, cỡ tối thiểu 5%")
    func resize() {
        let frame = UnitRect(x: 0.5, y: 0.5, width: 0.2, height: 0.2)
        let bigger = StageBlockText.resized(frame, dx: 1920, dy: 1080, canvas: canvas)
        #expect(bigger.x == 0.5 && bigger.y == 0.5)
        #expect(abs(bigger.width - 0.5) < 0.0001 && abs(bigger.height - 0.5) < 0.0001)
        let tiny = StageBlockText.resized(frame, dx: -1920, dy: -1080, canvas: canvas)
        #expect(abs(tiny.width - 0.05) < 0.0001 && abs(tiny.height - 0.05) < 0.0001)
    }

    @Test("Ô số điểm ảnh đổi về tỉ lệ khung vẽ")
    func pixelFields() {
        let unit = StageBlockText.unit(PixelRect(x: 960, y: 540, width: 480, height: 270), canvas: canvas)
        #expect(unit == UnitRect(x: 0.5, y: 0.5, width: 0.25, height: 0.25))
    }

    @Test("Chữ mẫu: câu mẫu khi chưa có trang, chữ trang kế và ghi chú khi có")
    func samples() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let empty = StageBlockText.samples(
            sequence: nil, index: nil, now: Date(timeIntervalSince1970: 3661), timeZone: utc)
        #expect(empty[.clock] == "01:01:01")
        #expect(empty[.next] == "Chữ của trang kế tiếp")

        let first = Slide(notes: "Đọc chậm")
        let second = Slide()
        let sequence = SlideSequence(
            source: .presentation(id: UUID(), arrangementID: nil), title: "Thánh ca 1",
            slides: [
                SequencedSlide(slide: first, groupID: UUID(), groupLabel: nil, indexInGroup: 0, presentationID: UUID()),
                SequencedSlide(
                    slide: second, groupID: UUID(), groupLabel: nil, indexInGroup: 1, presentationID: UUID()),
            ])
        let live = StageBlockText.samples(sequence: sequence, index: 0, now: Date(), timeZone: utc)
        #expect(live[.title] == "Thánh ca 1")
        #expect(live[.notes] == "Đọc chậm")
        #expect(live[.next] == "Trang kế không có chữ")
        let last = StageBlockText.samples(sequence: sequence, index: 1, now: Date(), timeZone: utc)
        #expect(last[.next] == "Hết bài")
        #expect(last[.notes] == "Trang này chưa có ghi chú")
    }

    @Test("Cảnh báo khối thiếu chỉ khi Cảnh đã có khối")
    func warnings() {
        var look = OutputLook.fullScreen(canvas: canvas).duplicated(name: "Người hướng dẫn")
        #expect(StageBlockText.warnings(look).isEmpty)
        LookEditing.addStageBlock(.next, to: &look)
        #expect(StageBlockText.warnings(look) == [StageBlockText.countdownMissing, StageBlockText.clipMissing])
        LookEditing.addDefaultStageBlocks(to: &look)
        #expect(StageBlockText.warnings(look).isEmpty)
    }
}
