import Foundation
import Testing

@testable import CoreModel

/// Kéo dòng Chương trình để đổi thứ tự (Phuoc 2026-12-23).
@Suite("Kéo đổi thứ tự mục chương trình")
struct PlanReorderTests {
    struct Row: Identifiable, Equatable {
        let id: UUID
        let name: String
    }

    static func rows(_ names: String...) -> [Row] {
        names.enumerated().map { Row(id: fixedID(500 + $0.offset), name: $0.element) }
    }

    @Test("Mã kéo đọc lại được, chuỗi lạ thì bỏ qua")
    func payloadRoundTrip() {
        let id = fixedID(42)
        #expect(PlanReorder.itemID(fromDrag: PlanReorder.payload(for: id)) == id)
        #expect(PlanReorder.itemID(fromDrag: "trinhchieu:presentation:" + id.uuidString) == nil)
        #expect(PlanReorder.itemID(fromDrag: "trinhchieu:planitem:không-phải-mã") == nil)
        #expect(PlanReorder.itemID(fromDrag: id.uuidString) == nil)
    }

    @Test("Thả lên một dòng: mục chiếm đúng chỗ dòng đó, kéo xuống hay kéo lên")
    func dropOntoRow() {
        var items = Self.rows("A", "B", "C", "D")
        // Kéo A xuống thả lên C: A nằm ở chỗ của C.
        let down = PlanReorder.destination(from: 0, onto: 2)
        #expect(PlanReorder.insertsBelow(from: 0, onto: 2))
        #expect(PlanReorder.move(&items, itemID: items[0].id, to: down))
        #expect(items.map(\.name) == ["B", "C", "A", "D"])
        // Kéo D lên thả lên B: D nằm ở chỗ của B.
        let up = PlanReorder.destination(from: 3, onto: 0)
        #expect(!PlanReorder.insertsBelow(from: 3, onto: 0))
        #expect(PlanReorder.move(&items, itemID: items[3].id, to: up))
        #expect(items.map(\.name) == ["D", "B", "C", "A"])
    }

    @Test("Thả vào khe giữa hai dòng, đầu và cuối danh sách")
    func dropIntoGap() {
        var items = Self.rows("A", "B", "C")
        #expect(PlanReorder.move(&items, itemID: items[0].id, to: 3))
        #expect(items.map(\.name) == ["B", "C", "A"])
        #expect(PlanReorder.move(&items, itemID: items[2].id, to: 0))
        #expect(items.map(\.name) == ["A", "B", "C"])
        // Vị trí ngoài mảng được kẹp vào hai đầu.
        #expect(PlanReorder.move(&items, itemID: items[0].id, to: 99))
        #expect(items.map(\.name) == ["B", "C", "A"])
        #expect(PlanReorder.move(&items, itemID: items[2].id, to: -5))
        #expect(items.map(\.name) == ["A", "B", "C"])
    }

    @Test("Thả về đúng chỗ cũ hay mục không còn: không đổi, không thêm bước hoàn tác")
    func noOp() {
        var items = Self.rows("A", "B", "C")
        let before = items
        #expect(!PlanReorder.move(&items, itemID: items[1].id, to: 1))
        #expect(!PlanReorder.move(&items, itemID: items[1].id, to: 2))
        #expect(!PlanReorder.move(&items, itemID: fixedID(999), to: 0))
        #expect(items == before)
        // Thả lên chính dòng mình.
        #expect(!PlanReorder.changesOrder(from: 1, to: PlanReorder.destination(from: 1, onto: 1)))
    }

    @Test("Đổi thứ tự giữ nguyên mã mục, nên mục đang chiếu vẫn là mục đó")
    func keepsIdentity() {
        var items = Self.rows("A", "B", "C", "D")
        let live = items[1].id
        PlanReorder.move(&items, itemID: items[3].id, to: 0)
        PlanReorder.move(&items, itemID: live, to: 4)
        #expect(Set(items.map(\.id)).count == 4)
        #expect(items.first(where: { $0.id == live })?.name == "B")
        #expect(items.map(\.name) == ["D", "A", "C", "B"])
    }
}
