import Foundation
import Testing

@testable import CoreModel

/// Bài thử: Câu 1 (2 trang), Điệp khúc (1), Câu 2 (1); thứ tự "Chúa Nhật" lặp điệp khúc ba lần.
@MainActor private func song() -> (Presentation, custom: UUID) {
    func slide(_ text: String) -> Slide {
        Slide(elements: [.text(TextElement(slot: .body, text: text))])
    }
    let verse1 = SlideGroup(label: GroupLabel(kind: .verse, number: 1), slides: [slide("A"), slide("B")])
    let chorus = SlideGroup(label: GroupLabel(kind: .chorus), slides: [slide("C")])
    let verse2 = SlideGroup(label: GroupLabel(kind: .verse, number: 2), slides: [slide("D")])
    let original = Arrangement(name: Arrangement.storedDefaultName, groupIDs: [verse1.id, chorus.id, verse2.id])
    let custom = Arrangement(
        name: "Chúa Nhật", groupIDs: [verse1.id, chorus.id, verse2.id, chorus.id, chorus.id])
    let now = Date(timeIntervalSince1970: 0)
    let presentation = Presentation(
        kind: .song, title: "Bài thử", createdAt: now, modifiedAt: now, song: SongInfo(),
        groups: [verse1, chorus, verse2], arrangements: [original, custom], activeArrangementID: custom.id)
    return (presentation, custom.id)
}

private func texts(_ sequence: SlideSequence?) -> [String] {
    (sequence?.slides ?? []).map { $0.slide.primaryText ?? "" }
}

@Suite("Thứ tự hát: trang gốc và Chiếu theo thứ tự")
@MainActor struct SongOrderTests {
    @Test("Xem bài không chọn thứ tự là trang gốc; chọn thứ tự thì nhân bản đoạn")
    func presentationSourceDefaultsToOriginal() {
        let (presentation, custom) = song()
        let provider = InMemoryContentProvider(presentations: [presentation])
        #expect(
            texts(provider.sequence(for: .presentation(id: presentation.id, arrangementID: nil))) == [
                "A", "B", "C", "D",
            ])
        #expect(
            texts(provider.sequence(for: .presentation(id: presentation.id, arrangementID: custom)))
                == ["A", "B", "C", "D", "C", "C"])
        #expect(
            texts(
                provider.sequence(for: .presentation(id: presentation.id, arrangementID: Arrangement.originalOrderID)))
                == ["A", "B", "C", "D"])
    }

    @Test("Mục chương trình mới tắt Chiếu theo thứ tự (trừ khi tạo kèm thứ tự); bật thì theo thứ tự của mục")
    func planItemFollowsSwitch() {
        let (presentation, custom) = song()
        #expect(PlanPresentationItem(presentationID: presentation.id).followsArrangement == false)
        // Bài đang xem theo thứ tự ở Thư viện thả vào chương trình: mục giữ thứ tự và bật.
        #expect(PlanPresentationItem(presentationID: presentation.id, arrangementID: custom).followsArrangement == true)
        var item = PlanPresentationItem(
            presentationID: presentation.id, arrangementID: custom, followsArrangement: false)
        let plan = ServicePlan(title: "Chúa Nhật", date: "2026-12-30", items: [.presentation(item)])
        let provider = InMemoryContentProvider(presentations: [presentation], plans: [plan])
        let source = LiveSource.planItem(planID: plan.id, itemID: item.id)
        #expect(texts(provider.sequence(for: source)) == ["A", "B", "C", "D"])

        item.followsArrangement = true
        let followed = ServicePlan(id: plan.id, title: "Chúa Nhật", date: "2026-12-30", items: [.presentation(item)])
        let provider2 = InMemoryContentProvider(presentations: [presentation], plans: [followed])
        #expect(texts(provider2.sequence(for: source)) == ["A", "B", "C", "D", "C", "C"])
    }

    @Test("Tệp cũ chưa có công tắc: thứ tự khác trang gốc thì bật, trùng trang gốc thì tắt; ghi lại giữ đúng")
    func legacyItemKeepsCustomOrder() throws {
        let (presentation, custom) = song()
        let original = presentation.arrangements[0].id
        func legacy(_ arrangement: UUID?) throws -> PlanPresentationItem {
            var json = "{\"id\":\"\(UUID().uuidString)\",\"presentationID\":\"\(presentation.id.uuidString)\""
            if let arrangement { json += ",\"arrangementID\":\"\(arrangement.uuidString)\"" }
            json += "}"
            return try JSONDecoder().decode(PlanPresentationItem.self, from: Data(json.utf8))
        }
        let chosen = try legacy(custom)
        #expect(chosen.followsArrangement == nil)
        #expect(chosen.followsArrangement(in: presentation))
        // Mục không chọn thứ tự: theo thứ tự đang chọn của bài (đang là "Chúa Nhật"), như trước.
        #expect(try legacy(nil).followsArrangement(in: presentation))
        #expect(try !legacy(original).followsArrangement(in: presentation))
        // Tệp cũ ghi lại không thêm trường mới.
        let encoded = try String(decoding: JSONEncoder().encode(chosen), as: UTF8.self)
        #expect(!encoded.contains("followsArrangement"))
        // Mục mới ghi rõ là tắt.
        let fresh = PlanPresentationItem(presentationID: presentation.id)
        let freshJSON = try String(decoding: JSONEncoder().encode(fresh), as: UTF8.self)
        #expect(freshJSON.contains("\"followsArrangement\":false"))
        let roundTrip = try JSONDecoder().decode(PlanPresentationItem.self, from: Data(freshJSON.utf8))
        #expect(roundTrip == fresh)
    }

    @Test("Thả nguồn trang gốc vào chương trình: mục không trỏ thứ tự, tắt")
    func originalSourceIntoPlan() {
        let item = PlanPresentationItem(presentationID: UUID(), arrangementID: Arrangement.originalOrderID)
        #expect(item.arrangementID == nil)
        #expect(item.followsArrangement == false)
    }

    @Test("Sửa thứ tự theo mã: nhân đôi, thêm ở vị trí, gỡ, về gốc; không đụng thứ tự đang chọn")
    func editsByArrangementID() {
        var (presentation, custom) = song()
        let original = presentation.arrangements[0].id
        let ids = presentation.groups.map(\.id)
        presentation.duplicateInArrangement(at: 0, in: original)
        #expect(presentation.arrangements[0].groupIDs == [ids[0], ids[0], ids[1], ids[2]])
        presentation.appendToActiveArrangement(ids[2], in: original, at: 1)
        #expect(presentation.arrangements[0].groupIDs == [ids[0], ids[2], ids[0], ids[1], ids[2]])
        presentation.moveInActiveArrangement(from: 4, to: 0, in: original)
        #expect(presentation.arrangements[0].groupIDs == [ids[2], ids[0], ids[2], ids[0], ids[1]])
        presentation.removeFromActiveArrangement(at: 0, in: original)
        #expect(presentation.arrangements[0].groupIDs == [ids[0], ids[2], ids[0], ids[1]])
        presentation.resetArrangementToOriginal(original)
        #expect(presentation.arrangements[0].groupIDs == ids)
        #expect(presentation.activeArrangementID == custom)
        #expect(presentation.arrangements[1].groupIDs.count == 5)
    }

    @Test("Không gỡ được lần xuất hiện cuối cùng")
    func keepsLastOccurrence() {
        var (presentation, _) = song()
        let only = presentation.addArrangement(name: "Một", copying: nil)
        while presentation.arrangements.last?.groupIDs.count ?? 0 > 1 {
            presentation.removeFromActiveArrangement(at: 0, in: only)
        }
        presentation.removeFromActiveArrangement(at: 0, in: only)
        #expect(presentation.arrangements.last?.groupIDs.count == 1)
    }

    @Test("Lưu thành thứ tự mới chép đúng thứ tự nguồn")
    func saveAsNewCopiesSource() {
        var (presentation, custom) = song()
        let original = presentation.arrangements[0].id
        let copy = presentation.addArrangement(name: "Bản sao", copying: custom)
        #expect(presentation.arrangements.last?.groupIDs == presentation.arrangements[1].groupIDs)
        #expect(presentation.activeArrangementID == copy)
        #expect(presentation.resolvedArrangementID(original) == original)
        #expect(presentation.resolvedArrangementID(Arrangement.originalOrderID) == copy)
        #expect(presentation.resolvedArrangementID(nil) == copy)
    }

    @Test("Trang đang chiếu sau khi chuỗi đổi: giữ chỗ nếu còn, không thì lần hát gần nhất")
    func liveRelocatesToNearestOccurrence() throws {
        let (presentation, custom) = song()
        let followed = SlideSequence(
            presentation: presentation, source: .presentation(id: presentation.id, arrangementID: custom),
            arrangementID: custom, themeID: nil)
        let chorus = try #require(presentation.groups[1].slides.first?.id)
        func position(_ index: Int) -> LivePosition {
            LivePosition(
                source: followed.source, slideIndex: index, slideID: chorus, wentLiveAt: Date(timeIntervalSince1970: 0))
        }
        // Chuỗi theo thứ tự: điệp khúc ở 2, 4, 5.
        #expect(followed.index(of: position(4)) == 4)
        #expect(followed.index(of: position(3)) == 2)
        #expect(followed.index(of: position(1)) == 2)
        #expect(followed.index(of: position(9)) == 5)
        // Tắt (trang gốc): điệp khúc chỉ còn ở 2.
        let original = SlideSequence(
            presentation: presentation, source: followed.source, arrangementID: Arrangement.originalOrderID,
            themeID: nil)
        #expect(original.index(of: position(5)) == 2)
    }

    @Test("Thứ tự khác trang gốc")
    func customOrderDetection() {
        let (presentation, custom) = song()
        #expect(presentation.hasCustomOrder(arrangementID: custom))
        #expect(!presentation.hasCustomOrder(arrangementID: presentation.arrangements[0].id))
        #expect(!presentation.hasCustomOrder(arrangementID: Arrangement.originalOrderID))
    }
}
