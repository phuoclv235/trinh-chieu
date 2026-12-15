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
}
