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
}
