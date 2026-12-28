import Foundation
import Testing

@testable import CoreModel

/// Morph lớp trên LED (Phuoc chọn A 2026-12-28): lớp đổi chỗ, đổi cỡ thì trượt, co giãn ease in-out; kéo tay thì bám tay.
@Suite("Morph lớp trên LED")
struct LayerMorphTests {
    static let zoom = InputRef(id: InputSourceID("zoom-stage"))
    static let left = PixelRect(x: 0, y: 0, width: 960, height: 540)
    static let right = PixelRect(x: 960, y: 270, width: 480, height: 270)

    static func zoomLayer(_ frame: PixelRect, crop: UnitRect = UnitRect(x: 0, y: 0, width: 1, height: 1)) -> RenderLayer
    {
        var ref = zoom
        ref.crop = crop
        return RenderLayer(kind: .zoom, contentID: UUID(), items: [.input(ref, frame: frame, fit: .fill)])
    }

    @Test("Nhịp: Nhanh 0,35, Vừa 0,6, Chậm 1 giây; Tắt không morph; kéo tay bám trong 0,09 giây, chậm dần")
    func paces() {
        #expect(LayerMorphPace.fast.duration == 0.35)
        #expect(LayerMorphPace.medium.duration == 0.6)
        #expect(LayerMorphPace.slow.duration == 1)
        #expect(LayerMorph(pace: .off).motion == nil)
        #expect(LayerMorph(pace: .medium).motion?.duration == 0.6)
        #expect(LayerMorph(pace: .medium).motion?.curve == .easeInOut)
        let hand = LayerMorph(pace: .slow, followsHand: true).motion
        #expect(hand?.duration == LayerMorph.followDuration)
        #expect(hand?.curve == .easeOut)
        #expect(LayerMorph(duration: .nan).motion == nil)
    }

    @Test("Đường cong ease in-out: kẹp hai đầu, đối xứng, êm đầu và cuối; chậm dần đi ngay từ đầu")
    func curves() {
        let inOut = LayerMorph.Curve.easeInOut
        #expect(inOut.value(0) == 0)
        #expect(inOut.value(1) == 1)
        #expect(inOut.value(-1) == 0)
        #expect(inOut.value(.nan) == 1)
        #expect(abs(inOut.value(0.5) - 0.5) < 1e-9)
        #expect(abs(inOut.value(0.25) + inOut.value(0.75) - 1) < 1e-9)
        #expect(inOut.value(0.05) < 0.05)
        #expect(LayerMorph.Curve.easeOut.value(0.1) > 0.1)
    }

    @Test("Khối Zoom đổi chỗ, đổi cỡ (vùng cắt đổi theo dáng khối) thì morph; nguồn khác, màu khác, đứng yên thì không")
    func morphable() {
        let old = Self.zoomLayer(Self.left)
        #expect(LayerMorph.isMorphable(from: old, to: Self.zoomLayer(Self.right)))
        #expect(
            LayerMorph.isMorphable(
                from: old, to: Self.zoomLayer(Self.right, crop: UnitRect(x: 0.2, y: 0, width: 0.6, height: 1))))
        #expect(!LayerMorph.isMorphable(from: old, to: Self.zoomLayer(Self.left)))
        let other = RenderLayer(
            kind: .zoom, contentID: UUID(),
            items: [.input(InputRef(id: InputSourceID("camera-a")), frame: Self.right, fit: .fill)])
        #expect(!LayerMorph.isMorphable(from: old, to: other))
        let red = RenderLayer(kind: .overlay, contentID: UUID(), items: [.color(.black, frame: Self.left)])
        let white = RenderLayer(kind: .overlay, contentID: UUID(), items: [.color(.white, frame: Self.right)])
        #expect(!LayerMorph.isMorphable(from: red, to: white))
        var moved = Self.zoomLayer(Self.right)
        moved.motion = LayerMotion(kind: .dissolve, duration: 0.4)
        #expect(!LayerMorph.isMorphable(from: old, to: moved))
    }

    @Test("Ánh xạ: mục trong vùng bao cũ co giãn hai chiều riêng sang vùng bao mới")
    func mapping() {
        let content = PixelRect(x: 100, y: 100, width: 200, height: 100)
        let current = PixelRect(x: 0, y: 0, width: 400, height: 50)
        let item = PixelRect(x: 150, y: 150, width: 50, height: 50)
        let mapped = LayerMorph.map(item, from: content, to: current)
        #expect(mapped == PixelRect(x: 100, y: 25, width: 100, height: 25))
        #expect(LayerMorph.map(item, from: PixelRect(x: 0, y: 0, width: 0, height: 0), to: current) == item)
    }

    @Test("Lượt morph: đi từ chỗ cũ tới chỗ mới đúng thời lượng; đổi hướng giữa chừng đi tiếp từ chỗ đang đứng")
    func track() throws {
        let track = try #require(
            LayerMorphTrack(from: Self.left, to: Self.right, at: 10, morph: LayerMorph(pace: .medium)))
        #expect(track.rect(at: 10) == Self.left)
        #expect(track.rect(at: 10.6) == Self.right)
        #expect(!track.isDone(at: 10.59))
        #expect(track.isDone(at: 10.6))
        let middle = track.rect(at: 10.3)
        #expect(abs(middle.x - 480) < 1e-6)
        let back = try #require(track.retargeted(to: Self.left, at: 10.3, morph: LayerMorph(pace: .medium)))
        #expect(back.rect(at: 10.3).isClose(to: middle, tolerance: 1e-9))
        #expect(LayerMorphTrack(from: Self.left, to: Self.left, at: 0, morph: LayerMorph(pace: .medium)) == nil)
        #expect(LayerMorphTrack(from: Self.left, to: Self.right, at: 0, morph: nil) == nil)
        #expect(LayerMorphTrack(from: Self.left, to: Self.right, at: 0, morph: LayerMorph(pace: .off)) == nil)
    }

    @Test("Thiết lập: mặc định Vừa, chỉ ghi khi khác mặc định, giá trị lạ về Vừa; đang kéo không ghi ra JSON")
    func settingsCoding() throws {
        #expect(ShowSettings().layerMorph == .medium)
        var settings = ShowSettings()
        settings.placementDragging = true
        let plain = String(decoding: try JSONEncoder().encode(settings), as: UTF8.self)
        #expect(!plain.contains("layerMorph"))
        #expect(!plain.contains("placementDragging"))
        settings.layerMorph = .slow
        let decoded = try JSONDecoder().decode(ShowSettings.self, from: try JSONEncoder().encode(settings))
        #expect(decoded.layerMorph == .slow)
        #expect(!decoded.placementDragging)
        let odd = try JSONDecoder().decode(ShowSettings.self, from: Data(#"{"layerMorph":"zigzag"}"#.utf8))
        #expect(odd.layerMorph == .medium)
    }

    @Test("Cảnh cũ không có morph vẫn đọc được; cảnh có morph khứ hồi")
    func sceneCoding() throws {
        let old = try JSONDecoder().decode(
            RenderScene.self,
            from: try JSONEncoder().encode(RenderScene(canvasSize: PixelSize(width: 1920, height: 1080), layers: [])))
        #expect(old.morph == nil)
        let scene = RenderScene(
            canvasSize: PixelSize(width: 1920, height: 1080), layers: [], morph: LayerMorph(pace: .fast))
        #expect(try JSONDecoder().decode(RenderScene.self, from: try JSONEncoder().encode(scene)) == scene)
    }
}

@MainActor @Suite("Morph lớp trên LED: lõi trình chiếu")
struct LayerMorphControllerTests {
    @Test(
        "Màn LED và hình gửi Zoom mang morph theo thiết lập, màn hình nhắc thì không; đang kéo thì bám tay; Tắt thì nil"
    )
    func stampsScenes() {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.program.morph == LayerMorph(pace: .medium))
        #expect(harness.sink.outputs.last?.broadcast.morph == LayerMorph(pace: .medium))
        #expect(harness.sink.outputs.last?.stage.morph == nil)
        var settings = harness.controller.state.settings
        settings.placementDragging = true
        harness.controller.updateSettings(settings)
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 1))
        #expect(harness.program.morph?.followsHand == true)
        settings.placementDragging = false
        settings.layerMorph = .off
        harness.controller.updateSettings(settings)
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.program.morph == nil)
    }
}
