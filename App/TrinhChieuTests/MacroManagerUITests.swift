import Foundation
import Testing

@testable import TrinhChieu

@Suite("Quản lý Thao tác nhanh trên Mac (TD.4 PR 2b)")
struct MacroManagerUITests {
    @Test("Tên mới không trùng: thêm số, so không phân biệt hoa thường")
    func uniqueName() {
        #expect(AppEnvironment.uniqueMacroName("Thao tác nhanh mới", existing: []) == "Thao tác nhanh mới")
        let taken = ["thao tác nhanh mới", "Thao tác nhanh mới 2"]
        #expect(AppEnvironment.uniqueMacroName("Thao tác nhanh mới", existing: taken) == "Thao tác nhanh mới 3")
        #expect(AppEnvironment.uniqueMacroName("Đầu giờ (bản sao)", existing: ["Đầu giờ"]) == "Đầu giờ (bản sao)")
    }

    @Test("Dòng phụ: số bước, phím của 9 ô đầu, số bước mất đích")
    func subtitle() {
        #expect(AppEnvironment.macroSubtitle(steps: 4, slot: 2, missing: 0) == "4 bước · ⌃3")
        #expect(AppEnvironment.macroSubtitle(steps: 5, slot: nil, missing: 1) == "5 bước · 1 bước mất đích")
        #expect(AppEnvironment.macroSubtitle(steps: 2, slot: 12, missing: 0) == "2 bước · Trang 2 · ⌃4")
        #expect(AppEnvironment.macroSubtitle(steps: 2, slot: 36, missing: 0) == "2 bước")
    }
}
