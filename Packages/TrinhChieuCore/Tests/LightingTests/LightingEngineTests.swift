import CorruptCorpus
import Foundation
import Testing

@testable import Lighting

private let profiles = BuiltInProfiles.byID

/// Một đèn của loại dựng sẵn ở địa chỉ `channel` đường 1.
private func fixture(
    _ n: Int, _ profile: UUID, mode: Int = 0, channel: Int, keeps: Bool = false, invertPan: Bool = false,
    swap: Bool = false
) -> Fixture {
    Fixture(
        id: testID(n), number: n, name: "", profileID: profile, modeID: builtInMode(profile, mode).id,
        address: DMXAddress(universe: 1, channel: channel), invertPan: invertPan, swapPanTilt: swap,
        keepsOnBlackout: keeps)
}

private func rig(_ fixtures: [Fixture]) -> LightRig {
    LightRig(
        id: testID(1), name: "Thử", fixtures: fixtures,
        routes: [OutputRoute(id: testID(2), universe: 1, destination: .enttecPro(serial: "A", port: 1))])
}

private func key(_ n: Int, _ attribute: LightAttribute, head: Int? = nil) -> AttributeKey {
    AttributeKey(fixtureID: testID(n), head: head, attribute: attribute)
}

/// Bọc máy đèn để dựng ảnh chụp gọn trong test.
private final class Bench {
    let engine = LightingEngine()
    var snapshot: LightingSnapshot
    init(_ fixtures: [Fixture], sources: [ActiveSource] = []) {
        snapshot = LightingSnapshot(revision: 1, rig: rig(fixtures), profiles: profiles, sources: sources)
        engine.update(snapshot)
    }
    func set(_ change: (inout LightingSnapshot) -> Void) {
        change(&snapshot)
        snapshot.revision += 1
        engine.update(snapshot)
    }
    /// Byte của kênh DMX 1...512 đường 1 lúc `t`.
    func bytes(at t: Double, _ channels: ClosedRange<Int>) -> [Int] {
        let frame = engine.render(at: t).first { $0.universe == 1 }
        return channels.map { Int(frame?.slots[$0 - 1] ?? 0) }
    }
}

@Suite("Máy đèn")
struct LightingEngineTests {
    @Test("Một nguồn, một đèn RGB có kênh độ sáng ở kênh 1: byte đúng")
    func singleSource() {
        let bench = Bench(
            [fixture(1, BuiltInProfiles.rgb, mode: 1, channel: 1)],
            sources: [
                ActiveSource(
                    activatedAt: 0,
                    values: [
                        key(1, .dimmer): .level(1), key(1, .color): .color(LightColor(red: 1, green: 0.5, blue: 0)),
                    ])
            ])
        #expect(bench.bytes(at: 0, 1...5) == [255, 255, 128, 0, 0])
    }

    @Test("Mờ 2 giây từ 0 lên 1, kênh 16 bit đơn điệu")
    func fade() {
        let bench = Bench(
            [fixture(1, BuiltInProfiles.dimmer, channel: 1), fixture(2, BuiltInProfiles.spot16, channel: 10)],
            sources: [
                ActiveSource(
                    activatedAt: 0, values: [key(1, .dimmer): .level(1), key(2, .pan): .level(1)], fadeIn: 2)
            ])
        let expected = [0, 64, 128, 255, 255]
        for (t, value) in zip([0, 0.5, 1, 2, 3], expected) {
            #expect(abs(bench.bytes(at: t, 1...1)[0] - value) <= 1, "t = \(t)")
        }
        // Pan bắt đầu 0,5 (mặc định), đi lên 1: giá trị 16 bit tăng đều, không đứng theo bậc 8 bit.
        var last = -1
        for step in 0...400 {
            let b = bench.bytes(at: Double(step) * 0.005, 10...11)
            let value = b[0] << 8 | b[1]
            #expect(value > last || value == 65_535)
            last = value
        }
    }

    @Test("Mờ chéo: nguồn sau bắt đầu từ giá trị đang ra, không nhảy")
    func crossfade() {
        let a = ActiveSource(id: testID(10), activatedAt: 0, values: [key(1, .pan): .level(1)], fadeIn: 2)
        let b = ActiveSource(id: testID(11), activatedAt: 1, values: [key(1, .pan): .level(0)], fadeIn: 2)
        let bench = Bench([fixture(1, BuiltInProfiles.spot8, channel: 1)], sources: [a, b])
        // Pan mặc định 0,5 (128); A ở giữa quãng mờ lúc 1 giây: 0,75.
        let atSwitch = bench.bytes(at: 1, 1...1)[0]
        #expect(abs(atSwitch - 191) <= 1)
        var previous = atSwitch
        for step in 1...200 {
            let value = bench.bytes(at: 1 + Double(step) * 0.01, 1...1)[0]
            #expect(abs(value - previous) <= 4, "nhảy ở bước \(step)")
            previous = value
        }
        #expect(bench.bytes(at: 3, 1...1)[0] == 0)
    }

    @Test("HTP: hai nguồn cùng mức lấy lớn nhất; nhả nguồn lớn thì mờ xuống nguồn nhỏ")
    func htp() {
        let low = ActiveSource(id: testID(10), activatedAt: 0, values: [key(1, .dimmer): .level(0.3)])
        var high = ActiveSource(id: testID(11), activatedAt: 0, values: [key(1, .dimmer): .level(0.8)])
        let bench = Bench([fixture(1, BuiltInProfiles.dimmer, channel: 1)], sources: [high, low])
        #expect(bench.bytes(at: 1, 1...1) == [204])
        high.releasingSince = 1
        high.fadeOut = 2
        bench.set { $0.sources = [high, low] }
        #expect(bench.bytes(at: 2, 1...1)[0] == 102)  // giữa quãng: 0,8 × 0,5 = 0,4 > 0,3
        #expect(bench.bytes(at: 3, 1...1) == [77])
        #expect(bench.bytes(at: 10, 1...1) == [77])
        #expect(bench.engine.finishedReleases == [testID(11)])
        // Cần của nguồn nhân vào độ sáng.
        bench.set { $0.sources = [ActiveSource(activatedAt: 0, values: [key(1, .dimmer): .level(1)], level: 0.5)] }
        #expect(bench.bytes(at: 1, 1...1) == [128])
    }

    @Test("LTP: nguồn sau thắng màu, nhả thì trôi về nguồn trước; Bàn chỉnh đèn thắng mọi cảnh")
    func ltpAndPriority() {
        let red = ActiveSource(
            id: testID(10), activatedAt: 0, values: [key(1, .color): .color(LightColor(red: 1, green: 0, blue: 0))])
        var blue = ActiveSource(
            id: testID(11), activatedAt: 1, values: [key(1, .color): .color(LightColor(red: 0, green: 0, blue: 1))])
        let bench = Bench([fixture(1, BuiltInProfiles.rgb, channel: 1)], sources: [red, blue])
        #expect(bench.bytes(at: 2, 1...3) == [0, 0, 255])
        blue.releasingSince = 2
        blue.fadeOut = 1
        bench.set { $0.sources = [red, blue] }
        #expect(bench.bytes(at: 2.5, 1...3) == [128, 0, 128])
        #expect(bench.bytes(at: 3, 1...3) == [255, 0, 0])

        let programmer = ActiveSource(
            priority: ActiveSource.programmerPriority, activatedAt: 0,
            values: [key(1, .color): .color(LightColor(red: 0, green: 1, blue: 0))])
        let laterScene = ActiveSource(
            activatedAt: 5, values: [key(1, .color): .color(LightColor(red: 1, green: 1, blue: 1))])
        bench.set { $0.sources = [programmer, laterScene] }
        #expect(bench.bytes(at: 6, 1...3) == [0, 255, 0])
        bench.set { $0.sources = [laterScene] }
        #expect(bench.bytes(at: 6, 1...3) == [255, 255, 255])
    }

    @Test("Kênh nhảy không nội suy; trễ được tôn trọng")
    func snapAndDelay() {
        let source = ActiveSource(
            activatedAt: 0, values: [key(1, .gobo): .level(1), key(1, .tilt): .level(1)], fadeIn: 2, delay: 1)
        let bench = Bench([fixture(1, BuiltInProfiles.spot8, channel: 1)], sources: [source])
        // Kênh: pan 1, tilt 2, tốc độ 3, độ sáng 4, chớp 5, bánh màu 6, gobo 7.
        #expect(bench.bytes(at: 0.99, 1...7) == [128, 128, 0, 0, 0, 0, 0])
        #expect(bench.bytes(at: 1.01, 7...7) == [255])
        #expect(bench.bytes(at: 2, 2...2) == [191])
        #expect(bench.bytes(at: 3, 2...2) == [255])
    }

    @Test("Cần tổng, độ sáng ảo, Tắt đèn")
    func mastersAndBlackout() {
        let bench = Bench(
            [
                fixture(1, BuiltInProfiles.rgb, mode: 1, channel: 1), fixture(2, BuiltInProfiles.rgb, channel: 10),
                fixture(3, BuiltInProfiles.dimmer, channel: 20, keeps: true),
            ],
            sources: [
                ActiveSource(
                    activatedAt: 0,
                    values: [
                        key(1, .dimmer): .level(1), key(1, .color): .color(.white), key(2, .color): .color(.white),
                        key(3, .dimmer): .level(1),
                    ])
            ])
        bench.set { $0.grandMaster = 0.5 }
        #expect(bench.bytes(at: 1, 1...4) == [128, 255, 255, 255])  // màu không đổi khi có kênh độ sáng
        #expect(bench.bytes(at: 1, 10...12) == [128, 128, 128])  // độ sáng ảo: màu giảm theo
        #expect(bench.bytes(at: 1, 20...20) == [128])
        bench.set {
            $0.grandMaster = 1
            $0.blackout = true
        }
        #expect(bench.bytes(at: 1, 1...1) == [0])
        #expect(bench.bytes(at: 1, 10...12) == [0, 0, 0])
        #expect(bench.bytes(at: 1, 20...20) == [255])  // đèn hội trường giữ nguyên
        // Chỉ đổi cần tổng, không đổi revision: vẫn nhận.
        bench.snapshot.blackout = false
        bench.engine.update(bench.snapshot)
        #expect(bench.bytes(at: 1, 1...1) == [255])
    }

    @Test("Đổi màu ra RGBW, RGBA, CMY và trắng ấm lạnh")
    func colorConversion() {
        let cmy = FixtureProfile(
            id: testID(900), manufacturer: "", name: "CMY",
            modes: [
                FixtureMode(
                    id: testID(901), name: "3", channelCount: 3,
                    channels: [
                        ChannelDefinition(attribute: .cyan, offset: 0),
                        ChannelDefinition(attribute: .magenta, offset: 1),
                        ChannelDefinition(attribute: .yellow, offset: 2),
                    ])
            ])
        func run(
            _ profile: UUID, width: Int, _ color: LightColor, extra: FixtureProfile? = nil, dimmer: Double? = nil
        ) -> [Int] {
            let engine = LightingEngine()
            var lookup = profiles
            if let extra { lookup[extra.id] = extra }
            let modeID = extra?.modes[0].id ?? builtInMode(profile).id
            let fixture = Fixture(
                id: testID(1), number: 1, name: "", profileID: profile, modeID: modeID,
                address: DMXAddress(universe: 1, channel: 1))
            engine.update(
                LightingSnapshot(
                    revision: 1, rig: rig([fixture]), profiles: lookup,
                    sources: [
                        ActiveSource(
                            activatedAt: 0,
                            values: [key(1, .color): .color(color)].merging(
                                dimmer.map { [key(1, .dimmer): LightValue.level($0)] } ?? [:]
                            ) { a, _ in a })
                    ]))
            let frame = engine.render(at: 1).first
            return (0..<width).map { Int(frame?.slots[$0] ?? 0) }
        }
        let grey = LightColor(red: 0.5, green: 0.5, blue: 0.5)
        let amberColor = LightColor(red: 1, green: 0.5, blue: 0)
        #expect(run(BuiltInProfiles.rgbw, width: 4, .white) == [0, 0, 0, 255])
        #expect(run(BuiltInProfiles.rgbw, width: 4, LightColor(red: 1, green: 0, blue: 0)) == [255, 0, 0, 0])
        #expect(run(BuiltInProfiles.rgbw, width: 4, grey) == [0, 0, 0, 128])
        #expect(
            run(BuiltInProfiles.rgbw, width: 4, LightColor(red: 1, green: 0, blue: 0, white: 0.5)) == [255, 0, 0, 128])
        #expect(run(BuiltInProfiles.rgba, width: 4, amberColor) == [0, 0, 0, 255])
        #expect(run(BuiltInProfiles.rgba, width: 4, LightColor(red: 1, green: 0, blue: 0)) == [255, 0, 0, 0])
        #expect(run(BuiltInProfiles.rgbaw, width: 5, .white) == [0, 0, 0, 0, 255])
        #expect(run(testID(900), width: 3, LightColor(red: 1, green: 0, blue: 0), extra: cmy) == [0, 255, 255])
        #expect(run(testID(900), width: 3, .white, extra: cmy) == [0, 0, 0])
        // D27: CMY không có kênh độ sáng: tắt là lọc hết cỡ, không mở trắng.
        #expect(run(testID(900), width: 3, .white, extra: cmy, dimmer: 0) == [255, 255, 255])
        #expect(run(BuiltInProfiles.warmCoolWhite, width: 2, .white) == [255, 255])
        let warm = run(BuiltInProfiles.warmCoolWhite, width: 2, LightColor(red: 1, green: 0.6, blue: 0.2))
        #expect(warm[0] == 255 && warm[1] < 40)
        #expect(run(BuiltInProfiles.warmCoolWhite, width: 2, .black) == [0, 0])
    }

    @Test("Đặt riêng một kênh màu thắng màu trộn của đầu")
    func channelOverride() {
        let bench = Bench(
            [fixture(1, BuiltInProfiles.rgb, channel: 1)],
            sources: [
                ActiveSource(activatedAt: 0, values: [key(1, .color): .color(.white), key(1, .green): .level(0)])
            ])
        #expect(bench.bytes(at: 1, 1...3) == [255, 0, 255])
    }

    @Test("Đảo kênh, đảo và đổi pan, tilt")
    func inversion() {
        let inverted = FixtureProfile(
            id: testID(900), manufacturer: "", name: "Đảo",
            modes: [
                FixtureMode(
                    id: testID(901), name: "1", channelCount: 1,
                    channels: [ChannelDefinition(attribute: .dimmer, offset: 0, inverted: true)])
            ])
        let engine = LightingEngine()
        var lookup = profiles
        lookup[inverted.id] = inverted
        let fixtures = [
            Fixture(
                id: testID(1), number: 1, name: "", profileID: inverted.id, modeID: testID(901),
                address: DMXAddress(universe: 1, channel: 1)),
            fixture(2, BuiltInProfiles.spot8, channel: 10, invertPan: true),
            fixture(3, BuiltInProfiles.spot8, channel: 20, swap: true),
        ]
        engine.update(
            LightingSnapshot(
                revision: 1, rig: rig(fixtures), profiles: lookup,
                sources: [
                    ActiveSource(
                        activatedAt: 0,
                        values: [
                            key(1, .dimmer): .level(1), key(2, .pan): .level(0.25), key(3, .pan): .level(1),
                            key(3, .tilt): .level(0),
                        ])
                ]))
        let slots = engine.render(at: 1).first?.slots ?? []
        #expect(slots[0] == 0)
        #expect(slots[9] == 191)
        #expect(slots[19] == 0 && slots[20] == 255)
        #expect(engine.meter.heads.count == 3)
        #expect(engine.meter.heads[1].pan == 0.75)
    }

    @Test("Đèn nhiều đầu: giá trị cả đèn áp mọi đầu, giá trị riêng một đầu thắng")
    func multiHead() {
        let bench = Bench(
            [fixture(1, BuiltInProfiles.bar8, channel: 1)],
            sources: [
                ActiveSource(
                    activatedAt: 0,
                    values: [
                        key(1, .color): .color(LightColor(red: 1, green: 0, blue: 0)),
                        key(1, .color, head: 2): .color(LightColor(red: 0, green: 0, blue: 1)),
                        key(1, .dimmer, head: 3): .level(0.5),
                    ])
            ])
        let bytes = bench.bytes(at: 1, 1...24)
        #expect(Array(bytes[0..<3]) == [255, 0, 0])
        #expect(Array(bytes[6..<9]) == [0, 0, 255])
        #expect(Array(bytes[9..<12]) == [128, 0, 0])
        #expect(Array(bytes[21..<24]) == [255, 0, 0])
    }

    @Test("Thuộc tính đèn không có bị bỏ qua; làm nổi đưa đèn lên sáng")
    func missingAttributeAndHighlight() {
        let bench = Bench(
            [fixture(1, BuiltInProfiles.rgb, mode: 1, channel: 1)],
            sources: [
                ActiveSource(
                    activatedAt: 0, values: [key(1, .zoom): .level(1), key(1, .dimmer): .color(.white)])
            ])
        #expect(bench.bytes(at: 1, 1...4) == [0, 0, 0, 0])
        bench.set { $0.highlighted = [HeadRef(fixtureID: testID(1))] }
        #expect(bench.bytes(at: 1, 1...4) == [255, 255, 255, 255])
        #expect(bench.engine.meter.heads.first?.intensity == 1)
    }

    @Test("Đèn chưa địa chỉ, tràn 512, chồng địa chỉ: không sập, bỏ qua đèn tràn")
    func skippedFixtures() {
        var unaddressed = fixture(1, BuiltInProfiles.dimmer, channel: 1)
        unaddressed.address = nil
        let bench = Bench(
            [
                unaddressed, fixture(2, BuiltInProfiles.spot16, channel: 510),
                fixture(3, BuiltInProfiles.rgb, channel: 512),
            ],
            sources: [ActiveSource(activatedAt: 0, values: [key(2, .dimmer): .level(1), key(1, .dimmer): .level(1)])])
        #expect(bench.bytes(at: 1, 505...512).allSatisfy { $0 == 0 })
        #expect(!bench.engine.hasSnapshot == false)
    }

    @Test("10.000 ảnh chụp ngẫu nhiên (NaN, thời gian âm, chồng địa chỉ): không sập")
    func randomized() {
        var random = SeededRandom(seed: 0x7_1C)
        let attributes: [LightAttribute] = [.dimmer, .color, .red, .pan, .tilt, .gobo, .white, .warmWhite, .zoom]
        let numbers: [Double] = [0, 1, 0.5, -3, 7, .nan, .infinity, -.infinity, 1e300]
        let profileIDs = BuiltInProfiles.all.map(\.id)
        let engine = LightingEngine()
        for round in 0..<10_000 {
            func pick<T>(_ list: [T]) -> T { list[Int(random.next(below: UInt64(list.count)))] }
            let fixtures = (0..<Int(random.next(below: 6))).map { n -> Fixture in
                let profile = pick(profileIDs)
                return Fixture(
                    id: testID(n), number: n + 1, name: "", profileID: profile, modeID: builtInMode(profile).id,
                    address: DMXAddress(universe: 1, channel: 1 + Int(random.next(below: 512))),
                    invertPan: random.next(below: 2) == 0, swapPanTilt: random.next(below: 2) == 0)
            }
            let sources = (0..<Int(random.next(below: 4))).map { _ -> ActiveSource in
                var values: [AttributeKey: LightValue] = [:]
                for _ in 0..<5 {
                    let k = AttributeKey(
                        fixtureID: testID(Int(random.next(below: 6))), head: random.next(below: 3) == 0 ? 1 : nil,
                        attribute: pick(attributes))
                    values[k] =
                        random.next(below: 2) == 0
                        ? .level(pick(numbers))
                        : .color(LightColor(red: pick(numbers), green: pick(numbers), blue: pick(numbers)))
                }
                return ActiveSource(
                    priority: Int(random.next(below: 3)), activatedAt: pick(numbers), values: values,
                    fadeIn: pick(numbers), delay: pick(numbers), level: pick(numbers),
                    releasingSince: random.next(below: 2) == 0 ? pick(numbers) : nil, fadeOut: pick(numbers))
            }
            engine.update(
                LightingSnapshot(
                    revision: UInt64(round), rig: rig(fixtures), profiles: profiles, sources: sources,
                    grandMaster: pick(numbers), blackout: random.next(below: 5) == 0))
            for t in [pick(numbers), -1.0, 0.25] {
                let frames = engine.render(at: t)
                #expect(frames.allSatisfy { $0.slots.count == 512 })
            }
            #expect(engine.meter.heads.allSatisfy { $0.intensity >= 0 && $0.intensity <= 1 })
        }
    }
}
