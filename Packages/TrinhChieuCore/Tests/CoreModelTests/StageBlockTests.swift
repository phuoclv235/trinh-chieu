import Foundation
import Testing

@testable import CoreModel

/// Khối màn nhắc trong Cảnh đầu ra (TB.7): tệp, phép soạn, dựng màn nhắc.
@Suite("OutputLook: khối màn nhắc")
struct StageBlockDocumentTests {
    static func look(_ blocks: [StageBlockRegion] = []) -> OutputLook {
        var look = OutputLook.fullScreen(canvas: .fullHD)
        look.id = UUID(hashing: "test:stage-look")
        look.name = "Màn nhắc thử"
        look.builtIn = false
        look.stageBlocks = blocks
        return look
    }

    @Test("Không có khối: không ghi trường; tệp cũ đọc ra rỗng; khứ hồi đủ khối")
    func coding() throws {
        let plain = Self.look()
        let data = try DocumentCoding.encode(plain)
        #expect(!String(decoding: data, as: UTF8.self).contains("stageBlocks"))
        #expect(try DocumentCoding.decode(OutputLook.self, from: data).stageBlocks.isEmpty)

        let full = Self.look(StageBlockRegion.defaultSet())
        let again = try DocumentCoding.decode(OutputLook.self, from: try DocumentCoding.encode(full))
        #expect(again == full)
        #expect(again.stageBlocks.count == 6)
    }

    @Test("Phần tử lạ, khối current, khối trùng, cỡ không phải số, khung ngoài khung vẽ: bỏ hoặc sửa riêng")
    func lenientDecoding() throws {
        var json = String(decoding: try DocumentCoding.encode(Self.look()), as: UTF8.self)
        let a = UUID(hashing: "a").uuidString
        let b = UUID(hashing: "b").uuidString
        let c = UUID(hashing: "c").uuidString
        let d = UUID(hashing: "d").uuidString
        let blocks = """
            "stageBlocks": [
              {"id": "\(a)", "block": "next", "frame": [0.5, 0.5, 0.9, 0.9], "scale": 9},
              {"id": "\(b)", "block": "lyrics", "frame": [0, 0, 1, 1]},
              {"id": "\(c)", "block": "current", "frame": [0, 0, 1, 1]},
              {"id": "\(d)", "block": "next", "frame": [0, 0, 1, 1]},
              {"id": "\(b)", "block": "notes", "frame": [0, 0, 1, 0.1], "scale": "to"},
              42
            ],
            """
        json = json.replacingOccurrences(of: "{", with: "{" + blocks, options: [], range: json.range(of: "{"))
        let look = try DocumentCoding.decode(OutputLook.self, from: Data(json.utf8))
        #expect(look.stageBlocks.map(\.block) == [.next, .notes])
        let next = try #require(look.stageBlocks.first)
        #expect(next.frame.isClamped && next.scale == 2)
        #expect(look.stageBlocks.last?.scale == nil)
        #expect(look.regions == Self.look().regions)
    }

    @Test("Soạn: thêm (mỗi loại một), bộ mặc định, dời, ẩn, cỡ, xoá; Cảnh dựng sẵn không sửa được")
    func editing() throws {
        var look = Self.look()
        let next = try #require(LookEditing.addStageBlock(.next, to: &look))
        #expect(LookEditing.addStageBlock(.next, to: &look) == nil)
        #expect(LookEditing.addStageBlock(.current, to: &look) == nil)
        #expect(LookEditing.missingStageBlocks(in: look).contains(.countdown))
        #expect(LookEditing.addDefaultStageBlocks(to: &look) == 5)
        #expect(LookEditing.missingStageBlocks(in: look).isEmpty)
        #expect(
            LookEditing.setStageBlockFrame(UnitRect(x: 0.8, y: 0.8, width: 0.5, height: 0.5), of: next.id, in: &look))
        #expect(look.stageBlocks.first { $0.id == next.id }?.frame.isClamped == true)
        #expect(LookEditing.setStageBlockVisible(false, of: next.id, in: &look))
        #expect(LookEditing.setStageBlockScale(.nan, of: next.id, in: &look))
        #expect(look.stageBlocks.first { $0.id == next.id }?.scale == nil)
        #expect(LookEditing.removeStageBlock(next.id, from: &look))
        #expect(!LookEditing.removeStageBlock(next.id, from: &look))

        var builtIn = OutputLook.fullScreen(canvas: .fullHD)
        builtIn.builtIn = true
        #expect(LookEditing.addStageBlock(.next, to: &builtIn) == nil)
        #expect(LookEditing.addDefaultStageBlocks(to: &builtIn) == 0)
        #expect(LookEditing.missingStageBlocks(in: Self.look()).isEmpty)
    }
}

@MainActor @Suite("SceneResolver: khối màn nhắc theo Cảnh")
struct StageBlockSceneTests {
    static let nextFrame = UnitRect(x: 0.55, y: 0.1, width: 0.4, height: 0.3)
    static let notesFrame = UnitRect(x: 0.55, y: 0.5, width: 0.4, height: 0.2)

    static func harness(blocks: [StageBlockRegion]) -> (ResolverHarness, OutputLook) {
        let harness = ResolverHarness()
        let look = StageBlockDocumentTests.look(blocks)
        harness.library.provider.looks[look.id] = look
        return (harness, look)
    }

    static func texts(_ scene: RenderScene) -> [PixelRect: String] {
        var result: [PixelRect: String] = [:]
        for layer in scene.layers {
            for case .text(let block, let frame) in layer.items {
                result[frame] = block.string
            }
        }
        return result
    }

    @Test("Trang kế và ghi chú dựng vào khung của khối; khối không có vùng thì không hiện")
    func blocksAtTheirFrames() {
        let (harness, look) = Self.harness(blocks: [
            StageBlockRegion(block: .next, frame: Self.nextFrame),
            StageBlockRegion(block: .notes, frame: Self.notesFrame),
        ])
        harness.controller.send(.setLook(.stage, lookID: look.id))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let texts = Self.texts(harness.stage)
        let canvas = harness.stage.canvasSize
        #expect(texts[Self.notesFrame.pixelRect(in: canvas)] == "Chậm lại")
        #expect(texts[Self.nextFrame.pixelRect(in: canvas)] != nil)
        // Không có khối Giờ, Tiêu đề: không hiện.
        let defaultClock = StageLayout.Region.clock.frame
        #expect(texts[defaultClock] == nil)
        #expect(!texts.values.contains { $0.contains(harness.library.song.title) })
    }

    @Test("Lời nhắn màn nhắc luôn hiện ở chỗ mặc định, dù Cảnh chỉ có một khối")
    func messageAlwaysShown() {
        let (harness, look) = Self.harness(blocks: [StageBlockRegion(block: .notes, frame: Self.notesFrame)])
        harness.controller.send(.setLook(.stage, lookID: look.id))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setStageMessage("Còn 5 phút"))
        #expect(Self.texts(harness.stage).values.contains("Còn 5 phút"))
    }

    @Test("Cùng Cảnh lên LED: không thấy khối màn nhắc, LED y như Cảnh không có khối")
    func ledIgnoresBlocks() {
        let (harness, look) = Self.harness(blocks: StageBlockRegion.defaultSet())
        var plain = look
        plain.stageBlocks = []
        let (other, _) = Self.harness(blocks: [])
        other.library.provider.looks[plain.id] = plain
        for item in [harness, other] {
            item.controller.send(.setLook(.program, lookID: look.id))
            item.controller.send(.goLive(item.library.songSource, slideIndex: 0))
        }
        #expect(harness.program == other.program)
    }

    @Test("Khối ẩn ở Cài đặt › Màn hình nhắc vẫn ẩn; khối tắt trong Cảnh không hiện")
    func hiddenBlocks() {
        let (harness, look) = Self.harness(blocks: [
            StageBlockRegion(block: .notes, frame: Self.notesFrame),
            StageBlockRegion(block: .next, frame: Self.nextFrame, visible: false),
        ])
        harness.controller.updateSettings(ShowSettings(stage: StageDisplayOptions(hidden: [.notes])))
        harness.controller.send(.setLook(.stage, lookID: look.id))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let canvas = harness.stage.canvasSize
        let texts = Self.texts(harness.stage)
        #expect(texts[Self.notesFrame.pixelRect(in: canvas)] == nil)
        #expect(texts[Self.nextFrame.pixelRect(in: canvas)] == nil)
    }
}
