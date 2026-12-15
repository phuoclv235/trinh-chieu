import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Trình soạn Cảnh đầu ra: bản nháp (TB.2)")
struct OutputLookDraftTests {
    @Test("Tên đầu ra trên dải nháp theo thứ tự cố định")
    func targetNames() {
        #expect(OutputLookEditorWindow.targetNames([.stage, .program]) == "LED, Màn hình nhắc")
        #expect(OutputLookEditorWindow.targetNames([.broadcast]) == "Cửa sổ phát")
        #expect(OutputLookEditorWindow.targetNames([]) == "không đầu ra nào")
    }

    @Test("Vùng khoá và cảnh dựng sẵn không sửa được")
    @MainActor func canEdit() throws {
        var look = OutputLook.fullScreen(canvas: PixelSize(width: 3840, height: 2160)).duplicated(name: "Chúa Nhật")
        let region = try #require(look.regions.first)
        #expect(LookCanvasRules.canEdit(region.id, in: look))
        look.setLocked(true, of: region.id)
        #expect(!LookCanvasRules.canEdit(region.id, in: look))
        let builtIn = OutputLook.fullScreen(canvas: PixelSize(width: 3840, height: 2160))
        if let first = builtIn.regions.first {
            #expect(!LookCanvasRules.canEdit(first.id, in: builtIn))
        }
    }
}
