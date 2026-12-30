import Foundation
import Testing

@testable import Lighting

/// Khung đường 1 sau máy đèn thật cho một trạng thái phát lúc `time`.
func playbackFrame(_ playback: LightingPlayback, _ context: LightingContext, at time: Double) -> [UInt8] {
    let engine = LightingEngine()
    engine.update(
        LightingSnapshotBuilder.snapshot(
            playback: playback, rig: context.rig, profiles: context.profiles, revision: 1))
    return engine.render(at: time).first { $0.universe == 1 }?.slots ?? []
}

/// Cảnh đặt độ sáng (và tông) cho hai nhóm của giàn Phuoc.
func groupScene(
    _ n: Int, white: Double?, color: Double? = nil, tone: LightTone? = nil, stacking: LightScene.Stacking = .base,
    fade: Double = 2
) -> LightScene {
    var groups: [GroupLook] = []
    if let white {
        groups.append(GroupLook(groupID: PhuocRig.white, look: LightLook(intensity: white, tone: .white(balance: 0.5))))
    }
    if let color {
        groups.append(
            GroupLook(groupID: PhuocRig.color, look: LightLook(intensity: color, tone: tone ?? .color(.white))))
    }
    return LightScene(id: testID(8_000 + n), name: "Cảnh \(n)", stacking: stacking, groups: groups, fadeIn: fade)
}

struct PlaybackHarness {
    var context: LightingContext
    var playback = LightingPlayback()
    var notes: [LightingNote] = []

    init(scenes: [LightScene]) {
        context = LightingContext(
            now: 0, rig: PhuocRig.make(), profiles: PhuocRig.profiles,
            scenes: Dictionary(uniqueKeysWithValues: scenes.map { ($0.id, $0) }))
    }

    mutating func send(_ command: LightingCommand, at time: Double) {
        context.now = time
        let result = LightingReducer.reduce(playback, command, context: &context)
        playback = result.playback
        notes = result.notes
    }

    func frame(_ time: Double) -> [UInt8] { playbackFrame(playback, context, at: time) }

    /// Kênh trắng ấm của đèn hai màu đầu tiên (byte 19).
    func warm(_ time: Double) -> Int { Int(frame(time)[18]) }
}

@Suite("Phát Cảnh đèn")
struct LightingPlaybackTests {
    @Test("Mờ chéo nền 1,0 → 0,2 trong 2 giây: 255, 153, 51 tại 0, 1, 2 giây, đơn điệu; chiều lên tương tự")
    func baseCrossfade() {
        let a = groupScene(1, white: 1, fade: 0)
        let b = groupScene(2, white: 0.2)
        var h = PlaybackHarness(scenes: [a, b])
        h.send(.runScene(a.id, fade: nil), at: 0)
        h.send(.runScene(b.id, fade: nil), at: 10)
        #expect(h.warm(10) == 255)
        #expect(abs(h.warm(11) - 153) <= 1)
        #expect(abs(h.warm(12) - 51) <= 1)
        var previous = 255
        for step in 0...80 {
            let value = h.warm(10 + Double(step) * 0.025)
            #expect(value <= previous)
            previous = value
        }
        h.send(.runScene(a.id, fade: 2), at: 20)
        #expect(abs(h.warm(21) - 153) <= 1)
        #expect(h.warm(22) == 255)
        // Chạy lại đúng cảnh đang là nền khi đã dọn: việc rỗng.
        h.send(.runScene(a.id, fade: nil), at: 30)
        #expect(h.notes == [.alreadyRunning(a.name)])
        #expect(h.playback.outgoing.isEmpty)
    }

    @Test("Bấm ba cảnh nền cách nhau 0,5 giây, mờ 2 giây: không byte nào đổi quá 8 mỗi nhịp 25 ms")
    func rapidBases() {
        let scenes = [
            groupScene(1, white: 1, color: 0.2), groupScene(2, white: 0.1, color: 1),
            groupScene(3, white: 0.6, color: 0.6, tone: .color(LightColor(red: 0, green: 0, blue: 1))),
        ]
        var h = PlaybackHarness(scenes: scenes)
        h.send(.runScene(scenes[0].id, fade: 0), at: 0)
        var last = h.frame(0)
        var time = 0.0
        var nextPress = 1
        while time < 5 {
            time += 0.025
            if nextPress < 3, time >= 0.5 * Double(nextPress) {
                h.send(.runScene(scenes[nextPress].id, fade: nil), at: time)
                nextPress += 1
            }
            let frame = h.frame(time)
            let jump = zip(last, frame).map { abs(Int($0) - Int($1)) }.max() ?? 0
            #expect(jump <= 8, "nhịp \(time): \(jump)")
            last = frame
        }
    }

    @Test("Kế thừa: cảnh chỉ đặt nhóm màu giữ đèn hai màu của cảnh trước, suốt quãng mờ và sau khi dọn")
    func inheritance() {
        let a = groupScene(1, white: 0.7, color: 0.1)
        let b = groupScene(2, white: nil, color: 1)
        var h = PlaybackHarness(scenes: [a, b])
        h.send(.runScene(a.id, fade: 0), at: 0)
        let held = h.warm(0)
        h.send(.runScene(b.id, fade: nil), at: 1)
        for step in 0...100 { #expect(h.warm(1 + Double(step) * 0.025) == held) }
        h.send(.runScene(a.id, fade: 0), at: 9)
        h.send(.runScene(b.id, fade: 0), at: 10)
        #expect(h.playback.base?.carried.isEmpty == false)
        #expect(h.warm(11) == held)
        h.playback = LightingReducer.settle(h.playback, now: 11)
        #expect(h.playback.outgoing.isEmpty)
        #expect(h.warm(11) == held)
    }

    @Test("D16: cảnh mới đặt màu cho đầu đèn thì không giữ sắc trắng ấm lạnh của cảnh cũ; đầu khác vẫn kế thừa")
    func colorDropsCarriedWhite() {
        let lamp = testID(9_001)
        let other = testID(9_002)
        var playback = LightingPlayback()
        LightingReducer.replaceBase(
            sceneID: testID(9_010), name: "Trắng",
            own: [
                AttributeKey(fixtureID: lamp, attribute: .warmWhite): .level(1),
                AttributeKey(fixtureID: lamp, attribute: .dimmer): .level(0.8),
                AttributeKey(fixtureID: other, attribute: .warmWhite): .level(0.5),
            ], fadeIn: 0, state: &playback, now: 0)
        LightingReducer.replaceBase(
            sceneID: testID(9_011), name: "Xanh",
            own: [AttributeKey(fixtureID: lamp, attribute: .color): .color(LightColor(red: 0, green: 0, blue: 1))],
            fadeIn: 0, state: &playback, now: 1)
        let carried = playback.base?.carried ?? [:]
        #expect(carried[AttributeKey(fixtureID: lamp, attribute: .warmWhite)] == nil)
        #expect(carried[AttributeKey(fixtureID: lamp, attribute: .dimmer)] == .level(0.8))
        #expect(carried[AttributeKey(fixtureID: other, attribute: .warmWhite)] == .level(0.5))
    }

    @Test("Cảnh chồng: HTP giữa hai cảnh chồng; nhả về đúng nền; nhả nền bị từ chối; cảnh chồng thứ 9 bị từ chối")
    func overlays() {
        let base = groupScene(1, white: 0.2, fade: 0)
        let up = groupScene(2, white: 0.8, stacking: .overlay, fade: 1)
        let mid = groupScene(3, white: 0.5, stacking: .overlay, fade: 0)
        var h = PlaybackHarness(scenes: [base, up, mid])
        h.send(.runScene(base.id, fade: nil), at: 0)
        let baseFrame = h.frame(0)
        h.send(.runScene(up.id, fade: nil), at: 1)
        h.send(.runScene(mid.id, fade: nil), at: 1)
        #expect(h.warm(2) == 204)
        h.send(.runScene(up.id, fade: nil), at: 2)
        #expect(h.notes == [.alreadyRunning(up.name)])
        h.send(.releaseScene(up.id, fade: nil), at: 3)
        #expect(h.warm(4) == 128)
        h.send(.releaseAllOverlays(fade: 0.5), at: 5)
        #expect(h.frame(6) == baseFrame)
        h.send(.releaseScene(base.id, fade: nil), at: 6)
        #expect(h.notes == [.cannotReleaseBase(base.name)])
        #expect(h.frame(7) == baseFrame)
        h.send(.releaseScene(up.id, fade: nil), at: 7)
        #expect(h.notes == [.notRunning(up.name)])
        h.send(.releaseScene(testID(1), fade: nil), at: 7)
        #expect(h.notes == [.sceneMissing(testID(1))])
        #expect(h.playback.overlays.isEmpty)

        var many: [LightScene] = [base]
        for index in 0..<9 { many.append(groupScene(20 + index, white: 0.1, stacking: .overlay)) }
        var h2 = PlaybackHarness(scenes: many)
        for scene in many { h2.send(.runScene(scene.id, fade: nil), at: 0) }
        #expect(h2.playback.overlays.count == 8)
        #expect(h2.notes == [.tooManyOverlays])
    }

    @Test(
        "Tắt đèn: mờ 1 giây về 0 trừ đèn giữ sáng; chạy cảnh trong lúc tối; mở ra cảnh mới; bật hai lần; 0 giây là cắt")
    func blackout() {
        let a = groupScene(1, white: 1, color: 1, fade: 0)
        let b = groupScene(2, white: 0.4, color: 0.4, fade: 0)
        var h = PlaybackHarness(scenes: [a, b])
        h.send(.runScene(a.id, fade: nil), at: 0)
        h.send(.setBlackout(true, fade: nil), at: 1)
        #expect(h.playback.isBlackout)
        #expect(abs(h.warm(1.5) - 128) <= 1)
        let dark = h.frame(2)
        #expect(dark[0..<40].allSatisfy { $0 == 0 })
        #expect(Array(dark[40...41]) == [255, 255])
        h.send(.setBlackout(true, fade: nil), at: 2.5)
        #expect(h.playback.blackout?.startedAt == 1)
        h.send(.runScene(b.id, fade: nil), at: 3)
        #expect(h.frame(3)[0..<40].allSatisfy { $0 == 0 })
        h.send(.toggleBlackout, at: 4)
        #expect(h.warm(5) == 102)
        h.playback = LightingReducer.settle(h.playback, now: 5)
        #expect(h.playback.blackout == nil)
        h.send(.setBlackout(false, fade: nil), at: 5)
        #expect(h.playback.blackout == nil)
        h.send(.setBlackout(true, fade: 0), at: 6)
        #expect(h.warm(6) == 0)
        // Bật lại giữa lúc đang nhả: liền mạch.
        h.send(.setBlackout(false, fade: 1), at: 7)
        let before = h.warm(7.5)
        h.send(.setBlackout(true, fade: 1), at: 7.5)
        #expect(abs(h.warm(7.5) - before) <= 1)
    }

    @Test("Cần tổng 0,5 chia đôi độ sáng, không đổi tập nguồn")
    func grandMaster() {
        let a = groupScene(1, white: 1, fade: 0)
        var h = PlaybackHarness(scenes: [a])
        h.send(.runScene(a.id, fade: nil), at: 0)
        let sources = LightingSnapshotBuilder.sources(playback: h.playback, rig: h.context.rig)
        h.send(.setGrandMaster(0.5), at: 1)
        #expect(h.warm(1) == 128)
        h.send(.setGrandMaster(.nan), at: 1)
        #expect(h.playback.grandMaster == 0.5)
        h.send(.setGrandMaster(7), at: 1)
        #expect(h.playback.grandMaster == 1)
        #expect(LightingSnapshotBuilder.sources(playback: h.playback, rig: h.context.rig) == sources)
    }

    @Test("Dọn không thấy được: khung trước và sau settle giống hệt từng byte")
    func settleIsInvisible() {
        let a = groupScene(1, white: 1, color: 0.3, fade: 0)
        let b = groupScene(2, white: 0.2, color: nil, fade: 1)
        let o = groupScene(
            3, white: 0.1, color: 0.9, tone: .color(LightColor(red: 1, green: 0, blue: 0)), stacking: .overlay)
        let o2 = groupScene(4, white: 0.05, stacking: .overlay, fade: 0)
        var h = PlaybackHarness(scenes: [a, b, o, o2])
        h.send(.runScene(a.id, fade: nil), at: 0)
        h.send(.runScene(b.id, fade: nil), at: 1)
        h.send(.runScene(o.id, fade: 0.5), at: 1.2)
        h.send(.runScene(o2.id, fade: nil), at: 1.3)
        h.send(.releaseScene(o.id, fade: 0.5), at: 2.5)
        h.send(.setBlackout(true, fade: 0.2), at: 3.2)
        h.send(.setBlackout(false, fade: 0.2), at: 3.5)
        h.send(.preview(groupScene(9, white: 1)), at: 3.6)
        h.send(.preview(groupScene(9, white: 0.5)), at: 3.7)
        h.send(.preview(nil), at: 3.8)
        for step in 0...200 {
            let time = Double(step) * 0.025
            let before = h.frame(time)
            let settled = LightingReducer.settle(h.playback, now: time)
            var copy = h
            copy.playback = settled
            #expect(copy.frame(time) == before, "lúc \(time)")
        }
        let final = LightingReducer.settle(h.playback, now: 10)
        #expect(final.outgoing.isEmpty && final.overlays.count == 1 && final.blackout == nil)
        #expect(final.preview == nil && final.releasingPreviews.isEmpty)
    }

    @Test("Xem thử trên đèn nằm trên cảnh, dưới Tắt đèn; nhả về cảnh")
    func preview() {
        let a = groupScene(1, white: 0.2, fade: 0)
        var h = PlaybackHarness(scenes: [a])
        h.send(.runScene(a.id, fade: nil), at: 0)
        h.send(.preview(groupScene(9, white: 1)), at: 1)
        #expect(h.warm(1.3) == 255)
        h.send(.setBlackout(true, fade: 0), at: 2)
        #expect(h.warm(2) == 0)
        h.send(.setBlackout(false, fade: 0), at: 3)
        h.send(.preview(nil), at: 3)
        #expect(h.warm(3.3) == 51)
    }

    @Test("Sửa khi đang chạy: lưu cảnh nền mờ 0,5 giây sang giá trị mới; xoá thì giữ; đổi giàn chỉ đèn bị bỏ đổi")
    func editWhileRunning() {
        var a = groupScene(1, white: 1, fade: 0)
        let o = groupScene(2, white: nil, color: 0.5, stacking: .overlay, fade: 0)
        var h = PlaybackHarness(scenes: [a, o])
        h.send(.runScene(a.id, fade: nil), at: 0)
        h.send(.runScene(o.id, fade: nil), at: 0)
        a.groups[0].look.intensity = 0.2
        h.send(.saveScene(a), at: 1)
        #expect(abs(h.warm(1.25) - 153) <= 1)
        #expect(h.warm(1.5) == 51)
        // Chỉ đổi tên: không đổi đèn.
        a.name = "Đổi tên"
        h.send(.saveScene(a), at: 2)
        #expect(h.playback.base?.name == "Đổi tên")
        #expect(h.playback.base?.startedAt == 1)
        var o2 = o
        o2.groups[0].look.intensity = 1
        h.send(.saveScene(o2), at: 3)
        #expect(h.frame(3.5)[0] == 255)
        var empty = a
        empty.name = ""
        h.send(.saveScene(empty), at: 4)
        #expect(h.notes.count == 1)
        #expect(h.context.scenes[a.id]?.name == "Đổi tên")

        let before = h.frame(5)
        h.send(.deleteScene(a.id), at: 5)
        #expect(h.frame(5) == before)
        #expect(h.context.scenes[a.id] == nil)

        var h2 = PlaybackHarness(scenes: [groupScene(1, white: 1, fade: 0)])
        h2.send(.runScene(testID(8_001), fade: nil), at: 0)
        let full = h2.frame(0)
        var rig = h2.context.rig
        rig.groups[1].members.removeFirst()
        h2.send(.replaceRig(rig), at: 1)
        let after = h2.frame(1)
        #expect(Array(after[18...19]) == [0, 0])
        #expect(after[20...] == full[20...])
    }

    @Test("Xếp lại, xoá, lưu: hiệu ứng ghi tệp đúng")
    func effects() {
        let a = groupScene(1, white: 1)
        let b = groupScene(2, white: 0.5)
        var context = LightingContext(
            now: 0, rig: PhuocRig.make(), profiles: PhuocRig.profiles, scenes: [a.id: a, b.id: b])
        let reordered = LightingReducer.reduce(LightingPlayback(), .reorderScenes([b.id, a.id]), context: &context)
        #expect(reordered.effects.count == 1)
        #expect(context.scenes[b.id]?.position == 0 && context.scenes[a.id]?.position == 1)
        let deleted = LightingReducer.reduce(LightingPlayback(), .deleteScene(a.id), context: &context)
        #expect(deleted.effects == [.deleteSceneFile(a.id)])
        #expect(LightingReducer.reduce(LightingPlayback(), .deleteScene(a.id), context: &context).effects.isEmpty)
        let missing = LightingReducer.reduce(LightingPlayback(), .runScene(a.id, fade: nil), context: &context)
        #expect(missing.notes == [.sceneMissing(a.id)])
        #expect(LightingReducer.reduce(LightingPlayback(), .restoreLastSession, context: &context).notes.isEmpty)
        for note in [
            LightingNote.alreadyRunning("x"), .tooManyOverlays, .cannotReleaseBase("x"), .sceneMissing(testID(1)),
            .notRunning("x"), .sceneRejected("x"), .nothingToRestore, .restored("x"),
            .storage(LightingStoreNote(file: "f", message: "m")),
        ] {
            #expect(!note.message.isEmpty)
        }
    }

    @Test(
        "Bộ thử ngẫu nhiên: 150 chuỗi (2.000 khi chạy đủ) × 200 lệnh, không sập, trong giới hạn, dọn không đổi khung, không nhảy"
    )
    func fuzz() {
        let scenes: [LightScene] = [
            groupScene(1, white: 1, color: 0.2, fade: 0.5), groupScene(2, white: 0.1, color: 1, fade: 1),
            groupScene(3, white: nil, color: 0.5, tone: .color(LightColor(red: 0, green: 1, blue: 0)), fade: 2),
            groupScene(4, white: 0.3, color: nil, stacking: .overlay, fade: 0.5),
            groupScene(5, white: 0.9, color: 0.9, tone: .white(balance: 0.1), stacking: .overlay, fade: 1),
        ]
        var generator = SplitMix(seed: 2_026)
        let fades: [Double?] = [nil, 0.5, 1, 3, -1, .nan, .infinity, 0]
        // Lệch đặc tả: mặc định 150 chuỗi cho CI nhanh (bản debug trên container 4 nhân: khoảng 145 giây); đặt
        // LIGHTING_FUZZ_FULL=1 để chạy đủ 2.000 chuỗi như đặc tả. Dưới TSan (TRINHCHIEU_FUZZ_LIMIT=N) chỉ chạy 5×N
        // chuỗi: 150 chuỗi mất hơn 10 phút và giữ khoá metadata của runtime Swift, làm cả bể luồng async của bộ test
        // đứng chờ (docs/nhat-ky-loi-ci.md CI-71).
        let environment = ProcessInfo.processInfo.environment
        let limit = environment["TRINHCHIEU_FUZZ_LIMIT"].flatMap { Int($0) }.map { max($0, 1) * 5 }
        let chains = environment["LIGHTING_FUZZ_FULL"] != nil ? 2_000 : min(150, limit ?? 150)
        for chain in 0..<chains {
            var h = PlaybackHarness(scenes: scenes)
            let smooth = chain % 2 == 0
            var time = 0.0
            for _ in 0..<200 {
                time += Double(generator.next() % 8) * 0.025
                let pick = generator.next() % 12
                let id = pick < 10 ? scenes[Int(generator.next() % 5)].id : testID(Int(generator.next() % 3))
                var fade = fades[Int(generator.next() % UInt64(fades.count))]
                if smooth { fade = [0.5, 1, 2][Int(generator.next() % 3)] }
                let outgoingBefore = h.playback.outgoing.count
                let checkFrames = chain % 5 == 0 || chain % 5 == 1
                let before = checkFrames ? h.frame(time) : []
                let command: LightingCommand
                switch pick {
                case 0...4: command = .runScene(id, fade: fade)
                case 5, 6: command = .releaseScene(id, fade: fade)
                case 7: command = .releaseAllOverlays(fade: fade)
                case 8: command = .setGrandMaster(smooth ? 1 : [0, 0.5, .nan, 2][Int(generator.next() % 4)])
                case 9:
                    command = smooth ? .runScene(id, fade: fade) : .setBlackout(generator.next() % 2 == 0, fade: fade)
                case 10: command = smooth ? .releaseAllOverlays(fade: fade) : .toggleBlackout
                default: command = .runScene(id, fade: fade)
                }
                h.send(command, at: time)
                #expect(h.playback.outgoing.count <= LightingPlayback.maxOutgoing)
                #expect(h.playback.overlays.count <= LightingPlayback.maxOverlays)
                // Chỉ kiểm khung ở một phần chuỗi cho nhanh; mọi chuỗi vẫn chạy đủ lệnh.
                guard checkFrames else { continue }
                let frame = h.frame(time)
                #expect(frame.count == 512)
                var settled = h
                settled.playback = LightingReducer.settle(h.playback, now: time)
                #expect(settled.frame(time) == frame, "chuỗi \(chain) lúc \(time)")
                // Lệnh không gây nhảy. Lệch đặc tả: đặc tả đo 40 đơn vị giữa hai nhịp 25 ms, nhưng tới 10 quãng mờ
                // 0,5 giây chồng nhau hợp lệ cộng tốc độ vượt 40. Đo chặt hơn: đúng lúc lệnh, khung trước và sau lệnh
                // lệch tối đa 1; 1 ms sau lệch tối đa 8 (mười quãng mờ nhanh nhất chỉ đi được khoảng 5).
                let trimmed =
                    outgoingBefore == LightingPlayback.maxOutgoing && h.playback.outgoing.count == outgoingBefore
                if smooth, !trimmed {
                    let now = h.frame(time)
                    let step = zip(before, now).map { abs(Int($0) - Int($1)) }.max() ?? 0
                    #expect(step <= 1, "chuỗi \(chain) lúc \(time): \(step) sau \(command)")
                    let soon = h.frame(time + 0.001)
                    let diffs = zip(now, soon).map { abs(Int($0) - Int($1)) }
                    let jump = diffs.max() ?? 0
                    let at = diffs.firstIndex(of: jump) ?? 0
                    #expect(
                        jump <= 8,
                        "chuỗi \(chain) lúc \(time): \(jump) ở kênh \(at + 1) \(now[at])→\(soon[at]) sau \(command)")
                }
            }
        }
    }
}

/// Bộ sinh số giả ngẫu nhiên có hạt giống.
struct SplitMix {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
