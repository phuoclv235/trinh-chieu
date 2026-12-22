import CoreModel
import Foundation
import LocalWeb
import Testing

@testable import NodeSync

@Suite("TM.18: Trang chờ khi mất liên lạc")
struct NodeHoldingPageTests {
    private typealias F = NodeFixtures
    private typealias H = ClientHarness
    private static let page = NodeHoldingPage(mediaID: "trang-cho")

    // MARK: - Kiểu và luật

    @Test("NodeHoldingPage: kẹp số giây, đọc khoan dung, mã media lạ là ảnh cấp sẵn")
    func coding() {
        #expect(NodeHoldingPage(mediaID: "a", afterSeconds: 3).afterSeconds == 10)
        #expect(NodeHoldingPage(mediaID: "a", afterSeconds: 900).afterSeconds == 120)
        #expect(!NodeHoldingPage(mediaID: "a", afterSeconds: 0).isActive)
        #expect(NodeHoldingPage(mediaID: "../a").mediaID == nil)
        #expect(!NodeHoldingPage.none.isActive)
        #expect(NodeHoldingPage.builtIn.isActive && NodeHoldingPage.builtIn.afterSeconds == 30)
        let cases: [(String, NodeHoldingPage)] = [
            (#"{"mediaID":"a","afterSeconds":45}"#, NodeHoldingPage(mediaID: "a", afterSeconds: 45)),
            (#"{"mediaID":"a"}"#, NodeHoldingPage(mediaID: "a", afterSeconds: 30)),
            (#"{"mediaID":7,"afterSeconds":"x"}"#, .builtIn),
            (#"{"afterSeconds":0}"#, .none),
            ("{}", .builtIn),
        ]
        for (text, expected) in cases {
            #expect(NodeCoding.decode(NodeHoldingPage.self, from: text) == expected, "\(text)")
        }
    }

    @Test("config: chưa đặt thì giống từng byte bản trước; đặt rồi thì có khoá holding, hỏng thì bỏ")
    func options() throws {
        #expect(NodeCoding.encodeLine(NodeOptions(audio: true)) == #"{"audio":true,"onMasterExit":"hold"}"#)
        var options = NodeOptions(audio: true)
        options.link = .far
        #expect(NodeCoding.encodeLine(options) == #"{"audio":true,"link":"far","onMasterExit":"hold"}"#)
        #expect(options.effectiveHolding == .builtIn)
        #expect(NodeOptions(audio: true).effectiveHolding == .none)
        // "Không bao giờ" phải tới được máy con, nếu không nó dùng mặc định.
        options.holding = NodeHoldingPage.none
        let never = try #require(NodeCoding.encodeLine(options))
        #expect(never == #"{"audio":true,"holding":{"afterSeconds":0},"link":"far","onMasterExit":"hold"}"#)
        #expect(NodeCoding.decode(NodeOptions.self, from: never)?.effectiveHolding == NodeHoldingPage.none)
        options.holding = Self.page
        let line = try #require(NodeCoding.encodeLine(options))
        #expect(
            line
                == #"{"audio":true,"holding":{"afterSeconds":30,"mediaID":"trang-cho"},"link":"far","onMasterExit":"hold"}"#
        )
        #expect(NodeCoding.decode(NodeOptions.self, from: line) == options)
        let odd = #"{"audio":true,"holding":[1],"onMasterExit":"black"}"#
        #expect(
            NodeCoding.decode(NodeOptions.self, from: odd) == NodeOptions(audio: true, onMasterExit: .black))
    }

    @Test(
        "Bảng 2.3: chạy nốt, giữ khung cuối, Trang chờ; chưa chọn hay thiếu tệp thì ảnh cấp sẵn; không khi máy chủ báo thoát"
    )
    func policy() {
        func decide(
            _ lost: TimeInterval, drained: Bool = true, _ page: NodeHoldingPage = Self.page, media: Bool = true,
            bye: Bool = false
        ) -> NodeHoldingPagePolicy.Decision {
            NodeHoldingPagePolicy.decide(
                lostFor: lost, playoutDrained: drained, options: page, mediaAvailable: media, masterSaidBye: bye)
        }
        #expect(decide(0.5, drained: false) == .keepLast)
        #expect(decide(29.9) == .keepLast)
        #expect(decide(30) == .holding)
        #expect(decide(30, drained: false) == .keepLast)
        #expect(decide(4000, .none) == .keepLast)
        #expect(decide(4000, NodeHoldingPage(mediaID: "a", afterSeconds: 0)) == .keepLast)
        #expect(decide(29.9, .builtIn) == .keepLast)
        #expect(decide(30, .builtIn) == .builtIn)
        #expect(decide(30, media: false) == .builtIn)
        #expect(decide(4000, bye: true) == .keepLast)
        #expect(decide(.infinity) == .keepLast)
    }

    @Test("Cảnh cục bộ: một lớp nền; video thì lặp và tắt tiếng")
    func scene() throws {
        func item(_ ext: String) -> RenderItem? {
            let scene = NodeHoldingPage.scene(
                media: "a", fileExtension: ext, canvas: .fullHD, playbackID: F.epochA, startedAt: F.t0)
            #expect(scene.layers.map(\.kind) == [.background])
            return scene.layers.first?.items.first
        }
        guard case .image(let ref, _, let fit) = item("jpg") else {
            Issue.record("phải là ảnh")
            return
        }
        #expect(ref.id == "a" && fit == .fill)
        guard case .video(let video, _, _) = item("MP4") else {
            Issue.record("phải là video")
            return
        }
        #expect(video.loop && video.muted)
    }

    @Test("Danh sách cần có: tệp Trang chờ đứng đầu; chưa đặt thì như cũ")
    func manifest() {
        let scene = F.scene(1, [F.imageLayer("nen")])
        let set = NodeManifestSources.groups(
            scenes: [scene], planItems: [], liveItemID: nil, extra: ["trang-cho"], audio: ["nhac"],
            holding: ["trang-cho"])
        #expect(set.onAir == ["trang-cho", "nhac", "nen"])
        let unset = NodeManifestSources.groups(
            scenes: [scene], planItems: [], liveItemID: nil, extra: [], audio: ["nhac"])
        #expect(unset.onAir == ["nhac", "nen"])
    }

    @Test("Trang chờ cấp sẵn: nền tối và một dòng chữ, không cần tệp nào")
    func builtInScene() throws {
        let scene = NodeHoldingPage.builtInScene(canvas: .fullHD)
        #expect(MediaManifestBuilder.mediaIDs(in: scene).isEmpty)
        let items = try #require(scene.layers.first).items
        #expect(scene.layers.count == 1 && items.count == 2)
        #expect(items.first == .color(NodeHoldingPage.builtInColor, frame: PixelRect(size: .fullHD)))
        guard case .text(let block, _) = items.last else {
            Issue.record("phải là chữ")
            return
        }
        #expect(block.string == "Đang nối lại với hội trường chính")
    }

    @Test("Máy chủ không gửi khoá holding: đường xa hiện cấp sẵn sau 30 giây, mạng nội bộ không bao giờ")
    func missingField() throws {
        for (link, shown) in [(NodeLink.far, ["hiện"]), (.lan, [])] {
            var (harness, stream) = try NodePlayoutTests.delayedClient()
            var value = NodeOptions()
            value.link = link
            harness.send(.streamBytes(stream, H.sse([(4, "config", H.json(value))])))
            #expect(Self.lose(&harness, stream, wait: 40).holdings == shown)
        }
    }

    // MARK: - Hub

    @Test("Hub chỉ gửi Trang chờ cho máy con đường xa")
    func hub() async {
        let clock = FakeNodeClock()
        let hub = NodeHub(masterID: F.masterID, masterName: "Máy chủ", epoch: F.epochA, clock: { clock.now })
        await hub.register(nodeID: F.nodeA, assignment: NodeAssignment())
        await hub.register(nodeID: F.nodeB, assignment: NodeAssignment())
        await hub.setLink(.far, for: F.nodeA)
        var options = NodeOptions(audio: true)
        options.holding = Self.page
        await hub.setOptions(options)
        #expect(await hub.currentOptions(for: F.nodeA)?.holding == Self.page)
        #expect(await hub.currentOptions(for: F.nodeB) == NodeOptions(audio: true))
        await hub.setLink(.lan, for: F.nodeA)
        #expect(await hub.currentOptions(for: F.nodeA) == NodeOptions(audio: true))
    }

    // MARK: - NodeClient

    private static func options(_ page: NodeHoldingPage, link: NodeLink = .far) -> String {
        var value = NodeOptions()
        value.link = link
        value.holding = page
        return H.json(value)
    }

    /// Máy con đường xa, độ trễ 1000 ms, có Trang chờ, đang hiện cảnh 1.
    private static func farClient(
        page: NodeHoldingPage = Self.page, media: Set<MediaID> = ["trang-cho"]
    ) throws -> (ClientHarness, NodeRequestID) {
        var (harness, stream) = try NodePlayoutTests.delayedClient()
        harness.send(.mediaChanged(available: media, plan: nil))
        let effects = harness.send(
            .streamBytes(
                stream,
                H.sse([
                    (4, "config", options(page)),
                    (5, "scene", NodePlayoutTests.scene(1, sent: harness.time - 2)),
                ])))
        #expect(effects.presented.map(\.revision) == [1])
        #expect(effects.timer(.holding) == (page.isActive ? TimeInterval(page.afterSeconds) : nil))
        return (harness, stream)
    }

    /// Đứt rồi chờ `seconds` giây; trả việc của lần hẹn giờ `.holding`.
    private static func lose(
        _ harness: inout ClientHarness, _ stream: NodeRequestID, wait seconds: TimeInterval = 30
    ) -> [NodeClientEffect] {
        harness.send(.streamClosed(stream))
        return harness.send(.timerFired(.holding), after: seconds)
    }

    /// Nối lại; trả mã luồng mới.
    private static func reopen(_ harness: inout ClientHarness) throws -> NodeRequestID {
        let stream = try #require(harness.send(.timerFired(.reconnect)).streams.first?.id)
        harness.send(.streamOpened(stream))
        return stream
    }

    @Test("Mất 30 giây thì hiện; nối lại thì thôi trước cảnh đầu tiên, cảnh đó lên ngay, cảnh sau theo độ trễ")
    func shownThenLeft() throws {
        var (harness, stream) = try Self.farClient()
        // Còn nghe được thì chỉ hẹn lại phần còn thiếu.
        harness.send(.streamBytes(stream, Data(": giữ kết nối\n\n".utf8)), after: 20)
        let early = harness.send(.timerFired(.holding), after: 10)
        #expect(early.holdings.isEmpty)
        #expect(abs((early.timer(.holding) ?? 0) - 20) < 0.01)
        let shown = Self.lose(&harness, stream, wait: 20)
        #expect(shown == [.showHolding("trang-cho")])
        #expect(harness.client.isHolding)

        let next = try Self.reopen(&harness)
        let now = harness.time
        let back = harness.send(
            .streamBytes(
                next,
                H.sse([
                    (6, "scene", NodePlayoutTests.scene(2, sent: now)),
                    (7, "scene", NodePlayoutTests.scene(3, sent: now + 0.01)),
                ])))
        let order = back.compactMap { effect -> String? in
            switch effect {
            case .leaveHolding: "thôi"
            case .present(let scene): "r\(scene.revision)"
            default: nil
            }
        }
        #expect(order == ["thôi", "r2"])
        #expect(!harness.client.isHolding)
        #expect(abs((back.timer(.apply) ?? 0) - 1) < 0.05)
        let later = harness.send(.timerFired(.apply), after: 1.02)
        #expect(later.presented.map(\.revision) == [3])
    }

    @Test("Nối lại mà cảnh không đổi: thôi Trang chờ sau 1 giây; đứt lại trước đó thì giữ Trang chờ")
    func fallback() throws {
        var (harness, stream) = try Self.farClient()
        #expect(Self.lose(&harness, stream).holdings == ["hiện"])
        var again = harness
        _ = try Self.reopen(&harness)
        let left = harness.send(.timerFired(.holding), after: 1)
        #expect(left.holdings == ["thôi"])
        // Báo máy chủ biết vừa hiện Trang chờ, vài giây sau thì thôi báo.
        #expect(left.timer(.holding) == 30)

        let second = try Self.reopen(&again)
        again.send(.streamClosed(second), after: 0.5)
        #expect(again.send(.timerFired(.holding), after: 0.5).holdings.isEmpty)
        #expect(again.client.isHolding)
        _ = try Self.reopen(&again)
        #expect(again.send(.timerFired(.holding), after: 1).holdings == ["thôi"])
    }

    @Test("Máy chủ báo thoát: không bao giờ hiện; nối lại rồi đứt thì lại như thường")
    func bye() throws {
        var (harness, stream) = try Self.farClient()
        let said = harness.send(.streamBytes(stream, H.sse([(6, "bye", #"{"reason":"shutdown"}"#)])))
        #expect(said.contains(.masterSaysBye))
        let quiet = harness.send(.timerFired(.holding), after: 600)
        #expect(quiet.holdings.isEmpty)
        #expect(quiet.timer(.holding) == nil)
        let next = try Self.reopen(&harness)
        #expect(Self.lose(&harness, next).holdings == ["hiện"])
    }

    @Test("Chưa chọn hay chưa có tệp thì hiện Trang chờ cấp sẵn; đặt không bao giờ thì không hẹn giờ")
    func missingFile() throws {
        var (harness, stream) = try Self.farClient(media: [])
        #expect(Self.lose(&harness, stream) == [.showHolding(nil)])
        var (plain, next) = try Self.farClient(page: .builtIn, media: [])
        #expect(Self.lose(&plain, next) == [.showHolding(nil)])
        for page in [NodeHoldingPage.none, NodeHoldingPage(mediaID: "trang-cho", afterSeconds: 0)] {
            var (plain, stream) = try Self.farClient(page: page)
            #expect(Self.lose(&plain, stream, wait: 600).holdings.isEmpty)
        }
    }

    @Test("Phần đã nhận còn chạy nốt thì chờ hết rồi mới hiện")
    func waitsForPlayout() throws {
        var (harness, stream) = try Self.farClient(page: NodeHoldingPage(mediaID: "trang-cho", afterSeconds: 10))
        // Cảnh có mốc xa hơn hạn 10 giây không có thật; đưa giờ gửi sát lúc đứt và xét ngay khi chưa tới mốc.
        harness.send(.streamBytes(stream, H.sse([(6, "scene", NodePlayoutTests.scene(2, sent: harness.time))])))
        harness.send(.streamClosed(stream))
        #expect(harness.client.applySchedule.isEmpty == false)
        let done = harness.send(.timerFired(.apply), after: 1.01)
        #expect(done.presented.map(\.revision) == [2])
        #expect(harness.send(.timerFired(.holding), after: 9).holdings == ["hiện"])
    }

    @Test("Bị gỡ khi đang hiện Trang chờ: thôi, không hẹn lại")
    func revoked() throws {
        var (harness, stream) = try Self.farClient()
        #expect(Self.lose(&harness, stream).holdings == ["hiện"])
        let next = try Self.reopen(&harness)
        let gone = harness.send(.streamBytes(next, H.sse([(6, "revoked", "{}")])))
        #expect(gone.holdings == ["thôi"])
        #expect(harness.send(.timerFired(.holding), after: 600).holdings.isEmpty)
    }

    @Test("Báo cáo: chỉ đường xa có awake, holding, presenting; holding còn vài giây sau khi thôi")
    func report() throws {
        func last(_ effects: [NodeClientEffect]) -> NodeReport? {
            let request = effects.requests.last { $0.path == "/node/report" }
            return request.flatMap { NodeCoding.decode(NodeReport.self, from: $0.body) }
        }
        var (harness, stream) = try Self.farClient()
        harness.send(.presenting(NodePresentingReport(video: 1080, audio: .playing)))
        harness.send(.awake(true), after: 10)
        let sent = harness.send(.timerFired(.report), after: 10)
        let normal = try #require(last(sent))
        #expect(normal.awake == true && normal.holding == false && normal.presenting?.video == 1080)
        // Đứt mạng thì yêu cầu đang chờ hỏng theo.
        for request in sent.requests {
            harness.send(.requestFailed(request.id))
        }
        _ = Self.lose(&harness, stream)
        let next = try #require(harness.send(.timerFired(.reconnect)).streams.first?.id)
        let first = try #require(last(harness.send(.streamOpened(next))))
        #expect(first.holding == true)
        harness.send(.timerFired(.holding), after: 1)
        let soon = try #require(last(harness.send(.timerFired(.report), after: 9)))
        #expect(soon.holding == false)

        var lan = ClientHarness()
        let lanStream = try NodeFrameSyncTests.onlineWithClock(&lan)
        _ = lanStream
        lan.send(.presenting(NodePresentingReport(video: 1080)))
        lan.send(.awake(true), after: 10)
        let plain = try #require(last(lan.send(.timerFired(.report), after: 10)))
        #expect(plain.awake == nil && plain.holding == nil && plain.presenting == nil)
    }
}

extension [NodeClientEffect] {
    /// "hiện", "thôi" theo thứ tự.
    var holdings: [String] {
        compactMap {
            switch $0 {
            case .showHolding: "hiện"
            case .leaveHolding: "thôi"
            default: nil
            }
        }
    }
}
