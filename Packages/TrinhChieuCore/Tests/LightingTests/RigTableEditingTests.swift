import Foundation
import Testing

@testable import Lighting

private let profiles = BuiltInProfiles.byID

/// Giàn như Hội Thánh: 6 đèn RGB 3 kênh từ 1, 12 đèn trắng ấm lạnh 2 kênh từ 19.
private func churchRig() throws -> LightRig {
    let rgb = try #require(profiles[BuiltInProfiles.rgb])
    let white = try #require(profiles[BuiltInProfiles.warmCoolWhite])
    var rig = LightRig(name: "Hội trường")
    rig = try RigEditing.addFixtures(
        to: rig, profile: rgb, modeID: rgb.modes[0].id, count: 6, universe: 1, profiles: profiles, name: "RGB"
    ).rig
    rig = try RigEditing.addFixtures(
        to: rig, profile: white, modeID: white.modes[0].id, count: 12, universe: 1, startingAt: 19,
        profiles: profiles, name: "Hai màu"
    ).rig
    return rig
}

@Suite("Bảng Giàn đèn và Nhóm đèn (TL.5 PR 3)")
struct RigTableEditingTests {
    @Test("Giàn 6 + 12 đèn: địa chỉ liền nhau, không vấn đề; gom tự động ra hai nhóm theo số đèn")
    func churchRigGroups() throws {
        let rig = try churchRig()
        #expect(rig.fixtures.count == 18)
        #expect(rig.fixtures.map { $0.address?.description }.prefix(2) == ["1.001", "1.004"])
        #expect(rig.fixtures[6].address?.description == "1.019")
        #expect(RigEditing.visibleIssues(rig: rig, profiles: profiles).isEmpty)
        let grouped = RigEditing.regroup(rig, profiles: profiles)
        #expect(grouped.groups.map(\.name) == ["RGB", "Hai màu"])
        #expect(grouped.groups.map(\.members.count) == [6, 12])
        #expect(RigEditing.regroup(grouped, profiles: profiles) == grouped)
    }

    @Test("Đọc địa chỉ gõ tay: 1.019, 1/19, 19; rỗng là gỡ; sai là nil")
    func parseAddress() {
        #expect(RigEditing.parseAddress("1.019") == .some(DMXAddress(universe: 1, channel: 19)))
        #expect(RigEditing.parseAddress(" 2/7 ") == .some(DMXAddress(universe: 2, channel: 7)))
        #expect(RigEditing.parseAddress("19") == .some(DMXAddress(universe: 1, channel: 19)))
        #expect(RigEditing.parseAddress("") == .some(nil))
        for bad in ["0", "513", "1.0", "a.b", "1.2.3", "1.600", "-1"] {
            #expect(RigEditing.parseAddress(bad) == nil, "\(bad)")
        }
    }

    @Test("Hai đèn chồng địa chỉ: gợi ý dời đèn đứng sau sang chỗ trống đầu tiên, dời xong hết vấn đề")
    func overlapMove() throws {
        var rig = try churchRig()
        let first = rig.fixtures[6].id
        let second = rig.fixtures[7].id
        rig = try RigEditing.readdress(rig, fixture: second, to: DMXAddress(universe: 1, channel: 19))
        let moves = RigEditing.overlapMoves(rig: rig, profiles: profiles)
        #expect(moves.count == 1)
        let move = try #require(moves.first)
        #expect(move.fixtureID == second && move.otherID == first)
        #expect(move.to == DMXAddress(universe: 1, channel: 21))
        let fixed = try RigEditing.readdress(rig, fixture: move.fixtureID, to: move.to)
        #expect(RigEditing.visibleIssues(rig: fixed, profiles: profiles).isEmpty)
        #expect(RigEditing.overlapMoves(rig: fixed, profiles: profiles).isEmpty)
    }

    @Test("Tên, giữ khi tắt, đèn lạ ném lỗi")
    func renameAndKeep() throws {
        let rig = try churchRig()
        let id = rig.fixtures[0].id
        let renamed = try RigEditing.rename(rig, fixture: id, to: "  Bục giảng ")
        #expect(renamed.fixture(id)?.name == "Bục giảng")
        let kept = try RigEditing.setKeepsOnBlackout(renamed, fixture: id, true)
        #expect(kept.fixture(id)?.keepsOnBlackout == true)
        #expect(throws: RigEditError.unknownFixture) { try RigEditing.rename(rig, fixture: UUID(), to: "x") }
        #expect(throws: RigEditError.unknownFixture) { try RigEditing.setKeepsOnBlackout(rig, fixture: UUID(), true) }
        #expect(throws: RigEditError.unknownFixture) { try RigEditing.setGroup(rig, fixture: UUID(), group: nil) }
    }

    @Test("Nhóm: thêm, đổi tên, đưa đèn vào đúng một nhóm theo số đèn, xoá nhóm")
    func groups() throws {
        var rig = RigEditing.regroup(try churchRig(), profiles: profiles)
        let added = RigEditing.addGroup(rig, name: " ")
        rig = added.rig
        #expect(rig.groups.last?.name == "Nhóm 3")
        rig = RigEditing.renameGroup(rig, group: added.added, to: "Bục")
        #expect(rig.groups.last?.name == "Bục")
        #expect(RigEditing.renameGroup(rig, group: added.added, to: "  ") == rig)
        let third = rig.fixtures[2].id
        let first = rig.fixtures[0].id
        rig = try RigEditing.setGroup(rig, fixture: third, group: added.added)
        rig = try RigEditing.setGroup(rig, fixture: first, group: added.added)
        #expect(rig.groups.last?.members.map(\.fixtureID) == [first, third])
        #expect(rig.groups[0].members.count == 4)
        #expect(RigEditing.group(of: third, in: rig)?.id == added.added)
        rig = try RigEditing.setGroup(rig, fixture: third, group: nil)
        #expect(RigEditing.group(of: third, in: rig) == nil)
        rig = RigEditing.removeGroup(rig, group: added.added)
        #expect(rig.groups.count == 2)
        #expect(rig.fixtures.count == 18)
    }
}

@Suite("Thử kênh (TL.5 PR 3)")
struct ChannelTestTests {
    @Test("Giàn chưa có đèn có địa chỉ: không mở được bảng thử")
    func emptyRig() {
        #expect(ChannelTest(rig: LightRig(name: "Rỗng"), profiles: profiles) == nil)
    }

    @Test("Đèn RGB: đỏ hết cỡ trước; kéo lục ra màu vàng; tắt hết thì độ sáng 0; cảnh tạm một dòng sửa riêng")
    func rgb() throws {
        let rig = try churchRig()
        var test = try #require(ChannelTest(rig: rig, profiles: profiles))
        #expect(test.fixtureID == rig.fixtures[0].id)
        #expect(test.parts == [.red, .green, .blue])
        #expect(test.look == LightLook(intensity: 1, tone: .color(LightColor(red: 1, green: 0, blue: 0))))
        test.set(.green, 300)
        #expect(test.level(.green) == 255)
        #expect(test.look.tone == .color(LightColor(red: 1, green: 1, blue: 0)))
        test.set(.red, 0)
        test.set(.green, 51)
        #expect(test.look.intensity == 0.2)
        test.set(.green, -4)
        #expect(test.look == LightLook(intensity: 0))
        test.set(.warm, 200)
        #expect(test.level(.warm) == 0)
        let scene = test.scene
        #expect(scene.id == ChannelTest.sceneID)
        #expect(scene.groups.isEmpty)
        #expect(scene.fixtures.map(\.target.fixtureID) == [rig.fixtures[0].id])
        #expect(scene.fadeIn == 0)
    }

    @Test("Đèn hai màu: trắng ấm hết cỡ là Sắc trắng 0; hai kênh bằng nhau là 0,5; chỉ lạnh là 1")
    func whitePair() throws {
        let rig = try churchRig()
        var test = try #require(ChannelTest(rig: rig, profiles: profiles, start: rig.fixtures[6].id))
        #expect(test.parts == [.warm, .cool])
        #expect(test.look == LightLook(intensity: 1, tone: .white(balance: 0)))
        test.set(.cool, 255)
        #expect(test.look == LightLook(intensity: 1, tone: .white(balance: 0.5)))
        test.set(.warm, 0)
        #expect(test.look == LightLook(intensity: 1, tone: .white(balance: 1)))
        test.set(.cool, 0)
        #expect(test.look == LightLook(intensity: 0))
    }

    @Test("Đèn kế, đèn trước đi hết 18 đèn theo số rồi quay vòng; sang đèn mới thì mức về mặc định")
    func navigation() throws {
        let rig = try churchRig()
        var test = try #require(ChannelTest(rig: rig, profiles: profiles))
        test.set(.green, 255)
        var seen: [UUID] = [test.fixtureID]
        for _ in 0..<17 {
            test.next(rig: rig, profiles: profiles)
            seen.append(test.fixtureID)
        }
        #expect(seen == rig.fixtures.map(\.id))
        test.next(rig: rig, profiles: profiles)
        #expect(test.fixtureID == rig.fixtures[0].id)
        #expect(test.level(.green) == 0)
        test.previous(rig: rig, profiles: profiles)
        #expect(test.fixtureID == rig.fixtures[17].id)
        #expect(test.level(.warm) == 255)
    }

    @Test("Đèn chỉ có độ sáng: một thanh, mức theo thanh")
    func dimmerOnly() throws {
        let dimmer = try #require(profiles[BuiltInProfiles.dimmer])
        let rig = try RigEditing.addFixtures(
            to: LightRig(name: "Dimmer"), profile: dimmer, modeID: dimmer.modes[0].id, count: 1, universe: 1,
            profiles: profiles
        ).rig
        var test = try #require(ChannelTest(rig: rig, profiles: profiles))
        #expect(test.parts == [.intensity])
        test.set(.intensity, 51)
        #expect(test.look == LightLook(intensity: 0.2))
        #expect(ChannelTest.Part.allCases.allSatisfy { !$0.label.isEmpty })
    }

    /// Dò lỗi 25/12, D15: tệp giàn đèn có hai đèn trùng mã làm văng app khi đổi cột Nhóm.
    @Test("Hai đèn trùng mã: đổi Nhóm không văng")
    func duplicateFixtureID() throws {
        var rig = try churchRig()
        rig.fixtures[1].id = rig.fixtures[0].id
        let added = RigEditing.addGroup(rig, name: "Bục")
        rig = try RigEditing.setGroup(added.rig, fixture: rig.fixtures[0].id, group: added.added)
        #expect(rig.groups.last?.members.count == 1)
    }
}
