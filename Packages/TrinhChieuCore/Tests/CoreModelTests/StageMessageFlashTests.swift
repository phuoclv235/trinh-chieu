import Foundation
import Testing

@testable import CoreModel

/// Lời nhắn màn hình nhắc nhấp nháy (Phuoc 2026-12-30, mẫu `design/stage-message-flash.html` A: dải đảo màu).
@MainActor @Suite("Lời nhắn màn hình nhắc nhấp nháy")
struct StageMessageFlashTests {
    @MainActor struct World {
        let library = SampleLibrary()
        let sink = RecordingSink()
        let clock = FakeClock()
        let controller: ShowController

        init() {
            controller = ShowController(
                provider: library.provider, sink: sink, resolver: SceneResolver(), log: InMemoryServiceLog(),
                clock: clock)
        }

        /// Màu dải lời nhắn trên màn hình nhắc lần giao gần nhất; `nil` khi không có dải.
        var band: RGBA? {
            guard let stage = sink.outputs.last?.stage else { return nil }
            for layer in stage.layers {
                for item in layer.items {
                    if case .color(let color, let frame) = item, frame == StageLayout.messageFrame {
                        return color
                    }
                }
            }
            return nil
        }

        /// Chạy nhịp nhanh tới `seconds` giây sau lúc bấm (mỗi nửa chu kỳ một nhịp).
        func runFast(halves: Int) {
            for _ in 0..<halves {
                clock.advance(by: StageLayout.messageFlashHalfPeriod)
                clock.fireFast()
            }
        }
    }

    @Test("Pha chớp: đảo màu trước, 1 lần mỗi giây, dừng sau 10 giây; nhịp lệch chút vẫn đúng pha")
    func phases() {
        let start = Date(timeIntervalSince1970: 1_000)
        func at(_ seconds: Double) -> Bool { StageLayout.messageFlashInverted(start: start, now: start + seconds) }
        #expect(at(0))
        #expect(at(0.3))
        #expect(!at(0.5))
        #expect(!at(0.45))  // nhịp đến sớm 50 ms vẫn rơi vào pha sau
        #expect(at(1.03))
        #expect(!at(9.5))
        #expect(!at(10))
        #expect(!at(30))
        #expect(!StageLayout.messageFlashInverted(start: nil, now: start))
        #expect(StageLayout.messageFlashEnded(start: start, now: start + 9.95))
        #expect(!StageLayout.messageFlashEnded(start: start, now: start + 9.4))
        // Đồng hồ lùi bất thường: coi như đã dừng, không chớp mãi.
        #expect(StageLayout.messageFlashEnded(start: start, now: start - 60))
        // An toàn cho người nhạy ánh sáng: không quá 3 lần mỗi giây.
        #expect(1 / (2 * StageLayout.messageFlashHalfPeriod) <= 3)
    }

    @Test("Dải đảo màu: nền trắng chữ đỏ")
    func invertedItems() {
        let normal = StageLayout.messageItems("Còn 5 phút")
        let inverted = StageLayout.messageItems("Còn 5 phút", inverted: true)
        guard case .color(let base, _) = normal.first, case .color(let flipped, _) = inverted.first,
            case .text(let block, _) = inverted.last
        else {
            Issue.record("Thiếu dải hay chữ")
            return
        }
        #expect(base == StageLayout.messageBand)
        #expect(flipped == .white)
        #expect(block.style.color == StageLayout.messageBand)
        #expect(StageLayout.messageItems(nil, inverted: true).isEmpty)
    }

    @Test("Chưa có lời nhắn thì không chớp")
    func needsMessage() {
        let world = World()
        #expect(world.controller.send(.flashStageMessage(true)) == .ignored(.nothingLive))
        #expect(world.controller.state.stageMessageFlashStart == nil)
        #expect(!world.clock.isFastTicking)
        #expect(world.controller.send(.flashStageMessage(false)) == .ignored(.nothingLive))
    }

    @Test("Bấm chớp: dải đổi màu theo nhịp, 10 giây sau đứng yên và tắt nhịp nhanh")
    func flashesThenStops() {
        let world = World()
        world.controller.send(.setStageMessage("Còn 5 phút"))
        #expect(world.band == StageLayout.messageBand)
        #expect(world.controller.send(.flashStageMessage(true)) == .applied)
        #expect(world.clock.isFastTicking)
        #expect(world.clock.fastInterval == StageLayout.messageFlashHalfPeriod)
        #expect(world.band == .white)
        world.runFast(halves: 1)
        #expect(world.band == StageLayout.messageBand)
        world.runFast(halves: 1)
        #expect(world.band == .white)
        world.runFast(halves: 18)
        #expect(world.controller.state.stageMessageFlashStart == nil)
        #expect(!world.clock.isFastTicking)
        #expect(world.band == StageLayout.messageBand)
        #expect(world.controller.state.stageMessage == "Còn 5 phút")
    }

    @Test("Dừng sớm, gửi lời nhắn mới hay xoá đều dừng chớp")
    func stops() {
        let world = World()
        world.controller.send(.setStageMessage("Còn 5 phút"))
        world.controller.send(.flashStageMessage(true))
        #expect(world.controller.send(.flashStageMessage(false)) == .applied)
        #expect(world.controller.state.stageMessageFlashStart == nil)
        #expect(!world.clock.isFastTicking)
        #expect(world.band == StageLayout.messageBand)

        world.controller.send(.flashStageMessage(true))
        world.controller.send(.setStageMessage("Mời Mục sư kết thúc"))
        #expect(world.controller.state.stageMessageFlashStart == nil)
        #expect(!world.clock.isFastTicking)

        world.controller.send(.flashStageMessage(true))
        world.controller.send(.setStageMessage(nil))
        #expect(world.controller.state.stageMessageFlashStart == nil)
        #expect(world.band == nil)
        // Nhịp nhanh còn sót (đến sau khi lời nhắn mất) không làm gì sai.
        world.clock.fireFast()
        #expect(world.band == nil)
    }

    @Test("Bấm lại khi đang chớp thì chớp lại từ đầu")
    func restarts() {
        let world = World()
        world.controller.send(.setStageMessage("Còn 5 phút"))
        world.controller.send(.flashStageMessage(true))
        world.runFast(halves: 15)
        world.controller.send(.flashStageMessage(true))
        world.runFast(halves: 10)
        #expect(world.controller.state.stageMessageFlashStart != nil)
        #expect(world.clock.isFastTicking)
    }

    @Test("Chỉ màn hình nhắc chớp, LED không đổi")
    func ledUntouched() {
        let world = World()
        world.controller.send(.setStageMessage("Còn 5 phút"))
        let program = world.sink.outputs.last?.program
        world.controller.send(.flashStageMessage(true))
        world.runFast(halves: 3)
        #expect(world.sink.outputs.last?.program.layers == program?.layers)
    }

    @Test("Lệnh mã hoá, đọc lại được; JSON thiếu enabled là bật")
    func codable() throws {
        for command in [ShowCommand.flashStageMessage(true), .flashStageMessage(false)] {
            let data = try JSONEncoder().encode(command)
            #expect(try JSONDecoder().decode(ShowCommand.self, from: data) == command)
        }
        let bare = Data(#"{"type":"flashStageMessage"}"#.utf8)
        #expect(try JSONDecoder().decode(ShowCommand.self, from: bare) == .flashStageMessage(true))
    }
}
