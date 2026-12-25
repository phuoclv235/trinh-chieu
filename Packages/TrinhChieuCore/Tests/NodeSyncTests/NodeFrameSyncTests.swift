import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

/// Đồng hồ máy con đã đo `count` mẫu với máy chủ lệch `offset` giây (giờ máy chủ = uptime + offset), đường 1 ms.
private func estimator(samples count: Int, offset: TimeInterval = 1_799_999_000, at uptime: TimeInterval = 100)
    -> ClockEstimator
{
    var clock = ClockEstimator()
    for index in 0..<count {
        let t1 = uptime - Double(count - index) * 0.05
        let master = Date(timeIntervalSince1970: t1 + 0.001 + offset)
        clock.add(ClockSample(t1: t1, t2: master, t3: master, t4: t1 + 0.002))
    }
    return clock
}

private func presented(_ revision: UInt64, _ target: OutputTarget = .program, look: UUID? = nil) -> NodePresentedScene {
    NodePresentedScene(
        target: target, epoch: NodeFixtures.epochA, revision: revision,
        scene: NodeFixtures.scene(revision, [NodeFixtures.textLayer("T\(revision)")]), pendingMedia: [],
        unsupportedInputs: [], isComplete: true, look: look)
}

@Suite("TM.7b: Đổi đồng khung (applyAt)")
struct NodeFrameSyncTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness

    static let offset: TimeInterval = 1_799_999_000

    /// Giờ máy chủ ứng với uptime `u` của máy con (theo `offset`).
    static func master(_ uptime: TimeInterval) -> Date {
        Date(timeIntervalSince1970: uptime + offset)
    }

    // MARK: - Máy chủ

    @Test("Máy chủ: tắt hay không có máy con thì áp ngay; bật thì hẹn +100 ms")
    func hostSchedule() {
        var sync = NodeHostFrameSync()
        let now = F.t0
        #expect(sync.schedule(now: now, enabled: false, hasNodes: true) == nil)
        #expect(sync.schedule(now: now, enabled: true, hasNodes: false) == nil)
        #expect(sync.schedule(now: now, enabled: true, hasNodes: true) == now + NodeFrameSync.delay)
    }

    @Test("Máy chủ: mốc không lùi khi giờ máy lùi chút ít; mốc cũ xa quá thì bỏ")
    func hostMonotonic() {
        var sync = NodeHostFrameSync()
        let first = sync.schedule(now: F.t0, enabled: true, hasNodes: true)
        let back = sync.schedule(now: F.t0 - 0.05, enabled: true, hasNodes: true)
        #expect(back == first)
        let later = sync.schedule(now: F.t0 + 0.02, enabled: true, hasNodes: true)
        #expect(later == F.t0 + 0.02 + NodeFrameSync.delay)
        // Giờ máy bị chỉnh lùi một giờ: mốc cũ quá maxLead, không treo cảnh.
        let jumped = sync.schedule(now: F.t0 - 3600, enabled: true, hasNodes: true)
        #expect(jumped == F.t0 - 3600 + NodeFrameSync.delay)
    }

    @Test("Hub gửi applyAt kèm scene; GET /node/scene và lời chào không mang mốc")
    func hubCarriesApplyAt() async throws {
        let clock = FakeNodeClock()
        let hub = NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
        let sub = try #require(
            await hub.subscribe(
                nodeID: F.nodeA, assignment: NodeAssignment(displays: ["D1": .program]), lastEventID: nil,
                resumeEpoch: nil, now: F.t0))
        _ = await hub.takePending(sub)
        #expect(await hub.hasConnectedNodes)
        let applyAt = F.t0 + 1.1
        await hub.publish(F.publication(1, stage: 1), now: F.t0 + 1, applyAt: applyAt)
        let sent = await hub.takePending(sub).filter { $0.event == NodeEventName.scene }
        let envelope = try #require(sent.first.flatMap { NodeCoding.decode(NodeSceneEnvelope.self, from: $0.data) })
        // Ngày đi qua JSON theo mili giây.
        #expect(abs((envelope.applyAt ?? .distantPast).timeIntervalSince(applyAt)) < 0.001)
        #expect(sent.first?.data.contains("\"applyAt\":") == true)
        #expect(await hub.currentScenes(for: F.nodeA).allSatisfy { $0.applyAt == nil })
        await hub.unsubscribe(sub)
        #expect(await !hub.hasConnectedNodes)
    }

    @Test("Không có applyAt thì JSON không có khoá (máy con bản cũ, tệp mẫu node-replay)")
    func noKeyWithoutApplyAt() {
        #expect(!F.json(F.scene(1, [F.textLayer("Một")])).contains("applyAt"))
    }

    // MARK: - Lịch áp phía máy con

    @Test("Luật 1: không mốc, đồng hồ chưa tin, mốc đã qua, mốc quá xa đều áp ngay")
    func immediateCases() {
        let now: TimeInterval = 100
        let trusted = estimator(samples: NodeFrameSync.minClockSamples, at: now)
        let untrusted = estimator(samples: NodeFrameSync.minClockSamples - 1, at: now)
        var schedule = NodeApplySchedule()
        let cases: [(Date?, ClockEstimator)] = [
            (nil, trusted),
            (Self.master(now + 0.1), untrusted),
            (Self.master(now + 0.1), ClockEstimator()),
            (Self.master(now - 0.01), trusted),
            (Self.master(now + NodeFrameSync.maxLead + 0.1), trusted),
        ]
        for (index, entry) in cases.enumerated() {
            let decision = schedule.admit(presented(UInt64(index + 1)), applyAt: entry.0, clock: entry.1, now: now)
            #expect(decision == .presentNow, "trường hợp \(index)")
        }
        #expect(schedule.isEmpty)
        let decision = schedule.admit(presented(6), applyAt: Self.master(now + 0.1), clock: trusted, now: now)
        guard case .hold(let due) = decision else {
            Issue.record("phải giữ")
            return
        }
        #expect(abs(due - (now + 0.1)) < 1e-3)
    }

    @Test("Luật 2, 3: cảnh sau thắng; áp ngay thì bỏ cảnh đang giữ; mốc sớm hơn thì thay cảnh cũ")
    func newestWins() {
        let now: TimeInterval = 100
        let clock = estimator(samples: 8, at: now)
        var schedule = NodeApplySchedule()
        _ = schedule.admit(presented(1), applyAt: Self.master(now + 0.1), clock: clock, now: now)
        // Cảnh sau có mốc sớm hơn: thay cảnh cũ, lấy mốc mới.
        _ = schedule.admit(presented(2), applyAt: Self.master(now + 0.05), clock: clock, now: now + 0.01)
        #expect(schedule.heldChannels == [.shared(.program)])
        #expect(abs((schedule.nextDue ?? 0) - (now + 0.05)) < 1e-3)
        let taken = schedule.takeDue(now: now + 0.06)
        #expect(taken.map(\.revision) == [2])
        // Cảnh sau có mốc muộn hơn: thay nội dung, giữ mốc cũ (cảnh đổi liên tục không bị dời mãi).
        _ = schedule.admit(presented(20), applyAt: Self.master(now + 0.2), clock: clock, now: now + 0.1)
        let kept = schedule.admit(presented(21), applyAt: Self.master(now + 0.25), clock: clock, now: now + 0.15)
        guard case .hold(let keptDue) = kept else {
            Issue.record("phải giữ")
            return
        }
        #expect(abs(keptDue - (now + 0.2)) < 1e-3)
        let fired = schedule.takeDue(now: now + 0.2)
        #expect(fired.map(\.revision) == [21])
        // Giữ r3, rồi r4 phải áp ngay (không mốc): r3 bị bỏ, không bao giờ vẽ sau r4.
        _ = schedule.admit(presented(3), applyAt: Self.master(now + 0.2), clock: clock, now: now + 0.1)
        let immediate = schedule.admit(presented(4), applyAt: nil, clock: clock, now: now + 0.11)
        #expect(immediate == .presentNow)
        #expect(schedule.isEmpty)
        let later = schedule.takeDue(now: now + 1)
        #expect(later.isEmpty)
    }

    @Test("Hai kênh độc lập; tới mốc lấy theo thứ tự kênh; dung sai 1 ms")
    func twoChannels() {
        let now: TimeInterval = 100
        let clock = estimator(samples: 8, at: now)
        let look = UUID(uuidString: "DDDDDDDD-0000-0000-0000-000000000004")!
        var schedule = NodeApplySchedule()
        _ = schedule.admit(presented(1, .stage), applyAt: Self.master(now + 0.1), clock: clock, now: now)
        _ = schedule.admit(presented(1, look: look), applyAt: Self.master(now + 0.1), clock: clock, now: now)
        _ = schedule.admit(presented(5), applyAt: Self.master(now + 0.3), clock: clock, now: now)
        #expect(schedule.heldChannels.count == 3)
        // Áp ngay kênh chung program không đụng kênh khác.
        let immediate = schedule.admit(presented(6), applyAt: nil, clock: clock, now: now)
        #expect(immediate == .presentNow)
        #expect(schedule.heldChannels.count == 2)
        let due = schedule.takeDue(now: now + 0.1 - 0.0005)
        #expect(due.map(\.channel) == [NodeChannel(target: .program, look: look), .shared(.stage)])
        #expect(schedule.isEmpty)
    }

    @Test("Luật 4: flush trả cảnh đang giữ để áp ngay; media tới thì thay nội dung, giữ mốc; gỡ kênh thì bỏ")
    func flushRefreshRetain() {
        let now: TimeInterval = 100
        let clock = estimator(samples: 8, at: now)
        var schedule = NodeApplySchedule()
        _ = schedule.admit(presented(1), applyAt: Self.master(now + 0.1), clock: clock, now: now)
        _ = schedule.admit(presented(1, .stage), applyAt: Self.master(now + 0.1), clock: clock, now: now)
        var updated = presented(1)
        updated.scene.layers.append(F.imageLayer("nen"))
        let refreshed = schedule.refresh(updated)
        #expect(refreshed)
        let other = schedule.refresh(presented(9))
        #expect(!other)
        schedule.retain([.shared(.program)])
        let flushed = schedule.flush()
        #expect(flushed.map(\.channel) == [.shared(.program)])
        #expect(flushed.first?.scene.layers.count == 2)
        #expect(schedule.isEmpty)
        #expect(schedule.nextDue == nil)
    }

    // MARK: - NodeClient

    /// Máy con trực tuyến, đã đo đủ mẫu đồng hồ (máy chủ lệch `offset`). Trả mã luồng.
    static func onlineWithClock(_ harness: inout ClientHarness) throws -> NodeRequestID {
        harness.send(.start(savedToken: H.token, savedMasterID: F.masterID))
        let stream = try #require(harness.send(.masterFound(H.endpoint)).streams.first)
        harness.send(.streamOpened(stream.id))
        var effects = harness.send(
            .streamBytes(
                stream.id,
                H.sse([
                    (1, "hello", H.helloJSON()),
                    (2, "assign", H.json(NodeAssignment(displays: ["D1": .program, "D2": .stage]))),
                ])))
        for _ in 0..<NodeFrameSync.minClockSamples {
            let request = try #require(effects.requests.first { $0.path == "/node/clock" })
            let t1 = try #require(NodeCoding.decode(NodeClockRequest.self, from: request.body)).t1
            let reply = NodeClockReply(t1: t1, t2: master(t1 + 0.001), t3: master(t1 + 0.001))
            harness.send(.response(request.id, status: 200, headers: [:], body: H.json(reply)), after: 0.002)
            effects = harness.send(.timerFired(.clock), after: 0.05)
        }
        #expect((harness.client.clock.estimate?.sampleCount ?? 0) >= NodeFrameSync.minClockSamples)
        return stream.id
    }

    static func sceneJSON(
        _ revision: UInt64, _ target: OutputTarget = .program, applyAt: Date?, epoch: UUID = NodeFixtures.epochA
    ) -> String {
        let envelope = NodeSceneEnvelope(
            epoch: epoch, target: target, scene: F.scene(revision, [F.textLayer("T\(revision)")]), sentAt: F.t0,
            applyAt: applyAt)
        return NodeCoding.encodeLine(envelope) ?? ""
    }

    @Test("NodeClient: cảnh có mốc chờ hẹn giờ .apply rồi mới vẽ; báo cáo applied chỉ tính cảnh đã vẽ")
    func clientHoldsUntilDue() throws {
        var harness = ClientHarness()
        let stream = try Self.onlineWithClock(&harness)
        let first = harness.send(.streamBytes(stream, H.sse([(3, "scene", Self.sceneJSON(1, applyAt: nil))])))
        #expect(first.presented.map(\.revision) == [1])
        let applyAt = Self.master(harness.time + 0.1)
        let held = harness.send(.streamBytes(stream, H.sse([(4, "scene", Self.sceneJSON(2, applyAt: applyAt))])))
        #expect(held.presented.isEmpty)
        let delay = try #require(held.timer(.apply))
        #expect(abs(delay - 0.1) < 0.002)
        // Báo cáo lúc đang giữ: applied program vẫn là r1.
        let report = harness.send(.timerFired(.report), after: 0.01).requests.first { $0.path == "/node/report" }
        if let report {
            #expect(NodeCoding.decode(NodeReport.self, from: report.body)?.applied[.program] == 1)
        }
        let fired = harness.send(.timerFired(.apply), after: delay - 0.01)
        #expect(fired.presented.map(\.revision) == [2])
        #expect(harness.client.applySchedule.isEmpty)
    }

    @Test("NodeClient: hai cảnh liền nhau cùng kênh chỉ vẽ cảnh sau; cảnh áp ngay bỏ cảnh đang giữ")
    func clientConsecutive() throws {
        var harness = ClientHarness()
        let stream = try Self.onlineWithClock(&harness)
        harness.send(
            .streamBytes(stream, H.sse([(3, "scene", Self.sceneJSON(1, applyAt: Self.master(harness.time + 0.1)))])))
        harness.send(
            .streamBytes(stream, H.sse([(4, "scene", Self.sceneJSON(2, applyAt: Self.master(harness.time + 0.12)))])),
            after: 0.03)
        let fired = harness.send(.timerFired(.apply), after: 0.2)
        #expect(fired.presented.map(\.revision) == [2])
        harness.send(
            .streamBytes(stream, H.sse([(5, "scene", Self.sceneJSON(3, applyAt: Self.master(harness.time + 0.1)))])))
        let now = harness.send(
            .streamBytes(stream, H.sse([(6, "scene", Self.sceneJSON(4, applyAt: nil))])), after: 0.01)
        #expect(now.presented.map(\.revision) == [4])
        #expect(now.contains(.cancelTimer(.apply)))
        #expect(harness.send(.timerFired(.apply), after: 0.2).presented.isEmpty)
    }

    @Test("NodeClient: resync, đổi epoch, mất luồng thì cảnh đang giữ áp ngay (không kẹt trang cũ)")
    func clientFlush() throws {
        var harness = ClientHarness()
        let stream = try Self.onlineWithClock(&harness)
        harness.send(
            .streamBytes(stream, H.sse([(3, "scene", Self.sceneJSON(1, applyAt: Self.master(harness.time + 0.1)))])))
        let resync = harness.send(.streamBytes(stream, H.sse([(4, "resync", #"{"state":1}"#)])))
        #expect(resync.presented.map(\.revision) == [1])
        #expect(resync.requests.contains { $0.path == "/node/scene" })

        harness.send(
            .streamBytes(
                stream, H.sse([(5, "scene", Self.sceneJSON(2, .stage, applyAt: Self.master(harness.time + 0.1)))])))
        let restarted = harness.send(.streamBytes(stream, H.sse([(6, "hello", H.helloJSON(epoch: F.epochB))])))
        #expect(restarted.presented.map(\.revision) == [2])

        // Đồng hồ đo lại từ đầu sau đổi epoch: cảnh có mốc áp ngay.
        let fresh = harness.send(
            .streamBytes(
                stream,
                H.sse([(7, "scene", Self.sceneJSON(1, applyAt: Self.master(harness.time + 0.1), epoch: F.epochB))])))
        #expect(fresh.presented.map(\.revision) == [1])

        harness.send(.streamClosed(stream))
        #expect(harness.client.applySchedule.isEmpty)
    }

    @Test("NodeClient: mất luồng khi đang giữ thì vẽ ngay cảnh đó")
    func clientFlushOnDrop() throws {
        var harness = ClientHarness()
        let stream = try Self.onlineWithClock(&harness)
        harness.send(
            .streamBytes(stream, H.sse([(3, "scene", Self.sceneJSON(7, applyAt: Self.master(harness.time + 0.1)))])))
        let dropped = harness.send(.streamClosed(stream))
        #expect(dropped.presented.map(\.revision) == [7])
        #expect(harness.send(.timerFired(.apply), after: 0.2).presented.isEmpty)
    }

    // MARK: - Mô phỏng

    @Test("Kịch bản Đổi đồng khung cho đúng tệp mẫu; máy con vẽ đúng mốc; 20 hạt giống không vi phạm")
    func simulation() async throws {
        let fixtures = NodeSimulationTests.fixtures
        let text = try String(
            contentsOf: fixtures.appendingPathComponent("kich-ban-doi-dong-khung.jsonl"), encoding: .utf8)
        let steps = try NodeScript.parse(text).get()
        let result = await NodeSimulation(steps: steps).run()
        let expected = try String(
            contentsOf: fixtures.appendingPathComponent("kich-ban-doi-dong-khung.txt"), encoding: .utf8)
        #expect(result.lines.joined(separator: "\n") + "\n" == expected)
        #expect(result.violations.isEmpty)
        #expect(result.checkedSettled)
        // A (đường 3 ms, không nhiễu): mọi cảnh có mốc vẽ lệch dưới 2 ms.
        let lags = result.lines.filter { $0.contains(" A vẽ ") && $0.contains("lệch mốc") }
        #expect(lags.count >= 5)
        for line in lags {
            let number = line.components(separatedBy: "lệch mốc ").last?.components(separatedBy: " ms").first ?? ""
            let value = try #require(Double(number.replacingOccurrences(of: "+", with: "")))
            #expect(abs(value) < 2, "\(line)")
        }
        for seed in UInt64(1)...20 {
            let run = await NodeSimulation(steps: steps, seed: seed).run()
            #expect(run.violations.isEmpty, "hạt giống \(seed): \(run.violations)")
        }
    }

    @Test("Chữ dòng Đổi đồng khung đúng mẫu settings-sync")
    func settingsText() {
        #expect(NodeHostText.frameSyncField == "Đổi đồng khung")
        #expect(
            NodeHostText.frameSyncHint
                == "Mọi màn đổi trang cùng một khung hình; trang lên chậm hơn khoảng 0,1 giây.")
    }

    @Test("Kịch bản bước frame-sync thiếu on thì báo lỗi dòng")
    func scriptError() {
        let result = NodeScript.parse("{\"at\":1,\"op\":\"frame-sync\"}")
        guard case .failure(let error) = result else {
            Issue.record("phải lỗi")
            return
        }
        #expect(error.line == 1)
    }
}
