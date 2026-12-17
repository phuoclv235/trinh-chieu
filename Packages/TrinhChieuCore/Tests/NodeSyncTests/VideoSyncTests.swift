import CoreModel
import Foundation
import Testing

@testable import NodeSync

@Suite("TM.7: khớp vị trí video trên máy con")
struct VideoSyncTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static func video(
        loop: Bool = false, pausedAt: Double? = nil, seek: VideoSeek? = nil, id: String = "v"
    ) -> VideoRef {
        VideoRef(
            media: MediaRef(id: MediaID(id)), loop: loop, muted: false, playbackID: UUID(hashing: "play:" + id),
            startedAt: start, pausedAt: pausedAt, seek: seek)
    }

    static func sample(_ position: Double, rate: Double = 1, duration: Double? = 600, loop: Bool = false)
        -> VideoSyncSample
    {
        VideoSyncSample(position: position, duration: duration, rate: rate, loop: loop)
    }

    /// Tốc độ của việc `setRate`, làm tròn 3 chữ số; việc khác thì `nil`.
    static func rate(_ action: VideoSyncAction) -> Double? {
        guard case .setRate(let value) = action else {
            return nil
        }
        return (value * 1000).rounded() / 1000
    }

    // MARK: - Vị trí đích

    @Test("Đích = giờ máy chủ − startedAt; chưa có đồng hồ thì không khớp; tạm dừng thì để bộ phát tự đứng")
    func targetBasics() {
        let video = Self.video()
        #expect(VideoSyncTarget.target(for: video, masterNow: Self.start + 12.5, duration: 600) == .playing(12.5))
        #expect(VideoSyncTarget.target(for: video, masterNow: nil, duration: 600) == .unknown)
        #expect(VideoSyncTarget.target(for: Self.video(pausedAt: 3), masterNow: Self.start, duration: 600) == .paused)
        // Chưa tới giờ chạy (đồng hồ lệch, applyAt): không khớp.
        #expect(VideoSyncTarget.target(for: video, masterNow: Self.start - 1, duration: 600) == .unknown)
    }

    @Test("Lặp: quấn theo độ dài; không lặp: gần hết hay đã hết thì thôi")
    func targetLoopAndEnd() {
        let loop = Self.video(loop: true)
        #expect(VideoSyncTarget.target(for: loop, masterNow: Self.start + 25, duration: 10) == .playing(5))
        let once = Self.video()
        #expect(VideoSyncTarget.target(for: once, masterNow: Self.start + 25, duration: 10) == .unknown)
        #expect(VideoSyncTarget.target(for: once, masterNow: Self.start + 9.9, duration: 10) == .unknown)
        // Chưa biết độ dài: vẫn tính.
        #expect(VideoSyncTarget.target(for: once, masterNow: Self.start + 25, duration: nil) == .playing(25))
    }

    @Test("Tua: tính từ seek.at; mốc của máy chủ cùng lần tua và đủ mới thì ưu tiên")
    func targetSeekAndAnchor() {
        let seekID = UUID(hashing: "seek-1")
        let seek = VideoSeek(id: seekID, offset: 40, at: Self.start + 100)
        let video = Self.video(seek: seek)
        #expect(VideoSyncTarget.target(for: video, masterNow: Self.start + 102, duration: 600) == .playing(42))
        // Máy chủ mở tệp chậm: vị trí thật trễ 0,3 giây so với seek.
        let anchor = NodeVideoAnchor(
            playbackID: video.playbackID, position: 40.7, at: Self.start + 101, seekID: seekID)
        #expect(
            VideoSyncTarget.target(for: video, masterNow: Self.start + 102, anchor: anchor, duration: 600)
                == .playing(41.7))
        // Mốc của lần tua cũ, mốc quá cũ, mốc trước lúc tua: bỏ.
        let stale = NodeVideoAnchor(playbackID: video.playbackID, position: 5, at: Self.start + 101, seekID: nil)
        #expect(
            VideoSyncTarget.target(for: video, masterNow: Self.start + 102, anchor: stale, duration: 600)
                == .playing(42))
        let old = NodeVideoAnchor(playbackID: video.playbackID, position: 40, at: Self.start + 80, seekID: seekID)
        #expect(
            VideoSyncTarget.target(for: video, masterNow: Self.start + 102, anchor: old, duration: 600) == .playing(42))
        let paused = NodeVideoAnchor(
            playbackID: video.playbackID, position: 1, at: Self.start + 101, seekID: seekID, paused: true)
        #expect(
            VideoSyncTarget.target(for: video, masterNow: Self.start + 102, anchor: paused, duration: 600)
                == .playing(42))
    }

    @Test("Độ lệch theo vòng khi lặp")
    func loopError() {
        #expect(abs(VideoSyncController.error(target: 9.9, actual: 0.1, duration: 10, loop: true) - (-0.2)) < 1e-9)
        #expect(abs(VideoSyncController.error(target: 0.1, actual: 9.9, duration: 10, loop: true) - 0.2) < 1e-9)
        #expect(VideoSyncController.error(target: 9.9, actual: 0.1, duration: 10, loop: false) == 9.8)
    }

    // MARK: - Quyết định

    @Test("Lệch dưới 40 ms: giữ nguyên, không đụng tốc độ")
    func smallErrorHolds() {
        var controller = VideoSyncController()
        #expect(controller.decide(target: .playing(10.030), sample: Self.sample(10), now: 0) == .hold)
        #expect(controller.rate == 1)
        #expect(!controller.correcting)
    }

    @Test("Lệch quá 40 ms: tăng tốc theo tỉ lệ trong ±5%, giữ chỉnh tới khi dưới 10 ms rồi về 1")
    func rateCorrection() throws {
        var controller = VideoSyncController()
        let first = controller.decide(target: .playing(10.08), sample: Self.sample(10), now: 0)
        guard case .setRate(let rate) = first else {
            Issue.record("chưa chỉnh tốc độ: \(first)")
            return
        }
        #expect(abs(rate - 1.04) < 1e-9)
        // Máy con sớm 0,3 giây: chậm lại, kẹp ở 5%.
        var ahead = VideoSyncController()
        #expect(Self.rate(ahead.decide(target: .playing(10), sample: Self.sample(10.3), now: 0)) == 0.95)
        // Vùng trễ: lệch 20 ms vẫn đang chỉnh (tốc độ nhỏ dần), dưới 10 ms thì về 1.
        let mid = controller.decide(target: .playing(10.02), sample: Self.sample(10, rate: rate), now: 0.25)
        guard case .setRate(let slower) = mid else {
            Issue.record("không giảm tốc độ khi gần đích: \(mid)")
            return
        }
        #expect(slower > 1 && slower < rate)
        #expect(controller.correcting)
        #expect(
            controller.decide(target: .playing(10.005), sample: Self.sample(10, rate: slower), now: 0.5) == .setRate(1))
        #expect(!controller.correcting)
        #expect(controller.decide(target: .playing(10.02), sample: Self.sample(10), now: 0.75) == .hold)
    }

    @Test("Chống rung: tốc độ mới gần tốc độ đang đặt thì giữ; bộ phát tự về 1 thì đặt lại")
    func rateDeadband() {
        var controller = VideoSyncController()
        #expect(Self.rate(controller.decide(target: .playing(10.1), sample: Self.sample(10), now: 0)) == 1.05)
        #expect(controller.decide(target: .playing(10.099), sample: Self.sample(10, rate: 1.05), now: 0.25) == .hold)
        // AVPlayer gọi `play()` lại (chạy tiếp sau dừng): tốc độ thật về 1.
        #expect(
            Self.rate(controller.decide(target: .playing(10.099), sample: Self.sample(10, rate: 1), now: 0.5))
                == 1.05)
    }

    @Test("Hội tụ: mô phỏng bộ phát lệch 300 ms về dưới 10 ms, không tua, tốc độ luôn trong ±5%")
    func convergesWithoutSeeking() {
        var controller = VideoSyncController()
        var position = 9.7
        var rate = 1.0
        var target = 10.0
        var now = 0.0
        var seeks = 0
        for _ in 0..<400 {
            switch controller.decide(target: .playing(target), sample: Self.sample(position, rate: rate), now: now) {
            case .hold: break
            case .setRate(let value):
                #expect(value >= 0.95 && value <= 1.05)
                rate = value
            case .seek: seeks += 1
            }
            position += 0.25 * rate
            target += 0.25
            now += 0.25
        }
        #expect(seeks == 0)
        #expect(abs(target - position) < 0.010)
        #expect(rate == 1)
    }

    @Test("Lệch quá 500 ms hai lần liên tiếp thì tua; một lần đọc lạ không gây tua")
    func seekNeedsConfirmation() {
        var controller = VideoSyncController()
        let once = controller.decide(target: .playing(20), sample: Self.sample(10), now: 0)
        #expect(once != .seek(to: 20))
        #expect(controller.decide(target: .playing(10.25), sample: Self.sample(10.25), now: 0.25) != .seek(to: 10.25))
        _ = controller.decide(target: .playing(20.5), sample: Self.sample(10.5), now: 0.5)
        #expect(controller.decide(target: .playing(20.75), sample: Self.sample(10.75), now: 0.75) == .seek(to: 20.75))
        #expect(controller.seekCount == 1)
    }

    @Test("Đang tua thì giữ; sau tua học bù trễ cho lần sau")
    func seekLeadLearning() {
        var controller = VideoSyncController()
        _ = controller.decide(target: .playing(30), sample: Self.sample(10), now: 0)
        #expect(controller.decide(target: .playing(30.25), sample: Self.sample(10), now: 0.25) == .seek(to: 30.25))
        var seeking = Self.sample(10)
        seeking.seeking = true
        #expect(controller.decide(target: .playing(30.5), sample: seeking, now: 0.5) == .hold)
        // Tua xong chậm 0,2 giây: bù trễ học lên.
        _ = controller.decide(target: .playing(31), sample: Self.sample(30.8), now: 1)
        #expect(controller.seekLead > 0.05 && controller.seekLead <= 0.2)
    }

    @Test("Không tua liên tục: vẫn lệch lớn sau tua thì khoảng chờ tăng dần, trong lúc chờ chỉnh tốc độ")
    func seekBackoff() {
        var controller = VideoSyncController()
        var now = 0.0
        var seekTimes: [Double] = []
        // Bộ phát hỏng tua: luôn đứng ở 0 trong khi đích chạy.
        for step in 0..<400 {
            let target = 10 + Double(step) * 0.25
            let action = controller.decide(target: .playing(target), sample: Self.sample(0), now: now)
            if case .seek = action {
                seekTimes.append(now)
            }
            now += 0.25
        }
        #expect(seekTimes.count >= 3)
        #expect(seekTimes.count < 12)
        let gaps = zip(seekTimes.dropFirst(), seekTimes).map { $0 - $1 }
        #expect(gaps.allSatisfy { $0 >= 2 })
        #expect((gaps.last ?? 0) >= 16)
    }

    @Test("Không lặp: không tua quá cuối clip; lặp: tua quấn vòng")
    func seekClamp() {
        var once = VideoSyncController()
        _ = once.decide(target: .playing(9.7), sample: Self.sample(1, duration: 10), now: 0)
        #expect(once.decide(target: .playing(9.7), sample: Self.sample(1, duration: 10), now: 0.25) == .seek(to: 9.7))
        var loop = VideoSyncController()
        _ = loop.decide(target: .playing(6), sample: Self.sample(1, duration: 10, loop: true), now: 0)
        let action = loop.decide(target: .playing(6), sample: Self.sample(1, duration: 10, loop: true), now: 0.25)
        #expect(action == .seek(to: 6))
    }

    @Test("Mất đồng hồ, tạm dừng, bộ phát đứng giữa lúc chỉnh: trả tốc độ về 1 một lần rồi giữ")
    func releaseOnUnknown() {
        var controller = VideoSyncController()
        #expect(Self.rate(controller.decide(target: .playing(10.2), sample: Self.sample(10), now: 0)) == 1.05)
        #expect(controller.decide(target: .unknown, sample: Self.sample(10, rate: 1.05), now: 0.25) == .setRate(1))
        #expect(controller.decide(target: .unknown, sample: Self.sample(10), now: 0.5) == .hold)
        #expect(controller.decide(target: .paused, sample: Self.sample(10, rate: 0), now: 0.75) == .hold)
        #expect(controller.decide(target: .playing(10), sample: nil, now: 1) == .hold)
        // Gần cuối clip không lặp: không chỉnh.
        #expect(controller.decide(target: .playing(599.9), sample: Self.sample(599.8), now: 1.25) == .hold)
        // Số hỏng từ bộ phát.
        #expect(controller.decide(target: .playing(10), sample: Self.sample(.nan), now: 1.5) == .hold)
    }

    // MARK: - Sổ khớp

    @Test("Sổ khớp: một bộ cho mỗi playbackID, quên video rời màn, dùng mốc videoClock")
    func book() {
        var book = VideoSyncBook()
        let a = Self.video(id: "a")
        let b = Self.video(id: "b")
        let scene = RenderScene(
            revision: 1, canvasSize: .fullHD,
            layers: [
                RenderLayer(
                    kind: .clip, contentID: UUID(hashing: "a"),
                    items: [.video(a, frame: PixelRect(size: .fullHD), fit: .fit)]),
                RenderLayer(
                    kind: .background, contentID: UUID(hashing: "b"),
                    items: [
                        .video(b, frame: PixelRect(size: .fullHD), fit: .fill),
                        .video(a, frame: PixelRect(size: .fullHD), fit: .fit),
                    ]),
            ])
        let videos = VideoSyncBook.videos(in: [scene, scene])
        #expect(videos.map(\.playbackID) == [a.playbackID, b.playbackID])
        book.receive(
            NodeVideoClock(
                at: Self.start + 10, items: [NodeVideoClockItem(playbackID: a.playbackID, position: 9.7)]))
        let actions = book.step(
            videos: videos, samples: [a.playbackID: Self.sample(9.7), b.playbackID: Self.sample(9.7)],
            masterNow: Self.start + 10, now: 0)
        // a theo mốc (đúng chỗ), b theo startedAt (chậm 0,3 giây).
        #expect(actions[a.playbackID] == nil)
        #expect(actions[b.playbackID].flatMap(Self.rate) == 1.05)
        #expect(book.controllers.count == 2)
        _ = book.step(videos: [a], samples: [:], masterNow: Self.start + 11, now: 1)
        #expect(Set(book.controllers.keys) == [a.playbackID])
        #expect(book.anchors[b.playbackID] == nil)
    }

    @Test("Mốc của máy chủ: chỉ video trong cảnh đã phát, có vị trí, không tạm dừng; kèm mã lần tua")
    func masterAnchors() {
        let seek = VideoSeek(id: UUID(hashing: "seek"), offset: 5, at: Self.start + 3)
        let a = Self.video(seek: seek, id: "a")
        let paused = Self.video(pausedAt: 2, id: "p")
        let gone = Self.video(id: "g")
        let scene = RenderScene(
            revision: 1, canvasSize: .fullHD,
            layers: [
                RenderLayer(
                    kind: .clip, contentID: UUID(hashing: "a"),
                    items: [
                        .video(a, frame: PixelRect(size: .fullHD), fit: .fit),
                        .video(paused, frame: PixelRect(size: .fullHD), fit: .fit),
                    ])
            ])
        let publication = ScenePublication(program: scene, stage: RenderScene.empty(canvas: .fullHD))
        let positions = [a.playbackID: 7.5, paused.playbackID: 2, gone.playbackID: 1]
        let clock = NodeVideoClock.anchors(at: Self.start + 6, publication: publication, positions: positions)
        #expect(clock?.items == [NodeVideoClockItem(playbackID: a.playbackID, position: 7.5, seekID: seek.id)])
        #expect(NodeVideoClock.anchors(at: Self.start, publication: nil, positions: positions) == nil)
        #expect(NodeVideoClock.anchors(at: Self.start, publication: publication, positions: [:]) == nil)
    }
}
