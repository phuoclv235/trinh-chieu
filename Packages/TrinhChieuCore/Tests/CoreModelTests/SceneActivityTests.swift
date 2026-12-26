import CorruptCorpus
import Foundation
import Testing

@testable import CoreModel

/// Dựng cảnh nhỏ cho test T1.16 và TR.7.
private enum ActivityKit {
    static let canvas = PixelSize.fullHD
    static let full = PixelRect(size: canvas)

    static func text(_ string: String = "Ha-lê-lu-gia") -> RenderItem {
        let style = ResolvedTextStyle(TextStyle(fontWeight: 600, fontSize: 72, shadow: TextShadow.none))
        let block = TextBlock(string: string, style: style, autoFit: AutoFit(mode: .shrink, minScale: 0.6))
        return .text(block, frame: full)
    }

    static var video: RenderItem {
        let ref = VideoRef(
            media: MediaRef(id: "99aa88bb77cc"), loop: true, muted: true, playbackID: fixedID(7),
            startedAt: Date(timeIntervalSince1970: 0))
        return .video(ref, frame: full, fit: .fill)
    }

    static var input: RenderItem {
        .input(InputRef(id: InputSourceID(rawValue: "zoom-window")), frame: full, fit: .fit)
    }

    static func scene(_ items: [RenderItem], transition: TransitionSpec = .cut) -> RenderScene {
        let background = RenderLayer(kind: .background, contentID: fixedID(1), items: [.color(.black, frame: full)])
        let slide = RenderLayer(kind: .slide, contentID: fixedID(2), items: items)
        return RenderScene(canvasSize: canvas, layers: [background, slide], transition: transition)
    }

    static let dissolve = TransitionSpec(kind: .dissolve, duration: 0.5)
}

@Suite("SceneActivity: cảnh đứng yên hay đang đổi (T1.16)")
struct SceneActivityTests {
    typealias Context = SceneActivity.Context

    @Test("Chỉ có màu, ảnh, chữ thường, đã qua chuyển cảnh: đứng yên")
    func plainSceneIsStatic() {
        let image = RenderItem.image(MediaRef(id: "0f1e2d3c4b5a"), frame: ActivityKit.full, fit: .fit)
        let scene = ActivityKit.scene([image, ActivityKit.text()], transition: ActivityKit.dissolve)
        #expect(SceneActivity.isStatic(scene: scene, context: Context(sinceSceneChange: 0.5)))
        #expect(SceneActivity.reasons(scene: scene, context: Context(sinceSceneChange: 10)).isEmpty)
        let empty = RenderScene.empty(canvas: ActivityKit.canvas)
        #expect(SceneActivity.isStatic(scene: empty, context: Context(sinceSceneChange: 0)))
    }

    @Test("L21: chuyển động riêng của lớp và hiệu ứng chữ chưa xong thì cảnh cắt vẫn chưa đứng yên")
    func layerMotionKeepsSceneMoving() {
        var scene = ActivityKit.scene([ActivityKit.text()])
        scene.layers[1].motion = LayerMotion(kind: .rise, duration: 0.5)
        #expect(SceneActivity.reasons(scene: scene, context: Context(sinceSceneChange: 0.2)) == [.transition])
        #expect(SceneActivity.isStatic(scene: scene, context: Context(sinceSceneChange: 0.6)))
        scene.layers[1].motion = nil
        scene.layers[1].textMotion = TextMotion(kind: .sweep, pace: .normal)
        #expect(SceneActivity.reasons(scene: scene, context: Context(sinceSceneChange: 0.6)) == [.transition])
        #expect(SceneActivity.isStatic(scene: scene, context: Context(sinceSceneChange: 5)))
    }

    @Test("Mỗi lý do riêng lẻ làm cảnh không đứng yên")
    func eachReason() {
        let settled = Context(sinceSceneChange: 5)
        #expect(SceneActivity.reasons(scene: ActivityKit.scene([ActivityKit.video]), context: settled) == [.video])
        #expect(SceneActivity.reasons(scene: ActivityKit.scene([ActivityKit.input]), context: settled) == [.input])
        let dissolving = ActivityKit.scene([ActivityKit.text()], transition: ActivityKit.dissolve)
        #expect(SceneActivity.reasons(scene: dissolving, context: Context(sinceSceneChange: 0.2)) == [.transition])
        let plain = ActivityKit.scene([ActivityKit.text()])
        #expect(
            SceneActivity.reasons(scene: plain, context: Context(sinceSceneChange: 5, timeTextRefresh: .second))
                == [.timeText])
        #expect(
            SceneActivity.reasons(scene: plain, context: Context(sinceSceneChange: 5, timeTextRefresh: .minute))
                == [.timeText])
        let captioned = Context(sinceSceneChange: 5, captionsLive: true)
        #expect(SceneActivity.reasons(scene: plain, context: captioned) == [.captions])
    }

    @Test("Mọi tổ hợp lý do: đủ cả, không thừa; chuyển động chỉ gồm video, nguồn vào, chuyển cảnh")
    func combinations() {
        for mask in 0..<32 {
            let wantVideo = mask & 1 != 0
            let wantInput = mask & 2 != 0
            let wantTransition = mask & 4 != 0
            let wantTime = mask & 8 != 0
            let wantCaptions = mask & 16 != 0
            var items = [ActivityKit.text()]
            if wantVideo { items.append(ActivityKit.video) }
            if wantInput { items.append(ActivityKit.input) }
            let scene = ActivityKit.scene(items, transition: wantTransition ? ActivityKit.dissolve : .cut)
            let context = Context(
                sinceSceneChange: 0.1, timeTextRefresh: wantTime ? .second : nil, captionsLive: wantCaptions)
            var expected: Set<SceneActivity.Reason> = []
            if wantVideo { expected.insert(.video) }
            if wantInput { expected.insert(.input) }
            if wantTransition { expected.insert(.transition) }
            if wantTime { expected.insert(.timeText) }
            if wantCaptions { expected.insert(.captions) }
            let reasons = SceneActivity.reasons(scene: scene, context: context)
            #expect(reasons == expected, "mask \(mask)")
            #expect(SceneActivity.isStatic(scene: scene, context: context) == expected.isEmpty, "mask \(mask)")
            #expect(SceneActivity.hasMotion(reasons) == (wantVideo || wantInput || wantTransition), "mask \(mask)")
        }
    }

    @Test("Chuyển cảnh: đúng biên thời lượng; cắt, thời lượng 0, âm, vô hạn, NaN không bao giờ kẹt ở trạng thái đổi")
    func transitionEdges() {
        let dissolve = ActivityKit.dissolve
        #expect(SceneActivity.transitionRunning(dissolve, since: 0))
        #expect(SceneActivity.transitionRunning(dissolve, since: -3))
        #expect(SceneActivity.transitionRunning(dissolve, since: 0.499))
        #expect(!SceneActivity.transitionRunning(dissolve, since: 0.5))
        #expect(!SceneActivity.transitionRunning(dissolve, since: .infinity))
        #expect(!SceneActivity.transitionRunning(dissolve, since: .nan))
        #expect(!SceneActivity.transitionRunning(.cut, since: 0))
        for duration in [0, -1, Double.infinity, Double.nan] {
            #expect(!SceneActivity.transitionRunning(TransitionSpec(kind: .dissolve, duration: duration), since: 0))
        }
    }

    @Test("Nhịp chữ động lấy từ chuỗi nguồn: nhanh nhất thắng, thẻ không theo thời gian không tính")
    func timeTextRefresh() {
        #expect(SceneActivity.timeTextRefresh(in: ["Chúa Nhật", "{{item}} và {{next}}"]) == nil)
        #expect(SceneActivity.timeTextRefresh(in: ["Bây giờ {{clock}}"]) == .minute)
        #expect(SceneActivity.timeTextRefresh(in: ["{{clock}}", "Còn {{countdown}}"]) == .second)
        #expect(SceneActivity.timeTextRefresh(in: ["{{clock:HH:mm:ss}}"]) == .second)
        #expect(SceneActivity.timeTextRefresh(in: [String]()) == nil)
        #expect(SceneActivity.timeTextRefresh(in: ["\\{{clock}}"]) == nil)
    }

    /// Hình thấy được của một cảnh ở thời điểm `time` theo các đặc điểm của nó: mô hình độc lập với hàm được thử,
    /// chỉ dựa trên nghĩa của từng thứ (video 30 khung mỗi giây, hoà tan theo thời lượng, chữ động theo giây, phút).
    private struct Features {
        var video: Bool
        var input: Bool
        var transition: TransitionSpec
        var sinceSceneChange: Double
        var template: String
        var captions: Bool

        func appearance(at time: Double) -> [Double] {
            let since = sinceSceneChange + time
            var progress = 1.0
            if transition.kind != .cut, transition.duration.isFinite, transition.duration > 0 {
                progress = min(1, max(0, since) / transition.duration)
            }
            var clock = 0.0
            if template.contains("{{clock:HH:mm:ss}}") || template.contains("{{countdown}}") {
                clock = time.rounded(.down)
            } else if template.contains("{{clock}}") {
                clock = (time / 60).rounded(.down)
            }
            return [
                video ? (time * 30).rounded(.down) : 0,
                input ? (time * 30).rounded(.down) : 0,
                progress,
                clock,
                captions ? (time * 3).rounded(.down) : 0,
            ]
        }
    }

    @Test("1.000 cảnh ngẫu nhiên có hạt giống: hàm nói đứng yên thì hình trong giây kế tiếp không đổi")
    func randomScenesNeverFalselyStatic() {
        var random = SeededRandom(seed: 0x7431_3136)
        let templates = ["Lời bài hát", "{{item}}", "{{clock}}", "{{clock:HH:mm:ss}}", "Còn {{countdown}}", ""]
        let durations = [0, 0.35, 1, 2, Double.infinity, Double.nan]
        var staticCount = 0
        for index in 0..<1_000 {
            let features = Features(
                video: random.next(below: 4) == 0,
                input: random.next(below: 6) == 0,
                transition: TransitionSpec(
                    kind: random.next(below: 2) == 0 ? .cut : .dissolve,
                    duration: durations[Int(random.next(below: UInt64(durations.count)))]),
                sinceSceneChange: Double(random.next(below: 3_000)) / 1_000,
                template: templates[Int(random.next(below: UInt64(templates.count)))],
                captions: random.next(below: 8) == 0)
            var items = [ActivityKit.text(features.template)]
            if features.video { items.append(ActivityKit.video) }
            if features.input { items.append(ActivityKit.input) }
            let scene = ActivityKit.scene(items, transition: features.transition)
            let context = Context(
                sinceSceneChange: features.sinceSceneChange,
                timeTextRefresh: SceneActivity.timeTextRefresh(in: [features.template]),
                captionsLive: features.captions)
            guard SceneActivity.isStatic(scene: scene, context: context) else { continue }
            staticCount += 1
            // Giờ bắt đầu ngẫu nhiên trong hai phút để có lúc đi qua ranh giới phút.
            let start = Double(random.next(below: 120_000)) / 1_000
            for step in 1...60 {
                let later = start + Double(step) / 60
                #expect(
                    features.appearance(at: start) == features.appearance(at: later),
                    "cảnh \(index): \(features)")
            }
        }
        // Đủ cảnh đứng yên để phép thử có nghĩa.
        #expect(staticCount > 100)
    }
}

@Suite("BroadcastPacing: nhịp của Cửa sổ phát (TR.7 B2)")
struct BroadcastPacingTests {
    @Test("Tự động: chuyển động 30, chỉ chữ 15; lên ngay, xuống sau 1 giây yên")
    func automatic() {
        var pacing = BroadcastPacing()
        #expect(pacing.framesPerSecond(reasons: [], now: 0) == 15)
        #expect(pacing.framesPerSecond(reasons: [.timeText, .captions], now: 0.1) == 15)
        #expect(pacing.framesPerSecond(reasons: [.video], now: 1) == 30)
        #expect(pacing.framesPerSecond(reasons: [], now: 1.5) == 30)
        #expect(pacing.framesPerSecond(reasons: [.timeText], now: 1.99) == 30)
        #expect(pacing.framesPerSecond(reasons: [], now: 2) == 15)
        #expect(pacing.framesPerSecond(reasons: [.transition], now: 3) == 30)
        #expect(pacing.framesPerSecond(reasons: [.input], now: 3.5) == 30)
        #expect(pacing.framesPerSecond(reasons: [], now: 4.6) == 15)
    }

    @Test("Đồng hồ lùi (đổi máy, khởi động lại) thì không kẹt ở nhịp cao")
    func clockGoingBack() {
        var pacing = BroadcastPacing()
        #expect(pacing.framesPerSecond(reasons: [.video], now: 100) == 30)
        #expect(pacing.framesPerSecond(reasons: [], now: 5) == 15)
    }

    @Test("Chế độ cố định và theo màn; không vượt tần số màn")
    func fixedModes() {
        var full = BroadcastPacing(mode: .full)
        #expect(full.framesPerSecond(reasons: [], now: 0) == 60)
        #expect(full.framesPerSecond(reasons: [], now: 0, displayHz: 120) == 120)
        var thirty = BroadcastPacing(mode: .fixed30)
        #expect(thirty.framesPerSecond(reasons: [.video], now: 0) == 30)
        #expect(thirty.framesPerSecond(reasons: [], now: 0, displayHz: 24) == 24)
        var fifteen = BroadcastPacing(mode: .fixed15)
        #expect(fifteen.framesPerSecond(reasons: [.video], now: 0) == 15)
    }

    @Test("Bước nhịp màn: ước của tần số màn khi có ước gần, nhịp ra không vượt nhịp xin, không tụt xa")
    func strides() {
        #expect(BroadcastPacing.vsyncStride(framesPerSecond: 30, displayHz: 60) == 2)
        #expect(BroadcastPacing.vsyncStride(framesPerSecond: 15, displayHz: 60) == 4)
        #expect(BroadcastPacing.vsyncStride(framesPerSecond: 30, displayHz: 50) == 2)
        #expect(BroadcastPacing.vsyncStride(framesPerSecond: 30, displayHz: 144) == 6)
        #expect(BroadcastPacing.vsyncStride(framesPerSecond: 0, displayHz: 0) == 1)
        // L20: màn có tần số không có ước gần vẫn ra gần số khung xin, không còn 1 khung mỗi giây.
        #expect(BroadcastPacing.vsyncStride(framesPerSecond: 30, displayHz: 59) == 2)
        #expect(BroadcastPacing.vsyncStride(framesPerSecond: 30, displayHz: 119) == 4)
        #expect(BroadcastPacing.vsyncStride(framesPerSecond: 30, displayHz: 165) == 6)
        for hz in [24, 25, 30, 48, 50, 59, 60, 75, 90, 100, 120, 144, 165, 240] {
            for fps in [1, 15, 24, 30, 60, 120, 1_000] {
                let step = BroadcastPacing.vsyncStride(framesPerSecond: fps, displayHz: hz)
                let want = max(1, min(fps, hz))
                let base = (hz + want - 1) / want
                #expect(Double(hz) / Double(step) <= Double(want), "\(hz) Hz, \(fps)")
                #expect(step >= base && step <= base + base / 2, "\(hz) Hz, \(fps)")
                #expect(hz % step == 0 || step == base, "\(hz) Hz, \(fps)")
            }
        }
    }
}

@Suite("MeetingLoad: cờ đang dưới tải họp (TR.7 B6)")
struct MeetingLoadTests {
    @Test("Bật khi có phần mềm họp và hình đang đi sang nó; thiếu một trong hai thì tắt")
    func activation() {
        let running: [String?] = ["com.apple.Safari", nil, "us.zoom.xos", "com.google.Chrome"]
        let sharing = MeetingLoad(runningBundleIDs: running, broadcastWindowOpen: true, virtualCameraInUse: false)
        #expect(sharing.isActive)
        #expect(sharing.meetingApps == ["us.zoom.xos"])
        #expect(MeetingLoad(runningBundleIDs: running, broadcastWindowOpen: false, virtualCameraInUse: true).isActive)
        #expect(!MeetingLoad(runningBundleIDs: running, broadcastWindowOpen: false, virtualCameraInUse: false).isActive)
        let noMeeting: [String?] = ["com.google.Chrome", nil]
        #expect(!MeetingLoad(runningBundleIDs: noMeeting, broadcastWindowOpen: true, virtualCameraInUse: true).isActive)
        #expect(!MeetingLoad().isActive)
    }

    @Test("Nhận Teams, Webex; mã gói phân biệt hoa thường như macOS")
    func knownApps() {
        let running: [String?] = ["com.microsoft.teams2", "Cisco-Systems.Spark", "US.ZOOM.XOS"]
        let load = MeetingLoad(runningBundleIDs: running, broadcastWindowOpen: true, virtualCameraInUse: false)
        #expect(load.meetingApps == ["com.microsoft.teams2", "Cisco-Systems.Spark"])
    }

    @Test("Trong phòng Zoom qua Cầu nối thì bật, dù app Zoom không chạy và không chia sẻ cửa sổ")
    func inAppMeeting() {
        let none: [String?] = ["com.google.Chrome"]
        let bridge = MeetingLoad(
            runningBundleIDs: none, broadcastWindowOpen: false, virtualCameraInUse: false, inAppMeeting: true)
        #expect(bridge.isActive)
        #expect(bridge.hasMeeting)
        #expect(bridge.meetingApps.isEmpty)
        let zoomOnly = MeetingLoad(
            runningBundleIDs: ["us.zoom.xos"], broadcastWindowOpen: false, virtualCameraInUse: false)
        #expect(zoomOnly.hasMeeting)
        #expect(!zoomOnly.isActive)
        #expect(!MeetingLoad().hasMeeting)
    }
}
