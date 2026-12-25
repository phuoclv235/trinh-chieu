import CoreModel
import Foundation
import Testing

/// Dò lỗi 25/12, T6: trang mới tạo theo trang khác chép luôn hành động của trang mẫu (phát lại nhạc, tự nhảy trang).
@Suite("Trang mới theo bố cục trang khác")
struct SlideBlankTests {
    @Test("Không chép hành động; nhân đôi trang thì vẫn giữ")
    func dropsActions() {
        var template = Slide(elements: [.text(TextElement(slot: .body, text: "Lời"))])
        _ = template.setActions([
            .playAudio(MediaID("a1b2c3d4e5f6"), loop: false), .autoAdvance(after: 5, then: .next),
        ])
        #expect(template.actions.count == 2)
        let blank = Slide.blank(like: template)
        #expect(blank.actions.isEmpty)
        #expect(blank.autoAdvance == nil)
        #expect(blank.elements.count == 1)
        #expect(template.copyWithNewIDs().actions == template.actions)
    }
}
