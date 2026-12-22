import Foundation
import Testing

@testable import CoreModel

// TV.6 PR 1: mờ phông camera (`plans/giai-doan-2/TE.1-TV.6-hieu-ung-chu-va-mo-phong.md` mục 4.1).

private func sortedJSON<T: Encodable>(_ value: T) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return String(decoding: try encoder.encode(value), as: UTF8.self)
}

@Suite("Mờ phông camera: định dạng")
struct BackdropBlurCodingTests {
    @Test("Tham chiếu không mờ: không có khoá backdropBlur; có thì khứ hồi; mức lạ đọc thành nil")
    func inputRef() throws {
        let plain = InputRef(id: InputSourceID("camera-a"), cutout: .person)
        #expect(!(try sortedJSON(plain)).contains("backdropBlur"))
        let blur = InputRef(id: InputSourceID("camera-a"), cutout: .blur, backdropBlur: .strong)
        let back = try JSONDecoder().decode(InputRef.self, from: Data(try sortedJSON(blur).utf8))
        #expect(back == blur)
        #expect(back.effectiveBackdropBlur == .strong)
        #expect(InputRef(id: InputSourceID("camera-a"), cutout: .blur).effectiveBackdropBlur == .medium)
        #expect(plain.effectiveBackdropBlur == nil)

        let odd = try sortedJSON(blur).replacingOccurrences(of: #""strong""#, with: #""extreme""#)
            .replacingOccurrences(of: #""blur""#, with: #""halo""#)
        let lenient = try JSONDecoder().decode(InputRef.self, from: Data(odd.utf8))
        #expect(lenient.cutout == nil && lenient.backdropBlur == nil)
    }

    @Test("Vùng: khứ hồi mức mờ; vùng cũ ghi lại không có khoá mới")
    func region() throws {
        let old = LookRegion(id: UUID(hashing: "r"), component: .input(.mainCamera))
        #expect(!(try sortedJSON(old)).contains("backdropBlur"))
        let region = LookRegion(
            id: UUID(hashing: "r"), component: .input(.mainCamera), cutout: .blur, backdropBlur: .light)
        let back = try JSONDecoder().decode(LookRegion.self, from: Data(try sortedJSON(region).utf8))
        #expect(back == region)
    }

    @Test("Bán kính theo cỡ khung")
    func radius() {
        #expect(BackdropBlur.medium.radius(forHeight: 1080) == 24)
        #expect(BackdropBlur.strong.radius(forHeight: 2160) == 80)
        #expect(BackdropBlur.light.radius(forHeight: 540) == 6)
        #expect(BackdropBlur.light.radius(forHeight: .nan) == 0)
    }
}

@Suite("Mờ phông camera: soạn bố cục")
struct BackdropBlurEditingTests {
    static func look() -> OutputLook {
        OutputLook.BuiltIn.personBesideText.look(canvas: .fullHD).duplicated(name: "Thử", id: UUID(hashing: "look"))
    }

    static func cameraID(_ look: OutputLook) -> UUID {
        look.regions.first { $0.component == .input(.mainCamera) }!.id
    }

    @Test("Đặt phông: mờ có mức, bỏ phông thì xoá mức; vùng không phải camera không đổi")
    func setBackdrop() {
        var look = Self.look()
        let camera = Self.cameraID(look)
        look.setBackdrop(.blur, level: .strong, of: camera)
        #expect(look.regions.first { $0.id == camera }?.cutout == .blur)
        #expect(look.regions.first { $0.id == camera }?.backdropBlur == .strong)
        look.setBackdrop(.person, level: .light, of: camera)
        #expect(look.regions.first { $0.id == camera }?.backdropBlur == nil)
        look.setBackdrop(nil, of: camera)
        #expect(look.regions.first { $0.id == camera }?.cutout == nil)

        let slide = look.regions.first { $0.component == .slide }!.id
        look.setBackdrop(.blur, of: slide)
        #expect(look.regions.first { $0.id == slide }?.cutout == nil)

        var builtIn = OutputLook.BuiltIn.personBesideText.look(canvas: .fullHD)
        builtIn.setBackdrop(.blur, of: Self.cameraID(builtIn))
        #expect(builtIn.regions.first { $0.component == .input(.mainCamera) }?.cutout == .person)
    }

    @Test("Mờ phông vẫn đục, không báo người đè chữ; bỏ phông thì không đục")
    func opaqueAndIssues() {
        let blur = LookRegion(component: .input(.mainCamera), cutout: .blur)
        let cut = LookRegion(component: .input(.mainCamera), cutout: .person)
        #expect(LookEditing.isOpaque(blur))
        #expect(!LookEditing.isOpaque(cut))

        var look = OutputLook.BuiltIn.personOverSlide.look(canvas: .fullHD).duplicated(
            name: "Thử", id: UUID(hashing: "over"))
        let camera = Self.cameraID(look)
        #expect(LookEditing.check(look).contains { $0.kind == .personOverSlide })
        look.setBackdrop(.blur, of: camera)
        #expect(!LookEditing.check(look).contains { $0.kind == .personOverSlide })
    }

    @Test("repaired() bỏ mức mờ khi vùng không mờ phông")
    func repair() {
        var look = Self.look()
        let camera = Self.cameraID(look)
        let index = look.regions.firstIndex { $0.id == camera }!
        look.regions[index].cutout = .person
        look.regions[index].backdropBlur = .strong
        let (fixed, fixes) = look.repaired()
        #expect(fixed.regions[index].backdropBlur == nil)
        #expect(!fixes.isEmpty)

        look.regions[index].cutout = .blur
        #expect(look.repaired().0.regions[index].backdropBlur == .strong)
    }
}

@MainActor @Suite("Mờ phông camera: cảnh")
struct BackdropBlurSceneTests {
    static let cameraA = InputRef(id: InputSourceID("camera-a"))

    static func harness(level: BackdropBlur?, allows: Bool = true) -> (ResolverHarness, UUID) {
        let harness = CutoutSceneTests.harness(allows: allows)
        var look = OutputLook.BuiltIn.personBesideText.look(canvas: .fullHD).duplicated(
            name: "Mờ phông", id: UUID(hashing: "look:blur"))
        look.setBackdrop(.blur, level: level, of: look.regions.first { $0.component == .input(.mainCamera) }!.id)
        harness.library.provider.looks[look.id] = look
        return (harness, look.id)
    }

    @Test("Camera cho phép: mục mang blur và mức; vẫn xin mặt nạ")
    func allowed() {
        let (harness, look) = Self.harness(level: .strong)
        harness.controller.send(.setLook(.program, lookID: look))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let refs = CutoutSceneTests.cameraRefs(harness.program)
        #expect(refs.map(\.cutout) == [.blur])
        #expect(refs.map(\.backdropBlur) == [.strong])
        #expect(InputDemand.cutouts(in: [harness.program]) == [Self.cameraA.id])
    }

    @Test("Không chọn mức: Vừa; camera không cho phép: nguyên khung, không mức")
    func defaultsAndOff() {
        let (harness, look) = Self.harness(level: nil)
        harness.controller.send(.setLook(.program, lookID: look))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(CutoutSceneTests.cameraRefs(harness.program).map(\.backdropBlur) == [.medium])

        let (off, offLook) = Self.harness(level: .strong, allows: false)
        off.controller.send(.setLook(.program, lookID: offLook))
        off.controller.send(.goLive(off.library.songSource, slideIndex: 0))
        let refs = CutoutSceneTests.cameraRefs(off.program)
        #expect(refs.map(\.cutout) == [nil] && refs.map(\.backdropBlur) == [nil])
    }

    @Test("Đổi mức mờ: contentID đổi để chuyển cảnh mềm")
    func levelChangesContentID() throws {
        let (harness, look) = Self.harness(level: .light)
        harness.controller.send(.setLook(.program, lookID: look))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let light = try #require(harness.layer(.zoom)?.contentID)
        var edited = try #require(harness.library.provider.looks[look])
        edited.setBackdrop(.blur, level: .strong, of: edited.regions.first { $0.component == .input(.mainCamera) }!.id)
        harness.library.provider.looks[look] = edited
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 1))
        #expect(harness.layer(.zoom)?.contentID != light)
    }
}
