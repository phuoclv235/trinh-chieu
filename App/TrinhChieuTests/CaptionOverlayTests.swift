import Testing

@testable import TrinhChieu

/// Ghép dòng cũ với dòng mới của lớp hiệu ứng phụ đề: dòng rời khung, dòng mới vào, dòng bị bộ dịch sửa.
@MainActor
@Suite("Lớp hiệu ứng phụ đề: ghép dòng")
struct CaptionOverlayTests {
    @Test("Dòng mới vào dưới, dòng trên cùng rời khung")
    func pushUp() {
        #expect(CaptionOverlay.alignment(old: ["A", "B", "C"], new: ["B", "C", "D"]) == 1)
        #expect(CaptionOverlay.alignment(old: ["A", "B"], new: ["A", "B", "C"]) == 0)
    }

    @Test("Bộ dịch sửa dòng cuối: giữ chỗ để xoá ngược rồi gõ lại")
    func revisionKeepsSlot() {
        #expect(CaptionOverlay.alignment(old: ["A", "B"], new: ["A", "B sửa"]) == 0)
        #expect(CaptionOverlay.alignment(old: ["A", "B", "C"], new: ["B", "C sửa", "D"]) == 1)
    }

    @Test("Cột thay hẳn hoặc rỗng: mọi dòng cũ rời khung")
    func replacedColumn() {
        #expect(CaptionOverlay.alignment(old: ["A", "B"], new: ["X", "Y"]) == 2)
        #expect(CaptionOverlay.alignment(old: ["A", "B"], new: []) == 2)
        #expect(CaptionOverlay.alignment(old: [], new: ["A"]) == 0)
    }
}
