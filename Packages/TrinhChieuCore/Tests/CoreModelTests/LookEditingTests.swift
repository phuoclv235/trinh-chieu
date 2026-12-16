import Foundation
import Testing

@testable import CoreModel

/// Sinh số giả ngẫu nhiên có hạt giống (SplitMix64), để test tính chất lặp lại được.
private struct LookRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Thao tác soạn Cảnh đầu ra và kiểm tra bố cục (TB.2a).
@Suite("LookEditing: soạn Cảnh đầu ra")
struct LookEditingTests {
    static let canvases: [PixelSize] = [
        .fullHD, PixelSize(width: 3840, height: 2160), PixelSize(width: 3840, height: 1152),
    ]
    static let uhd = PixelSize(width: 3840, height: 2160)
    static let camera = LookComponent.input(InputSourceID("camera"))

    /// Bản sửa được của bố cục dựng sẵn `kind`.
    static func editable(_ kind: OutputLook.BuiltIn = .fullScreen, canvas: PixelSize = .fullHD) -> OutputLook {
        kind.look(canvas: canvas).duplicated(name: "Bản sửa", id: UUID(hashing: "test:look:\(kind.rawValue)"))
    }

    /// Bố cục tự dựng với các vùng cho trước (khung điểm ảnh).
    static func custom(canvas: PixelSize = uhd, _ regions: [(LookComponent, PixelRect, Bool)]) -> OutputLook {
        let list = regions.enumerated().map { index, entry in
            LookRegion(
                id: UUID(hashing: "test:region:\(index)"), component: entry.0,
                frame: UnitRect(
                    x: entry.1.x / canvas.width, y: entry.1.y / canvas.height, width: entry.1.width / canvas.width,
                    height: entry.1.height / canvas.height),
                visible: entry.2)
        }
        return OutputLook(name: "Tự dựng", canvasSize: canvas, regions: list)
    }

    static func id(_ look: OutputLook, _ component: LookComponent) -> UUID {
        look.region(for: component)!.id
    }

    static func rounded(_ rect: PixelRect?) -> PixelRect? {
        rect.map(CanvasSnapping.rounded)
    }

    // MARK: - Toạ độ

    @Test("Khứ hồi toạ độ: ra điểm ảnh, làm tròn, đổi lại, ra lần nữa cho đúng cùng số nguyên", arguments: canvases)
    func pixelRoundTrip(canvas: PixelSize) {
        for kind in OutputLook.BuiltIn.allCases {
            var look = Self.editable(kind, canvas: canvas)
            for region in look.regions {
                let pixels = Self.rounded(look.pixelFrame(of: region.id))
                #expect(pixels != nil)
                guard let pixels else { continue }
                look.setPixelFrame(pixels, of: region.id)
                let again = Self.rounded(look.pixelFrame(of: region.id))
                #expect(again == pixels, "\(kind.rawValue) \(canvas.width)x\(canvas.height)")
            }
        }
    }

    @Test("Khứ hồi với khung điểm ảnh bất kỳ", arguments: canvases)
    func pixelRoundTripArbitrary(canvas: PixelSize) {
        var look = Self.editable(canvas: canvas)
        let slide = Self.id(look, .slide)
        var random = LookRandom(state: 7)
        for _ in 0..<200 {
            let width = Double(Int.random(in: 1...Int(canvas.width), using: &random))
            let height = Double(Int.random(in: 1...Int(canvas.height), using: &random))
            let x = Double(Int.random(in: 0...Int(canvas.width - width), using: &random))
            let y = Double(Int.random(in: 0...Int(canvas.height - height), using: &random))
            look.setPixelFrame(PixelRect(x: x, y: y, width: width, height: height), of: slide)
            let first = Self.rounded(look.pixelFrame(of: slide))!
            look.setPixelFrame(first, of: slide)
            #expect(Self.rounded(look.pixelFrame(of: slide)) == first)
        }
    }

    @Test("Đặt khung làm tròn về điểm ảnh nguyên")
    func setPixelFrameRounds() {
        var look = Self.editable()
        let captions = Self.id(look, .captions)
        look.setPixelFrame(PixelRect(x: 100.4, y: 200.6, width: 640.5, height: 120.2), of: captions)
        #expect(Self.rounded(look.pixelFrame(of: captions)) == PixelRect(x: 100, y: 201, width: 641, height: 120))
    }

    @Test("Cỡ tối thiểu 2% mỗi chiều, làm tròn lên", arguments: canvases)
    func setPixelFrameMinimumSize(canvas: PixelSize) {
        var look = Self.editable(canvas: canvas)
        let captions = Self.id(look, .captions)
        look.setPixelFrame(PixelRect(x: 10, y: 10, width: 1, height: 1), of: captions)
        let frame = look.region(for: .captions)!.frame
        #expect(frame.width >= UnitRect.minimumSide)
        #expect(frame.height >= UnitRect.minimumSide)
        let pixels = Self.rounded(look.pixelFrame(of: captions))!
        #expect(pixels.width == (canvas.width * 0.02).rounded(.up))
        #expect(pixels.height == (canvas.height * 0.02).rounded(.up))
    }

    @Test("Khung ra ngoài khung vẽ thì kẹp lại, giữ cỡ")
    func setPixelFrameClamps() {
        var look = Self.editable()
        let captions = Self.id(look, .captions)
        look.setPixelFrame(PixelRect(x: 1800, y: -50, width: 400, height: 100), of: captions)
        #expect(Self.rounded(look.pixelFrame(of: captions)) == PixelRect(x: 1520, y: 0, width: 400, height: 100))
        look.setPixelFrame(PixelRect(x: -10, y: 0, width: 5000, height: 3000), of: captions)
        #expect(look.region(for: .captions)?.frame == .full)
    }

    @Test("Giá trị không phải số thành 0 rồi kẹp")
    func setPixelFrameNonFinite() {
        var look = Self.editable()
        let captions = Self.id(look, .captions)
        look.setPixelFrame(PixelRect(x: .nan, y: .infinity, width: 300, height: .nan), of: captions)
        let frame = look.region(for: .captions)!.frame
        #expect(frame.isClamped)
        #expect(look.repaired().fixes.isEmpty)
    }

    @Test("Mã vùng không có: không có khung, thao tác không đổi gì")
    func unknownRegion() {
        var look = Self.editable()
        let before = look
        let missing = UUID(hashing: "test:missing")
        #expect(look.pixelFrame(of: missing) == nil)
        look.setPixelFrame(PixelRect(x: 0, y: 0, width: 10, height: 10), of: missing)
        look.setVisible(false, of: missing)
        look.bringForward(missing)
        look.removeRegion(missing)
        look.align(missing, to: .left)
        look.nudge(missing, dx: 1, dy: 1)
        #expect(look == before)
    }

    // MARK: - Khoá vùng

    @Test("Vùng khoá: đặt khung không đổi gì")
    func lockedIgnoresSetPixelFrame() {
        var look = Self.editable()
        let captions = Self.id(look, .captions)
        look.setLocked(true, of: captions)
        let before = look
        look.setPixelFrame(PixelRect(x: 0, y: 0, width: 300, height: 100), of: captions)
        #expect(look == before)
    }

    @Test("Vùng khoá: căn không đổi gì")
    func lockedIgnoresAlign() {
        var look = Self.editable()
        let captions = Self.id(look, .captions)
        look.setLocked(true, of: captions)
        let before = look
        for edge in LookAlignment.allCases { look.align(captions, to: edge) }
        #expect(look == before)
    }

    @Test("Vùng khoá: phím mũi tên không đổi gì")
    func lockedIgnoresNudge() {
        var look = Self.editable()
        let captions = Self.id(look, .captions)
        look.setLocked(true, of: captions)
        let before = look
        look.nudge(captions, dx: 10, dy: -10)
        #expect(look == before)
    }

    @Test("Vùng khoá vẫn đổi được hiện ẩn, thứ tự và mở khoá")
    func lockedKeepsOtherEdits() {
        var look = Self.editable()
        let captions = Self.id(look, .captions)
        look.setLocked(true, of: captions)
        look.setVisible(false, of: captions)
        #expect(look.region(for: .captions)?.visible == false)
        look.sendBackward(captions)
        #expect(look.regions[2].id == captions)
        look.setLocked(false, of: captions)
        #expect(look.region(for: .captions)?.locked == false)
        look.setPixelFrame(PixelRect(x: 0, y: 0, width: 300, height: 100), of: captions)
        #expect(Self.rounded(look.pixelFrame(of: captions)) == PixelRect(x: 0, y: 0, width: 300, height: 100))
    }

    // MARK: - Bố cục dựng sẵn không sửa được

    static let builtInLook = OutputLook.fullScreen(canvas: .fullHD)
    static let builtInCaptions = builtInLook.region(for: .captions)!.id

    @Test("Dựng sẵn: setPixelFrame không đổi gì")
    func builtInSetPixelFrame() {
        var look = Self.builtInLook
        look.setPixelFrame(PixelRect(x: 0, y: 0, width: 300, height: 100), of: Self.builtInCaptions)
        #expect(look == Self.builtInLook)
    }

    @Test("Dựng sẵn: setVisible không đổi gì")
    func builtInSetVisible() {
        var look = Self.builtInLook
        look.setVisible(false, of: Self.builtInCaptions)
        #expect(look == Self.builtInLook)
    }

    @Test("Dựng sẵn: setLocked không đổi gì")
    func builtInSetLocked() {
        var look = Self.builtInLook
        look.setLocked(true, of: Self.builtInCaptions)
        #expect(look == Self.builtInLook)
    }

    @Test("Dựng sẵn: setFit không đổi gì")
    func builtInSetFit() {
        var look = Self.builtInLook
        look.setFit(.stretch, of: Self.builtInCaptions)
        #expect(look == Self.builtInLook)
    }

    @Test("Dựng sẵn: bringForward và sendBackward không đổi gì")
    func builtInOrder() {
        var look = Self.builtInLook
        look.bringForward(look.regions[0].id)
        look.sendBackward(Self.builtInCaptions)
        #expect(look == Self.builtInLook)
    }

    @Test("Dựng sẵn: move không đổi gì")
    func builtInMove() {
        var look = Self.builtInLook
        look.move(regionAt: 0, to: 3)
        #expect(look == Self.builtInLook)
    }

    @Test("Dựng sẵn: addRegion trả nil, không đổi gì")
    func builtInAddRegion() {
        var look = Self.builtInLook
        #expect(look.addRegion(Self.camera) == nil)
        #expect(look == Self.builtInLook)
    }

    @Test("Dựng sẵn: removeRegion không đổi gì")
    func builtInRemoveRegion() {
        var look = Self.builtInLook
        look.removeRegion(Self.builtInCaptions)
        #expect(look == Self.builtInLook)
    }

    @Test("Dựng sẵn: setCanvasSize không đổi gì")
    func builtInSetCanvasSize() {
        var look = Self.builtInLook
        look.setCanvasSize(Self.uhd)
        #expect(look == Self.builtInLook)
    }

    @Test("Dựng sẵn: align và nudge không đổi gì")
    func builtInAlignNudge() {
        var look = Self.builtInLook
        look.align(Self.builtInCaptions, to: .top)
        look.nudge(Self.builtInCaptions, dx: 10, dy: 10)
        #expect(look == Self.builtInLook)
    }

    // MARK: - Hiện ẩn, cách đặt

    @Test("Ẩn rồi hiện lại một vùng")
    func setVisible() {
        var look = Self.editable()
        let slide = Self.id(look, .slide)
        look.setVisible(false, of: slide)
        #expect(look.region(for: .slide)?.visible == false)
        look.setVisible(true, of: slide)
        #expect(look.region(for: .slide)?.visible == true)
    }

    @Test("Nguồn vào đổi được vừa khung, phủ kín, kéo giãn")
    func setFitInput() {
        var look = Self.editable()
        let zoom = Self.id(look, .input(.zoomWindow))
        for fit in [ContentFit.fit, .stretch, .fill] {
            look.setFit(fit, of: zoom)
            #expect(look.region(for: .input(.zoomWindow))?.fit == fit)
        }
    }

    @Test("Trang chiếu không nhận phủ kín (mất chữ)")
    func setFitSlideRefusesFill() {
        var look = Self.editable()
        let slide = Self.id(look, .slide)
        look.setFit(.fill, of: slide)
        #expect(look.region(for: .slide)?.fit == .fit)
    }

    // MARK: - Thứ tự

    @Test("Đưa lên một lớp đổi chỗ với vùng ngay trên")
    func bringForward() {
        var look = Self.editable()
        let zoom = Self.id(look, .input(.zoomWindow))
        look.bringForward(zoom)
        #expect(look.regions.map(\.component) == [.background, .slide, .input(.zoomWindow), .captions])
    }

    @Test("Đưa xuống một lớp đổi chỗ với vùng ngay dưới")
    func sendBackward() {
        var look = Self.editable()
        let slide = Self.id(look, .slide)
        look.sendBackward(slide)
        #expect(look.regions.map(\.component) == [.background, .slide, .input(.zoomWindow), .captions])
    }

    @Test("Vùng trên cùng không lên nữa, vùng dưới cùng không xuống nữa")
    func orderAtEnds() {
        var look = Self.editable()
        let before = look
        look.bringForward(Self.id(look, .captions))
        look.sendBackward(Self.id(look, .background))
        #expect(look == before)
    }

    @Test("Kéo thả trong danh sách: lên trên và xuống dưới")
    func moveRegion() {
        var look = Self.editable()
        look.move(regionAt: 0, to: 3)
        #expect(look.regions.map(\.component) == [.input(.zoomWindow), .slide, .captions, .background])
        look.move(regionAt: 2, to: 0)
        #expect(look.regions.map(\.component) == [.captions, .input(.zoomWindow), .slide, .background])
    }

    @Test("Kéo thả chỉ số ngoài phạm vi thì không đổi")
    func moveOutOfRange() {
        var look = Self.editable()
        let before = look
        look.move(regionAt: 4, to: 0)
        look.move(regionAt: 0, to: -1)
        look.move(regionAt: 1, to: 1)
        #expect(look == before)
    }

    // MARK: - Thêm, xoá vùng

    @Test("Thêm phụ đề: dải dưới mặc định, nằm trên cùng")
    func addCaptions() {
        var look = Self.editable(.sourceFull)
        look.removeRegion(Self.id(look, .captions))
        let id = look.addRegion(.captions)
        #expect(id != nil)
        #expect(look.regions.last?.id == id)
        #expect(look.regions.last?.frame == OutputLook.defaultCaptionFrame)
        #expect(look.regions.last?.fit == .fit)
    }

    @Test("Thêm nền: phủ kín, luôn chèn dưới cùng")
    func addBackground() {
        var look = Self.editable(.sourceFull)
        let id = look.addRegion(.background)
        #expect(look.regions.first?.id == id)
        #expect(look.regions.first?.frame == .full)
        #expect(look.regions.first?.fit == .fill)
    }

    @Test("Thêm nguồn vào: nửa trái, nằm trên cùng")
    func addInput() {
        var look = Self.editable()
        let id = look.addRegion(Self.camera)
        #expect(id != nil)
        #expect(look.regions.last?.component == Self.camera)
        #expect(look.regions.last?.frame == UnitRect(x: 0, y: 0, width: 0.5, height: 1))
    }

    @Test("Thêm trang chiếu: phủ kín")
    func addSlide() {
        var look = Self.editable()
        look.removeRegion(Self.id(look, .slide))
        let id = look.addRegion(.slide)
        #expect(look.regions.last?.id == id)
        #expect(look.regions.last?.frame == .full)
    }

    @Test("Vai chỉ có một đã có vùng thì không thêm (cả khi vùng đang ẩn)")
    func addExisting() {
        var look = Self.editable()
        look.setVisible(false, of: Self.id(look, .captions))
        let before = look
        #expect(look.addRegion(.captions) == nil)
        #expect(look.addRegion(.slide) == nil)
        #expect(look.addRegion(.background) == nil)
        #expect(look == before)
    }

    @Test("Xoá vùng")
    func removeRegion() {
        var look = Self.editable()
        look.removeRegion(Self.id(look, .captions))
        #expect(look.region(for: .captions) == nil)
        #expect(look.regions.count == 3)
    }

    // MARK: - Khung vẽ

    @Test("Đổi khung vẽ: vùng giữ nguyên tỉ lệ")
    func setCanvasSize() {
        var look = Self.editable()
        let frames = look.regions.map(\.frame)
        look.setCanvasSize(PixelSize(width: 3840, height: 1152))
        #expect(look.canvasSize == PixelSize(width: 3840, height: 1152))
        #expect(look.regions.map(\.frame) == frames)
        #expect(look.pixelFrame(of: Self.id(look, .slide)) == PixelRect(x: 0, y: 0, width: 3840, height: 1152))
    }

    @Test("Khung vẽ không hợp lệ thì không đổi")
    func setCanvasSizeInvalid() {
        var look = Self.editable()
        let before = look
        look.setCanvasSize(PixelSize(width: 8, height: 1080))
        look.setCanvasSize(PixelSize(width: .nan, height: 1080))
        look.setCanvasSize(PixelSize(width: 1920, height: .infinity))
        #expect(look == before)
    }

    // MARK: - Nhân bản

    @Test("Nhân bản bố cục dựng sẵn: tên, mã mới, không dựng sẵn, mã vùng mới, khung giữ nguyên")
    func duplicate() {
        let original = OutputLook.BuiltIn.sourceLeft.look(canvas: Self.uhd)
        let copy = original.duplicated(name: "LED hội trường")
        #expect(copy.name == "LED hội trường")
        #expect(copy.id != original.id)
        #expect(!copy.builtIn)
        #expect(copy.canvasSize == original.canvasSize)
        #expect(copy.regions.map(\.frame) == original.regions.map(\.frame))
        #expect(copy.regions.map(\.component) == original.regions.map(\.component))
        #expect(Set(copy.regions.map(\.id)).isDisjoint(with: original.regions.map(\.id)))
        #expect(Set(copy.regions.map(\.id)).count == copy.regions.count)
    }

    @Test("Mã vùng của bản sao suy ra tất định từ mã bản sao")
    func duplicateDeterministic() {
        let original = OutputLook.fullScreen(canvas: .fullHD)
        let id = UUID(hashing: "test:copy")
        #expect(original.duplicated(name: "A", id: id).regions == original.duplicated(name: "A", id: id).regions)
        #expect(original.duplicated(name: "A", id: id).regions != original.duplicated(name: "A").regions)
    }

    @Test("Nhân bản dựng sẵn rồi lưu, đọc lại qua JSON cho đúng bản đã lưu", arguments: OutputLook.BuiltIn.allCases)
    func duplicateCodable(kind: OutputLook.BuiltIn) throws {
        var copy = kind.look(canvas: Self.uhd).duplicated(name: "Bản sao \(kind.rawValue)")
        copy.align(copy.regions.last!.id, to: .bottom)
        let data = try JSONEncoder().encode(copy)
        let decoded = try JSONDecoder().decode(OutputLook.self, from: data)
        #expect(decoded == copy)
        #expect(decoded.repaired().fixes.isEmpty)
    }

    // MARK: - Căn, phím mũi tên

    @Test("Căn sát mép vùng an toàn 3%")
    func alignEdges() {
        var look = Self.editable()
        let captions = Self.id(look, .captions)
        look.setPixelFrame(PixelRect(x: 500, y: 500, width: 600, height: 200), of: captions)
        look.align(captions, to: .left)
        #expect(Self.rounded(look.pixelFrame(of: captions))?.x == 58)
        look.align(captions, to: .right)
        #expect(Self.rounded(look.pixelFrame(of: captions))?.x == 1262)
        look.align(captions, to: .top)
        #expect(Self.rounded(look.pixelFrame(of: captions))?.y == 32)
        look.align(captions, to: .bottom)
        #expect(Self.rounded(look.pixelFrame(of: captions))?.y == 848)
        #expect(Self.rounded(look.pixelFrame(of: captions))?.width == 600)
    }

    @Test("Căn giữa ngang và giữa dọc")
    func alignCenter() {
        var look = Self.editable()
        let captions = Self.id(look, .captions)
        look.setPixelFrame(PixelRect(x: 10, y: 10, width: 600, height: 200), of: captions)
        look.align(captions, to: .centerX)
        look.align(captions, to: .centerY)
        #expect(Self.rounded(look.pixelFrame(of: captions)) == PixelRect(x: 660, y: 440, width: 600, height: 200))
    }

    @Test("Phủ kín khung vẽ")
    func alignFill() {
        var look = Self.editable()
        let captions = Self.id(look, .captions)
        look.align(captions, to: .fill)
        #expect(look.region(for: .captions)?.frame == .full)
    }

    @Test("Căn với vùng an toàn tuỳ chọn")
    func alignCustomInset() {
        var look = Self.editable()
        let captions = Self.id(look, .captions)
        look.setPixelFrame(PixelRect(x: 500, y: 500, width: 600, height: 200), of: captions)
        look.align(captions, to: .left, safeInset: 0)
        #expect(Self.rounded(look.pixelFrame(of: captions))?.x == 0)
        look.align(captions, to: .bottom, safeInset: 0.05)
        #expect(Self.rounded(look.pixelFrame(of: captions))?.y == 826)
    }

    @Test("Phím mũi tên: 1 điểm ảnh, giữ ⇧ là 10")
    func nudge() {
        var look = Self.editable()
        let captions = Self.id(look, .captions)
        look.setPixelFrame(PixelRect(x: 500, y: 500, width: 600, height: 200), of: captions)
        look.nudge(captions, dx: 1, dy: 0)
        look.nudge(captions, dx: 0, dy: -10)
        #expect(Self.rounded(look.pixelFrame(of: captions)) == PixelRect(x: 501, y: 490, width: 600, height: 200))
    }

    @Test("Phím mũi tên ở mép: dừng ở mép, giữ cỡ")
    func nudgeAtEdge() {
        var look = Self.editable()
        let captions = Self.id(look, .captions)
        look.setPixelFrame(PixelRect(x: 0, y: 0, width: 600, height: 200), of: captions)
        look.nudge(captions, dx: -10, dy: -1)
        #expect(Self.rounded(look.pixelFrame(of: captions)) == PixelRect(x: 0, y: 0, width: 600, height: 200))
    }

    // MARK: - Hút

    static let snapBase: [(LookComponent, PixelRect, Bool)] = [
        (.slide, PixelRect(x: 1000, y: 1000, width: 400, height: 300), true),
        (.captions, PixelRect(x: 1500, y: 500, width: 200, height: 200), true),
    ]

    @Test("Ngưỡng hút 1% cạnh dài: 38,4 điểm ảnh ở 3840×2160")
    func snapThreshold() {
        #expect(LookEditing.snapThreshold(canvas: Self.uhd) == 38.4)
        #expect(LookEditing.snapThreshold(canvas: PixelSize(width: 1080, height: 1920)) == 19.2)
    }

    @Test("Cách mép vùng khác 30 điểm ảnh thì hút")
    func snapAt30() {
        let look = Self.custom(Self.snapBase)
        let moving = Self.id(look, .captions)
        let snapped = LookEditing.snapMove(
            PixelRect(x: 1430, y: 500, width: 200, height: 200), in: look, moving: moving)
        #expect(snapped.rect.x == 1400)
        #expect(snapped.rect.y == 500)
        #expect(snapped.guides == [CanvasGuide(axis: .vertical, position: 1400, source: .element)])
    }

    @Test("Cách 45 điểm ảnh thì không hút")
    func noSnapAt45() {
        let look = Self.custom(Self.snapBase)
        let rect = PixelRect(x: 1445, y: 500, width: 200, height: 200)
        let snapped = LookEditing.snapMove(rect, in: look, moving: Self.id(look, .captions))
        #expect(snapped.rect == rect)
        #expect(snapped.guides.isEmpty)
    }

    @Test("Vùng đang ẩn không làm đích hút")
    func hiddenNotSnapTarget() {
        var base = Self.snapBase
        base[0].2 = false
        let look = Self.custom(base)
        let rect = PixelRect(x: 1430, y: 500, width: 200, height: 200)
        #expect(LookEditing.snapMove(rect, in: look, moving: Self.id(look, .captions)).rect == rect)
    }

    @Test("Hút vào mép vùng an toàn 3%, không phải 5% của trình soạn trang")
    func snapSafeEdge() {
        let look = Self.custom(Self.snapBase)
        let snapped = LookEditing.snapMove(
            PixelRect(x: 110, y: 500, width: 200, height: 200), in: look, moving: Self.id(look, .captions))
        #expect(abs(snapped.rect.x - 115.2) < 1e-9)
        #expect(snapped.guides.first?.source == .safeEdge)
    }

    @Test("Đổi cỡ: mép đang kéo hút vào vùng khác")
    func snapResize() {
        let look = Self.custom(Self.snapBase)
        let snapped = LookEditing.snapResize(
            PixelRect(x: 500, y: 500, width: 870, height: 200), handle: .right, in: look,
            moving: Self.id(look, .captions))
        #expect(snapped.rect == PixelRect(x: 500, y: 500, width: 900, height: 200))
    }

    @Test("Đổi cỡ: cỡ nhỏ nhất 2% cạnh ngắn, rồi đặt khung nâng mỗi chiều lên 2% cạnh tương ứng")
    func resizedMinimum() {
        var look = Self.editable()
        let captions = Self.id(look, .captions)
        let start = PixelRect(x: 100, y: 100, width: 200, height: 200)
        let rect = LookEditing.resized(start, handle: .left, dx: 1000, dy: 0, keepAspect: false, in: look)
        #expect(abs(rect.width - 21.6) < 1e-9)
        look.setPixelFrame(rect, of: captions)
        #expect(Self.rounded(look.pixelFrame(of: captions))?.width == 39)
    }

    @Test("CanvasSnapping: vùng an toàn mặc định cho đúng kết quả cũ (5%)")
    func canvasSnappingDefaultInset() {
        let canvas = PixelSize.fullHD
        let rect = PixelRect(x: 90, y: 50, width: 300, height: 200)
        let byDefault = CanvasSnapping.snapMove(rect, canvas: canvas, others: [])
        let explicit = CanvasSnapping.snapMove(rect, canvas: canvas, others: [], safeInset: 0.05)
        #expect(byDefault.rect == explicit.rect)
        #expect(byDefault.rect.x == 96)
        let resize = CanvasSnapping.snapResize(rect, handle: .left, canvas: canvas, others: [])
        #expect(resize.rect.x == 96)
    }

    // MARK: - Kiểm tra bố cục

    @Test("Các bố cục dựng sẵn qua kiểm tra")
    func checkBuiltIns() {
        let issues = Dictionary(
            uniqueKeysWithValues: OutputLook.builtIns(canvas: Self.uhd).map { look in
                (look.id, LookEditing.check(look).map(\.kind))
            })
        #expect(issues[OutputLook.BuiltIn.fullScreen.id] == [.captionsOverSlide])
        #expect(issues[OutputLook.BuiltIn.sourceLeft.id] == [.outsideSafeArea])
        #expect(issues[OutputLook.BuiltIn.sourceFull.id] == [.outsideSafeArea])
        #expect(issues[OutputLook.BuiltIn.textCaptions.id] == [.outsideSafeArea])
        // Hai bố cục thêm cho sự kiện 2026-12-02: nằm gọn trong vùng an toàn, phụ đề không đè chữ, không vùng nào
        // bị che.
        #expect(issues[OutputLook.BuiltIn.textLeft.id] == [])
        #expect(issues[OutputLook.BuiltIn.captionBlock.id] == [])
        #expect(issues[OutputLook.BuiltIn.captionsTop.id] == [])
    }

    @Test("Bố cục dựng sẵn: mã cố định, không trùng, thứ tự cũ giữ nguyên")
    func builtInIdentity() {
        let ids = OutputLook.BuiltIn.allCases.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(
            OutputLook.BuiltIn.allCases.prefix(4).map(\.rawValue) == [
                "full-screen", "source-left", "source-full", "text-captions",
            ])
        #expect(OutputLook.BuiltIn.textLeft.id == UUID(hashing: "look:builtin:text-left"))
        for look in OutputLook.builtIns(canvas: Self.uhd) {
            #expect(look.builtIn && look.repaired().fixes.isEmpty, "\(look.name)")
        }
    }

    @Test("Chữ toàn màn, phụ đề dải dưới: phụ đề không đè trang chiếu")
    func textCaptionsNoOverlap() {
        let look = OutputLook.BuiltIn.textCaptions.look(canvas: .fullHD)
        #expect(!LookEditing.check(look).contains { $0.kind == .captionsOverSlide })
    }

    @Test("Phụ đề đè trang chiếu: cảnh báo, phần diện tích phụ đề nằm trên trang")
    func captionsOverSlide() {
        let look = Self.custom([
            (.slide, PixelRect(x: 0, y: 0, width: 3840, height: 1080), true),
            (.captions, PixelRect(x: 400, y: 980, width: 1000, height: 400), true),
        ])
        let issue = LookEditing.check(look).first { $0.kind == .captionsOverSlide }
        #expect(issue?.severity == .warning)
        #expect(issue?.regionIDs == [Self.id(look, .captions), Self.id(look, .slide)])
        #expect(abs((issue?.share ?? 0) - 0.25) < 1e-9)
    }

    @Test("Sửa nhanh phụ đề đè chữ: còn chỗ thì dời phụ đề xuống ngay dưới trang chiếu")
    func moveCaptionsBelowSlideFits() {
        var look = Self.custom([
            (.slide, PixelRect(x: 0, y: 117, width: 3840, height: 1080), true),
            (.captions, PixelRect(x: 400, y: 980, width: 1000, height: 400), true),
        ])
        look.moveCaptionsBelowSlide()
        let captions = Self.rounded(look.pixelFrame(of: Self.id(look, .captions)))
        let slide = Self.rounded(look.pixelFrame(of: Self.id(look, .slide)))
        #expect(captions?.y == 1197)
        #expect(captions?.height == 400 && captions?.x == 400)
        #expect(slide?.height == 1080)
        #expect(!LookEditing.check(look).contains { $0.kind == .captionsOverSlide })
    }

    @Test("Sửa nhanh phụ đề đè chữ: hết chỗ thì thu trang chiếu, phụ đề sát mép dưới vùng an toàn")
    func moveCaptionsBelowSlideShrinks() {
        for canvas in Self.canvases {
            var look = Self.editable(.fullScreen, canvas: canvas)
            #expect(LookEditing.check(look).contains { $0.kind == .captionsOverSlide })
            look.moveCaptionsBelowSlide()
            #expect(!LookEditing.check(look).contains { $0.kind == .captionsOverSlide }, "\(canvas)")
            let captions = Self.rounded(look.pixelFrame(of: Self.id(look, .captions)))
            let bottom = (canvas.height * (1 - LookEditing.safeInset)).rounded(.down)
            #expect((captions?.y ?? 0) + (captions?.height ?? 0) <= bottom)
        }
    }

    @Test("Sửa nhanh phụ đề đè chữ: phụ đề khoá hoặc bố cục dựng sẵn thì không đổi")
    func moveCaptionsBelowSlideLocked() {
        var look = Self.editable(.fullScreen)
        look.setLocked(true, of: Self.id(look, .captions))
        let before = look
        look.moveCaptionsBelowSlide()
        #expect(look == before)
        var builtIn = OutputLook.BuiltIn.fullScreen.look(canvas: .fullHD)
        let original = builtIn
        builtIn.moveCaptionsBelowSlide()
        #expect(builtIn == original)
    }

    @Test("Phụ đề hoặc trang chiếu đang ẩn thì không báo đè")
    func hiddenNoOverlap() {
        let look = Self.custom([
            (.slide, PixelRect(x: 0, y: 0, width: 3840, height: 2160), true),
            (.captions, PixelRect(x: 400, y: 980, width: 1000, height: 400), false),
        ])
        #expect(!LookEditing.check(look).contains { $0.kind == .captionsOverSlide })
    }

    @Test("Không có trang chiếu: cảnh báo; trang chiếu ẩn: ghi chú")
    func slideMissingOrHidden() {
        var look = Self.editable()
        let slide = Self.id(look, .slide)
        look.setVisible(false, of: slide)
        let hidden = LookEditing.check(look)
        #expect(hidden.contains(LookIssue(kind: .hiddenSlide, severity: .note, regionIDs: [slide])))
        look.removeRegion(slide)
        let missing = LookEditing.check(look)
        #expect(missing.contains(LookIssue(kind: .noSlide, severity: .warning, regionIDs: [])))
        #expect(!missing.contains { $0.kind == .hiddenSlide })
    }

    @Test("Ra ngoài vùng an toàn: ghi chú; vùng phủ kín và nền không bị báo")
    func outsideSafeArea() {
        let look = Self.custom([
            (.background, PixelRect(x: 0, y: 0, width: 1000, height: 1000), true),
            (.input(.zoomWindow), PixelRect(x: 0, y: 0, width: 3840, height: 2160), true),
            (.slide, PixelRect(x: 115.2, y: 64.8, width: 3609.6, height: 2030.4), true),
            (.captions, PixelRect(x: 0, y: 1800, width: 3840, height: 300), true),
        ])
        let notes = LookEditing.check(look).filter { $0.kind == .outsideSafeArea }
        #expect(notes.map(\.regionIDs) == [[Self.id(look, .captions)]])
        #expect(notes.first?.severity == .note)
    }

    @Test("Vùng bị nguồn vào nằm trên che từ 95%: cảnh báo; trang chiếu, phụ đề nằm trên không tính là che")
    func coveredRegion() {
        let look = Self.custom([
            (.slide, PixelRect(x: 400, y: 400, width: 1000, height: 600), true),
            (.input(.zoomWindow), PixelRect(x: 380, y: 400, width: 1020, height: 580), true),
            (.captions, PixelRect(x: 0, y: 0, width: 3840, height: 2160), true),
        ])
        let covered = LookEditing.check(look).filter { $0.kind == .coveredRegion }
        #expect(covered.map(\.regionIDs) == [[Self.id(look, .slide), Self.id(look, .input(.zoomWindow))]])
        #expect(abs((covered.first?.share ?? 0) - 580.0 / 600.0) < 1e-9)
    }

    @Test("Che dưới 95% hoặc vùng che đang ẩn thì không báo")
    func notCovered() {
        let partly = Self.custom([
            (.slide, PixelRect(x: 400, y: 400, width: 1000, height: 600), true),
            (.input(.zoomWindow), PixelRect(x: 400, y: 400, width: 1000, height: 560), true),
        ])
        #expect(!LookEditing.check(partly).contains { $0.kind == .coveredRegion })
        let hidden = Self.custom([
            (.slide, PixelRect(x: 400, y: 400, width: 1000, height: 600), true),
            (.input(.zoomWindow), PixelRect(x: 0, y: 0, width: 3840, height: 2160), false),
        ])
        #expect(!LookEditing.check(hidden).contains { $0.kind == .coveredRegion })
    }

    @Test("Thứ tự kết quả: cảnh báo trước, ghi chú sau, theo thứ tự loại")
    func checkOrder() {
        let look = Self.custom([
            (.captions, PixelRect(x: 0, y: 1900, width: 3840, height: 200), true),
            (.input(.zoomWindow), PixelRect(x: 0, y: 0, width: 3840, height: 2160), true),
        ])
        let kinds = LookEditing.check(look).map(\.kind)
        #expect(kinds == [.noSlide, .coveredRegion, .outsideSafeArea])
        let severities = LookEditing.check(look).map(\.severity)
        #expect(severities == [.warning, .warning, .note])
    }

    @Test("Mã mục kiểm tra ổn định: loại và mã vùng")
    func issueIDs() {
        let look = OutputLook.fullScreen(canvas: .fullHD)
        let first = LookEditing.check(look)
        #expect(first == LookEditing.check(look))
        let captions = Self.id(look, .captions)
        let slide = Self.id(look, .slide)
        #expect(first.first?.id == "captionsOverSlide:\(captions.uuidString):\(slide.uuidString)")
    }

    // MARK: - Tính chất

    @Test("500 chuỗi thao tác ngẫu nhiên: bố cục luôn đúng ràng buộc (repaired không sửa gì)")
    func randomOperationsKeepInvariants() {
        var random = LookRandom(state: 0x7B2A)
        let components: [LookComponent] = [.background, .slide, .captions, .input(.zoomWindow), Self.camera]
        let odd = [
            PixelSize(width: 100, height: 40), PixelSize(width: 1080, height: 1920), PixelSize(width: 5, height: 5),
        ]
        let sizes = Self.canvases + odd
        let wild: [Double] = [-500, -1, 0, 0.4, 1, 17.5, 960, 1919.6, 4000, 1e9, .nan, .infinity, -.infinity]
        func value(_ limit: Double) -> Double {
            Bool.random(using: &random)
                ? wild.randomElement(using: &random)!
                : Double.random(in: -100...(limit + 100), using: &random)
        }
        for sequence in 0..<500 {
            let kind = OutputLook.BuiltIn.allCases.randomElement(using: &random)!
            let canvas = Self.canvases.randomElement(using: &random)!
            var look = kind.look(canvas: canvas).duplicated(name: "Chuỗi \(sequence)")
            for step in 0..<Int.random(in: 5...30, using: &random) {
                let target = look.regions.randomElement(using: &random)?.id ?? UUID()
                let width = look.canvasSize.width
                let height = look.canvasSize.height
                switch Int.random(in: 0..<14, using: &random) {
                case 0:
                    look.setPixelFrame(
                        PixelRect(x: value(width), y: value(height), width: value(width), height: value(height)),
                        of: target)
                case 1: look.setVisible(Bool.random(using: &random), of: target)
                case 2: look.setLocked(Bool.random(using: &random), of: target)
                case 3: look.setFit([.fit, .fill, .stretch].randomElement(using: &random)!, of: target)
                case 4: look.bringForward(target)
                case 5: look.sendBackward(target)
                case 6:
                    look.move(
                        regionAt: Int.random(in: -1...5, using: &random), to: Int.random(in: -1...5, using: &random))
                case 7: look.addRegion(components.randomElement(using: &random)!)
                case 8: look.removeRegion(target)
                case 9: look.setCanvasSize(sizes.randomElement(using: &random)!)
                case 10:
                    look.align(
                        target, to: LookAlignment.allCases.randomElement(using: &random)!,
                        safeInset: Double.random(in: 0...0.2, using: &random))
                case 11: look.nudge(target, dx: value(20), dy: value(20))
                case 12:
                    let start = look.pixelFrame(of: target) ?? PixelRect(x: 0, y: 0, width: 10, height: 10)
                    let handle = ResizeHandle.all.randomElement(using: &random)!
                    let rect = LookEditing.resized(
                        start, handle: handle, dx: value(width), dy: value(height),
                        keepAspect: Bool.random(using: &random), in: look)
                    let snapped = LookEditing.snapResize(rect, handle: handle, in: look, moving: target)
                    look.setPixelFrame(snapped.rect, of: target)
                default:
                    let start = look.pixelFrame(of: target) ?? PixelRect(x: 0, y: 0, width: 10, height: 10)
                    var moved = start
                    moved.x += value(width)
                    moved.y += value(height)
                    look.setPixelFrame(LookEditing.snapMove(moved, in: look, moving: target).rect, of: target)
                }
                let fixes = look.repaired().fixes
                #expect(fixes.isEmpty, "Chuỗi \(sequence), bước \(step): \(fixes)")
                if !fixes.isEmpty { return }
                _ = LookEditing.check(look)
            }
        }
    }
}
