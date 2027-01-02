import Foundation
import Testing

@testable import LibraryStore

@Suite("Bảng lệnh: chương trình mới từ mẫu (TD.1 PR 2)")
struct PaletteTemplateTests {
    @Test("Dòng mẫu mang đích planTemplate, không nằm trong lệnh hay dùng của ô trống")
    func templateRows() {
        let id = UUID()
        let template = PaletteCommand(
            id: .newPlanFromTemplate, title: "Chương trình mới từ mẫu Tiệc Thánh", keywords: ["chuong trinh mau"],
            templateID: id)
        #expect(template.target == .planTemplate(id: id))
        #expect(!template.isFixed)
        #expect(template.target.key == "plan-template:\(id.uuidString)")
        #expect(!template.target.hasSecondaryAction && !template.target.isRecordable)
        let fixed = PaletteCommand(id: .clearAll, title: "Xoá tất cả")
        #expect(fixed.isFixed && fixed.target == .command(.clearAll))
        let sections = PaletteRanker().rank(
            query: "", scriptureParse: nil, scripture: nil, hits: [], commands: [template, fixed], planItems: [],
            recents: [], commandUsage: [:])
        let targets = sections.flatMap(\.rows).map(\.target)
        #expect(!targets.contains(.planTemplate(id: id)))
    }

    @Test("Dòng ô Bảng bấm nhanh (TD.7) mang đích quickItem, không vào danh sách dùng gần đây")
    func quickItemRows() {
        let id = UUID()
        let row = PaletteCommand(
            id: .runQuickItem, title: "Bảng bấm nhanh: Biểu trưng", keywords: ["bang bam nhanh"], shortcut: "⌃1",
            quickItemID: id)
        #expect(row.target == .quickItem(id: id))
        #expect(!row.isFixed)
        #expect(row.target.key == "quick:\(id.uuidString)")
        #expect(!row.target.hasSecondaryAction && !row.target.isRecordable)
        let sections = PaletteRanker().rank(
            query: "", scriptureParse: nil, scripture: nil, hits: [], commands: [row], planItems: [], recents: [],
            commandUsage: [:])
        #expect(!sections.flatMap(\.rows).map(\.target).contains(.quickItem(id: id)))
        let edit = PaletteCommand(
            id: .editQuickItem, title: "Sửa ô ⌃1: Biểu trưng", keywords: ["sua o"], quickItemID: id)
        #expect(edit.target == .editQuickItem(id: id))
        #expect(edit.target.key == "quick-edit:\(id.uuidString)")
        #expect(!edit.target.hasSecondaryAction && !edit.target.isRecordable)
    }

    @Test("Dòng Thao tác nhanh (TD.4 PR 2b) mang đích macro, không vào danh sách dùng gần đây")
    func macroRows() {
        let id = UUID()
        let row = PaletteCommand(id: .runMacro, title: "Chạy Thao tác nhanh: Đầu giờ", macroID: id)
        #expect(row.target == .macro(id: id))
        #expect(!row.isFixed)
        #expect(row.target.key == "macro:\(id.uuidString)")
        #expect(!row.target.hasSecondaryAction && !row.target.isRecordable)
    }
}
