import Foundation
import LibraryStore
import Testing

@testable import TrinhChieu

@Suite("Hộp xác nhận xoá media (2026-12-20)")
struct MediaDeleteTextTests {
    @Test("Không nơi nào dùng: nói rõ, kèm cách lấy lại")
    func unused() {
        let text = MediaDeleteText.message(references: [])
        #expect(text.hasPrefix("Không nơi nào đang dùng media này."))
        #expect(text.contains("⌘Z"))
    }

    @Test("Đang dùng: tối đa 3 tên, bỏ trùng, còn lại đếm")
    func used() {
        let references = ["Chúa Nhật", "Bài A", "Chúa Nhật", "Bài B", "Bài C", "Bài D"].map {
            MediaReference(owner: .presentation, title: $0)
        }
        let text = MediaDeleteText.message(references: references)
        #expect(text.hasPrefix("Đang dùng ở: Chúa Nhật, Bài A, Bài B và 2 chỗ khác."))
        #expect(MediaDeleteText.title("logo.png") == "Xoá “logo.png” khỏi thư viện?")
    }
}
