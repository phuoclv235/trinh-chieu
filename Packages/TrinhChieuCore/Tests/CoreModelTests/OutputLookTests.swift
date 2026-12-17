import Foundation
import Testing

@testable import CoreModel

/// Mô hình Cảnh đầu ra và bốn bố cục dựng sẵn (TB.1).
@Suite("OutputLook: mô hình và bố cục dựng sẵn")
struct OutputLookTests {
    static let canvases: [PixelSize] = [
        .fullHD, PixelSize(width: 3840, height: 2160), PixelSize(width: 3840, height: 1152),
    ]

    @Test("Bố cục dựng sẵn: tên, mã cố định, thứ tự, đánh dấu dựng sẵn")
    func builtInNames() {
        let looks = OutputLook.builtIns(canvas: .fullHD)
        #expect(
            looks.map(\.name) == [
                "Toàn màn", "Nguồn bên trái, chữ bên phải", "Nguồn toàn màn, chữ dải dưới",
                "Chữ toàn màn, phụ đề dải dưới", "Chữ bên trái, nguồn bên phải", "Chữ nửa trên, phụ đề khung lớn",
                "Phụ đề trên, chữ dưới", "Chỉ nền", "Camera, chữ dải dưới", "Chỉ camera",
                "Người cạnh chữ", "Người trước trang chiếu",
            ])
        #expect(looks.allSatisfy { $0.builtIn })
        #expect(Set(looks.map(\.id)).count == 12)
        #expect(OutputLook.fullScreenID == UUID(hashing: "look:builtin:full-screen"))
        #expect(OutputLook.builtIns(canvas: .fullHD) == looks)
    }

    @Test("Bố cục dựng sẵn sinh theo khung vẽ, vùng giữ tỉ lệ", arguments: canvases)
    func builtInsFollowCanvas(canvas: PixelSize) {
        for look in OutputLook.builtIns(canvas: canvas) {
            #expect(look.canvasSize == canvas)
            #expect(look.regions == OutputLook.builtIn(id: look.id, canvas: .fullHD)?.regions)
        }
    }

    @Test("Không vùng nào ra ngoài khung, mỗi thành phần một vùng", arguments: canvases)
    func builtInsStayInside(canvas: PixelSize) {
        for look in OutputLook.builtIns(canvas: canvas) {
            #expect(look.regions.allSatisfy { $0.frame.isClamped }, "\(look.name)")
            #expect(Set(look.regions.map(\.component)).count == look.regions.count)
            #expect(Set(look.regions.map(\.id)).count == look.regions.count)
            #expect(look.repaired().fixes.isEmpty)
            for region in look.regions {
                let rect = region.frame.pixelRect(in: canvas)
                #expect(rect.x >= 0 && rect.y >= 0)
                #expect(rect.x + rect.width <= canvas.width + 0.000_001)
                #expect(rect.y + rect.height <= canvas.height + 0.000_001)
            }
        }
    }

    @Test("Chữ toàn màn, phụ đề dải dưới: phụ đề không giao chữ bài")
    func textCaptionsNeverOverlap() throws {
        let look = OutputLook.BuiltIn.textCaptions.look(canvas: .fullHD)
        let slide = try #require(look.region(for: .slide))
        let captions = try #require(look.region(for: .captions))
        #expect(!slide.frame.intersects(captions.frame))
        #expect(slide.frame == UnitRect(x: 0, y: 0, width: 1, height: 0.78))
    }

    @Test("Toàn màn: nền, nguồn vào, trang, phụ đề; mặc định cách đặt theo thành phần")
    func fullScreenLayout() {
        let look = OutputLook.fullScreen(canvas: .fullHD)
        #expect(look.regions.map(\.component) == [.background, .input(.zoomWindow), .slide, .captions])
        #expect(look.regions.map(\.fit) == [.fill, .fill, .fit, .fit])
        #expect(look.regions.allSatisfy { $0.visible && !$0.locked && $0.opacity == 1 })
        #expect(look.regions[0].frame == .full && look.regions[2].frame == .full)
    }

    @Test("Khung phụ đề và nguồn vào: theo vùng, thiếu vùng thì mặc định")
    func hookFrames() {
        let canvas = PixelSize(width: 3840, height: 2160)
        let left = OutputLook.BuiltIn.sourceLeft.look(canvas: canvas)
        let captions = left.captionFrame(canvas: canvas)
        #expect(abs(captions.x - 115.2) < 0.001 && abs(captions.y - 1468.8) < 0.001)
        let input = left.inputFrame(for: .zoomWindow, canvas: canvas)
        #expect(abs(input.width - 2380.8) < 0.001)
        let bare = OutputLook(name: "Trống", canvasSize: canvas, regions: [])
        let fallback = bare.captionFrame(canvas: canvas)
        #expect(abs(fallback.x - 192) < 0.001 && abs(fallback.width - 3456) < 0.001)
        #expect(abs(fallback.y + fallback.height - 2052) < 0.001)
        #expect(bare.inputFrame(for: .zoomWindow, canvas: canvas) == PixelRect(size: canvas))
        #expect(left.inputFrame(for: InputSourceID("camera-1"), canvas: canvas) == PixelRect(size: canvas))
    }

    // MARK: - Mã hoá

    @Test("Mã hoá rồi giải mã giữ nguyên bố cục")
    func codableRoundTrip() throws {
        for look in OutputLook.builtIns(canvas: PixelSize(width: 3840, height: 1152)) {
            let data = try DocumentCoding.encode(look)
            #expect(try DocumentCoding.decode(OutputLook.self, from: data) == look)
        }
    }

    @Test("JSON của thành phần và vùng: khoá type, khung là mảng bốn số")
    func componentJSON() throws {
        let region = LookRegion(
            id: fixedID(1), component: .input(.zoomWindow), frame: UnitRect(x: 0.5, y: 0, width: 0.5, height: 1))
        let data = try ShowCommand.makeEncoder().encode(region)
        let expected =
            #"{"component":{"source":"zoom-window","type":"input"},"fit":"fill","frame":[0.5,0,0.5,1],"#
            + #""id":"00000000-0000-4000-8000-000000000001","locked":false,"opacity":1,"visible":true}"#
        #expect(String(decoding: data, as: UTF8.self) == expected)
        let slide = try ShowCommand.makeEncoder().encode(LookComponent.slide)
        #expect(String(decoding: slide, as: UTF8.self) == #"{"type":"slide"}"#)
    }

    @Test("Vùng thiếu trường tuỳ chọn thì lấy mặc định")
    func regionDefaults() throws {
        let json = #"{"id":"00000000-0000-4000-8000-000000000002","component":{"type":"slide"},"frame":[0,0,1,1]}"#
        let region = try JSONDecoder().decode(LookRegion.self, from: Data(json.utf8))
        #expect(region.visible && !region.locked)
        #expect(region.fit == .fit)
        #expect(region.opacity == 1)
    }

    @Test("Đọc tệp looks/<uuid>.json mẫu trong tài liệu định dạng")
    func decodesDocumentedFormat() throws {
        let json = """
            {"schemaVersion": 1, "id": "00000000-0000-4000-8000-000000000010", "name": "Chúa Nhật · Zoom bên trái",
             "canvasSize": [3840, 2160], "builtIn": false, "regions": [
              {"id": "00000000-0000-4000-8000-000000000011", "component": {"type": "background"},
               "frame": [0, 0, 1, 1], "locked": true},
              {"id": "00000000-0000-4000-8000-000000000012", "component": {"type": "input", "source": "zoom-window"},
               "frame": [0.03, 0.05, 0.62, 0.62]},
              {"id": "00000000-0000-4000-8000-000000000013", "component": {"type": "slide"},
               "frame": [0.67, 0.05, 0.3, 0.62], "fit": "fit"},
              {"id": "00000000-0000-4000-8000-000000000014", "component": {"type": "captions"},
               "frame": [0.03, 0.74, 0.94, 0.18], "visible": false}
            ]}
            """
        let look = try DocumentCoding.decode(OutputLook.self, from: Data(json.utf8))
        #expect(look.canvasSize == PixelSize(width: 3840, height: 2160))
        #expect(look.regions.map(\.component) == [.background, .input(.zoomWindow), .slide, .captions])
        #expect(look.regions[0].locked)
        #expect(!look.regions[3].visible)
        #expect(look.repaired().fixes.isEmpty)
    }

    @Test("Thành phần lạ thì báo lỗi")
    func unknownComponentFails() {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(LookComponent.self, from: Data(#"{"type":"clock"}"#.utf8))
        }
    }

    // MARK: - Sửa khi đọc

    @Test("Khung vùng ra ngoài hoặc quá nhỏ: kẹp lại")
    func repairClampsFrames() {
        let look = OutputLook(
            id: fixedID(20), name: "Lệch", canvasSize: .fullHD,
            regions: [
                LookRegion(id: fixedID(21), component: .slide, frame: UnitRect(x: 0.9, y: -0.2, width: 0.5, height: 0)),
                LookRegion(
                    id: fixedID(22), component: .captions, frame: UnitRect(x: .nan, y: 0.5, width: 2, height: 0.3)),
            ])
        let (repaired, fixes) = look.repaired()
        #expect(fixes.count == 2)
        #expect(repaired.regions[0].frame == UnitRect(x: 0.5, y: 0, width: 0.5, height: 0.02))
        #expect(repaired.regions[1].frame == UnitRect(x: 0, y: 0.5, width: 1, height: 0.3))
        #expect(repaired.regions.allSatisfy { $0.frame.isClamped })
    }

    @Test("Thành phần trùng: giữ vùng đầu; nguồn vào khác mã thì được")
    func repairDropsDuplicates() {
        let look = OutputLook(
            id: fixedID(30), name: "Trùng", canvasSize: .fullHD,
            regions: [
                LookRegion(id: fixedID(31), component: .slide),
                LookRegion(id: fixedID(32), component: .input(.zoomWindow)),
                LookRegion(id: fixedID(33), component: .input(InputSourceID("camera-1"))),
                LookRegion(id: fixedID(34), component: .slide, frame: UnitRect(x: 0, y: 0, width: 0.5, height: 0.5)),
            ])
        let (repaired, fixes) = look.repaired()
        #expect(fixes.count == 1)
        #expect(repaired.regions.map(\.id) == [fixedID(31), fixedID(32), fixedID(33)])
    }

    @Test("Mã vùng trùng: cấp mã mới tất định")
    func repairDuplicateIDs() {
        let look = OutputLook(
            id: fixedID(40), name: "Mã trùng", canvasSize: .fullHD,
            regions: [
                LookRegion(id: fixedID(41), component: .background),
                LookRegion(id: fixedID(41), component: .slide),
            ])
        let first = look.repaired()
        #expect(first.fixes.count == 1)
        #expect(first.look.regions[1].id != fixedID(41))
        #expect(look.repaired().look == first.look)
    }

    @Test("Khung vẽ không hợp lệ thành 1920x1080; độ mờ kẹp trong 0...1")
    func repairCanvasAndOpacity() {
        let look = OutputLook(
            id: fixedID(50), name: "Hỏng", canvasSize: PixelSize(width: 0, height: .infinity),
            regions: [LookRegion(id: fixedID(51), component: .slide, opacity: 3)])
        let (repaired, fixes) = look.repaired()
        #expect(fixes.count == 2)
        #expect(repaired.canvasSize == .fullHD)
        #expect(repaired.regions[0].opacity == 1)
    }

    @Test("UnitRect kẹp: rộng cao tối thiểu 0,02, dời vào trong khung")
    func unitRectClamp() {
        let clamped = UnitRect(x: 0.99, y: 0.99, width: 0.001, height: 0.5).clamped
        #expect(abs(clamped.x - 0.98) < 0.000_001 && clamped.y == 0.5)
        #expect(clamped.width == UnitRect.minimumSide && clamped.height == 0.5)
        #expect(clamped.isClamped && UnitRect.full.isClamped)
        let half = UnitRect(x: 0, y: 0, width: 0.5, height: 1)
        #expect(half.intersects(UnitRect(x: 0.4, y: 0, width: 0.5, height: 1)))
        #expect(!half.intersects(UnitRect(x: 0.5, y: 0, width: 0.5, height: 1)))
    }

    @Test("Đầu ra đích: ba tên cố định")
    func outputTargets() {
        #expect(OutputTarget.allCases.map(\.rawValue) == ["program", "broadcast", "stage"])
    }
}
