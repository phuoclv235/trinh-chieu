import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

@Suite("TM.13: nhạc nền trên máy con")
struct NodeAudioTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness

    let clock = FakeNodeClock()

    func makeHub() -> NodeHub {
        let clock = clock
        return NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
    }

    static let playback = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001") ?? UUID()

    static func sample(
        _ media: MediaID = "nhac-1", paused: Bool = false, offset: Double = 12.5, fade: Date? = nil
    ) -> NodeAudio {
        NodeAudio(
            state: NodeAudioState(
                mediaID: media, playbackID: playback, startedAt: NodeFixtures.t0, offset: offset, loop: true,
                isPaused: paused, fadeOutUntil: fade),
            crossfade: 2)
    }

    func subscribe(_ hub: NodeHub, _ nodeID: NodeID) async throws -> NodeHub.Subscription {
        try #require(
            await hub.subscribe(
                nodeID: nodeID, assignment: NodeAssignment(displays: ["D1": .program]), lastEventID: nil,
                resumeEpoch: nil, now: F.t0))
    }

    // MARK: - Mã hoá

    @Test("NodeAudio: JSON ổn định (mốc mili giây), vòng kín; dừng chỉ có crossfade")
    func coding() throws {
        let line = try #require(NodeCoding.encodeLine(Self.sample()))
        let millis = Int64((F.t0.timeIntervalSince1970 * 1000).rounded())
        let expected =
            "{\"crossfade\":2,\"state\":{\"isPaused\":false,\"loop\":true,\"mediaID\":\"nhac-1\",\"offset\":12.5,"
            + "\"playbackID\":\"\(Self.playback.uuidString)\",\"startedAt\":\(millis)}}"
        #expect(line == expected)
        #expect(NodeCoding.decode(NodeAudio.self, from: line) == Self.sample())
        #expect(NodeCoding.encodeLine(NodeAudio.stopped) == "{\"crossfade\":0}")
        let fading = Self.sample(fade: F.t0.addingTimeInterval(3))
        let fadingLine = try #require(NodeCoding.encodeLine(fading))
        #expect(fadingLine.contains("\"fadeOutUntil\":\(millis + 3000)"))
        #expect(NodeCoding.decode(NodeAudio.self, from: fadingLine) == fading)
    }

    @Test("NodeAudio: đọc khoan dung; mediaID hỏng, thiếu playbackID hay startedAt là dừng; số lạ về mặc định")
    func lenient() throws {
        let id = Self.playback.uuidString
        let loose = try #require(
            NodeCoding.decode(
                NodeAudio.self,
                from: "{\"crossfade\":\"x\",\"later\":1,\"state\":{\"mediaID\":\"nhac-1\",\"playbackID\":\"\(id)\","
                    + "\"startedAt\":1000,\"offset\":\"y\",\"loop\":3,\"isPaused\":null,\"fadeOutUntil\":\"z\"}}"))
        #expect(
            loose
                == NodeAudio(
                    state: NodeAudioState(
                        mediaID: "nhac-1", playbackID: Self.playback, startedAt: Date(timeIntervalSince1970: 1))))
        for broken in [
            "{\"state\":{\"mediaID\":\"../x\",\"playbackID\":\"\(id)\",\"startedAt\":1000}}",
            "{\"state\":{\"mediaID\":\"nhac-1\",\"startedAt\":1000}}",
            "{\"state\":{\"mediaID\":\"nhac-1\",\"playbackID\":\"\(id)\"}}",
            "{\"state\":7}",
        ] {
            #expect(NodeCoding.decode(NodeAudio.self, from: broken)?.state == nil, "\(broken)")
        }
        #expect(NodeCoding.decode(NodeAudio.self, from: "[]") == nil)
        #expect(NodeAudio(state: nil, crossfade: .infinity).crossfade == 0)
        #expect(NodeAudio(state: nil, crossfade: 500).crossfade == NodeAudio.maxCrossfade)
        #expect(NodeAudioState(mediaID: "a", playbackID: Self.playback, startedAt: F.t0, offset: -3).offset == 0)
    }

    @Test("NodeSceneSnapshot: không có nhạc nền thì không có khoá")
    func snapshotCompatible() throws {
        let plain = try #require(NodeCoding.encodeLine(NodeSceneSnapshot(epoch: F.epochA, scenes: [])))
        #expect(!plain.contains("audio"))
        let with = try #require(
            NodeCoding.encodeLine(NodeSceneSnapshot(epoch: F.epochA, scenes: [], audio: Self.sample())))
        #expect(NodeCoding.decode(NodeSceneSnapshot.self, from: with)?.audio == Self.sample())
    }

    // MARK: - Quy tắc thuần

    @Test("NodeAudioSync: vị trí khi phát, khi dừng; ngưỡng 0,15 giây; công tắc tắt; đổi mốc sang giờ máy con")
    func sync() throws {
        let state = try #require(Self.sample().state)
        #expect(NodeAudioSync.position(state: state, nowMaster: F.t0.addingTimeInterval(10)) == 22.5)
        // Giờ máy chủ trước mốc (đồng hồ vừa chỉnh): không lùi dưới `offset`.
        #expect(NodeAudioSync.position(state: state, nowMaster: F.t0.addingTimeInterval(-5)) == 12.5)
        let paused = try #require(Self.sample(paused: true).state)
        #expect(NodeAudioSync.position(state: paused, nowMaster: F.t0.addingTimeInterval(100)) == 12.5)
        #expect(NodeAudioSync.correction(expected: 10, actual: 10.14) == .none)
        #expect(NodeAudioSync.correction(expected: 10, actual: 9.86) == .none)
        #expect(NodeAudioSync.correction(expected: 10, actual: 10.15) == .seek(10))
        #expect(NodeAudioSync.correction(expected: 10, actual: 8) == .seek(10))
        #expect(NodeAudioSync.correction(expected: .nan, actual: 8) == .none)
        #expect(NodeAudioSync.correction(expected: 10, actual: .infinity) == .none)
        #expect(NodeAudioSync.shouldPlay(options: NodeOptions(audio: true), state: state))
        #expect(!NodeAudioSync.shouldPlay(options: NodeOptions(audio: false), state: state))
        #expect(!NodeAudioSync.shouldPlay(options: nil, state: state))
        #expect(!NodeAudioSync.shouldPlay(options: NodeOptions(audio: true), state: nil))
        // Máy con chạy nhanh hơn máy chủ 3 giây: mốc dời theo, vị trí ở giờ máy con trùng vị trí ở giờ máy chủ.
        let fading = try #require(Self.sample(fade: F.t0.addingTimeInterval(4)).state)
        let masterNow = F.t0.addingTimeInterval(1)
        let localNow = masterNow.addingTimeInterval(3)
        let local = NodeAudioSync.localState(fading, masterNow: masterNow, localNow: localNow)
        #expect(local.startedAt == F.t0.addingTimeInterval(3))
        #expect(local.fadeOutUntil == F.t0.addingTimeInterval(7))
        #expect(local.position(at: localNow) == NodeAudioSync.position(state: fading, nowMaster: masterNow))
        #expect(local.playbackID == Self.playback && local.loop && local.mediaID == "nhac-1")
        #expect(NodeAudioSync.localState(fading, masterNow: nil, localNow: localNow).startedAt == F.t0)
    }

    @Test("Danh sách cần có: nhạc đang phát đứng đầu nhóm đang lên màn, không lặp ở nhóm khác")
    func manifestGroups() {
        let item = UUID()
        let next = UUID()
        let groups = NodeManifestSources.groups(
            scenes: [F.scene(1, [F.imageLayer("nen-1")])],
            planItems: [(id: item, media: ["nen-1"]), (id: next, media: ["nhac-2"])], liveItemID: item,
            extra: ["nhac-3", "nhac-1"], audio: ["nhac-1"])
        #expect(groups.onAir == ["nhac-1", "nen-1"])
        #expect(groups.next == ["nhac-2"])
        let facts = MediaFileFacts(fileExtension: "mp3", byteCount: 10, modifiedAt: F.t0)
        let manifest = MediaManifestBuilder.build(
            onAir: groups.onAir, next: groups.next, rest: groups.rest, facts: { _ in facts }, fonts: [],
            wholeLibrary: false, previous: nil
        ).manifest
        let priority = Dictionary(uniqueKeysWithValues: manifest.items.map { ($0.id, $0.priority) })
        #expect(priority["nhac-1"] == .onAir)
        #expect(priority["nhac-2"] == .next)
        #expect(priority["nhac-3"] == .rest)
    }

    // MARK: - Máy chủ

    @Test("Hub: chưa đặt thì lời chào như cũ; đặt rồi thì lời chào có audio ngay sau config; trùng không phát")
    func hubGreetingAndDedupe() async throws {
        let hub = makeHub()
        await hub.setOptions(NodeOptions(audio: true))
        let before = try await subscribe(hub, F.nodeA)
        #expect(!(await hub.takePending(before).map(\.event).contains(NodeEventName.audio)))
        await hub.setAudio(Self.sample())
        await hub.setAudio(Self.sample())
        let sent = await hub.takePending(before)
        #expect(sent.map(\.event) == [NodeEventName.audio])
        let fresh = try await subscribe(hub, F.nodeB)
        let greeting = await hub.takePending(fresh).map(\.event)
        let config = try #require(greeting.firstIndex(of: NodeEventName.config))
        #expect(greeting[config + 1] == NodeEventName.audio)
        #expect(await hub.currentAudio == Self.sample())
        // Không lọc theo vai: máy con không có màn nào cũng nhận.
        await hub.setAudio(.stopped)
        #expect(await hub.takePending(fresh).map(\.data) == ["{\"crossfade\":0}"])
    }

    @Test("Hub: gửi lại bản đang phát cho máy con đang nối; dừng hay tạm dừng thì không gửi")
    func hubResend() async throws {
        let hub = makeHub()
        await hub.resendAudio()
        let sub = try await subscribe(hub, F.nodeA)
        _ = await hub.takePending(sub)
        await hub.resendAudio()
        #expect(await hub.takePending(sub).isEmpty)
        await hub.setAudio(Self.sample())
        _ = await hub.takePending(sub)
        await hub.resendAudio()
        #expect(await hub.takePending(sub).map(\.event) == [NodeEventName.audio])
        await hub.setAudio(Self.sample(paused: true))
        _ = await hub.takePending(sub)
        await hub.resendAudio()
        #expect(await hub.takePending(sub).isEmpty)
        await hub.setAudio(.stopped)
        _ = await hub.takePending(sub)
        await hub.resendAudio()
        #expect(await hub.takePending(sub).isEmpty)
    }

    @Test("GET /node/scene trả kèm nhạc nền (cho máy con nhận resync)")
    func sceneRoute() async throws {
        let tests = NodeRouterTests()
        let router = tests.makeRouter()
        let token = await tests.pair(router)
        await router.hub.setAudio(Self.sample())
        let reply = await router.respond(
            to: tests.request("GET", "/node/scene", token: token),
            from: NodePeer(address: "192.168.1.50", isLocal: true),
            now: F.t0)
        #expect(reply.status == 200)
        let snapshot = try #require(NodeCoding.decode(NodeSceneSnapshot.self, from: tests.text(reply)))
        #expect(snapshot.audio == Self.sample())
    }

    @MainActor @Test("Bộ chuyển tiếp: bộ phát thật nhận trước; Tập dượt gửi dừng cho máy con, hết Tập dượt gửi lại")
    func forwarder() throws {
        let player = RecordingAudioSink()
        let forwarder = NodeAudioForwarder(inner: player)
        var sent: [NodeAudio] = []
        forwarder.onChange = { sent.append($0) }
        let state = AudioLayerState(mediaID: "nhac-1", playbackID: Self.playback, startedAt: F.t0, loop: true)
        forwarder.audioDidChange(state, crossfade: 2)
        #expect(player.deliveries.map(\.audio) == [state])
        #expect(player.deliveries.map(\.crossfade) == [2])
        #expect(sent == [NodeAudio(state: NodeAudioState(state), crossfade: 2)])
        forwarder.setRehearsal(true)
        forwarder.setRehearsal(true)
        #expect(sent.last == .stopped)
        #expect(sent.count == 2)
        // Đang Tập dượt: bộ phát vẫn nhận (tắt tiếng ở bộ phát), máy con không nhận.
        var paused = state
        paused.isPaused = true
        forwarder.audioDidChange(paused, crossfade: 0)
        #expect(player.deliveries.count == 2)
        #expect(sent.count == 2)
        #expect(forwarder.current == .stopped)
        forwarder.setRehearsal(false)
        #expect(sent.last == NodeAudio(state: NodeAudioState(paused), crossfade: 0))
        forwarder.audioDidChange(nil, crossfade: 0)
        #expect(sent.last == .stopped)
    }

    // MARK: - Máy con

    @Test("NodeClient: audio thành việc; khối dồn chỉ áp bản cuối, không cắt việc gộp cảnh; tin hỏng bị đếm")
    func clientEffects() {
        var harness = ClientHarness()
        let stream = harness.online()
        let one = harness.send(.streamBytes(stream, H.sse([(3, "audio", H.json(Self.sample()))])))
        #expect(one.audio == [Self.sample()])
        let events: [(Int, String, String)] = [
            (4, "scene", F.json(F.scene(4, [F.textLayer("T4")]))),
            (5, "audio", H.json(Self.sample(paused: true))),
            (6, "scene", F.json(F.scene(6, [F.textLayer("T6")]))),
            (7, "audio", H.json(Self.sample("nhac-2"))),
        ]
        let block = harness.send(.streamBytes(stream, H.sse(events)))
        #expect(block.audio == [Self.sample("nhac-2")])
        #expect(block.presented.map(\.revision) == [6])
        let before = harness.client.ignoredEvents
        harness.send(.streamBytes(stream, H.sse([(8, "audio", "[]")])))
        #expect(harness.client.ignoredEvents == before + 1)
        #expect(harness.client.phase == .online)
    }

    @Test("NodeClient: resync lấy lại nhạc nền; máy chủ bản cũ không có khoá thì thôi")
    func clientResync() throws {
        var harness = ClientHarness()
        let stream = harness.online()
        let first = harness.send(.streamBytes(stream, H.sse([(3, "resync", #"{"state":1}"#)])))
        let request = try #require(first.requests.first { $0.path == "/node/scene" })
        let body = H.json(NodeSceneSnapshot(epoch: F.epochA, scenes: [], audio: Self.sample()))
        let restored = harness.send(.response(request.id, status: 200, headers: [:], body: body))
        #expect(restored.audio == [Self.sample()])
        let second = harness.send(.streamBytes(stream, H.sse([(4, "resync", #"{"state":1}"#)])))
        let old = try #require(second.requests.first { $0.path == "/node/scene" })
        let oldBody = "{\"epoch\":\"\(F.epochA.uuidString)\",\"scenes\":[]}"
        #expect(harness.send(.response(old.id, status: 200, headers: [:], body: oldBody)).audio.isEmpty)
    }

    @Test("NodeClient: bị thu hồi thì dừng; máy chủ mở lại hay mất luồng thì nhạc chạy tiếp (không ra việc)")
    func clientStops() {
        var harness = ClientHarness()
        let stream = harness.online()
        harness.send(.streamBytes(stream, H.sse([(3, "audio", H.json(Self.sample()))])))
        let restarted = harness.send(.streamBytes(stream, H.sse([(1, "hello", H.helloJSON(epoch: F.epochB))])))
        #expect(restarted.audio.isEmpty)
        let closed = harness.send(.streamClosed(stream))
        #expect(closed.audio.isEmpty)

        var other = ClientHarness()
        let live = other.online()
        other.send(.streamBytes(live, H.sse([(3, "audio", H.json(Self.sample()))])))
        let revoked = other.send(.streamBytes(live, H.sse([(4, "revoked", "{\"reason\":\"revoked\"}")])))
        #expect(revoked.audio == [.stopped])

        var quiet = ClientHarness()
        let silent = quiet.online()
        #expect(quiet.send(.streamBytes(silent, H.sse([(3, "revoked", "{}")]))).audio.isEmpty)
    }

    @Test("Máy con bản cũ bỏ qua sự kiện lạ, vẫn nối")
    func oldNodeIgnores() {
        #expect(NodeEventName.all.contains(NodeEventName.audio))
        var harness = ClientHarness()
        let stream = harness.online()
        let before = harness.client.ignoredEvents
        let effects = harness.send(.streamBytes(stream, H.sse([(3, "audioV2", H.json(Self.sample()))])))
        #expect(effects.audio.isEmpty)
        #expect(harness.client.ignoredEvents == before + 1)
        #expect(harness.client.phase == .online)
    }

    // MARK: - Mô phỏng

    @Test("Kịch bản nhạc nền cho đúng tệp mẫu; 20 hạt giống không vi phạm bất biến, máy con theo bản cuối")
    func simulation() async throws {
        let fixtures = NodeSimulationTests.fixtures
        let text = try String(contentsOf: fixtures.appendingPathComponent("kich-ban-nhac-nen.jsonl"), encoding: .utf8)
        let steps = try NodeScript.parse(text).get()
        let first = await NodeSimulation(steps: steps).run()
        let expected = try String(contentsOf: fixtures.appendingPathComponent("kich-ban-nhac-nen.txt"), encoding: .utf8)
        #expect(first.lines.joined(separator: "\n") + "\n" == expected)
        #expect(first.violations.isEmpty)
        for seed in UInt64(1)...20 {
            let result = await NodeSimulation(steps: steps, seed: seed).run()
            #expect(result.violations.isEmpty, "hạt giống \(seed): \(result.violations)")
            // B nối lại sau khi đứt mạng phải nghe bản nhac-2.
            #expect(result.lines.contains { $0.contains("B nhạc nền: phát nhac-2") }, "hạt giống \(seed)")
        }
        #expect(NodeScript.parse("{\"at\":0,\"op\":\"audio\",\"media\":\"../x\"}").isFailure)
    }
}

extension [NodeClientEffect] {
    var audio: [NodeAudio] {
        compactMap {
            if case .audio(let value) = $0 {
                return value
            }
            return nil
        }
    }
}
