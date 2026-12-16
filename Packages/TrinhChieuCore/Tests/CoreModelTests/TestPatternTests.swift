import Foundation
import Testing

@testable import CoreModel

@Suite("TestPattern: ảnh thử cho đầu ra (N6)")
struct TestPatternTests {
    static let canvases = [
        PixelSize(width: 1920, height: 1080), PixelSize(width: 3840, height: 2160), PixelSize(width: 1280, height: 720),
        PixelSize(width: 2560, height: 768),
    ]

    private static func frames(_ scene: RenderScene) -> [PixelRect] {
        scene.layers.flatMap(\.items).compactMap { item in
            switch item {
            case .color(_, let frame), .text(_, let frame): frame
            default: nil
            }
        }
    }

    @Test("Mọi kiểu ở mọi cỡ: một lớp nền, mọi ô nằm trong khung vẽ, cỡ cảnh đúng cỡ đầu ra")
    func insideCanvas() {
        for canvas in Self.canvases {
            for pattern in TestPattern.allCases {
                let scene = pattern.scene(canvas: canvas, label: "Màn LED", viewingArea: .hallLED)
                #expect(scene.canvasSize == canvas)
                #expect(scene.layers.count == 1)
                #expect(scene.layers.first?.kind == .background)
                for frame in Self.frames(scene) {
                    #expect(frame.x >= -1 && frame.y >= -1, "\(pattern) \(canvas)")
                    #expect(frame.x + frame.width <= canvas.width + 1, "\(pattern) \(canvas)")
                    #expect(frame.y + frame.height <= canvas.height + 1, "\(pattern) \(canvas)")
                    #expect(frame.width > 0 && frame.height > 0)
                }
            }
        }
    }

    @Test("Mã nội dung khác nhau theo kiểu và cố định giữa các lần gọi")
    func contentIDs() {
        let ids = TestPattern.allCases.map(\.contentID)
        #expect(Set(ids).count == ids.count)
        #expect(!ids.contains(RenderScene.emptyContentID))
        #expect(TestPattern.grid.contentID == TestPattern.grid.contentID)
    }

    @Test("Dải màu: tám dải phủ kín bề ngang không hở, thang xám từ đen tới trắng")
    func colorBars() {
        let canvas = PixelSize(width: 1919, height: 1080)
        let scene = TestPattern.colorBars.scene(canvas: canvas)
        let colors = scene.layers[0].items.compactMap { item -> (RGBA, PixelRect)? in
            if case .color(let color, let frame) = item { return (color, frame) }
            return nil
        }
        let bars = colors.prefix(TestPattern.barColors.count)
        #expect(bars.map(\.0) == TestPattern.barColors)
        var x = 0.0
        for (_, frame) in bars {
            #expect(frame.x == x)
            x = frame.x + frame.width
        }
        #expect(x == canvas.width)
        let ramp = colors.dropFirst(TestPattern.barColors.count).prefix(TestPattern.grayStepCount)
        #expect(ramp.first?.0 == .black)
        #expect(ramp.last?.0 == .white)
    }

    @Test("Vùng dễ bị khuất chỉ hiện khi màn có vùng xem chính, và nằm đúng phần đáy")
    func hiddenBand() {
        let canvas = PixelSize(width: 3840, height: 2160)
        let texts: (RenderScene) -> [String] = { scene in
            scene.layers[0].items.compactMap { item in
                if case .text(let block, _) = item { return block.string }
                return nil
            }
        }
        let full = TestPattern.grid.scene(canvas: canvas, label: "LED")
        #expect(!texts(full).contains("Vùng dễ bị khuất"))
        let hall = TestPattern.grid.scene(canvas: canvas, label: "LED", viewingArea: .hallLED)
        #expect(texts(hall).contains("Vùng dễ bị khuất"))
        let band = hall.layers[0].items.first { item in
            if case .text(let block, _) = item { return block.string == "Vùng dễ bị khuất" }
            return false
        }
        if case .text(_, let frame)? = band {
            #expect(abs(frame.y - canvas.height * 5 / 6) <= 1)
            #expect(abs(frame.y + frame.height - canvas.height) <= 1)
        } else {
            Issue.record("Thiếu dải vùng khuất")
        }
        // Toàn trắng: không chữ, không dải, để soi điểm chết.
        let white = TestPattern.white.scene(canvas: canvas, label: "LED", viewingArea: .hallLED)
        #expect(white.layers[0].items == [.color(.white, frame: PixelRect(size: canvas))])
    }

    @Test("Nhãn giữa màn có tên đầu ra, cỡ khung vẽ và tên ảnh thử; tên rỗng thì bỏ")
    func caption() {
        let scene = TestPattern.border.scene(canvas: PixelSize(width: 1920, height: 1080), label: "  Màn nhắc ")
        let strings = scene.layers[0].items.compactMap { item -> String? in
            if case .text(let block, _) = item { return block.string }
            return nil
        }
        #expect(strings.contains("Màn nhắc\n1920×1080\nViền khung"))
        let unnamed = TestPattern.border.scene(canvas: PixelSize(width: 1920, height: 1080))
        #expect(
            unnamed.layers[0].items.contains { item in
                if case .text(let block, _) = item { return block.string == "1920×1080\nViền khung" }
                return false
            })
    }

    @Test("Cỡ khung vẽ hỏng (0 hay âm) vẫn cho cảnh hợp lệ, không sập")
    func degenerateCanvas() {
        for pattern in TestPattern.allCases {
            let scene = pattern.scene(canvas: PixelSize(width: 0, height: -5))
            #expect(scene.canvasSize.width >= 1 && scene.canvasSize.height >= 1)
        }
        #expect(TestPattern.lineWidth(for: PixelSize(width: 1920, height: 1080)) == 2)
        #expect(TestPattern.lineWidth(for: PixelSize(width: 3840, height: 2160)) == 4)
        #expect(TestPattern.lineWidth(for: PixelSize(width: 100, height: 100)) == 1)
    }
}
