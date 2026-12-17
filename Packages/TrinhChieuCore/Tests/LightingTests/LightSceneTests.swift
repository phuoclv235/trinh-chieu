import CorruptCorpus
import Foundation
import Testing

@testable import Lighting

/// Giàn của Phuoc (TL.3 mục 9): 6 đèn RGB 3 kênh ở 1 đến 18, 12 đèn trắng ấm lạnh 2 kênh ở 19 đến 42, một đường DMX,
/// hai nhóm tự gom.
enum PhuocRig {
    static let rgbMode = builtInMode(BuiltInProfiles.rgb, 0)
    static let whiteMode = builtInMode(BuiltInProfiles.warmCoolWhite, 0)
    static let profiles = BuiltInProfiles.byID

    static func rgbID(_ index: Int) -> UUID { testID(500 + index) }
    static func whiteID(_ index: Int) -> UUID { testID(600 + index) }

    static func make(groups: Bool = true) -> LightRig {
        var fixtures: [Fixture] = []
        for index in 0..<6 {
            fixtures.append(
                Fixture(
                    id: rgbID(index), number: 1 + index, name: "RGB \(index + 1)", profileID: BuiltInProfiles.rgb,
                    modeID: rgbMode.id, address: DMXAddress(universe: 1, channel: 1 + index * 3)))
        }
        for index in 0..<12 {
            fixtures.append(
                Fixture(
                    id: whiteID(index), number: 11 + index, name: "Hai màu \(index + 1)",
                    profileID: BuiltInProfiles.warmCoolWhite, modeID: whiteMode.id,
                    address: DMXAddress(universe: 1, channel: 19 + index * 2), keepsOnBlackout: index == 11))
        }
        var rig = LightRig(
            id: testID(2), name: "Hội trường", fixtures: fixtures,
            routes: [OutputRoute(id: testID(30), universe: 1, destination: .enttecPro(serial: "EN1", port: 1))])
        if groups { rig.groups = GroupSuggestions.groups(for: rig, profiles: profiles) }
        return rig
    }

    static let color = GroupSuggestions.colorGroupID
    static let white = GroupSuggestions.whitePairGroupID

    /// Khung đường 1 sau máy đèn thật cho một bộ giá trị (nguồn có mặt đủ).
    static func frame(_ values: [AttributeKey: LightValue], rig: LightRig = make()) -> [UInt8] {
        let engine = LightingEngine()
        engine.update(
            LightingSnapshot(
                revision: 1, rig: rig, profiles: profiles,
                sources: [ActiveSource(activatedAt: 0, values: values)]))
        return engine.render(at: 1).first { $0.universe == 1 }?.slots ?? []
    }
}

@Suite("Cảnh đèn: mô hình, đổi giá trị, kiểm, sửa")
struct LightSceneTests {
    @Test("Hai nhóm ra đúng khoá và giá trị")
    func resolveGroups() {
        let rig = PhuocRig.make()
        let scene = LightScene(
            name: "A",
            groups: [
                GroupLook(groupID: PhuocRig.white, look: LightLook(intensity: 0.8, tone: .white(balance: 0.5))),
                GroupLook(
                    groupID: PhuocRig.color,
                    look: LightLook(intensity: 0.4, tone: .color(LightColor(red: 1, green: 0, blue: 0)))),
            ])
        let values = SceneResolver.values(scene: scene, rig: rig, profiles: PhuocRig.profiles)
        #expect(values.count == 6 * 2 + 12 * 3)
        let red = AttributeKey(fixtureID: PhuocRig.rgbID(0), attribute: .color)
        #expect(values[red] == .color(LightColor(red: 1, green: 0, blue: 0)))
        #expect(values[AttributeKey(fixtureID: PhuocRig.rgbID(5), attribute: .dimmer)] == .level(0.4))
        #expect(values[AttributeKey(fixtureID: PhuocRig.whiteID(3), attribute: .warmWhite)] == .level(1))
        #expect(values[AttributeKey(fixtureID: PhuocRig.whiteID(3), attribute: .coolWhite)] == .level(1))
        #expect(values[AttributeKey(fixtureID: PhuocRig.whiteID(3), attribute: .color)] == nil)
    }

    @Test("Sắc trắng qua máy đèn: bảng viết tay trên đèn hai màu và đèn RGB")
    func whiteBalanceTable() {
        let rig = PhuocRig.make()
        let expectedPair: [(Double, UInt8, UInt8)] = [
            (0, 255, 0), (0.25, 255, 128), (0.5, 255, 255), (0.75, 128, 255), (1, 0, 255),
        ]
        let expectedRGB: [(Double, [UInt8])] = [
            (0, [255, 179, 102]), (0.25, [255, 217, 179]), (0.5, [255, 255, 255]), (0.75, [223, 236, 255]),
            (1, [191, 217, 255]),
        ]
        for (balance, warm, cool) in expectedPair {
            let scene = LightScene(
                name: "T", groups: [GroupLook(groupID: PhuocRig.white, look: LightLook(tone: .white(balance: balance)))]
            )
            let slots = PhuocRig.frame(SceneResolver.values(scene: scene, rig: rig, profiles: PhuocRig.profiles))
            #expect(Array(slots[18...19]) == [warm, cool], "sắc \(balance)")
        }
        for (balance, rgb) in expectedRGB {
            let scene = LightScene(
                name: "T", groups: [GroupLook(groupID: PhuocRig.color, look: LightLook(tone: .white(balance: balance)))]
            )
            let slots = PhuocRig.frame(SceneResolver.values(scene: scene, rig: rig, profiles: PhuocRig.profiles))
            #expect(Array(slots[0...2]) == rgb, "sắc \(balance)")
        }
    }

    @Test("Sửa riêng một đèn thắng nhóm; đầu thắng cả đèn; đèn trong hai nhóm theo thứ tự giàn")
    func overridesAndOrder() {
        var rig = PhuocRig.make()
        let extra = FixtureGroup(
            id: testID(77), name: "Bục giảng", members: [HeadRef(fixtureID: PhuocRig.whiteID(0))])
        rig.groups.append(extra)
        var scene = LightScene(
            name: "A",
            groups: [
                GroupLook(groupID: extra.id, look: LightLook(intensity: 0.9)),
                GroupLook(groupID: PhuocRig.white, look: LightLook(intensity: 0.5)),
            ],
            fixtures: [
                FixtureLook(target: HeadRef(fixtureID: PhuocRig.whiteID(1), head: 0), look: LightLook(intensity: 0.2)),
                FixtureLook(target: HeadRef(fixtureID: PhuocRig.whiteID(1)), look: LightLook(intensity: 0)),
            ])
        let dimmer = { (id: UUID, head: Int?) in AttributeKey(fixtureID: id, head: head, attribute: .dimmer) }
        var values = SceneResolver.values(scene: scene, rig: rig, profiles: PhuocRig.profiles)
        // Nhóm "Bục giảng" đứng sau trong giàn: thắng.
        #expect(values[dimmer(PhuocRig.whiteID(0), nil)] == .level(0.9))
        #expect(values[dimmer(PhuocRig.whiteID(1), nil)] == .level(0))
        #expect(values[dimmer(PhuocRig.whiteID(1), 0)] == .level(0.2))
        // Đảo thứ tự mảng trong tệp: cùng kết quả.
        scene.groups.reverse()
        scene.fixtures.reverse()
        #expect(SceneResolver.values(scene: scene, rig: rig, profiles: PhuocRig.profiles) == values)
        // Nhóm và đèn không còn: bỏ qua.
        scene.groups.append(GroupLook(groupID: testID(999), look: LightLook(intensity: 1)))
        scene.fixtures.append(FixtureLook(target: HeadRef(fixtureID: testID(998)), look: LightLook(intensity: 1)))
        values = SceneResolver.values(scene: scene, rig: rig, profiles: PhuocRig.profiles)
        #expect(!values.keys.contains { $0.fixtureID == testID(998) })
        // Sửa riêng cả đèn xoá giá trị từng đầu do nhóm đặt.
        let headGroup = FixtureGroup(
            id: testID(78), name: "Đầu", members: [HeadRef(fixtureID: PhuocRig.rgbID(0), head: 0)])
        rig.groups.append(headGroup)
        let headScene = LightScene(
            name: "B", groups: [GroupLook(groupID: headGroup.id, look: LightLook(intensity: 1, tone: .color(.white)))],
            fixtures: [
                FixtureLook(
                    target: HeadRef(fixtureID: PhuocRig.rgbID(0)), look: LightLook(intensity: 0.3, tone: .color(.black))
                )
            ])
        let headValues = SceneResolver.values(scene: headScene, rig: rig, profiles: PhuocRig.profiles)
        #expect(headValues[dimmer(PhuocRig.rgbID(0), 0)] == nil)
        #expect(headValues[AttributeKey(fixtureID: PhuocRig.rgbID(0), head: 0, attribute: .color)] == nil)
        #expect(headValues[dimmer(PhuocRig.rgbID(0), nil)] == .level(0.3))
    }

    @Test("Qua máy đèn: cảnh Giảng luận ra đúng 42 byte; RGB 3 kênh độ sáng 0,5 màu đỏ ra 128, 0, 0")
    func throughEngine() {
        let rig = PhuocRig.make()
        let scenes = SceneTemplates.starter(rig: rig, profiles: PhuocRig.profiles)
        let sermon = scenes[1]
        #expect(sermon.name == "Giảng luận")
        let slots = PhuocRig.frame(SceneResolver.values(scene: sermon, rig: rig, profiles: PhuocRig.profiles))
        // Đèn màu: ấm 0,15 → (1; 0,79; 0,58) × 0,3.
        let rgbExpected: [UInt8] = [77, 60, 44]
        for index in 0..<6 { #expect(Array(slots[(index * 3)...(index * 3 + 2)]) == rgbExpected) }
        // Hai màu: sắc 0,4 → ấm 1, lạnh 0,8, × 0,9.
        for index in 0..<12 { #expect(Array(slots[(18 + index * 2)...(19 + index * 2)]) == [230, 184]) }
        #expect(slots[42...].allSatisfy { $0 == 0 })

        let scene = LightScene(
            name: "Đỏ",
            groups: [
                GroupLook(
                    groupID: PhuocRig.color,
                    look: LightLook(intensity: 0.5, tone: .color(LightColor(red: 1, green: 0, blue: 0))))
            ])
        let red = PhuocRig.frame(SceneResolver.values(scene: scene, rig: rig, profiles: PhuocRig.profiles))
        #expect(Array(red[0...2]) == [128, 0, 0])
    }

    @Test("Vòng mã hoá: tệp phẳng, tông viết tường minh, trường lạ giữ lại, giá trị lạ kẹp")
    func codecRoundTrip() throws {
        var scene = LightScene(
            id: testID(40), name: "Thờ phượng", rigID: testID(2), stacking: .overlay,
            groups: [
                GroupLook(groupID: PhuocRig.white, look: LightLook(intensity: 0.8, tone: .white(balance: 0.35))),
                GroupLook(
                    groupID: PhuocRig.color, look: LightLook(tone: .color(LightColor(red: 1, green: 0.6, blue: 0.2)))),
            ],
            fixtures: [FixtureLook(target: HeadRef(fixtureID: PhuocRig.rgbID(2)), look: LightLook(intensity: 0))],
            fadeIn: 3, fadeOut: 1, position: 2)
        scene.unknownFields["tuongLai"] = .string("x")
        let data = try LightingCodec.encode(scene)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("\"white\" : 0.35"))
        #expect(text.contains("\"groupID\""))
        #expect(!text.contains("\"look\""))
        #expect(!text.contains("_0"))
        let decoded = try LightingCodec.decodeScene(data)
        #expect(decoded.value == scene)
        #expect(decoded.notes.isEmpty)

        let messy = Data(
            """
            {"id":"\(testID(41).uuidString)","name":"X","stacking":"lạ","fadeIn":-4,"fadeOut":1e9,
             "groups":[{"groupID":"\(PhuocRig.white.uuidString)","intensity":7,"tone":{"white":-1}},
                       {"intensity":1},{"groupID":"\(PhuocRig.color.uuidString)","tone":{"gì":1}}],
             "fixtures":[{"fixtureID":"\(PhuocRig.rgbID(0).uuidString)","head":2,"intensity":0.5}]}
            """.utf8)
        let lenient = try LightingCodec.decodeScene(messy)
        #expect(lenient.value.stacking == .base)
        #expect(lenient.value.fadeIn == 0)
        #expect(lenient.value.fadeOut == 300)
        #expect(lenient.value.groups.count == 2)
        #expect(lenient.value.groups[0].look == LightLook(intensity: 1, tone: .white(balance: 0)))
        #expect(lenient.value.groups[1].look.tone == nil)
        #expect(lenient.value.fixtures.first?.target.head == 2)
        #expect(lenient.notes.count >= 5)
        #expect(throws: LightingCodecError.self) { try LightingCodec.decodeScene(Data("{\"schemaVersion\":99}".utf8)) }
        #expect(LightingFileKind.scene.currentSchemaVersion == 1)
    }

    @Test("Kiểm cảnh: mỗi loại vấn đề một ca dương, một ca âm")
    func validator() {
        let rig = PhuocRig.make()
        let good = SceneTemplates.starter(rig: rig, profiles: PhuocRig.profiles)[0]
        func kinds(_ scene: LightScene, _ all: [LightScene] = []) -> Set<SceneIssue.Kind> {
            Set(SceneValidator.issues(scene: scene, rig: rig, profiles: PhuocRig.profiles, allScenes: all).map(\.kind))
        }
        #expect(kinds(good).isEmpty)
        var empty = LightScene(name: "  ")
        #expect(kinds(empty) == [.emptyName, .emptyScene, .groupUntouched])
        empty.name = "Có tên"
        #expect(!kinds(empty).contains(.emptyName))

        var missing = good
        missing.groups.append(GroupLook(groupID: testID(900), look: LightLook(intensity: 1)))
        missing.fixtures.append(FixtureLook(target: HeadRef(fixtureID: testID(901)), look: LightLook(intensity: 1)))
        #expect(kinds(missing).isSuperset(of: [.missingGroup, .missingFixture]))

        var twin = good
        twin.id = testID(902)
        twin.name = "SÁNG ĐỀU"
        #expect(kinds(good, [good, twin]).contains(.duplicateName))
        let clash = SceneValidator.issues(scene: good, rig: rig, profiles: PhuocRig.profiles, allScenes: [good, twin])
            .first { $0.kind == .duplicateName }
        #expect(clash?.severity == .blocking)
        #expect(clash?.message == "Đã có cảnh tên “\(good.name)”. Đổi tên để lưu.")
        #expect(!kinds(good, [good]).contains(.duplicateName))

        let noColor = SceneEditing.setLook(LightLook(intensity: 0.5), group: PhuocRig.color, in: good)
        let noColorIssues = SceneValidator.issues(scene: noColor, rig: rig, profiles: PhuocRig.profiles)
        #expect(noColorIssues.first { $0.kind == .intensityWithoutColor }?.groupIDs == [PhuocRig.color])
        var overlay = noColor
        overlay.stacking = .overlay
        #expect(!kinds(overlay).contains(.intensityWithoutColor))

        let partial = SceneEditing.setLook(LightLook(), group: PhuocRig.white, in: good)
        #expect(kinds(partial) == [.groupUntouched])
        let untouched = SceneValidator.issues(scene: partial, rig: rig, profiles: PhuocRig.profiles)
        #expect(untouched.first?.message.hasSuffix("giữ nguyên: cảnh này chỉ đổi đèn RGB.") == true)

        var dark = LightScene(
            name: "Tối",
            groups: [
                GroupLook(groupID: PhuocRig.color, look: LightLook(intensity: 0, tone: .color(.black))),
                GroupLook(groupID: PhuocRig.white, look: LightLook(intensity: 0)),
            ])
        #expect(kinds(dark) == [.darkStage])
        #expect(
            SceneValidator.issues(scene: dark, rig: rig, profiles: PhuocRig.profiles).first?.severity == .warning)
        dark.groups[1].look = LightLook(intensity: 0.1, tone: .white(balance: 0.5))
        #expect(kinds(dark).isEmpty)
        // Thứ tự: Chặn trước, Gợi ý sau.
        let ordered = SceneValidator.issues(scene: LightScene(name: ""), rig: rig, profiles: PhuocRig.profiles)
        #expect(ordered.first?.severity == .blocking)
        #expect(ordered.last?.severity == .hint)
        #expect(Set(ordered.map(\.id)).count == ordered.count)
    }

    @Test("Sửa cảnh: đặt hàng, sửa riêng, bỏ sửa riêng, nhân bản, xếp lại")
    func editing() {
        var scene = LightScene(id: testID(50), name: "A", position: 4)
        scene = SceneEditing.setLook(LightLook(intensity: 1), group: PhuocRig.color, in: scene)
        scene = SceneEditing.setLook(LightLook(intensity: 0.5), group: PhuocRig.white, in: scene)
        scene = SceneEditing.setLook(LightLook(intensity: 0.2), group: PhuocRig.color, in: scene)
        #expect(scene.groups.map(\.groupID) == [PhuocRig.color, PhuocRig.white])
        #expect(scene.look(group: PhuocRig.color)?.intensity == 0.2)
        scene = SceneEditing.setLook(LightLook(), group: PhuocRig.color, in: scene)
        #expect(scene.groups.map(\.groupID) == [PhuocRig.white])

        let target = HeadRef(fixtureID: PhuocRig.rgbID(1))
        scene = SceneEditing.setLook(LightLook(intensity: 0), fixture: target, in: scene)
        scene = SceneEditing.setLook(LightLook(intensity: 0.1), fixture: target, in: scene)
        scene = SceneEditing.setLook(
            LightLook(intensity: 0.3), fixture: HeadRef(fixtureID: target.fixtureID, head: 0), in: scene)
        #expect(scene.fixtures.count == 2)
        #expect(scene.fixtures[0].look.intensity == 0.1)
        #expect(SceneEditing.setLook(LightLook(), fixture: target, in: scene).fixtures.count == 1)
        #expect(SceneEditing.clearOverride(fixture: target.fixtureID, in: scene).fixtures.isEmpty)

        let copy = SceneEditing.duplicate(scene, id: testID(51))
        #expect(copy.id == testID(51))
        #expect(copy.name == "A (bản sao)")
        #expect(copy.groups == scene.groups)

        let list = [
            LightScene(id: testID(60), name: "B", position: 1), LightScene(id: testID(61), name: "A", position: 1),
            LightScene(id: testID(62), name: "C", position: 0),
        ]
        #expect(SceneEditing.sortedForDisplay(list).map(\.id) == [testID(62), testID(61), testID(60)])
        let reordered = SceneEditing.reorder([testID(60), testID(999), testID(60)], in: list)
        #expect(reordered.map(\.id) == [testID(60), testID(62), testID(61)])
        #expect(reordered.map(\.position) == [0, 1, 2])
    }

    @Test("Gom nhóm tự động, hàng gợi ý, ô màu xem trước, năm cảnh khởi đầu")
    func suggestionsAndTemplates() throws {
        let bare = PhuocRig.make(groups: false)
        let groups = GroupSuggestions.groups(for: bare, profiles: PhuocRig.profiles)
        #expect(groups.map(\.name) == ["RGB", "Hai màu"])
        #expect(groups.map(\.members.count) == [6, 12])
        #expect(GroupSuggestions.groups(for: bare, profiles: PhuocRig.profiles) == groups)
        var withDimmer = bare
        withDimmer.fixtures.append(
            Fixture(
                id: testID(700), number: 99, name: "Par", profileID: BuiltInProfiles.dimmer,
                modeID: builtInMode(BuiltInProfiles.dimmer).id))
        withDimmer.fixtures.append(
            Fixture(id: testID(701), number: 98, name: "Lạ", profileID: testID(9), modeID: testID(9)))
        #expect(GroupSuggestions.groups(for: withDimmer, profiles: PhuocRig.profiles).map(\.name).last == "Đèn trắng")

        let rig = PhuocRig.make()
        #expect(LightLook.suggested(for: rig.groups[0], rig: rig, profiles: PhuocRig.profiles).tone == .color(.white))
        #expect(
            LightLook.suggested(for: rig.groups[1], rig: rig, profiles: PhuocRig.profiles).tone
                == .white(balance: 0.5))
        let dimmerGroup = GroupSuggestions.groups(for: withDimmer, profiles: PhuocRig.profiles)[2]
        #expect(LightLook.suggested(for: dimmerGroup, rig: withDimmer, profiles: PhuocRig.profiles).tone == nil)

        let starter = SceneTemplates.starter(rig: rig, profiles: PhuocRig.profiles)
        #expect(starter.map(\.name) == ["Sáng đều", "Giảng luận", "Thờ phượng", "Cầu nguyện", "Nghỉ"])
        for scene in starter {
            let issues = SceneValidator.issues(scene: scene, rig: rig, profiles: PhuocRig.profiles, allScenes: starter)
            #expect(issues.allSatisfy { $0.severity == .hint }, "\(scene.name): \(issues.map(\.message))")
        }
        #expect(SceneTemplates.starter(rig: rig, profiles: PhuocRig.profiles) == starter)

        let swatches = ScenePreview.swatches(
            scene: SceneEditing.setLook(
                LightLook(intensity: 1), fixture: HeadRef(fixtureID: PhuocRig.rgbID(0)), in: starter[1]),
            rig: rig, profiles: PhuocRig.profiles)
        #expect(swatches.map(\.name) == ["RGB", "Hai màu"])
        #expect(swatches[0].hasOverride)
        #expect(!swatches[1].hasOverride)
        #expect(swatches[1].intensity == 0.9)
        #expect(swatches[1].color == LightTone.rgb(forWhiteBalance: 0.4))
        #expect(
            ScenePreview.swatches(scene: LightScene(name: "x"), rig: rig, profiles: PhuocRig.profiles)[0].color == nil)
    }
}
