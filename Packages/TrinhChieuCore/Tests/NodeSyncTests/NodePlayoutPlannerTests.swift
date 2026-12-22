import CoreModel
import Foundation
import Testing

@testable import NodeSync

@Suite("TM.16 PR 2: phần thuần cho ứng dụng Mac")
struct NodePlayoutPlannerTests {
    private typealias F = NodeFixtures
    private typealias Planner = NodePlayoutPlanner

    private static let nodeA = F.nodeA
    private static let nodeB = NodeID(UUID())
    private static let camera = InputSourceID(rawValue: "camera-1")

    private static func stats(_ roundTripMs: Double, _ jitterMs: Double, stalls: Int = 0) -> NodeLinkStats {
        NodeLinkStats(roundTrip: roundTripMs / 1000, jitter: jitterMs / 1000, stalls: stalls)
    }

    private static func at(_ seconds: TimeInterval) -> Date {
        F.t0.addingTimeInterval(seconds)
    }

    // MARK: - Cài đặt

    @Test("Cài đặt độ trễ: vòng kín theo máy con, đọc khoan dung, kẹp khoảng")
    func setting() throws {
        let saved: [NodeID: NodePlayoutSetting] = [
            Self.nodeA: NodePlayoutSetting(mode: .manual, delayMs: 700), Self.nodeB: NodePlayoutSetting(),
        ]
        let again = try JSONDecoder().decode([NodeID: NodePlayoutSetting].self, from: JSONEncoder().encode(saved))
        #expect(again == saved)
        let cases: [(String, NodePlayoutSetting)] = [
            (#"{"playoutMode":"manual","playoutMs":1200,"moi":1}"#, NodePlayoutSetting(mode: .manual, delayMs: 1200)),
            (#"{"playoutMode":"la","playoutMs":"x"}"#, NodePlayoutSetting()),
            (#"{"playoutMs":100}"#, NodePlayoutSetting(delayMs: 500)),
            (#"{"playoutMs":99999}"#, NodePlayoutSetting(delayMs: 3000)),
            (#"{"playoutMs":-4}"#, NodePlayoutSetting()),
            ("7", NodePlayoutSetting()),
        ]
        for (text, expected) in cases {
            let value = try JSONDecoder().decode(NodePlayoutSetting.self, from: Data(text.utf8))
            #expect(value == expected, "\(text)")
        }
    }

    @Test("Khoá thử: số hay chữ số, kẹp 0 đến 3000; vắng hay không phải số là nil")
    func testKey() {
        #expect(Planner.testDelay(nil) == nil)
        #expect(Planner.testDelay("abc") == nil)
        #expect(Planner.testDelay(["1"]) == nil)
        #expect(Planner.testDelay(1500) == 1500)
        #expect(Planner.testDelay(" 800 ") == 800)
        #expect(Planner.testDelay(0) == 0)
        #expect(Planner.testDelay(90_000) == 3000)
    }

    // MARK: - Lập độ trễ

    @Test("Máy nội bộ không bao giờ có việc; máy đường xa đặt ngay 1000 rồi thôi khi không đổi")
    func firstDelay() {
        var planner = Planner()
        let lan = Planner.Node(nodeID: Self.nodeA, link: .lan)
        let far = Planner.Node(nodeID: Self.nodeB, link: .far)
        #expect(!planner.needsFirstDelay([lan]))
        #expect(planner.needsFirstDelay([lan, far]))
        let first = planner.plan(nodes: [lan, far], settings: [:], isLive: false, now: Self.at(0))
        let saved = NodePlayoutSetting(delayMs: 1000)
        #expect(first == [.init(nodeID: Self.nodeB, delayMs: 1000, reason: .linkChanged, setting: saved)])
        #expect(!planner.needsFirstDelay([lan, far]))
        let next = planner.plan(nodes: [lan, far], settings: [Self.nodeB: saved], isLive: false, now: Self.at(5))
        #expect(next.isEmpty)
        // Mở lại ứng dụng: mức đã lưu được đưa lại cho hub, không cần lưu nữa.
        var reopened = Planner()
        let again = reopened.plan(nodes: [far], settings: [Self.nodeB: saved], isLive: true, now: Self.at(9))
        #expect(again == [.init(nodeID: Self.nodeB, delayMs: 1000)])
    }

    @Test("LIVE và đường yếu: tăng và lưu; máy con mất nối thì báo cáo cũ không làm tăng thêm")
    func liveRaise() {
        var planner = Planner()
        var settings = [Self.nodeB: NodePlayoutSetting(delayMs: 1000)]
        let weak = Planner.Node(nodeID: Self.nodeB, link: .far, stats: Self.stats(30, 5, stalls: 3))
        let changes = planner.plan(nodes: [weak], settings: settings, isLive: true, now: Self.at(0))
        #expect(changes.map(\.delayMs) == [1500])
        #expect(changes.first?.reason == .weakLink)
        settings[Self.nodeB] = changes.first?.setting
        #expect(settings[Self.nodeB] == NodePlayoutSetting(delayMs: 1500))
        var status = NodeStatus(
            nodeID: Self.nodeB, health: .offline, connected: false, link: .far,
            linkStats: Self.stats(30, 5, stalls: 3))
        #expect(Planner.Node(status: status).stats == nil)
        let offline = planner.plan(
            nodes: [Planner.Node(status: status)], settings: settings, isLive: true, now: Self.at(500))
        #expect(offline.isEmpty)
        status.connected = true
        #expect(Planner.Node(status: status).stats != nil)
    }

    @Test("Chỉnh tay giữ nguyên; khoá thử thắng cài đặt, bỏ khoá thì về mức đã lưu; đổi sang nội bộ thì quên")
    func manualAndTestKey() {
        var planner = Planner()
        let settings = [Self.nodeB: NodePlayoutSetting(mode: .manual, delayMs: 600)]
        let far = Planner.Node(nodeID: Self.nodeB, link: .far, stats: Self.stats(400, 200))
        func plan(_ test: Int?, _ seconds: TimeInterval, _ node: Planner.Node) -> [Int] {
            planner.plan(nodes: [node], settings: settings, testDelayMs: test, isLive: true, now: Self.at(seconds))
                .map(\.delayMs)
        }
        let steps: [[Int]] = [
            plan(nil, 0, far), plan(nil, 60, far), plan(2000, 65, far), plan(2000, 70, far), plan(nil, 75, far),
            plan(nil, 80, Planner.Node(nodeID: Self.nodeB, link: .lan)), plan(nil, 85, far),
        ]
        #expect(steps == [[600], [], [2000], [], [600], [], [600]])
    }

    @Test("Mở máy chủ: đưa mức đã lưu trước lời chào; chưa lưu thì chờ lần xét đầu")
    func restore() {
        let settings = [Self.nodeB: NodePlayoutSetting(delayMs: 1300)]
        let nodes = [Self.nodeA, Self.nodeB]
        #expect(
            Planner.restore(nodes: nodes, settings: settings) == [.init(nodeID: Self.nodeB, delayMs: 1300)])
        #expect(Planner.restore(nodes: nodes, settings: settings, testDelayMs: 900).map(\.delayMs) == [900, 900])
        #expect(Planner.restore(nodes: nodes, settings: settings, testDelayMs: 0).isEmpty)
    }

    // MARK: - Nguồn vào

    @Test("Mở đóng luồng khi có độ trễ: nguồn máy chủ thôi gửi còn mở thêm đúng độ trễ; có lại thì thử nối ngay")
    func subscriptions() {
        let one: Set<InputSourceID> = [Self.camera]
        var subs = NodeInputSubscriptions()
        func step(_ wanted: Set<InputSourceID>, _ available: Set<InputSourceID>, _ now: TimeInterval)
            -> NodeInputSubscriptions.Changes
        {
            subs.update(wanted: wanted, available: available, now: now, delay: 1)
        }
        let changes = [
            step(one, one, 0), step([], [], 10), step([], [], 10.9), step([], one, 10.95), step([], [], 11),
            step([], [], 11.9), step([], [], 12.1),
        ]
        #expect(
            changes == [
                .init(open: [Self.camera]), .init(), .init(), .init(retry: [Self.camera]), .init(), .init(),
                .init(close: [Self.camera]),
            ])
        // Đóng trễ của cảnh dài hơn độ trễ lớn nhất: cảnh cũ còn trên màn thì nguồn còn mở.
        #expect(NodeInputSubscriptions.closeDelay * 1000 > Double(NodePlayout.range.upperBound))
    }

    @Test("Khung đã giải nén: lên đúng mốc, giữ khung cuối, khung mới thắng, có trần")
    func timedFrames() {
        var frames = NodeTimedFrames<Int>()
        var shown: [Int?] = []
        func look(_ now: TimeInterval) {
            shown.append(frames.latest(now: now))
        }
        look(0)
        frames.hold(1, until: 1)
        frames.hold(2, until: 1.03)
        look(0.99)
        look(1)
        look(1.02)
        look(5)
        look(9)
        #expect(shown == [nil, nil, 1, 1, 2, 2])
        // Độ trễ giảm: khung sau có mốc sớm hơn thì khung trước nó bị bỏ. Trình ngay thì bỏ hết khung chờ.
        frames.hold(3, until: 11)
        frames.hold(4, until: 10.5)
        #expect(frames.pendingCount == 1)
        frames.show(5)
        #expect(frames.pendingCount == 0)
        shown = []
        look(20)
        for index in 10..<30 {
            frames.hold(index, until: 100 + TimeInterval(index))
        }
        #expect(frames.pendingCount == NodeTimedFrames<Int>.maxPending)
        look(20)
        #expect(shown == [5, 21])
    }

    // MARK: - Video

    @Test("Cảnh cho lõi dựng hình: mốc bắt đầu và mốc tua lùi đúng độ trễ; trễ 0 thì y nguyên")
    func delayedScene() throws {
        let seek = VideoSeek(id: UUID(), offset: 12, at: Self.at(3))
        let video = VideoRef(
            media: MediaRef(id: MediaID("a")), loop: false, muted: false, playbackID: UUID(),
            startedAt: Self.at(0), seek: seek)
        let frame = PixelRect(x: 0, y: 0, width: 10, height: 10)
        var scene = F.scene(1, [F.textLayer("Lời")])
        scene.layers[0].items.append(.video(video, frame: frame, fit: .fit))
        #expect(VideoSyncBook.delayed(scene, by: 0) == scene)
        #expect(VideoSyncBook.delayed(scene, by: .nan) == scene)
        let shifted = VideoSyncBook.delayed(scene, by: 1.5)
        let moved = try #require(VideoSyncBook.videos(in: [shifted]).first)
        #expect(moved.startedAt == Self.at(1.5))
        #expect(moved.seek == VideoSeek(id: seek.id, offset: 12, at: Self.at(4.5)))
        #expect(moved.playbackID == video.playbackID)
        #expect(shifted.layers[0].items.count == scene.layers[0].items.count)
        // Bộ phát mở lúc cảnh lên (T + D) đứng đúng chỗ máy chủ lúc T.
        #expect(moved.seek?.position(at: Self.at(4.5), paused: false) == 12)
    }
}
