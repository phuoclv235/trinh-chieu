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

    @Test("Các phần của một câu nối lại; câu đã kết thúc thì sang đoạn mới")
    func joinsSentenceParts() {
        #expect(
            CaptionOverlay.sentences(["Today the church gathers to", "worship the Lord.", "Amen."])
                == ["Today the church gathers to worship the Lord.", "Amen."])
        #expect(CaptionOverlay.sentences(["He said “yes.”", "Then"]) == ["He said “yes.”", "Then"])
    }

    @Test("Phần đầu câu rời bộ ghép: chỗ cũ vẫn hiện đủ câu, phần mới nối tiếp")
    func continuationKeepsWholeSentence() {
        let old = "Today the church gathers to worship the Lord"
        #expect(CaptionOverlay.continuation(old: old, new: "worship the Lord") == old)
        #expect(
            CaptionOverlay.continuation(old: old, new: "to worship the Lord and hear")
                == "Today the church gathers to worship the Lord and hear")
        #expect(CaptionOverlay.continuation(old: "Amen.", new: "Hallelujah.") == nil)
        #expect(CaptionOverlay.alignment(old: [old], new: ["worship the Lord in John 3:16."]) == 0)
    }
}
