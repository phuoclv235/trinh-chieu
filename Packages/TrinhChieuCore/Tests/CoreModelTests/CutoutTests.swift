import Foundation
import Testing

@testable import CoreModel

// TV.5 PR 1: tách nền người (`plans/giai-doan-3/TV.5-tach-nen-nguoi.md` mục 3.8).

private func sid(_ raw: String) -> InputSourceID {
    InputSourceID(raw)
}

private func json<T: Encodable>(_ value: T) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return String(decoding: try encoder.encode(value), as: UTF8.self)
}

/// Bản sao `InputRef` trước TV.5 (mã hoá tự sinh) để so từng byte.
private struct LegacyInputRef: Codable {
    var id: InputSourceID
    var crop: UnitRect
    var source: UnitRect?
}

@Suite("Tách nền: hợp đồng cảnh")
struct CutoutContractTests {
    @Test("Không tách nền: JSON giống từng byte bản tự sinh cũ; có tách thì khứ hồi")
    func inputRefBytes() throws {
        let crop = UnitRect(x: 0.1, y: 0.2, width: 0.5, height: 0.6)
        let source = UnitRect(x: 0, y: 0, width: -1, height: 1)
        for (ref, legacy) in [
            (InputRef(id: sid("camera-a")), LegacyInputRef(id: sid("camera-a"), crop: .full, source: nil)),
            (
                InputRef(id: sid("capture-x"), crop: crop, source: source),
                LegacyInputRef(id: sid("capture-x"), crop: crop.clamped, source: source)
            ),
        ] {
            #expect(try json(ref) == json(legacy))
        }
        let cut = InputRef(id: sid("camera-a"), cutout: .person)
        let data = try JSONEncoder().encode(cut)
        #expect(try JSONDecoder().decode(InputRef.self, from: data) == cut)
        #expect(try json(cut).contains(#""cutout":"person""#))
    }

    @Test("Giá trị lạ đọc thành nil, cảnh vẫn đọc được; thiếu source và cutout đọc được")
    func lenient() throws {
        let plain = try json(InputRef(id: sid("camera-a")))
        let odd = String(plain.dropLast()) + #","cutout":"la"}"#
        let ref = try JSONDecoder().decode(InputRef.self, from: Data(odd.utf8))
        #expect(ref.cutout == nil && ref.id == sid("camera-a"))
        let old = try JSONDecoder().decode(InputRef.self, from: Data(plain.utf8))
        #expect(old.source == nil && old.cutout == nil)
        let scene = RenderScene(
            canvasSize: .fullHD,
            layers: [
                RenderLayer(
                    kind: .zoom, contentID: fixedID(1),
                    items: [
                        .input(
                            InputRef(id: sid("camera-a"), cutout: .person), frame: PixelRect(size: .fullHD), fit: .fill)
                    ])
            ])
        let text = try json(scene).replacingOccurrences(of: #""cutout":"person""#, with: #""cutout":"khoa-mau""#)
        let decoded = try JSONDecoder().decode(RenderScene.self, from: Data(text.utf8))
        #expect(InputDemand.inputs(in: decoded) == [sid("camera-a")])
        #expect(InputDemand.cutouts(in: [decoded]).isEmpty)
    }
}

@Suite("Tách nền: bố cục")
struct CutoutLookTests {
    @Test("Khứ hồi vùng có và không có tách; vùng cũ ghi lại không có khoá cutout")
    func regionCoding() throws {
        let plain = LookRegion(id: fixedID(1), component: .input(.mainCamera))
        let cut = LookRegion(id: fixedID(2), component: .input(.mainCamera), cutout: .person)
        #expect(!(try json(plain)).contains("cutout"))
        for region in [plain, cut] {
            let back = try JSONDecoder().decode(LookRegion.self, from: JSONEncoder().encode(region))
            #expect(back == region)
        }
        let odd = try json(cut).replacingOccurrences(of: #""person""#, with: #""la""#)
        #expect(try JSONDecoder().decode(LookRegion.self, from: Data(odd.utf8)).cutout == nil)
    }

    @Test("repaired() bỏ tách trên vùng trang chiếu, nguồn Zoom, cửa sổ; giữ trên camera")
    func repair() {
        let look = OutputLook(
            id: fixedID(10), name: "Thử", canvasSize: .fullHD,
            regions: [
                LookRegion(id: fixedID(1), component: .slide, cutout: .person),
                LookRegion(id: fixedID(2), component: .input(.zoomWindow), cutout: .person),
                LookRegion(id: fixedID(3), component: .input(sid("capture-x")), cutout: .person),
                LookRegion(id: fixedID(4), component: .input(.mainCamera), cutout: .person),
            ])
        let (fixed, fixes) = look.repaired()
        #expect(fixed.regions.map(\.cutout) == [nil, nil, nil, .person])
        #expect(fixes.count == 3)
    }

    @Test("Hai bố cục mới ở cuối; vùng camera tách nền, phủ .fill; vùng tách không đục")
    func builtIns() {
        let all = OutputLook.BuiltIn.allCases
        #expect(Array(all.suffix(2)) == [.personBesideText, .personOverSlide])
        let beside = OutputLook.BuiltIn.personBesideText.look(canvas: .fullHD)
        #expect(beside.regions.map(\.component) == [.background, .slide, .input(.mainCamera), .captions])
        #expect(beside.regions[1].textLayout == .band)
        #expect(beside.regions[2].cutout == .person && beside.regions[2].fit == .fill)
        #expect(!LookEditing.isOpaque(beside.regions[2]))
        let over = OutputLook.BuiltIn.personOverSlide.look(canvas: .fullHD)
        #expect(over.regions[1].textLayout == nil && over.regions[2].cutout == .person)
        // Bố cục cũ không có vùng tách.
        for kind in all.dropLast(2) {
            #expect(kind.look(canvas: .fullHD).regions.allSatisfy { $0.cutout == nil })
        }
    }

    @Test("Kiểm bố cục: người tách nền đè trang chiếu thì cảnh báo; người cạnh chữ, ẩn, tắt tách thì không")
    func personOverSlideIssue() {
        let beside = OutputLook.BuiltIn.personBesideText.look(canvas: .fullHD)
        #expect(!LookEditing.check(beside).contains { $0.kind == .personOverSlide })
        var over = OutputLook.BuiltIn.personOverSlide.look(canvas: .fullHD)
        let issue = LookEditing.check(over).first { $0.kind == .personOverSlide }
        #expect(issue?.severity == .warning)
        #expect(issue?.regionIDs == [over.regions[2].id, over.regions[1].id])
        over.regions[2].visible = false
        #expect(!LookEditing.check(over).contains { $0.kind == .personOverSlide })
        over.regions[2].visible = true
        over.regions[2].cutout = nil
        #expect(!LookEditing.check(over).contains { $0.kind == .personOverSlide })
        over.regions[2].cutout = .person
        over.regions[1].visible = false
        #expect(!LookEditing.check(over).contains { $0.kind == .personOverSlide })
    }
}

@Suite("Tách nền: Nguồn vào của máy")
struct CutoutInputSourceTests {
    static let identity = CameraIdentity(uniqueID: "u", modelID: "m", name: "FX30")

    @Test("Mặc định tắt, không ghi khoá; bật thì khứ hồi; nguồn không phải camera luôn tắt")
    func coding() throws {
        let camera = InputSource(id: sid("camera-a"), name: "FX30", kind: .camera(Self.identity))
        #expect(!camera.allowsCutout && camera.cutoutQuality == .balanced)
        #expect(!(try json(camera)).contains("Cutout"))
        let on = InputSource(
            id: sid("camera-a"), name: "FX30", kind: .camera(Self.identity), allowsCutout: true, cutoutQuality: .fast)
        #expect(try JSONDecoder().decode(InputSource.self, from: JSONEncoder().encode(on)) == on)
        let screen = InputSource(name: "Màn", kind: .display(stableID: "d"), allowsCutout: true)
        #expect(!screen.allowsCutout)
        let odd = try json(on).replacingOccurrences(of: #""fast""#, with: #""accurate""#)
        #expect(try JSONDecoder().decode(InputSource.self, from: Data(odd.utf8)).cutoutQuality == .balanced)
    }

    @Test("Danh sách giải bí danh Camera chính trước khi tra công tắc")
    func listResolves() {
        let a = InputSource(id: sid("camera-a"), name: "A", kind: .camera(Self.identity), allowsCutout: true)
        let b = InputSource(id: sid("camera-b"), name: "B", kind: .camera(Self.identity))
        var list = InputSourceList(sources: [a, b], mainCameraID: sid("camera-a"))
        #expect(list.allowsCutout(.mainCamera) && list.allowsCutout(sid("camera-a")))
        #expect(!list.allowsCutout(sid("camera-b")) && !list.allowsCutout(sid("camera-z")))
        list.mainCameraID = sid("camera-b")
        #expect(!list.allowsCutout(.mainCamera))
    }
}

@MainActor @Suite("Tách nền: cảnh")
struct CutoutSceneTests {
    static let cameraA = InputRef(id: sid("camera-a"))
    static let beside = OutputLook.BuiltIn.personBesideText.id

    static func harness(camera: InputRef? = cameraA, allows: Bool = true) -> ResolverHarness {
        let harness = ResolverHarness()
        harness.library.provider.inputs[.zoomWindow] = InputRef(id: .zoomWindow)
        if let camera {
            harness.library.provider.inputs[.mainCamera] = camera
            harness.library.provider.inputs[camera.id] = camera
            if allows {
                harness.library.provider.cutoutCameras = [camera.id]
            }
        }
        return harness
    }

    static func cameraRefs(_ scene: RenderScene) -> [InputRef] {
        scene.layers.flatMap { layer in
            layer.items.compactMap { item -> InputRef? in
                if case .input(let ref, _, _) = item, ref.id.isCamera { return ref }
                return nil
            }
        }
    }

    @Test("Camera cho phép tách: mục camera mang cutout, nền vẫn được vẽ bên dưới")
    func allowed() {
        for look in [Self.beside, OutputLook.BuiltIn.personOverSlide.id] {
            let harness = Self.harness()
            harness.controller.send(.setLook(.program, lookID: look))
            harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
            let refs = Self.cameraRefs(harness.program)
            #expect(refs.map(\.cutout) == [.person])
            #expect(harness.program.layers.first?.kind == .background)
            #expect(InputDemand.cutouts(in: [harness.program]) == [Self.cameraA.id])
        }
    }

    @Test("Camera không cho phép: nguyên khung; máy không có camera: vùng bị bỏ, nền lộ ra")
    func notAllowedOrMissing() {
        let off = Self.harness(allows: false)
        off.controller.send(.setLook(.program, lookID: Self.beside))
        off.controller.send(.goLive(off.library.songSource, slideIndex: 0))
        #expect(Self.cameraRefs(off.program).map(\.cutout) == [nil])
        #expect(InputDemand.cutouts(in: [off.program]).isEmpty)

        let none = Self.harness(camera: nil)
        none.controller.send(.setLook(.program, lookID: Self.beside))
        none.controller.send(.goLive(none.library.songSource, slideIndex: 0))
        #expect(Self.cameraRefs(none.program).isEmpty)
        #expect(none.program.layers.first?.kind == .background)
    }

    @Test("Chưa lên trang: camera vẫn tách, nền có")
    func noSlide() {
        let harness = Self.harness()
        harness.controller.send(.setLook(.program, lookID: Self.beside))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.clearLayer(.slide))
        #expect(Self.cameraRefs(harness.program).map(\.cutout) == [.person])
        #expect(!harness.program.layers.contains { $0.kind == .slide })
    }

    @Test("Ghim kèm vùng: một mục có cutout; chỉ ghim (bố cục không vùng tách): không cutout")
    func pinned() {
        let both = Self.harness()
        both.controller.send(.setLook(.program, lookID: Self.beside))
        both.controller.send(.goLive(both.library.songSource, slideIndex: 0))
        both.controller.send(.setInputLive(Self.cameraA.id, true))
        #expect(Self.cameraRefs(both.program).map(\.cutout) == [.person])

        let only = Self.harness()
        only.controller.send(.goLive(only.library.songSource, slideIndex: 0))
        only.controller.send(.setInputLive(Self.cameraA.id, true))
        #expect(Self.cameraRefs(only.program).map(\.cutout) == [nil])
    }

    @Test("Camera chính đổi sang camera chưa bật công tắc: cutout mất, contentID đổi")
    func switchMain() throws {
        let harness = Self.harness()
        harness.controller.send(.setLook(.program, lookID: Self.beside))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let first = try #require(harness.layer(.zoom)?.contentID)
        let other = InputRef(id: sid("camera-b"))
        harness.library.provider.inputs[.mainCamera] = other
        harness.library.provider.inputs[other.id] = other
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 1))
        #expect(Self.cameraRefs(harness.program).map(\.cutout) == [nil])
        #expect(harness.layer(.zoom)?.contentID != first)
    }

    @Test("Bật công tắc cùng camera: contentID đổi để chuyển cảnh mềm")
    func toggleChangesContentID() throws {
        let harness = Self.harness(allows: false)
        harness.controller.send(.setLook(.program, lookID: Self.beside))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let plain = try #require(harness.layer(.zoom)?.contentID)
        harness.library.provider.cutoutCameras = [Self.cameraA.id]
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 1))
        #expect(harness.layer(.zoom)?.contentID != plain)
    }

    @Test("LED ghim Sân khấu Zoom, hình gửi đi Người cạnh chữ: gửi đi không có mục Zoom, camera tách")
    func broadcastHasNoZoom() {
        let harness = Self.harness()
        harness.controller.send(.setLook(.broadcast, lookID: Self.beside))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setInputLive(.zoomWindow, true))
        let sent = harness.sink.outputs.last!.broadcast
        let ids = InputDemand.inputs(in: sent)
        #expect(!ids.contains(.zoomWindow))
        #expect(Self.cameraRefs(sent).map(\.cutout) == [.person])
    }

    @Test("Nhu cầu tách: rỗng khi không cảnh nào xin; hai cảnh cùng xin một camera thì một mã")
    func demand() {
        let harness = Self.harness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(InputDemand.cutouts(in: [harness.program]).isEmpty)
        harness.controller.send(.setLook(.program, lookID: Self.beside))
        harness.controller.send(.setLook(.broadcast, lookID: Self.beside))
        let output = harness.sink.outputs.last!
        #expect(InputDemand.cutouts(in: [output.program, output.broadcast]) == [Self.cameraA.id])
    }
}

@Suite("Tách nền: bộ điều tiết")
struct CutoutGovernorTests {
    /// Chạy `seconds` giây, 30 mẫu mỗi giây, bắt đầu từ `start`; trả thời điểm cuối.
    @discardableResult
    static func run(
        _ governor: inout CutoutGovernor, from start: Duration, seconds: Double, sample: CutoutSample
    ) -> Duration {
        let steps = Int(seconds * 30)
        var now = start
        for _ in 0..<steps {
            now += .milliseconds(33)
            governor.observe(sample, now: now)
        }
        return now
    }

    static let healthy = CutoutSample(duration: .milliseconds(22), maskAge: .milliseconds(40))

    @Test("Số đo balanced 20 đến 27 ms: giữ balanced suốt 5 phút")
    func steady() {
        var governor = CutoutGovernor(ceiling: .balanced)
        var now = Duration.zero
        var lowest = CutoutLevel.balanced
        for index in 0..<(300 * 30) {
            now += .milliseconds(33)
            let ms = 20 + index % 8
            governor.observe(CutoutSample(duration: .milliseconds(ms), maskAge: .milliseconds(45)), now: now)
            lowest = min(lowest, governor.level)
        }
        #expect(lowest == .balanced)
        #expect(governor.notice == nil)
    }

    @Test("40 ms liên tục: xuống balancedHalf sau 2 giây rồi giữ")
    func slow40() {
        var governor = CutoutGovernor(ceiling: .balanced)
        var now = Self.run(&governor, from: .zero, seconds: 1.9, sample: CutoutSample(duration: .milliseconds(40)))
        #expect(governor.level == .balanced)
        now = Self.run(&governor, from: now, seconds: 0.2, sample: CutoutSample(duration: .milliseconds(40)))
        #expect(governor.level == .balancedHalf)
        Self.run(&governor, from: now, seconds: 60, sample: CutoutSample(duration: .milliseconds(40)))
        #expect(governor.level == .balancedHalf)
        #expect(governor.notice == .lowered)
    }

    @Test("80 ms liên tục: xuống tới nguyên khung")
    func slow80() {
        var governor = CutoutGovernor(ceiling: .balanced)
        Self.run(&governor, from: .zero, seconds: 10, sample: CutoutSample(duration: .milliseconds(80)))
        #expect(governor.level == .bypassed)
        #expect(governor.notice == .bypassed)
    }

    @Test("Quá tải 1 giây: về thẳng nguyên khung; 10 lỗi liên tiếp cũng vậy")
    func emergency() {
        var governor = CutoutGovernor(ceiling: .balanced)
        let now = Self.run(&governor, from: .zero, seconds: 3, sample: Self.healthy)
        Self.run(
            &governor, from: now, seconds: 1.1,
            sample: CutoutSample(duration: .milliseconds(20), pressure: .overloaded))
        #expect(governor.level == .bypassed)

        var failing = CutoutGovernor(ceiling: .balanced)
        var at = Duration.zero
        for _ in 0..<10 {
            at += .milliseconds(10)
            failing.observe(CutoutSample(duration: .zero, failed: true), now: at)
        }
        #expect(failing.level == .bypassed)
    }

    @Test("Hồi phục: yên 20 giây thì nâng; nâng hụt thì lần sau chờ gấp đôi")
    func recovery() {
        var governor = CutoutGovernor(ceiling: .balanced)
        var now = Self.run(&governor, from: .zero, seconds: 2.1, sample: CutoutSample(duration: .milliseconds(40)))
        #expect(governor.level == .balancedHalf)
        now = Self.run(&governor, from: now, seconds: 19, sample: Self.healthy)
        #expect(governor.level == .balancedHalf)
        now = Self.run(&governor, from: now, seconds: 1.5, sample: Self.healthy)
        #expect(governor.level == .balanced)
        // Nâng hụt: chậm lại ngay, hạ sau 2 giây (trong 10 giây sau khi nâng).
        now = Self.run(&governor, from: now, seconds: 2.1, sample: CutoutSample(duration: .milliseconds(40)))
        #expect(governor.level == .balancedHalf)
        now = Self.run(&governor, from: now, seconds: 25, sample: Self.healthy)
        #expect(governor.level == .balancedHalf)  // chờ 40 giây
        Self.run(&governor, from: now, seconds: 16, sample: Self.healthy)
        #expect(governor.level == .balanced)
    }

    @Test("Từ nguyên khung thử lại fast sau 30 giây áp lực bình thường")
    func retryFromBypass() {
        var governor = CutoutGovernor(ceiling: .balanced)
        var now = Self.run(
            &governor, from: .zero, seconds: 1.1, sample: CutoutSample(duration: .zero, pressure: .overloaded))
        #expect(governor.level == .bypassed)
        now = Self.run(&governor, from: now, seconds: 29, sample: CutoutSample(duration: .zero))
        #expect(governor.level == .bypassed)
        Self.run(&governor, from: now, seconds: 1.5, sample: CutoutSample(duration: .zero))
        #expect(governor.level == .fast)
    }

    @Test("3 lần về nguyên khung trong 10 phút: thôi thử tới khi bật lại")
    func suspend() {
        var governor = CutoutGovernor(ceiling: .balanced)
        var now = Duration.zero
        for _ in 0..<3 {
            now = Self.run(
                &governor, from: now, seconds: 1.1, sample: CutoutSample(duration: .zero, pressure: .overloaded))
            now = Self.run(&governor, from: now, seconds: 70, sample: CutoutSample(duration: .zero))
        }
        #expect(governor.isSuspended)
        #expect(governor.level == .bypassed && governor.notice == .suspended)
        now = Self.run(&governor, from: now, seconds: 300, sample: Self.healthy)
        #expect(governor.level == .bypassed)
        governor.reset(now: now)
        #expect(governor.level == .balanced && !governor.isSuspended && governor.notice == nil)
    }

    @Test("Trần fast không bao giờ lên quá fast")
    func ceilingFast() {
        var governor = CutoutGovernor(ceiling: .fast)
        #expect(governor.level == .fast)
        Self.run(&governor, from: .zero, seconds: 120, sample: Self.healthy)
        #expect(governor.level == .fast)
        #expect(governor.notice == nil)
    }

    @Test("Mẫu âm, bằng 0, cực lớn; thời điểm đi lùi: không sập, không đổi bậc sai")
    func hostileInput() {
        var governor = CutoutGovernor(ceiling: .balanced)
        governor.observe(CutoutSample(duration: .seconds(-5), maskAge: .seconds(-1)), now: .seconds(1))
        governor.observe(CutoutSample(duration: .zero), now: .seconds(2))
        governor.observe(CutoutSample(duration: .seconds(1_000_000)), now: .seconds(2) + .milliseconds(10))
        #expect(governor.level == .balanced)
        governor.observe(Self.healthy, now: .seconds(-100))
        governor.observe(Self.healthy, now: .seconds(-99))
        #expect(governor.level == .balanced)
    }

    @Test("Tính chất: không hai lần đổi bậc trong 2 giây, trừ hạ gấp về nguyên khung")
    func property() {
        var generator = CutoutSplitMix(seed: 5)
        var governor = CutoutGovernor(ceiling: .balanced)
        var now = Duration.zero
        var lastChange: Duration?
        var previous = governor.level
        var violations = 0
        var changes = 0
        for _ in 0..<(30 * 60 * 20) {
            now += .milliseconds(33)
            let roll = generator.next() % 100
            let duration = Duration.milliseconds(Int(generator.next() % 90))
            let pressure: OutputPressure = roll < 3 ? .overloaded : roll < 15 ? .strained : .normal
            governor.observe(
                CutoutSample(
                    duration: duration, maskAge: .milliseconds(Int(generator.next() % 160)), failed: roll == 99,
                    pressure: pressure),
                now: now)
            if governor.level != previous {
                changes += 1
                if let lastChange, now - lastChange < .seconds(2), governor.level != .bypassed {
                    violations += 1
                }
                lastChange = now
                previous = governor.level
            }
        }
        #expect(violations == 0)
        #expect(changes > 0)
    }

    @Test("Số của bộ vẽ trong miền dùng được")
    func tuningValid() {
        #expect(CutoutTuning.standard.isValid)
        var bad = CutoutTuning.standard
        bad.maskBlend = 2
        #expect(!bad.isValid)
        #expect(CutoutLevel.balancedHalf.frameStride == 2 && CutoutLevel.balanced.frameStride == 1)
        #expect(CutoutLevel.bypassed.quality == nil && CutoutLevel.fast.quality == .fast)
    }
}

private struct CutoutSplitMix {
    var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
