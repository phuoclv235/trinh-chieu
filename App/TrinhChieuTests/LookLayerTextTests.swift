import CoreModel
import Testing

@testable import TrinhChieu

@Suite("Thêm vùng và Bộ lọc: câu chữ, mã màu, ô phần trăm (TB.3 PR 3)")
@MainActor
struct LookLayerTextTests {
    @Test("Dòng loại: ảnh ghi tên tệp hoặc thiếu tệp, nguồn vào ghi tên nguồn, vai một vùng ghi 'chỉ có một'")
    func kindLines() {
        #expect(LookLayerText.kind(.image("logo"), mediaName: "logo.png", inputName: nil) == "Ảnh · logo.png")
        #expect(LookLayerText.kind(.image("logo"), mediaName: nil, inputName: nil) == "Ảnh · thiếu tệp")
        #expect(LookLayerText.kind(.color(LookComponent.defaultColor), mediaName: nil, inputName: nil) == "Mảng màu")
        #expect(LookLayerText.kind(.slide, mediaName: nil, inputName: nil) == "Trang chiếu · chỉ có một")
        #expect(LookLayerText.singleRoles.allSatisfy { $0.component.isSingleRole })
        #expect(LookLayerText.capacity(3).hasPrefix("Đang có 3 / \(LookEditing.maximumRegions) vùng"))
    }

    @Test("Mã màu: khứ hồi, chấp nhận thiếu dấu #, giữ độ trong; sai dạng thì nil")
    func hexColors() {
        let color = RGBA(red: 18, green: 52, blue: 255, alpha: 153)
        #expect(LookLayerText.hex(color) == "#1234FF")
        #expect(LookLayerText.color(fromHex: "#1234ff", alpha: 153) == color)
        #expect(LookLayerText.color(fromHex: " 1234FF ", alpha: 153) == color)
        #expect(LookLayerText.color(fromHex: "#12345", alpha: 255) == nil)
        #expect(LookLayerText.color(fromHex: "xyzxyz", alpha: 255) == nil)
    }

    @Test("Ô cắt: phần trăm ra tỉ lệ, kẹp 0…45%, dấu phẩy được, chữ thì nil")
    func percentField() {
        #expect(LookPercentField.parse("12", maximum: LookFilters.maximumCrop) == 0.12)
        #expect(LookPercentField.parse("7,5", maximum: LookFilters.maximumCrop) == 0.075)
        #expect(LookPercentField.parse("90", maximum: LookFilters.maximumCrop) == LookFilters.maximumCrop)
        #expect(LookPercentField.parse("-3", maximum: LookFilters.maximumCrop) == 0)
        #expect(LookPercentField.parse("abc", maximum: LookFilters.maximumCrop) == nil)
        #expect(LookPercentField.format(0.12) == "12")
    }

    @Test("Biểu tượng mỗi loại vùng khác rỗng; ghi chú đủ vùng làm mờ nêu tên hai vùng")
    func iconsAndNotes() {
        let components: [LookComponent] = [
            .background, .slide, .captions, .input(.zoomWindow), .foreground, .clip, .image("a"),
            .color(LookComponent.defaultColor),
        ]
        #expect(components.allSatisfy { !OutputLookEditorWindow.icon(for: $0).isEmpty })
        let note = LookLayerText.blurFull(["Nền mờ", "Camera"])
        #expect(note.contains("Nền mờ và Camera"))
    }
}
