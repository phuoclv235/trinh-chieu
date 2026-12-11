import Foundation
import Testing

@testable import CoreModel

/// Tiếng video mờ dần khi video rời đầu ra chính (Phuoc báo 2026-12-11).
@Suite("VideoAudioFade: tiếng clip mờ dần khi xoá")
struct VideoAudioFadeTests {
    static let canvas = PixelSize(width: 1920, height: 1080)

    static func video(_ id: UUID = UUID()) -> RenderItem {
        let ref = VideoRef(
            media: MediaRef(id: "aaaaaaaaaaaa"), loop: false, muted: false, playbackID: id, startedAt: Date())
        return .video(ref, frame: PixelRect(size: canvas), fit: .fill)
    }

    @Test("Cắt: mờ tiếng mức tối thiểu 1,5 giây")
    func cutUsesMinimum() {
        #expect(VideoAudioFade.duration(for: .cut) == 1.5)
        #expect(VideoAudioFade.duration(for: TransitionSpec(kind: .cut, duration: 3)) == 1.5)
    }

    @Test("Mờ chéo: ngắn hơn tối thiểu thì tối thiểu, dài hơn thì theo hình, kẹp tối đa 4 giây")
    func dissolveFollowsVisual() {
        #expect(VideoAudioFade.duration(for: TransitionSpec(kind: .dissolve, duration: 0.5)) == 1.5)
        #expect(VideoAudioFade.duration(for: TransitionSpec(kind: .dissolve, duration: 2.5)) == 2.5)
        #expect(VideoAudioFade.duration(for: TransitionSpec(kind: .dissolve, duration: 9)) == 4)
        #expect(VideoAudioFade.duration(for: TransitionSpec(kind: .dissolve, duration: .nan)) == 1.5)
        #expect(VideoAudioFade.duration(for: TransitionSpec(kind: .dissolve, duration: .infinity)) == 1.5)
    }

    @Test("Âm lượng: 1 lúc đầu, giảm dần đều, 0 khi hết; giá trị hỏng là 0")
    func gainCurve() {
        #expect(VideoAudioFade.gain(elapsed: 0, duration: 1.5) == 1)
        #expect(VideoAudioFade.gain(elapsed: -1, duration: 1.5) == 1)
        #expect(VideoAudioFade.gain(elapsed: 0.75, duration: 1.5) == 0.25)
        #expect(VideoAudioFade.gain(elapsed: 1.5, duration: 1.5) == 0)
        #expect(VideoAudioFade.gain(elapsed: 9, duration: 1.5) == 0)
        #expect(VideoAudioFade.gain(elapsed: 1, duration: 0) == 0)
        #expect(VideoAudioFade.gain(elapsed: .nan, duration: 1.5) == 0)
        #expect(VideoAudioFade.gain(elapsed: 1, duration: .nan) == 0)
        var previous: Float = 1
        for step in 1...30 {
            let value = VideoAudioFade.gain(elapsed: Double(step) * 0.05, duration: 1.5)
            #expect(value < previous)
            previous = value
        }
    }

    @Test("Mã lần phát: mọi video ở mọi lớp, bỏ qua mục khác")
    func playbackIDs() {
        let background = UUID()
        let clip = UUID()
        let scene = RenderScene(
            canvasSize: Self.canvas,
            layers: [
                RenderLayer(kind: .background, contentID: UUID(), items: [Self.video(background)]),
                RenderLayer(
                    kind: .slide, contentID: UUID(), items: [.color(.black, frame: PixelRect(size: Self.canvas))]),
                RenderLayer(kind: .clip, contentID: UUID(), items: [Self.video(clip)]),
            ])
        #expect(VideoAudioFade.playbackIDs(in: scene) == [background, clip])
        #expect(VideoAudioFade.playbackIDs(in: .empty(canvas: Self.canvas)).isEmpty)
    }
}
