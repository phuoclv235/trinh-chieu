import CoreModel
import Foundation
import Metal
import Testing

@testable import RenderEngine

/// N6 PR 2: ảnh thử là lớp đè theo vai, không đụng vai khác, tắt là giao lại cảnh mới nhất.
@Suite("Ảnh thử theo vai", .enabled(if: MTLCreateSystemDefaultDevice() != nil))
@MainActor
struct TestPatternEngineTests {
    @Test("Bật ảnh thử cho LED: LED hiện ảnh thử theo khung cảnh, màn nhắc không đổi; tắt là về cảnh mới nhất")
    func overrideAndRestore() throws {
        let engine = try RenderEngine(mediaLocator: NoMediaLocator())
        defer { engine.shutdown() }
        let canvas = PixelSize(width: 1280, height: 720)
        let stageScene = RenderScene(canvasSize: canvas, layers: [])
        engine.setScene(RenderScene(canvasSize: canvas, layers: []), for: .program)
        engine.setScene(stageScene, for: .stage)
        let stageRevision = engine.latestScene(for: .stage)?.revision

        engine.setTestPattern(TestPatternRequest(pattern: .grid, label: "LED"), for: .program)
        let shown = try #require(engine.latestScene(for: .program))
        #expect(shown.scene.layers.first?.contentID == TestPattern.grid.contentID)
        #expect(shown.scene.canvasSize == canvas)
        #expect(engine.latestScene(for: .stage)?.revision == stageRevision)

        // Đổi trang khi ảnh thử đang bật: ảnh thử giữ nguyên, không gửi lại.
        let page = RenderScene(
            canvasSize: canvas,
            layers: [RenderLayer(kind: .slide, contentID: UUID(), items: [])],
            transition: TransitionSpec(kind: .dissolve, duration: 0.5))
        engine.setScene(page, for: .program)
        #expect(engine.latestScene(for: .program)?.revision == shown.revision)

        engine.setTestPattern(nil, for: .program)
        let restored = try #require(engine.latestScene(for: .program))
        #expect(restored.scene.layers.map(\.contentID) == page.layers.map(\.contentID))
        #expect(restored.scene.transition == .cut)
        #expect(engine.testPattern(for: .program) == nil)
    }

    @Test("Chưa có cảnh nào: ảnh thử dùng khung 1920x1080; khung cố định thì theo khung đó")
    func canvasFallback() throws {
        let engine = try RenderEngine(mediaLocator: NoMediaLocator())
        defer { engine.shutdown() }
        engine.setTestPattern(TestPatternRequest(pattern: .border), for: .stage)
        #expect(engine.latestScene(for: .stage)?.scene.canvasSize == PixelSize(width: 1920, height: 1080))
        let fixed = PixelSize(width: 3840, height: 2160)
        engine.setTestPattern(TestPatternRequest(pattern: .colorBars, canvas: fixed), for: .stage)
        #expect(engine.latestScene(for: .stage)?.scene.canvasSize == fixed)
    }
}
