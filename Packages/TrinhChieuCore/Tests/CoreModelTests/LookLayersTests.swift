import Foundation
import Testing

@testable import CoreModel

/// Cảnh đầu ra nhiều lớp và bộ lọc (TB.3 PR 1): mô hình, mã hoá, sửa khi đọc, thao tác soạn, kiểm tra bố cục.
@Suite("TB.3: nhiều lớp và bộ lọc")
struct LookLayersTests {
    static let logo: MediaID = "logo-hoi-thanh"
    static let plate = LookComponent.color(LookComponent.defaultColor)

    /// Bản sửa được của "Toàn màn" trên khung vẽ `canvas`.
    static func editable(canvas: PixelSize = .fullHD) -> OutputLook {
        OutputLook.fullScreen(canvas: canvas).duplicated(name: "Bản sửa", id: UUID(hashing: "test:tb3"))
    }

    static func json(_ value: some Encodable) throws -> String {
        String(decoding: try ShowCommand.makeEncoder().encode(value), as: UTF8.self)
    }

    // MARK: - Mã hoá

    @Test("JSON của ba thành phần mới: lớp phủ, ảnh, mảng màu")
    func newComponentsJSON() throws {
        #expect(try Self.json(LookComponent.foreground) == #"{"type":"foreground"}"#)
        #expect(try Self.json(LookComponent.image(Self.logo)) == #"{"media":"logo-hoi-thanh","type":"image"}"#)
        #expect(try Self.json(Self.plate) == ##"{"color":"#00000099","type":"color"}"##)
        for component in [LookComponent.foreground, .image(Self.logo), Self.plate] {
            let data = try ShowCommand.makeEncoder().encode(component)
            #expect(try JSONDecoder().decode(LookComponent.self, from: data) == component)
        }
    }

    @Test("Vùng không tên, không lọc: JSON không sinh khoá mới (tệp cũ ghi lại không đổi)")
    func plainRegionHasNoNewKeys() throws {
        let region = LookRegion(id: fixedID(1), component: .slide)
        let text = try Self.json(region)
        #expect(!text.contains("filters"))
        #expect(!text.contains("name"))
    }

    @Test("Tên và bộ lọc khứ hồi qua JSON; bộ lọc chỉ ghi thông số khác mặc định")
    func filtersRoundTrip() throws {
        let filters = LookFilters(
            crop: EdgeInsets(top: 0.1, right: 0, bottom: 0.05, left: 0), saturation: 0, cornerRadius: 0.2)
        let region = LookRegion(
            id: fixedID(2), component: .image(Self.logo), name: "Logo góc phải", filters: filters)
        let text = try Self.json(region)
        #expect(text.contains(#""name":"Logo góc phải""#))
        #expect(text.contains(#""filters":{"cornerRadius":0.2,"crop":[0.1,0,0.05,0],"saturation":0}"#))
        let decoded = try JSONDecoder().decode(LookRegion.self, from: Data(text.utf8))
        #expect(decoded == region)
    }

    @Test("Bộ lọc thiếu khoá thì lấy mặc định")
    func filtersDefaults() throws {
        let filters = try JSONDecoder().decode(LookFilters.self, from: Data(#"{"blurRadius":12}"#.utf8))
        #expect(filters == LookFilters(blurRadius: 12))
        #expect(try JSONDecoder().decode(LookFilters.self, from: Data("{}".utf8)).isNone)
    }

    @Test("Bố cục dựng sẵn khứ hồi không đổi, không vùng nào có tên hay bộ lọc")
    func builtInsUnchanged() throws {
        for look in OutputLook.builtIns(canvas: .fullHD) {
            #expect(look.regions.allSatisfy { $0.name == nil && $0.filters.isNone })
            let text = String(decoding: try DocumentCoding.encode(look), as: UTF8.self)
            #expect(!text.contains("filters"))
        }
    }

    @Test("Đọc tệp có lớp ảnh, mảng màu, lớp phủ, hai vùng cùng một nguồn vào")
    func decodesLayeredFile() throws {
        let json = """
            {"schemaVersion": 1, "id": "00000000-0000-4000-8000-000000000020", "name": "Chúa Nhật · logo",
             "canvasSize": [3840, 2160], "builtIn": false, "regions": [
              {"id": "00000000-0000-4000-8000-000000000021", "component": {"type": "background"},
               "frame": [0, 0, 1, 1], "filters": {"blurRadius": 20}},
              {"id": "00000000-0000-4000-8000-000000000022", "component": {"type": "input", "source": "zoom-window"},
               "frame": [0.03, 0.05, 0.45, 0.6], "filters": {"cornerRadius": 0.05}},
              {"id": "00000000-0000-4000-8000-000000000023", "component": {"type": "input", "source": "zoom-window"},
               "frame": [0.52, 0.05, 0.45, 0.6], "filters": {"crop": [0, 0, 0, 0.5], "flipHorizontal": true}},
              {"id": "00000000-0000-4000-8000-000000000024", "component": {"type": "slide"}, "frame": [0, 0, 1, 1]},
              {"id": "00000000-0000-4000-8000-000000000025", "component": {"type": "foreground"},
               "frame": [0, 0, 1, 1]},
              {"id": "00000000-0000-4000-8000-000000000026", "component": {"type": "color", "color": "#00000099"},
               "frame": [0, 0.8, 1, 0.2], "name": "Tấm nền phụ đề"},
              {"id": "00000000-0000-4000-8000-000000000027", "component": {"type": "captions"},
               "frame": [0.05, 0.77, 0.9, 0.18]},
              {"id": "00000000-0000-4000-8000-000000000028", "component": {"type": "image", "media": "logo-hoi-thanh"},
               "frame": [0.77, 0.03, 0.2, 0.2], "opacity": 0.8}
            ]}
            """
        let look = try DocumentCoding.decode(OutputLook.self, from: Data(json.utf8))
        #expect(look.regions(for: .input(.zoomWindow)).map(\.id) == [fixedID(0x22), fixedID(0x23)])
        #expect(look.region(for: .input(.zoomWindow))?.id == fixedID(0x22))
        #expect(look.regions[5].name == "Tấm nền phụ đề")
        #expect(look.regions[7].component == .image(Self.logo))
        let (repaired, fixes) = look.repaired()
        // Phần cắt trái 0,5 vượt 0,45: kẹp lại; mọi vùng giữ nguyên.
        #expect(fixes == ["Bộ lọc của vùng thứ 3 ngoài khoảng cho phép, đã kẹp lại."])
        #expect(repaired.regions.count == 8)
        #expect(repaired.regions[2].filters.crop.left == 0.45)
        #expect(repaired.regions[2].filters.flipHorizontal)
    }

    // MARK: - Sửa khi đọc

    @Test("Sửa khi đọc: lớp phủ trùng bị bỏ; ảnh, mảng màu trùng thì giữ")
    func repairKeepsRepeatableLayers() {
        let look = OutputLook(
            id: fixedID(40), name: "Trùng", canvasSize: .fullHD,
            regions: [
                LookRegion(id: fixedID(41), component: .foreground),
                LookRegion(id: fixedID(42), component: .image(Self.logo)),
                LookRegion(id: fixedID(43), component: .image(Self.logo)),
                LookRegion(id: fixedID(44), component: Self.plate),
                LookRegion(id: fixedID(45), component: Self.plate),
                LookRegion(id: fixedID(46), component: .foreground),
            ])
        let (repaired, fixes) = look.repaired()
        #expect(fixes.count == 1)
        #expect(repaired.regions.map(\.id) == [41, 42, 43, 44, 45].map(fixedID))
    }

    @Test("Sửa khi đọc: trang chiếu và phụ đề bỏ làm mờ, lật; giá trị không phải số về mặc định")
    func repairFiltersForText() {
        let bad = LookFilters(brightness: .nan, contrast: 5, blurRadius: 10, flipHorizontal: true)
        let look = OutputLook(
            id: fixedID(50), name: "Chữ", canvasSize: .fullHD,
            regions: [
                LookRegion(id: fixedID(51), component: .slide, filters: bad),
                LookRegion(id: fixedID(52), component: .background, filters: LookFilters(blurRadius: 99)),
            ])
        let (repaired, fixes) = look.repaired()
        #expect(fixes.count == 2)
        #expect(repaired.regions[0].filters == LookFilters(contrast: 2))
        #expect(repaired.regions[1].filters == LookFilters(blurRadius: 40))
        #expect(repaired.repaired().fixes.isEmpty)
    }

    @Test("Kẹp bộ lọc: mỗi thông số vào khoảng của nó")
    func clampFilters() {
        let wild = LookFilters(
            crop: EdgeInsets(top: -1, right: 0.9, bottom: .infinity, left: 0.2), brightness: -3, contrast: -1,
            saturation: 9, blurRadius: -5, cornerRadius: 2, flipHorizontal: true)
        let expected = LookFilters(
            crop: EdgeInsets(top: 0, right: 0.45, bottom: 0, left: 0.2), brightness: -1, contrast: 0, saturation: 2,
            blurRadius: 0, cornerRadius: 0.5, flipHorizontal: true)
        #expect(wild.clamped() == expected)
        #expect(LookFilters.none.clamped().isNone)
    }

    // MARK: - Thêm, nhân bản

    @Test("Thêm ảnh: ô rộng 20% ở góc trên phải trong vùng an toàn, vuông theo điểm ảnh khi chưa biết tỉ lệ")
    func addImageDefaultFrame() throws {
        var look = Self.editable()
        let idAdded = look.addRegion(.image(Self.logo))
        let id = try #require(idAdded)
        #expect(look.regions.last?.id == id)
        #expect(look.regions.last?.fit == .fit)
        let frame = try #require(look.pixelFrame(of: id))
        #expect(abs(frame.width - 384) < 1e-6)
        #expect(abs(frame.height - 384) < 1e-6)
        #expect(abs(frame.x + frame.width - 1920 * 0.97) < 1e-6)
        #expect(abs(frame.y - 1080 * 0.03) < 1e-6)
    }

    @Test("Thêm ảnh có tỉ lệ 2:1: giữ tỉ lệ ảnh")
    func addImageKeepsAspect() throws {
        var look = Self.editable()
        let idAdded = look.addRegion(.image(Self.logo), aspect: 2)
        let id = try #require(idAdded)
        let frame = try #require(look.pixelFrame(of: id))
        #expect(abs(frame.width / frame.height - 2) < 1e-6)
    }

    @Test("Thêm mảng màu: dải dưới cùng cao 20%, thêm được nhiều lần")
    func addColorRepeatable() throws {
        var look = Self.editable()
        let firstAdded = look.addRegion(Self.plate)
        let first = try #require(firstAdded)
        let secondAdded = look.addRegion(Self.plate)
        let second = try #require(secondAdded)
        #expect(first != second)
        #expect(look.regions.first { $0.id == first }?.frame == UnitRect(x: 0, y: 0.8, width: 1, height: 0.2))
        #expect(look.regions(for: Self.plate).count == 2)
    }

    @Test("Nguồn vào thêm được lần nữa (hai cửa sổ cạnh nhau)")
    func addInputTwice() {
        var look = Self.editable()
        #expect(look.addRegion(.input(.zoomWindow)) != nil)
        #expect(look.regions(for: .input(.zoomWindow)).count == 2)
    }

    @Test("Thêm lớp phủ: phủ kín, ngay dưới phụ đề; chỉ một")
    func addForeground() throws {
        var look = Self.editable()
        let idAdded = look.addRegion(.foreground)
        let id = try #require(idAdded)
        let components = look.regions.map(\.component)
        #expect(components == [.background, .input(.zoomWindow), .slide, .foreground, .captions])
        #expect(look.regions.first { $0.id == id }?.frame == .full)
        #expect(look.addRegion(.foreground) == nil)
    }

    @Test("Tối đa 16 vùng: vùng thứ 17 không thêm, không nhân bản")
    func maximumRegions() throws {
        var look = Self.editable()
        var last: UUID?
        while look.regions.count < LookEditing.maximumRegions {
            last = look.addRegion(.image(Self.logo))
            #expect(last != nil)
        }
        let lastID = try #require(last)
        let before = look
        #expect(look.addRegion(Self.plate) == nil)
        #expect(look.duplicateRegion(lastID) == nil)
        #expect(look == before)
    }

    @Test("Nhân bản: cùng thành phần, tên, bộ lọc; dời 2%; nằm ngay trên vùng gốc; mở khoá")
    func duplicate() throws {
        var look = Self.editable()
        let idAdded = look.addRegion(.image(Self.logo))
        let id = try #require(idAdded)
        look.rename(id, to: "Logo")
        look.setFilters(LookFilters(cornerRadius: 0.2), of: id)
        look.setLocked(true, of: id)
        look.move(regionAt: look.regions.count - 1, to: 1)
        let copyIDAdded = look.duplicateRegion(id)
        let copyID = try #require(copyIDAdded)
        #expect(look.regions[2].id == copyID)
        let original = look.regions[1]
        let copy = look.regions[2]
        #expect(copy.component == original.component)
        #expect(copy.name == "Logo")
        #expect(copy.filters == original.filters)
        #expect(!copy.locked)
        #expect(abs(copy.frame.y - original.frame.y - 0.02) < 1e-9)
        // Sát mép phải: không dời ra ngoài, kẹp lại.
        #expect(copy.frame.isClamped)
    }

    @Test("Nhân bản trang chiếu, phụ đề: nil; nền thì được")
    func duplicateSingleRole() {
        var look = Self.editable()
        let before = look
        for component in [LookComponent.slide, .captions] {
            #expect(look.duplicateRegion(look.region(for: component)!.id) == nil)
        }
        #expect(look == before)
        let background = look.region(for: .background)!.id
        let copy = look.duplicateRegion(background)
        #expect(copy != nil)
        #expect(look.regions(for: .background).count == 2)
        #expect(look.regions.firstIndex { $0.id == copy } == look.regions.firstIndex { $0.id == background }! + 1)
    }

    @Test("Nhân bản vùng mờ khi đã đủ hai vùng mờ: bản sao bỏ làm mờ")
    func duplicateDropsBlurOverLimit() throws {
        var look = Self.editable()
        let aAdded = look.addRegion(.image(Self.logo))
        let a = try #require(aAdded)
        let bAdded = look.addRegion(Self.plate)
        let b = try #require(bAdded)
        look.setFilters(LookFilters(blurRadius: 10), of: a)
        look.setFilters(LookFilters(blurRadius: 10), of: b)
        let copyAdded = look.duplicateRegion(a)
        let copy = try #require(copyAdded)
        #expect(look.regions.first { $0.id == copy }?.filters.blurRadius == 0)
    }

    // MARK: - Tên, bộ lọc, độ mờ

    @Test("Đổi tên: cắt khoảng trắng; rỗng thì bỏ tên")
    func rename() {
        var look = Self.editable()
        let slide = look.region(for: .slide)!.id
        look.rename(slide, to: "  Lời bài hát  ")
        #expect(look.region(for: .slide)?.name == "Lời bài hát")
        look.rename(slide, to: "   ")
        #expect(look.region(for: .slide)?.name == nil)
    }

    @Test("Đặt bộ lọc: kẹp giá trị; trang chiếu và phụ đề không nhận làm mờ, lật")
    func setFiltersClampsAndProtectsText() {
        var look = Self.editable()
        let slide = look.region(for: .slide)!.id
        let background = look.region(for: .background)!.id
        look.setFilters(LookFilters(saturation: 5, blurRadius: 10, flipHorizontal: true), of: slide)
        #expect(look.region(for: .slide)?.filters == LookFilters(saturation: 2))
        look.setFilters(LookFilters(blurRadius: 100, flipHorizontal: true), of: background)
        #expect(look.region(for: .background)?.filters == LookFilters(blurRadius: 40, flipHorizontal: true))
        #expect(!look.canBlur(slide))
        look.resetFilters(of: background)
        #expect(look.region(for: .background)?.filters.isNone == true)
    }

    @Test("Tối đa 2 vùng làm mờ: vùng thứ ba giữ bán kính cũ, các thông số khác vẫn đổi")
    func blurLimit() throws {
        var look = Self.editable()
        let background = look.region(for: .background)!.id
        let input = look.region(for: .input(.zoomWindow))!.id
        let logoAdded = look.addRegion(.image(Self.logo))
        let logo = try #require(logoAdded)
        look.setFilters(LookFilters(blurRadius: 20), of: background)
        look.setFilters(LookFilters(blurRadius: 8), of: input)
        #expect(!look.canBlur(logo))
        #expect(look.canBlur(background))
        look.setFilters(LookFilters(saturation: 0, blurRadius: 5), of: logo)
        #expect(look.regions.first { $0.id == logo }?.filters == LookFilters(saturation: 0))
        // Vùng đã mờ vẫn đổi được bán kính.
        look.setFilters(LookFilters(blurRadius: 30), of: background)
        #expect(look.region(for: .background)?.filters.blurRadius == 30)
        // Bỏ mờ một vùng thì vùng khác mờ được.
        look.resetFilters(of: input)
        look.setFilters(LookFilters(blurRadius: 5), of: logo)
        #expect(look.regions.first { $0.id == logo }?.filters.blurRadius == 5)
    }

    @Test("Độ mờ kẹp trong 0...1; không phải số thì không đổi")
    func setOpacity() {
        var look = Self.editable()
        let slide = look.region(for: .slide)!.id
        look.setOpacity(1.5, of: slide)
        #expect(look.region(for: .slide)?.opacity == 1)
        look.setOpacity(0.4, of: slide)
        look.setOpacity(.nan, of: slide)
        #expect(look.region(for: .slide)?.opacity == 0.4)
        look.setOpacity(-1, of: slide)
        #expect(look.region(for: .slide)?.opacity == 0)
    }

    @Test("Bố cục dựng sẵn: thao tác mới không đổi gì")
    func builtInIgnoresNewEdits() {
        var look = OutputLook.fullScreen(canvas: .fullHD)
        let before = look
        let background = look.region(for: .background)!.id
        let input = look.region(for: .input(.zoomWindow))!.id
        #expect(look.addRegion(.image(Self.logo)) == nil)
        #expect(look.duplicateRegion(input) == nil)
        look.rename(background, to: "Nền")
        look.setFilters(LookFilters(saturation: 0), of: background)
        look.setOpacity(0.5, of: background)
        look.resetFilters(of: background)
        #expect(look == before)
    }

    // MARK: - Kiểm tra bố cục

    @Test("Hơn 2 vùng làm mờ (tệp sửa tay): cảnh báo, kèm mọi vùng mờ")
    func tooManyBlurs() {
        var look = Self.editable()
        for index in look.regions.indices where !look.regions[index].component.carriesText {
            look.regions[index].filters.blurRadius = 4
        }
        look.regions.append(LookRegion(component: Self.plate, filters: LookFilters(blurRadius: 4)))
        let issue = LookEditing.check(look).first { $0.kind == .tooManyBlurs }
        #expect(issue?.severity == .warning)
        #expect(issue?.regionIDs.count == 3)
    }

    @Test("Ảnh không còn trong thư viện: cảnh báo thiếu ảnh")
    func missingMedia() throws {
        var look = Self.editable()
        let idAdded = look.addRegion(.image(Self.logo))
        let id = try #require(idAdded)
        #expect(!LookEditing.check(look).contains { $0.kind == .missingMedia })
        let issues = LookEditing.check(look) { $0 != Self.logo }
        #expect(issues.contains(LookIssue(kind: .missingMedia, severity: .warning, regionIDs: [id])))
    }

    @Test("Vùng đang hiện mà độ mờ 0 hoặc cắt hết: ghi chú; đang ẩn thì không báo")
    func invisibleLayer() throws {
        var look = Self.editable()
        let logoAdded = look.addRegion(.image(Self.logo))
        let logo = try #require(logoAdded)
        look.setOpacity(0, of: logo)
        #expect(LookEditing.check(look).contains(LookIssue(kind: .invisibleLayer, severity: .note, regionIDs: [logo])))
        look.setVisible(false, of: logo)
        #expect(!LookEditing.check(look).contains { $0.kind == .invisibleLayer })
        var cropped = Self.editable()
        let index = cropped.regions.count
        cropped.regions.append(
            LookRegion(
                component: Self.plate,
                filters: LookFilters(crop: EdgeInsets(top: 0, right: 0.5, bottom: 0, left: 0.5))))
        let id = cropped.regions[index].id
        #expect(LookEditing.check(cropped).contains { $0.kind == .invisibleLayer && $0.regionIDs == [id] })
    }

    @Test("Che vùng: ảnh và mảng màu đục là lớp che; bo góc, độ mờ dưới 1, màu trong suốt thì không")
    func coveringLayers() {
        let logo = LookRegion(id: fixedID(61), component: .image(Self.logo), frame: .full)
        let base = OutputLook(
            id: fixedID(60), name: "Che", canvasSize: .fullHD,
            regions: [LookRegion(id: fixedID(62), component: .slide), logo])
        let covered = LookEditing.check(base).filter { $0.kind == .coveredRegion }
        #expect(covered.map(\.regionIDs) == [[fixedID(62), fixedID(61)]])

        var rounded = base
        rounded.regions[1].filters.cornerRadius = 0.1
        var faded = base
        faded.regions[1].opacity = 0.9
        var tinted = base
        tinted.regions[1].component = Self.plate
        var solid = base
        solid.regions[1].component = .color(.black)
        #expect(!LookEditing.check(rounded).contains { $0.kind == .coveredRegion })
        #expect(!LookEditing.check(faded).contains { $0.kind == .coveredRegion })
        #expect(!LookEditing.check(tinted).contains { $0.kind == .coveredRegion })
        #expect(LookEditing.check(solid).contains { $0.kind == .coveredRegion })
    }

    @Test("Mảng màu tràn mép không bị báo ra ngoài vùng an toàn; ảnh sát mép thì báo")
    func colorBleedsEdges() throws {
        var look = Self.editable()
        let plateAdded = look.addRegion(Self.plate)
        let plate = try #require(plateAdded)
        let logoAdded = look.addRegion(.image(Self.logo))
        let logo = try #require(logoAdded)
        look.align(logo, to: .right, safeInset: 0)
        let outside = LookEditing.check(look).filter { $0.kind == .outsideSafeArea }.flatMap(\.regionIDs)
        #expect(!outside.contains(plate))
        #expect(outside.contains(logo))
    }

    @Test("Đếm bộ lọc đang bật: mặc định 0, cắt bốn cạnh tính một, mỗi nhóm khác mặc định tính một")
    func activeFilterCount() {
        #expect(LookFilters.none.activeCount == 0)
        var filters = LookFilters.none
        filters.crop = EdgeInsets(top: 0.1, right: 0.1, bottom: 0, left: 0.05)
        #expect(filters.activeCount == 1)
        filters.brightness = -0.45
        filters.saturation = 0.8
        filters.blurRadius = 12
        filters.flipHorizontal = true
        #expect(filters.activeCount == 5)
        // Màu viền hay thông số bóng khi chưa bật viền, bóng thì không tính.
        filters.borderColor = RGBA(red: 0, green: 0, blue: 0)
        filters.shadowOffset = 30
        #expect(filters.activeCount == 5)
        filters.borderWidth = 2
        filters.shadowRadius = 30
        filters.cornerRadius = 0.05
        filters.contrast = 1.2
        #expect(filters.activeCount == 9)
    }

    @Test("Vùng làm mờ liệt kê dưới lên; đủ 16 vùng thì không thêm được, dựng sẵn cũng không")
    func blurredAndCapacity() {
        var look = Self.editable()
        #expect(look.canAddRegion)
        #expect(look.blurredRegions.isEmpty)
        var blurred: [UUID] = []
        for _ in 0..<2 {
            guard let id = look.addRegion(Self.plate) else { return #expect(Bool(false)) }
            var filters = LookFilters.none
            filters.blurRadius = 10
            look.setFilters(filters, of: id)
            blurred.append(id)
        }
        #expect(look.blurredRegions.map(\.id) == blurred)
        while look.addRegion(Self.plate) != nil {}
        #expect(look.regions.count == LookEditing.maximumRegions)
        #expect(!look.canAddRegion)
        #expect(!OutputLook.fullScreen(canvas: .fullHD).canAddRegion)
    }

    @Test("Giữ ⌥ kéo tay nắm: cắt cạnh theo quãng kéo, kéo ra bớt cắt, kẹp 0 đến 45%")
    func optionDragCrops() {
        let frame = PixelRect(x: 100, y: 100, width: 400, height: 200)
        let corner = LookEditing.cropped(.zero, handle: [.left, .top], dx: 40, dy: 20, frame: frame)
        #expect(abs(corner.left - 0.1) < 1e-9)
        #expect(abs(corner.top - 0.1) < 1e-9)
        #expect(corner.right == 0 && corner.bottom == 0)
        let right = LookEditing.cropped(corner, handle: .right, dx: -80, dy: 50, frame: frame)
        #expect(abs(right.right - 0.2) < 1e-9)
        #expect(right.top == corner.top && right.left == corner.left)
        let back = LookEditing.cropped(corner, handle: .left, dx: -400, dy: 0, frame: frame)
        #expect(back.left == 0)
        let far = LookEditing.cropped(.zero, handle: .bottom, dx: 0, dy: -1_000, frame: frame)
        #expect(far.bottom == LookFilters.maximumCrop)
    }
}
