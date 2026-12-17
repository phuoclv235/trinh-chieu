import Foundation
import Lighting
import Testing

@testable import LightingIO

/// Kho giả trả sẵn giàn một đèn và một cảnh.
private struct OneSceneStore: LightingStoring {
    var library: LightingLibrary

    func load() async -> LightingLibrary { library }
    func save(scene: LightScene) async -> LightingStoreNote? { nil }
    func deleteScene(id: UUID) async -> LightingStoreNote? { nil }
    func save(rig: LightRig) async -> LightingStoreNote? { nil }
}

@Suite("Bộ điều phối đèn nối vòng gửi", .serialized)
@MainActor
struct LightingControllerRunnerTests {
    @Test("Bộ điều phối thật giao cho vòng gửi thật: cảnh mờ 1 giây ra đúng quãng mờ; chưa bấm cảnh thì im")
    func controllerDrivesRunner() async {
        var rig = RunnerRig.rig(routes: RunnerRig.defaultRoutes())
        let groupID = UUID(uuidString: "00000000-0000-4000-8000-000000000301") ?? UUID()
        rig.groups = [FixtureGroup(id: groupID, name: "RGB", members: [HeadRef(fixtureID: RunnerRig.fixtureID)])]
        let scene = LightScene(
            id: UUID(uuidString: "00000000-0000-4000-8000-000000000401") ?? UUID(), name: "Sáng",
            groups: [
                GroupLook(
                    groupID: groupID,
                    look: LightLook(intensity: 1, tone: .color(LightColor(red: 1, green: 0, blue: 0))))
            ], fadeIn: 1)
        let clock = MonotonicLightingClock()
        let box = TransportBox()
        let runner = LightingRunner(clock: clock, makeTransport: box.make)
        let controller = LightingController(
            clock: clock, sink: runner, store: OneSceneStore(library: LightingLibrary(rig: rig, scenes: [scene])),
            journal: nil)
        await controller.load(now: Date())
        runner.start()
        try? await Task.sleep(nanoseconds: 300_000_000)
        #expect(box.all(RunnerRig.routeA).isEmpty)
        let start = clock.now()
        controller.send(.runScene(scene.id, fade: nil))
        try? await Task.sleep(nanoseconds: 1_400_000_000)
        runner.stop(mode: .hold)
        #expect(waitUntil(1) { !runner.isRunning })
        let sent = box.latest(RunnerRig.routeA)?.sent ?? []
        let full = sent.first { $0.slots[0] == 255 && $0.slots[1] == 255 }
        #expect(full != nil)
        // Không bao giờ đủ sáng sớm hơn một nhịp; trễ cho phép rộng vì máy CI dùng chung có nhịp tới muộn (CI-28).
        if let full {
            let elapsed = full.time - start
            #expect(elapsed >= 1 - LightingRunner.interval - 0.005, "đủ sáng sớm: \(elapsed) giây")
            #expect(elapsed < 1 + LightingFadeTolerance.late, "đủ sáng muộn: \(elapsed) giây")
        }
        let middle = sent.min { abs($0.time - start - 0.5) < abs($1.time - start - 0.5) }
        if let middle {
            #expect(
                LightingFadeTolerance.midLevelMatches(level: middle.slots[0], at: middle.time, fadeStart: start),
                "giữa chừng \(middle.slots[0]) lúc \(middle.time - start) giây")
        }
    }
}
