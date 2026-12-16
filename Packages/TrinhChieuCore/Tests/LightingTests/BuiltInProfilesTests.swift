import Foundation
import Testing

@testable import Lighting

@Suite("Loại đèn dựng sẵn và kiểm loại đèn")
struct BuiltInProfilesTests {
    @Test("Mọi loại dựng sẵn qua ProfileValidator không lỗi")
    func allValid() {
        for profile in BuiltInProfiles.all {
            #expect(ProfileValidator.issues(profile: profile).isEmpty, "\(profile.name)")
            #expect(profile.source == .builtIn)
            #expect(!profile.name.isEmpty)
            for mode in profile.modes {
                let used = mode.channels.reduce(0) { $0 + $1.width }
                #expect(used == mode.channelCount, "\(profile.name) \(mode.name)")
            }
        }
    }

    @Test("Mã loại và mã chế độ không trùng, khớp ảnh chụp")
    func stableIDs() {
        let profileIDs = BuiltInProfiles.all.map(\.id.uuidString)
        let modeIDs = BuiltInProfiles.all.flatMap { $0.modes.map(\.id.uuidString) }
        let allIDs: [String] = profileIDs + modeIDs
        let distinct: Int = Set(allIDs).count
        #expect(distinct == allIDs.count)
        #expect(BuiltInProfiles.byID.count == BuiltInProfiles.all.count)
        // Ảnh chụp: đổi mã là làm hỏng giàn đèn đã lưu của người dùng. Chỉ được THÊM vào cuối danh sách.
        let expectedProfiles: [String] = (1...11).map { String(format: "6C1A0000-0000-4000-8000-%012X", $0) }
        #expect(profileIDs == expectedProfiles)
        let middle: [(Int, Int)] = (3...7).map { ($0, 3) }
        let expectedModes: [(Int, Int)] = [(1, 1), (2, 2)] + middle + [(8, 1), (9, 1), (10, 1), (11, 1)]
        var expectedModeIDs: [String] = []
        for (profile, count) in expectedModes {
            for mode in 1...count {
                expectedModeIDs.append(String(format: "6C1A0000-0000-4000-8001-%08X%04X", profile, mode))
            }
        }
        #expect(modeIDs == expectedModeIDs)
        #expect(BuiltInProfiles.warmCoolWhite.uuidString == "6C1A0000-0000-4000-8000-000000000002")
    }

    @Test("Thanh LED 8 đoạn có 8 đầu, mỗi đầu đủ RGB")
    func multiHeadBar() {
        let mode = builtInMode(BuiltInProfiles.bar8)
        #expect(mode.headCount == 8)
        #expect(mode.channelCount == 24)
        for head in 0..<8 {
            #expect(mode.channels.filter { $0.head == head }.map(\.attribute) == [.red, .green, .blue])
        }
    }

    @Test("Họ thuộc tính")
    func families() {
        #expect(LightAttribute.dimmer.family == .intensity)
        #expect(LightAttribute.warmWhite.family == .color)
        #expect(LightAttribute.tilt.family == .position)
        #expect(LightAttribute.gobo.family == .beam)
        #expect(LightAttribute.control.family == .control)
        #expect(LightAttribute.known.allSatisfy { $0.isKnown })
        #expect(Set(LightAttribute.known).count == LightAttribute.known.count)
        #expect(AttributeFamily.allCases.allSatisfy { family in LightAttribute.known.contains { $0.family == family } })
    }

    @Test("ProfileValidator bắt từng loại lỗi")
    func profileIssues() {
        func kinds(_ mode: FixtureMode) -> [ProfileIssue.Kind] { ProfileValidator.issues(mode: mode).map(\.kind) }
        #expect(
            ProfileValidator.issues(profile: FixtureProfile(id: testID(1), manufacturer: "", name: "x", modes: []))
                .map(\.kind) == [.noModes])
        #expect(kinds(FixtureMode(id: testID(2), name: "m", channelCount: 3, channels: [])) == [.emptyMode])
        #expect(
            kinds(
                FixtureMode(
                    id: testID(2), name: "m", channelCount: 2,
                    channels: [.init(attribute: .pan, offset: 0, fineOffset: 2)])) == [.channelOutOfRange])
        #expect(
            kinds(
                FixtureMode(
                    id: testID(2), name: "m", channelCount: 2,
                    channels: [.init(attribute: .red, offset: 0), .init(attribute: .green, offset: 0)]))
                == [.channelCollision])
        #expect(
            kinds(
                FixtureMode(
                    id: testID(2), name: "m", channelCount: 1,
                    channels: [
                        .init(
                            attribute: .gobo, offset: 0,
                            ranges: [
                                ChannelRange(from: 0, to: 20, name: "a"), ChannelRange(from: 20, to: 40, name: "b"),
                            ])
                    ])) == [.rangeOverlap])
        #expect(
            kinds(
                FixtureMode(
                    id: testID(2), name: "m", channelCount: 1, headCount: 2,
                    channels: [.init(attribute: .red, head: 2, offset: 0)])) == [.headOutOfRange])
        let mode = FixtureMode(
            id: testID(2), name: "m", channelCount: 1, channels: [.init(attribute: .dimmer, offset: 0)])
        #expect(
            ProfileValidator.issues(
                profile: FixtureProfile(id: testID(1), manufacturer: "", name: "x", modes: [mode, mode])
            )
            .map(\.kind) == [.duplicateModeID])
        // Khoảng có tên đọc từ tệp bị đảo đầu cuối thì tự sửa.
        #expect(ChannelRange(from: 50, to: 10, name: "đảo") == ChannelRange(from: 10, to: 50, name: "đảo"))
    }

    @Test("Tóm tắt đích xuất bằng tiếng Việt")
    func destinationSummary() {
        #expect(OutputDestination.sacn(universe: 1, unicastHost: nil, priority: 100).summary == "sACN đường 1")
        #expect(
            OutputDestination.sacn(universe: 1, unicastHost: "10.0.0.2", priority: 100).summary
                == "sACN đường 1 tới 10.0.0.2")
        #expect(OutputDestination.artNet(host: "2.0.0.1", portAddress: 0).summary == "Art-Net 2.0.0.1 cổng 0")
        #expect(OutputDestination.enttecPro(serial: "EN1", port: 1).summary == "ENTTEC EN1")
        #expect(OutputDestination.enttecPro(serial: "EN1", port: 2).summary == "ENTTEC EN1 cổng 2")
        #expect(
            OutputRoute(universe: 70_000, destination: .sacn(universe: 0, unicastHost: nil, priority: 500)).destination
                == .sacn(universe: 1, unicastHost: nil, priority: 200))
        #expect(OutputDestination.enttecPro(serial: "x", port: 9).normalized == .enttecPro(serial: "x", port: 2))
        #expect(OutputDestination.artNet(host: "h", portAddress: -1).normalized == .artNet(host: "h", portAddress: 0))
    }
}
