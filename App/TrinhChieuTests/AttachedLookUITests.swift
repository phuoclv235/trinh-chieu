import CoreModel
import Foundation
import LibraryStore
import Testing

@testable import TrinhChieu

@Suite("Cảnh đi kèm trên Mac (T1.31)")
@MainActor struct AttachedLookUITests {
    @Test("Nhãn khi kéo nói đúng việc sắp xảy ra")
    func hints() {
        #expect(AttachedLookText.hint(look: "Lời dưới", kind: .song) == "Gắn Cảnh “Lời dưới” cho cả bài")
        #expect(AttachedLookText.hint(look: "Lời dưới", kind: .deck) == "Gắn Cảnh “Lời dưới” cho cả bộ")
        #expect(AttachedLookText.hint(look: "Clip nhỏ", kind: .clip) == "Gắn Cảnh “Clip nhỏ” cho clip này")
        #expect(AttachedLookText.hint(look: "Clip nhỏ", kind: .photo) == "Gắn Cảnh “Clip nhỏ” cho ảnh này")
        #expect(AttachedLookText.tileHint(count: 1) == "Gắn vào Cảnh này")
        #expect(AttachedLookText.tileHint(count: 3) == "Gắn 3 mục vào Cảnh này")
    }

    @Test("Lời báo: gắn một, gắn nhiều, đang trên màn, gỡ")
    func notices() {
        func notice(_ look: String?, count: Int = 1, waits: Bool = false) -> String {
            AttachedLookText.notice(look: look, kind: .clip, name: "Trại hè", count: count, waits: waits)
        }
        #expect(notice("Clip nhỏ") == "Đã gắn Cảnh “Clip nhỏ” cho clip Trại hè")
        #expect(notice("Clip nhỏ", count: 3) == "Đã gắn 3 mục vào Cảnh “Clip nhỏ”")
        #expect(notice("Clip nhỏ", waits: true) == "Đã gắn Cảnh “Clip nhỏ”. Áp dụng từ lần chiếu sau.")
        #expect(notice(nil) == "Đã gỡ Cảnh đi kèm của clip Trại hè")
        #expect(notice(nil, count: 2) == "Đã gỡ Cảnh đi kèm của 2 mục")
    }

    @Test("Hộp xoá Cảnh nêu nơi đang dùng, tối đa ba tên")
    func deleteNote() {
        #expect(AttachedLookText.deleteNote(AttachedLookUsers()) == nil)
        let few = AttachedLookText.deleteNote(AttachedLookUsers(presentations: ["Bài A"], media: ["clip.mp4"]))
        #expect(few?.contains("Bài A, clip.mp4.") == true)
        let many = AttachedLookText.deleteNote(AttachedLookUsers(presentations: ["A", "B", "C", "D", "E"]))
        #expect(many?.contains("A, B, C và 2 mục khác") == true)
    }

    @Test("Mã kéo: chỗ nhận media chỉ lấy media; mã trang đọc lại đúng")
    func dragPayloads() {
        let look = AppEnvironment.lookDragPrefix + UUID().uuidString
        let song = LibraryDrag.presentationPrefix + UUID().uuidString
        let payloads = ["aaaaaaaaaaaa", LibraryDrag.prefix + "media:bbbbbbbbbbbb", look, song, ""]
        #expect(LibraryDrag.mediaIDs(in: payloads) == [MediaID("aaaaaaaaaaaa"), MediaID("bbbbbbbbbbbb")])

        let presentationID = UUID()
        let slideID = UUID()
        let slide = LibraryDrag.slide(
            from: LibraryDrag.slidePayload(presentationID: presentationID, slideID: slideID))
        #expect(slide?.presentationID == presentationID)
        #expect(slide?.slideID == slideID)
        #expect(LibraryDrag.slide(from: song) == nil)
        #expect(LibraryDrag.slide(from: LibraryDrag.prefix + "slide:hong|hong") == nil)
    }

    @Test("Nút Cảnh sẽ được trả về: chỉ khi Cảnh đang chiếu còn là Cảnh đi kèm")
    func awaitingReturn() {
        let before = UUID()
        let attached = UUID()
        var state = ShowState()
        #expect(AppEnvironment.lookAwaitingReturn(state) == nil)
        state.looks[.program] = attached
        state.attachedLooks = [
            AttachedLookRestore(owner: .layer(.clip), previousLookID: before, lookID: attached)
        ]
        #expect(AppEnvironment.lookAwaitingReturn(state) == before)
        state.attachedLooks[0].previousLookID = nil
        #expect(AppEnvironment.lookAwaitingReturn(state) == OutputLook.fullScreenID)
        // Người trực bấm Cảnh khác: không còn gì để trả.
        state.looks[.program] = UUID()
        #expect(AppEnvironment.lookAwaitingReturn(state) == nil)
    }
}
