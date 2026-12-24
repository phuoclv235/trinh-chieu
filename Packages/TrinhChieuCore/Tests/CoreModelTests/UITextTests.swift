import Foundation
import Testing

@testable import CoreModel

@Suite("Chữ giao diện ở lõi", .serialized)
struct UITextTests {
    @Test("Chưa gắn bộ tra thì trả nguyên câu tiếng Việt")
    func noLookup() {
        UIText.setLookup(nil)
        #expect(UIText.t("Màn LED chưa cắm") == "Màn LED chưa cắm")
        #expect(UIText.f("Còn %lld phút", 5) == "Còn 5 phút")
    }

    @Test("Có bộ tra thì dùng bản dịch, câu chưa dịch giữ tiếng Việt")
    func withLookup() {
        UIText.setLookup { key in
            ["Màn LED chưa cắm": "LED wall not connected", "Còn %lld phút": "%lld minutes left"][key] ?? key
        }
        defer { UIText.setLookup(nil) }
        #expect(UIText.t("Màn LED chưa cắm") == "LED wall not connected")
        #expect(UIText.t("Chưa dịch") == "Chưa dịch")
        #expect(UIText.f("Còn %lld phút", 3) == "3 minutes left")
    }

    @Test("Bản dịch rỗng hay lệch chỗ điền thì dùng mẫu tiếng Việt")
    func badTranslation() {
        UIText.setLookup { key in
            ["Trống": "", "Mục %@ còn %lld trang": "Item %@ has pages"][key] ?? key
        }
        defer { UIText.setLookup(nil) }
        #expect(UIText.t("Trống") == "Trống")
        #expect(UIText.f("Mục %@ còn %lld trang", "Chào mừng", 2) == "Mục Chào mừng còn 2 trang")
    }

    @Test("Đếm chỗ điền, bỏ %%")
    func countPlaceholders() {
        #expect(UIText.placeholderCount("100%% xong") == 0)
        #expect(UIText.placeholderCount("%1$@ và %2$lld") == 2)
        #expect(UIText.placeholderCount("%.1f giây") == 1)
    }
}
