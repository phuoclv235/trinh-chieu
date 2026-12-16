import Foundation
import Testing

@testable import Lighting

private let profiles = BuiltInProfiles.byID

private func kinds(_ rig: LightRig, _ lookup: RigValidator.ProfileLookup = profiles) -> [RigIssue.Kind] {
    RigValidator.issues(rig: rig, profiles: lookup).map(\.kind)
}

@Suite("Kiểm Giàn đèn")
struct RigValidatorTests {
    @Test("Giàn mẫu không có lỗi")
    func sampleIsClean() {
        #expect(RigValidator.issues(rig: SampleRig.make(), profiles: profiles).isEmpty)
    }

    @Test("Hai đèn chồng đúng một kênh bị chặn, nêu cả hai tên và khoảng kênh")
    func overlapByOneChannel() {
        var rig = SampleRig.make()
        // RGB 1 ở 1.001–1.004; dời RGB 2 từ 1.005 về 1.004.
        rig.fixtures[1].address = DMXAddress(universe: 1, channel: 4)
        let issues = RigValidator.issues(rig: rig, profiles: profiles)
        let overlap = issues.filter { $0.kind == .addressOverlap }
        #expect(overlap.count == 1)  // RGB 2 thành 1.004–1.007: chồng RGB 1 ở kênh 4, chưa chạm RGB 3 (1.009)
        let first = overlap.first { $0.fixtureIDs.contains(rig.fixtures[0].id) }
        #expect(first?.severity == .blocking)
        #expect(first?.message.contains("Đèn 1 \"RGB 1\"") == true)
        #expect(first?.message.contains("Đèn 2 \"RGB 2\"") == true)
        #expect(first?.message.contains("kênh 4 ") == true)
        // Ca âm: hai đèn liền nhau không chồng; cùng kênh nhưng khác đường cũng không chồng.
        #expect(!kinds(SampleRig.make()).contains(.addressOverlap))
        var otherUniverse = SampleRig.make()
        otherUniverse.fixtures[10].address = DMXAddress(universe: 1, channel: 200)
        otherUniverse.fixtures[11].address = DMXAddress(universe: 2, channel: 1)
        #expect(!kinds(otherUniverse).contains(.addressOverlap))
    }

    @Test("Đèn 16 kênh ở kênh 500 tràn quá 512")
    func overflow() {
        let wide = FixtureProfile(
            id: testID(900), manufacturer: "", name: "16 kênh",
            modes: [
                FixtureMode(
                    id: testID(901), name: "16", channelCount: 16,
                    channels: (0..<16).map { ChannelDefinition(attribute: .other, offset: $0) })
            ])
        var lookup = profiles
        lookup[wide.id] = wide
        var rig = LightRig(id: testID(1), name: "Tràn")
        rig.routes = [OutputRoute(id: testID(2), universe: 1, destination: .enttecPro(serial: "A", port: 1))]
        rig.fixtures = [
            Fixture(
                id: testID(3), number: 1, name: "", profileID: wide.id, modeID: testID(901),
                address: DMXAddress(universe: 1, channel: 500))
        ]
        let issues = RigValidator.issues(rig: rig, profiles: lookup)
        #expect(issues.map(\.kind) == [.addressOverflow])
        #expect(issues.first?.message.contains("tới kênh 515") == true)
        rig.fixtures[0].address = DMXAddress(universe: 1, channel: 497)
        #expect(RigValidator.issues(rig: rig, profiles: lookup).isEmpty)
    }

    @Test("Loại đèn hay chế độ không còn")
    func missingProfileOrMode() {
        var rig = SampleRig.make()
        rig.fixtures[0].profileID = testID(777)
        rig.fixtures[1].modeID = testID(778)
        let found = kinds(rig)
        #expect(found.contains(.missingProfile))
        #expect(found.contains(.missingMode))
        #expect(found.filter { $0 == .missingProfile }.count == 1)
    }

    @Test("Trùng số đèn là Nên sửa")
    func duplicateNumber() {
        var rig = SampleRig.make()
        rig.fixtures[5].number = 1
        let issue = RigValidator.issues(rig: rig, profiles: profiles).first { $0.kind == .duplicateNumber }
        #expect(issue?.severity == .warning)
        #expect(issue?.fixtureIDs.count == 2)
    }

    @Test("Đường DMX có đèn mà không có đường xuất đang bật")
    func universeWithoutRoute() {
        var rig = SampleRig.make()
        rig.routes[1].isEnabled = false
        let issue = RigValidator.issues(rig: rig, profiles: profiles).first { $0.kind == .universeWithoutRoute }
        #expect(issue?.message.contains("Đường DMX 2 có 2 đèn") == true)
        // Đèn chưa có địa chỉ không đòi đường xuất.
        var unaddressed = SampleRig.make()
        unaddressed.routes.removeAll { $0.universe == 2 }
        unaddressed.fixtures[10].address = nil
        unaddressed.fixtures[11].address = nil
        #expect(!kinds(unaddressed).contains(.universeWithoutRoute))
    }

    @Test("Hai đường xuất trùng đích bị chặn; đường tắt không tính")
    func duplicateDestination() {
        var rig = SampleRig.make()
        rig.routes.append(
            OutputRoute(id: testID(30), universe: 3, destination: .enttecPro(serial: "EN000001", port: 1)))
        #expect(kinds(rig).contains(.duplicateDestination))
        rig.routes[2].isEnabled = false
        #expect(!kinds(rig).contains(.duplicateDestination))
    }

    @Test("Nhóm trỏ tới đèn đã gỡ")
    func groupMemberMissing() {
        var rig = SampleRig.make()
        rig.fixtures.removeFirst()
        #expect(kinds(rig) == [.groupMemberMissing])
        #expect(kinds(RigEditing.remove(SampleRig.make(), fixtures: [testID(100)])).isEmpty)
    }

    @Test("Lỗi Chặn xếp trước Nên sửa")
    func ordering() {
        var rig = SampleRig.make()
        rig.fixtures[5].number = 1
        rig.fixtures[1].address = DMXAddress(universe: 1, channel: 4)
        let issues = RigValidator.issues(rig: rig, profiles: profiles)
        #expect(issues.first?.severity == .blocking)
        #expect(issues.last?.severity == .warning)
        #expect(Set(issues.map(\.id)).count == issues.count)
    }
}
