import Foundation
import Testing

@testable import Lighting

private let profiles = BuiltInProfiles.byID

/// Loại 7 kênh dùng cho test xếp địa chỉ.
private let seven = FixtureProfile(
    id: testID(800), manufacturer: "", name: "Bảy kênh",
    modes: [
        FixtureMode(
            id: testID(801), name: "7", channelCount: 7,
            channels: (0..<7).map { ChannelDefinition(attribute: .other, offset: $0) })
    ])

private func lookup() -> RigValidator.ProfileLookup {
    var result = profiles
    result[seven.id] = seven
    return result
}

@Suite("Sửa Giàn đèn")
struct RigEditingTests {
    @Test("Thêm 10 đèn 7 kênh điền đúng lỗ trống đầu tiên đủ rộng")
    func addFillsFirstGap() throws {
        var rig = SampleRig.make()
        // Đường 1 đang có 1–24 (RGB) và 101–108 (hai màu): lỗ 25–100 rộng 76 kênh, chưa đủ 70? Đủ: 70 ≤ 76.
        let (filled, added) = try RigEditing.addFixtures(
            to: rig, profile: seven, modeID: testID(801), count: 10, universe: 1, profiles: profiles)
        #expect(added.count == 10)
        let channels = added.compactMap { filled.fixture($0)?.address?.channel }
        #expect(channels == stride(from: 25, through: 88, by: 7).map { $0 })
        #expect(added.compactMap { filled.fixture($0)?.number } == Array(23...32))
        #expect(filled.fixture(added[0])?.name == "Bảy kênh 1")
        #expect(RigValidator.issues(rig: filled, profiles: lookup()).isEmpty)

        // Lỗ 25–100 chỉ còn 76 kênh: 11 đèn (77 kênh) phải xếp sau 108.
        let (later, more) = try RigEditing.addFixtures(
            to: rig, profile: seven, modeID: testID(801), count: 11, universe: 1, profiles: profiles)
        #expect(later.fixture(more[0])?.address?.channel == 109)

        // Hết chỗ thì ném lỗi, giàn không đổi.
        rig.fixtures.removeAll { $0.address?.universe == 2 }
        #expect(throws: RigEditError.noRoom(universe: 1, needed: 7 * 60)) {
            try RigEditing.addFixtures(
                to: rig, profile: seven, modeID: testID(801), count: 60, universe: 1, profiles: profiles)
        }
    }

    @Test("Thêm không địa chỉ, chế độ lạ, số lượng 0")
    func addEdgeCases() throws {
        let rig = LightRig(id: testID(1), name: "Trống")
        let (unaddressed, ids) = try RigEditing.addFixtures(
            to: rig, profile: seven, modeID: testID(801), count: 1, universe: nil, profiles: profiles, name: "Đèn bục")
        #expect(unaddressed.fixtures.map(\.name) == ["Đèn bục"])
        #expect(unaddressed.fixture(ids[0])?.address == nil)
        #expect(unaddressed.fixture(ids[0])?.number == 1)
        #expect(throws: RigEditError.unknownMode) {
            try RigEditing.addFixtures(
                to: rig, profile: seven, modeID: testID(999), count: 1, universe: 1, profiles: profiles)
        }
        #expect(
            try RigEditing.addFixtures(
                to: rig, profile: seven, modeID: testID(801), count: 0, universe: 1, profiles: profiles
            ).added.isEmpty)
        #expect(throws: RigEditError.noRoom(universe: 1, needed: 7 * 74)) {
            try RigEditing.addFixtures(
                to: rig, profile: seven, modeID: testID(801), count: 74, universe: 1, profiles: profiles)
        }
    }

    @Test("Lưới 512 ô và chỗ trống đầu tiên")
    func universeMap() {
        let rig = SampleRig.make()
        let map = RigEditing.universeMap(of: rig, universe: 1, profiles: profiles)
        #expect(map.count == 512)
        #expect(map[0] == SlotOwner(fixtureID: testID(100), offset: 0))
        #expect(map[23] == SlotOwner(fixtureID: testID(105), offset: 3))
        #expect(map[24] == nil)
        #expect(map[100]?.fixtureID == testID(200))
        #expect(RigEditing.firstFreeAddress(in: rig, universe: 1, width: 4, profiles: profiles) == 25)
        #expect(RigEditing.firstFreeAddress(in: rig, universe: 1, width: 80, profiles: profiles) == 109)
        #expect(RigEditing.firstFreeAddress(in: rig, universe: 1, width: 4, from: 101, profiles: profiles) == 109)
        #expect(RigEditing.firstFreeAddress(in: rig, universe: 1, width: 0, profiles: profiles) == nil)
        #expect(RigEditing.firstFreeAddress(in: rig, universe: 1, width: 513, profiles: profiles) == nil)
        #expect(
            RigEditing.firstFreeAddress(in: rig, universe: 1, width: 4, profiles: profiles, ignoring: [testID(100)])
                == 1)
        #expect(RigEditing.universeMap(of: rig, universe: 9, profiles: profiles).allSatisfy { $0 == nil })
    }

    @Test("Đổi địa chỉ, đổi số, gỡ, nhân bản")
    func singleEdits() throws {
        let rig = SampleRig.make()
        let moved = try RigEditing.readdress(rig, fixture: testID(100), to: DMXAddress(universe: 3, channel: 10))
        #expect(moved.fixture(testID(100))?.address == DMXAddress(universe: 3, channel: 10))
        #expect(try RigEditing.readdress(rig, fixture: testID(100), to: nil).fixture(testID(100))?.address == nil)
        #expect(throws: RigEditError.unknownFixture) { try RigEditing.readdress(rig, fixture: testID(5), to: nil) }

        #expect(try RigEditing.renumber(rig, fixture: testID(100), to: 99).fixture(testID(100))?.number == 99)
        #expect(try RigEditing.renumber(rig, fixture: testID(100), to: 1).fixture(testID(100))?.number == 1)
        #expect(throws: RigEditError.numberTaken(2)) { try RigEditing.renumber(rig, fixture: testID(100), to: 2) }
        #expect(throws: RigEditError.invalidNumber) { try RigEditing.renumber(rig, fixture: testID(100), to: 0) }
        #expect(throws: RigEditError.unknownFixture) { try RigEditing.renumber(rig, fixture: testID(5), to: 50) }

        let removed = RigEditing.remove(rig, fixtures: [testID(100), testID(200)])
        #expect(removed.fixtures.count == 10)
        #expect(removed.groups[0].members.count == 5)
        #expect(removed.groups[1].members.count == 3)

        let (copied, copyID) = try RigEditing.duplicate(rig, fixture: testID(105), profiles: profiles)
        #expect(copied.fixture(copyID)?.address == DMXAddress(universe: 1, channel: 25))
        #expect(copied.fixture(copyID)?.number == 23)
        #expect(copied.fixture(copyID)?.name == "RGB 6")
        #expect(throws: RigEditError.unknownFixture) {
            try RigEditing.duplicate(rig, fixture: testID(5), profiles: profiles)
        }
        // Đèn gốc chưa có địa chỉ: bản sao cũng chưa.
        let bare = try RigEditing.readdress(rig, fixture: testID(105), to: nil)
        #expect(
            try RigEditing.duplicate(bare, fixture: testID(105), profiles: profiles).rig.fixtures.last?.address == nil)
    }

    @Test("Mọi lỗi sửa có lời tiếng Việt")
    func errorMessages() {
        let errors: [RigEditError] = [
            .unknownMode, .noRoom(universe: 1, needed: 9), .unknownFixture, .numberTaken(3), .invalidNumber,
        ]
        for error in errors { #expect(!(error.errorDescription ?? "").isEmpty) }
    }
}
