import Foundation
import Testing

@testable import CoreModel

/// TB.5 PR 3: hành động "Đếm ngược lên LED", "Gỡ đếm ngược khỏi LED" theo trang và theo mục.
@MainActor @Suite("TB.5 PR 3: đếm ngược trên LED trong hành động theo trang và mục")
struct LedCountdownActionTests {
    @Test("Mã hoá đi về; khe ngoài 1...4 bị bỏ khi đọc; gỡ khối không ghi khe")
    func coding() throws {
        let style = CountdownStyle.corner.id
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let up = SlideAction.setLedCountdown(slot: 2, style: style)
        let json = String(decoding: try encoder.encode(up), as: UTF8.self)
        #expect(json == #"{"slot":2,"style":"\#(style.uuidString)","type":"setLedCountdown"}"#)
        #expect(try JSONDecoder().decode(SlideAction.self, from: Data(json.utf8)) == up)
        let down = SlideAction.setLedCountdown(slot: nil, style: nil)
        #expect(String(decoding: try encoder.encode(down), as: UTF8.self) == #"{"type":"setLedCountdown"}"#)
        #expect(SlideAction.setLedCountdown(slot: 7, style: nil).validated == nil)
        #expect(SlideAction.setLedCountdown(slot: nil, style: style).validated == down)
        #expect(up.command() == .setLedCountdown(slot: 2, style: style))
    }

    @Test("Vào mục: khối lên; rời mục có trả lại: khối xuống")
    func itemRestores() {
        let world = ItemWorld(
            a: [.setTimer(1, .countdown(duration: 300)), .setLedCountdown(slot: 1, style: nil)], aRestore: true)
        world.enter(world.itemA)
        #expect(world.state.ledCountdown?.slot == 1)
        #expect(world.state.itemRestore?.changes.contains { $0.key == .ledCountdown } == true)
        world.enter(world.itemC)
        #expect(world.state.ledCountdown == nil)
    }

    @Test("Mục gỡ khối đang lên; rời mục thì khối trở lại đúng khe và kiểu")
    func itemRemovesThenRestores() {
        let world = ItemWorld(a: [.setLedCountdown(slot: nil, style: nil)], aRestore: true)
        world.controller.send(.setTimer(3, .countdown(duration: 120)))
        world.controller.send(.setLedCountdown(slot: 3, style: CountdownStyle.band.id))
        world.enter(world.itemA)
        #expect(world.state.ledCountdown == nil)
        world.enter(world.itemC)
        #expect(world.state.ledCountdown?.slot == 3)
        #expect(world.state.ledCountdown?.styleID == CountdownStyle.band.id)
    }

    @Test("Tay người thắng máy: đã tự gỡ khối giữa mục thì rời mục không đưa lại")
    func manualWins() {
        let world = ItemWorld(
            a: [.setTimer(1, .countdown(duration: 300)), .setLedCountdown(slot: 1, style: nil)], aRestore: true)
        world.enter(world.itemA)
        world.controller.send(.setLedCountdown(slot: nil, style: nil))
        world.controller.send(.setTimer(2, .countUp))
        world.controller.send(.setLedCountdown(slot: 2, style: nil))
        world.enter(world.itemC)
        #expect(world.state.ledCountdown?.slot == 2)
    }

    @Test("Khe chưa đặt đồng hồ: hành động ghi vào danh sách lỗi, các hành động khác vẫn chạy")
    func missingTimer() {
        let world = ItemWorld(a: [.setLedCountdown(slot: 4, style: nil), .setStageMessage("A")])
        world.enter(world.itemA)
        #expect(world.state.ledCountdown == nil)
        #expect(world.state.stageMessage == "A")
        #expect(world.state.failedActions.contains(.setLedCountdown(slot: 4, style: nil)))
    }
}

/// TB.5 PR 3: ô "Đếm ngược LED" của Bảng bấm nhanh.
@MainActor @Suite("TB.5 PR 3: ô Đếm ngược LED trên Bảng bấm nhanh")
struct LedCountdownQuickTileTests {
    @Test("Mã hoá đi về; khe ngoài 1...4 bị bỏ riêng ô đó khi đọc")
    func coding() throws {
        let tile = QuickItem(id: fixedID(901), target: .ledCountdown(slot: 2), position: 0)
        let board = QuickBoard(pinned: [tile])
        let data = try JSONEncoder().encode(board)
        #expect(try JSONDecoder().decode(QuickBoard.self, from: data).pinned == [tile])
        let json = String(decoding: data, as: UTF8.self)
        let broken = json.replacingOccurrences(of: #""slot":2"#, with: #""slot":9"#)
        #expect(try JSONDecoder().decode(QuickBoard.self, from: Data(broken.utf8)).pinned.isEmpty)
    }

    @Test("Bấm ô: khối lên; bấm lại: gỡ; ô sáng khi khối đang hiện đúng khe")
    func toggles() {
        let world = QuickWorld()
        world.controller.send(.setTimer(2, .countdown(duration: 300)))
        let target = QuickTarget.ledCountdown(slot: 2)
        #expect(world.tap(target) == [.setLedCountdown(slot: 2, style: nil)])
        #expect(world.state.ledCountdown?.slot == 2)
        let slot = world.slots(QuickBoard(pinned: [QuickWorld.item(1, target)])).first
        #expect(slot?.isActive == true)
        #expect(slot?.isAvailable == true)
        #expect(world.tap(target) == [.setLedCountdown(slot: nil, style: nil)])
        #expect(world.state.ledCountdown == nil)
    }

    @Test("Khối đang hiện khe khác: bấm ô là đổi sang khe của ô")
    func switchesSlot() {
        let world = QuickWorld()
        world.controller.send(.setTimer(1, .countdown(duration: 60)))
        world.controller.send(.setTimer(3, .countUp))
        world.controller.send(.setLedCountdown(slot: 1, style: nil))
        world.tap(.ledCountdown(slot: 3))
        #expect(world.state.ledCountdown?.slot == 3)
    }
}
