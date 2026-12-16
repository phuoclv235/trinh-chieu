import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Bảng bấm nhanh trên Mac (TD.7 PR 2)")
struct QuickBoardUITests {
    @Test("Dời ô: kẹp vào danh sách, ô lạ giữ nguyên")
    func moving() {
        let items = (0..<4).map { _ in QuickItem(target: .macro(UUID())) }
        let order = { (id: UUID, index: Int) -> [Int] in
            QuickBoardEdit.moving(items, id: id, to: index).compactMap { moved in
                items.firstIndex { $0.id == moved.id }
            }
        }
        #expect(order(items[0].id, 2) == [1, 2, 0, 3])
        #expect(order(items[3].id, 0) == [3, 0, 1, 2])
        #expect(order(items[1].id, 99) == [0, 2, 3, 1])
        #expect(order(items[1].id, -3) == [1, 0, 2, 3])
        #expect(order(UUID(), 0) == [0, 1, 2, 3])
    }

    @Test("Chuỗi kéo của ô: quick:<mã>; mã media trần không phải ô")
    func dragValue() {
        let id = UUID()
        #expect(QuickBoardEdit.itemID(fromDragValue: QuickBoardEdit.dragValue(for: id)) == id)
        #expect(QuickBoardEdit.itemID(fromDragValue: "0123456789ab") == nil)
        #expect(QuickBoardEdit.itemID(fromDragValue: "quick:không-phải-mã") == nil)
    }

    @Test("Cùng đích: media so theo media ở mọi lớp, đích khác so đúng")
    func sameTarget() {
        let media = MediaID("0123456789ab")
        #expect(QuickBoardEdit.sameTarget(.media(media, layer: .background), .media(media, layer: .overlay)))
        let other = MediaID("x")
        #expect(!QuickBoardEdit.sameTarget(.media(media, layer: .background), .media(other, layer: .background)))
        let document = UUID()
        #expect(QuickBoardEdit.sameTarget(.document(document), .document(document)))
        #expect(!QuickBoardEdit.sameTarget(.document(document), .slide(document: document, slideID: UUID())))
    }

    @Test("Nút mở rộng và hàng chín ô")
    func expandAndRows() {
        #expect(QuickBoardEdit.expandTitle(expanded: false, count: 18) == "Mở rộng · 18 ô")
        #expect(QuickBoardEdit.expandTitle(expanded: true, count: 18) == "Thu gọn về một hàng")
        #expect(QuickBoardEdit.rows(Array(0..<27)).map(\.count) == [9, 9, 9])
        #expect(QuickBoardEdit.rows(Array(0..<10)).map(\.count) == [9, 1])
        #expect(QuickBoardEdit.rows([Int]()).isEmpty)
    }

    @Test("Cỡ ô Bảng bấm nhanh: Nhỏ, Vừa (T1.25)")
    func boardSizes() {
        // T1.25: hai cỡ, mặc định Vừa có tên; Lớn hai hàng đã bỏ.
        #expect(QuickBoardSize.allCases == [.small, .medium])
        #expect(QuickBoardSize(rawValue: "large") == nil)
        #expect(QuickBoardSize.medium.showsName)
        #expect(!QuickBoardSize.small.showsName)
    }

    @Test("Nhãn loại ô ở chú giải: media không có, trang, bài, thao tác có")
    func kindLabel() {
        #expect(QuickBoardEdit.kindLabel(.media(MediaID("a"), layer: .background)) == nil)
        #expect(QuickBoardEdit.kindLabel(.slide(document: UUID(), slideID: UUID())) == "Trang")
        #expect(QuickBoardEdit.kindLabel(.document(UUID())) == "Bài")
        #expect(QuickBoardEdit.kindLabel(.macro(UUID())) == "Thao tác")
    }
}
