import Foundation
import Testing

@testable import Lighting

/// TL.2 mục 1.3 test 14: 100 đèn 16 kênh, 3 nguồn, 4 Đường DMX. Đặc tả đặt 0,5 ms; CI chạy bản debug (không tối ưu)
/// nên ngưỡng ở đây là 2 ms. Đo trên container Linux: bản release khoảng 45 µs, bản debug khoảng 1 ms; cả hai xa nhịp
/// 25 ms của vòng gửi. Số đo ghi ra luồng lỗi chuẩn (dòng "ĐO HIỆU NĂNG"); máy ảo macOS dao động mạnh nên ngưỡng rộng.
@Suite("Máy đèn: hiệu năng", .serialized)
struct LightingEnginePerformanceTests {
    #if os(Linux)
        static let budget: Duration = .milliseconds(2)
    #else
        static let budget: Duration = .milliseconds(8)
    #endif

    @Test("render 100 đèn 16 kênh, 3 nguồn, 4 đường DMX trung bình dưới 2 ms (bản debug)")
    func renderBudget() {
        let wide = FixtureProfile(
            id: testID(900), manufacturer: "", name: "16 kênh",
            modes: [
                FixtureMode(
                    id: testID(901), name: "16", channelCount: 16,
                    channels: [
                        ChannelDefinition(attribute: .pan, offset: 0, fineOffset: 1),
                        ChannelDefinition(attribute: .tilt, offset: 2, fineOffset: 3),
                        ChannelDefinition(attribute: .dimmer, offset: 4, fineOffset: 5),
                        ChannelDefinition(attribute: .red, offset: 6), ChannelDefinition(attribute: .green, offset: 7),
                        ChannelDefinition(attribute: .blue, offset: 8), ChannelDefinition(attribute: .white, offset: 9),
                        ChannelDefinition(attribute: .zoom, offset: 10),
                        ChannelDefinition(attribute: .focus, offset: 11),
                        ChannelDefinition(attribute: .gobo, offset: 12, snaps: true),
                        ChannelDefinition(attribute: .strobe, offset: 13),
                        ChannelDefinition(attribute: .panTiltSpeed, offset: 14),
                        ChannelDefinition(attribute: .control, offset: 15, snaps: true),
                    ])
            ])
        let fixtures = (0..<100).map { n in
            Fixture(
                id: testID(n), number: n + 1, name: "", profileID: wide.id, modeID: testID(901),
                address: DMXAddress(universe: 1 + n / 25, channel: 1 + (n % 25) * 16))
        }
        func source(_ seed: Int, priority: Int) -> ActiveSource {
            var values: [AttributeKey: LightValue] = [:]
            for fixture in fixtures {
                values[AttributeKey(fixtureID: fixture.id, attribute: .dimmer)] = .level(Double(seed) / 3)
                values[AttributeKey(fixtureID: fixture.id, attribute: .color)] = .color(
                    LightColor(red: 1, green: Double(seed) / 3, blue: 0))
                values[AttributeKey(fixtureID: fixture.id, attribute: .pan)] = .level(0.2 * Double(seed))
            }
            return ActiveSource(priority: priority, activatedAt: Double(seed), values: values, fadeIn: 5)
        }
        let rig = LightRig(id: testID(1), name: "Lớn", fixtures: fixtures)
        let engine = LightingEngine()
        engine.update(
            LightingSnapshot(
                revision: 1, rig: rig, profiles: [wide.id: wide],
                sources: [source(1, priority: 0), source(2, priority: 0), source(3, priority: 1)]))
        _ = engine.render(at: 0)
        let iterations = 2_000
        var checksum = 0
        let elapsed = ContinuousClock().measure {
            for index in 0..<iterations {
                let frames = engine.render(at: Double(index) * 0.025)
                checksum &+= Int(frames[0].slots[4])
            }
        }
        let average = elapsed / iterations
        let microseconds = Double(average.components.attoseconds) / 1e12 + Double(average.components.seconds) * 1e6
        FileHandle.standardError.write(Data("ĐO HIỆU NĂNG: LightingEngine.render trung bình \(microseconds) µs\n".utf8))
        #expect(checksum > 0)
        #expect(engine.universes == [1, 2, 3, 4])
        #expect(average < Self.budget, "Trung bình \(average)")
    }
}
