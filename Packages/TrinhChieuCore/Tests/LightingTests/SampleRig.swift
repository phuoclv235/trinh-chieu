import Foundation

@testable import Lighting

/// Mã cố định cho test: `00000000-0000-4000-8000-00000000xxxx`.
func testID(_ n: Int) -> UUID {
    let hex = String(n, radix: 16, uppercase: true)
    let padded = String(repeating: "0", count: max(0, 12 - hex.count)) + hex
    return UUID(uuidString: "00000000-0000-4000-8000-\(padded)") ?? UUID()
}

/// Mode đầu tiên của một loại dựng sẵn.
func builtInMode(_ profileID: UUID, _ index: Int = 0) -> FixtureMode {
    BuiltInProfiles.byID[profileID]?.modes[index]
        ?? FixtureMode(id: testID(9_999), name: "", channelCount: 1, channels: [])
}

/// Giàn mẫu của test ảnh chụp: 12 đèn, 3 loại, 2 Đường DMX (TL.1 mục 5.1).
/// Đường 1: 6 đèn RGB 4 kênh (độ sáng) từ 1, 4 đèn trắng ấm lạnh 2 kênh từ 101. Đường 2: 2 đầu quay Spot 16 bit.
enum SampleRig {
    static let rgbMode = builtInMode(BuiltInProfiles.rgb, 1)
    static let whiteMode = builtInMode(BuiltInProfiles.warmCoolWhite, 0)
    static let spotMode = builtInMode(BuiltInProfiles.spot16, 0)

    static func make() -> LightRig {
        var fixtures: [Fixture] = []
        for index in 0..<6 {
            fixtures.append(
                Fixture(
                    id: testID(100 + index), number: 1 + index, name: "RGB \(index + 1)",
                    profileID: BuiltInProfiles.rgb, modeID: rgbMode.id,
                    address: DMXAddress(universe: 1, channel: 1 + index * 4)))
        }
        for index in 0..<4 {
            fixtures.append(
                Fixture(
                    id: testID(200 + index), number: 11 + index, name: "Hai màu \(index + 1)",
                    profileID: BuiltInProfiles.warmCoolWhite, modeID: whiteMode.id,
                    address: DMXAddress(universe: 1, channel: 101 + index * 2), keepsOnBlackout: index == 3))
        }
        for index in 0..<2 {
            fixtures.append(
                Fixture(
                    id: testID(300 + index), number: 21 + index, name: "Spot \(index + 1)",
                    profileID: BuiltInProfiles.spot16, modeID: spotMode.id,
                    address: DMXAddress(universe: 2, channel: 1 + index * 16), invertPan: index == 1,
                    plot: PlotPosition(x: 0.25 + Double(index) * 0.5, y: 0.1, rotation: 180)))
        }
        return LightRig(
            id: testID(1), name: "Hội trường chính", fixtures: fixtures,
            groups: [
                FixtureGroup(id: testID(10), name: "RGB", members: fixtures[0..<6].map { HeadRef(fixtureID: $0.id) }),
                FixtureGroup(
                    id: testID(11), name: "Hai màu", members: fixtures[6..<10].map { HeadRef(fixtureID: $0.id) }),
            ],
            routes: [
                OutputRoute(
                    id: testID(20), universe: 1, destination: .enttecPro(serial: "EN000001", port: 1)),
                OutputRoute(
                    id: testID(21), universe: 2,
                    destination: .sacn(universe: 2, unicastHost: nil, priority: 100)),
            ])
    }
}
