import Testing

@testable import CoreModel

@Suite("Ô gõ số trang")
struct SlideNumberEntryTests {
    @Test("Gõ 2, 3 rồi ↩ lên trang 23 (chỉ số 22), ô đóng")
    func goesToTypedSlide() {
        var entry = SlideNumberEntry()
        let r1 = entry.type(2, at: 0)
        #expect(r1)
        let r2 = entry.type(3, at: 0.5)
        #expect(r2)
        #expect(entry.number == 23)
        let r3 = entry.commit(slideCount: 40, at: 1)
        #expect(r3 == .go(index: 22))
        #expect(!entry.isActive)
    }

    @Test("Số vượt số trang báo không có trang, không lên màn")
    func outOfRange() {
        var entry = SlideNumberEntry()
        entry.type(4, at: 0)
        entry.type(5, at: 0)
        let r4 = entry.commit(slideCount: 40, at: 0)
        #expect(r4 == .outOfRange(number: 45))
        #expect(!entry.isActive)
    }

    @Test("↩ khi ô trống không thuộc ô gõ số")
    func emptyCommit() {
        var entry = SlideNumberEntry()
        let r5 = entry.commit(slideCount: 10, at: 0)
        #expect(r5 == .empty)
    }

    @Test("Số 0 đứng đầu bị bỏ, số 0 sau vẫn nhận")
    func leadingZero() {
        var entry = SlideNumberEntry()
        let r6 = entry.type(0, at: 0)
        #expect(!r6)
        #expect(!entry.isActive)
        entry.type(1, at: 0)
        entry.type(0, at: 0)
        #expect(entry.number == 10)
    }

    @Test("Quá ba chữ số thì bỏ chữ số đầu")
    func maxDigits() {
        var entry = SlideNumberEntry()
        for digit in [1, 2, 3, 4] { entry.type(digit, at: 0) }
        #expect(entry.digits == "234")
    }

    @Test("Không gõ quá hạn thì ↩ sau đó không lên màn, số mới bắt đầu lại")
    func idleTimeout() {
        var entry = SlideNumberEntry()
        entry.type(5, at: 0)
        #expect(!entry.isExpired(at: SlideNumberEntry.idleTimeout - 0.1))
        #expect(entry.isExpired(at: SlideNumberEntry.idleTimeout))
        entry.type(7, at: 10)
        #expect(entry.number == 7)
        var stale = SlideNumberEntry()
        stale.type(3, at: 0)
        let r7 = stale.commit(slideCount: 10, at: 9)
        #expect(r7 == .empty)
    }

    @Test("⌫ xoá số cuối, hết số thì ô đóng; chữ số lạ không nhận")
    func deleteAndInvalid() {
        var entry = SlideNumberEntry()
        entry.type(1, at: 0)
        entry.type(2, at: 0)
        entry.deleteLast(at: 1)
        #expect(entry.number == 1)
        entry.deleteLast(at: 1)
        #expect(!entry.isActive)
        let r8 = entry.type(12, at: 0)
        #expect(!r8)
    }
}
