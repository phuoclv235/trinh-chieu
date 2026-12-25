import Foundation
import Synchronization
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

    @Test("Chỗ điền là chữ: %@ lần lượt, %N$@ theo số, %% giữ dấu phần trăm")
    func fillsStrings() {
        UIText.setLookup { key in
            ["%@ máy con mất liên lạc": "%@ nodes offline", "Máy %@ còn %@ tệp": "%2$@ files left on %1$@"][key] ?? key
        }
        defer { UIText.setLookup(nil) }
        #expect(UIText.s("%@ máy con mất liên lạc", "3") == "3 nodes offline")
        #expect(UIText.s("Máy %@ còn %@ tệp", "Bục", "12") == "12 files left on Bục")
        #expect(UIText.s("Chưa dịch %@", "x") == "Chưa dịch x")
        #expect(UIText.s("%@%% CPU", "40") == "40% CPU")
        #expect(UIText.s("Thiếu %@ và %@", "a") == "Thiếu a và ")
    }

    @Test("Tra nhiều lần không ăn thêm ngăn xếp (N1: hàm cất trong Mutex bị bọc thêm một lớp mỗi lần tra)")
    func repeatedLookupKeepsStackFlat() throws {
        let key = "n1 kiểm ngăn xếp"
        let addresses = Mutex<[UInt]>([])
        UIText.setLookup { asked in
            var marker = 0
            let address = withUnsafeMutablePointer(to: &marker) { UInt(bitPattern: $0) }
            if asked == key { addresses.withLock { $0.append(address) } }
            return asked
        }
        defer { UIText.setLookup(nil) }
        for _ in 0..<2_000 {
            _ = UIText.t(key)
        }
        let seen = addresses.withLock { $0 }
        let first = try #require(seen.first)
        let last = try #require(seen.last)
        #expect(seen.count == 2_000)
        #expect(max(first, last) - min(first, last) < 1_024)
    }
}
