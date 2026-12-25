import Synchronization
import Testing

@testable import SettingsTransfer

@Suite("Chữ giao diện của Xuất / Nhập cấu hình (TQ.1)")
struct SettingsTransferUITextTests {
    @Test("Chưa gắn bộ tra: trả câu tiếng Việt, điền %@ lần lượt, %% thành %")
    func fillsWithoutLookup() {
        #expect(SettingsTransferUIText.fill("Đèn %@ ở kênh %@", ["3", "12"]) == "Đèn 3 ở kênh 12")
        #expect(SettingsTransferUIText.fill("Mức %@%%", ["80"]) == "Mức 80%")
        #expect(SettingsTransferUIText.fill("Thiếu %@ và %@", ["1"]) == "Thiếu 1 và ")
        #expect(SettingsTransferUIText.fill("Không có chỗ điền", []) == "Không có chỗ điền")
    }

    @Test("Tra nhiều lần không ăn thêm ngăn xếp (N1: hàm cất trong Mutex bị bọc thêm một lớp mỗi lần tra)")
    func repeatedLookupKeepsStackFlat() throws {
        let key = "n1 kiểm ngăn xếp"
        let addresses = Mutex<[UInt]>([])
        // Suite khác chạy song song cũng tra qua bộ này: phải điền chữ y như khi chưa gắn bộ tra.
        SettingsTransferUIText.setLookup { asked, arguments in
            var marker = 0
            let address = withUnsafeMutablePointer(to: &marker) { UInt(bitPattern: $0) }
            if asked == key { addresses.withLock { $0.append(address) } }
            return SettingsTransferUIText.fill(asked, arguments)
        }
        defer { SettingsTransferUIText.setLookup(nil) }
        for _ in 0..<2_000 {
            _ = SettingsTransferUIText.t(key)
        }
        let seen = addresses.withLock { $0 }
        let first = try #require(seen.first)
        let last = try #require(seen.last)
        #expect(seen.count == 2_000)
        #expect(max(first, last) - min(first, last) < 1_024)
    }
}
