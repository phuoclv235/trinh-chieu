import Foundation
import Testing

@testable import CoreModel

/// Luật mỗi lúc chỉ một ô (Phuoc 2027-01-02) và ô Gói (``QuickKind``).
@MainActor struct QuickRunTests {
    /// Thế giới mẫu thêm hai ảnh.
    @MainActor final class World {
        let base = QuickWorld()
        let second: MediaID = "0123456789ac"
        let third: MediaID = "0123456789ad"
        var run: QuickRun?

        init() {
            base.library.provider.mediaURLs[second] = URL(fileURLWithPath: "/tmp/0123456789ac.png")
            base.library.provider.mediaURLs[third] = URL(fileURLWithPath: "/tmp/0123456789ad.png")
        }

        var state: ShowState { base.state }

        /// Bấm ô như giao diện, ghi lại các lệnh đã gửi.
        @discardableResult
        func press(_ item: QuickItem) -> [ShowCommand] {
            var sent: [ShowCommand] = []
            let slot = QuickBoardResolver.Slot(index: 0, item: item, isPinned: true, isAvailable: true, isActive: false)
            let result = QuickBoardResolver.press(
                slot, run: run, provider: base.library.provider, state: { self.base.state },
                send: { command in
                    sent.append(command)
                    self.base.controller.send(command)
                })
            run = result.run
            return sent
        }
    }

    static func item(_ number: Int, _ target: QuickTarget, kind: QuickKind? = nil) -> QuickItem {
        QuickItem(id: fixedID(900 + number), target: target, kind: kind)
    }

    @Test("Khác lớp: ô mới lên trước, rồi Nền của ô cũ được gỡ")
    func differentLayer() {
        let world = World()
        world.press(Self.item(1, .media(world.base.image, layer: .background)))
        #expect(world.state.backgroundOverride == world.base.image)
        let sent = world.press(Self.item(2, .media(world.second, layer: .overlay)))
        #expect(sent == [.setLayerMedia(.overlay, world.second), .setLayerMedia(.background, nil)])
        #expect(world.state.overlayMedia == world.second)
        #expect(world.state.backgroundOverride == nil)
        #expect(world.run?.itemID == fixedID(902))
    }

    @Test("Cùng lớp: ô mới thay luôn, không gỡ thêm")
    func sameLayer() {
        let world = World()
        world.press(Self.item(1, .media(world.base.image, layer: .background)))
        let sent = world.press(Self.item(2, .media(world.second, layer: .background)))
        #expect(sent == [.setLayerMedia(.background, world.second)])
        #expect(world.state.backgroundOverride == world.second)
    }

    @Test("Lớp của ô cũ đã bị thay từ nơi khác: không gỡ")
    func replacedElsewhere() {
        let world = World()
        world.press(Self.item(1, .media(world.base.image, layer: .background)))
        world.base.controller.send(.setLayerMedia(.background, world.third))
        let sent = world.press(Self.item(2, .media(world.second, layer: .overlay)))
        #expect(sent == [.setLayerMedia(.overlay, world.second)])
        #expect(world.state.backgroundOverride == world.third)
    }

    @Test("Bấm lại chính ô đang chạy: theo Bấm lần nữa, Tắt lớp thì sổ rỗng")
    func represSameCell() {
        let world = World()
        let overlay = Self.item(1, .media(world.base.image, layer: .overlay))
        world.press(overlay)
        #expect(world.run?.itemID == overlay.id)
        #expect(world.press(overlay) == [.setLayerMedia(.overlay, nil)])
        #expect(world.run == nil)
        // Nền mặc định Giữ: bấm lại không làm gì, sổ vẫn giữ ô.
        let background = Self.item(2, .media(world.base.image, layer: .background))
        world.press(background)
        #expect(world.press(background).isEmpty)
        #expect(world.run?.itemID == background.id)
    }

    @Test("Nhạc của ô cũ dừng khi ô khác lên; trang đã sang từ nơi khác thì ở yên")
    func audioAndSlide() {
        let world = World()
        world.press(Self.item(1, .media(world.base.audio, layer: .audio)))
        #expect(world.state.audio?.mediaID == world.base.audio)
        let fade = world.state.settings.audioFadeDuration
        let sent = world.press(Self.item(2, .document(world.base.library.song.id)))
        #expect(sent.last == .stopAudio(fade: fade))
        #expect(world.state.live != nil)

        world.base.controller.send(.next)
        let after = world.press(Self.item(3, .media(world.second, layer: .overlay)))
        #expect(after == [.setLayerMedia(.overlay, world.second)])
        #expect(world.state.live != nil)
    }

    @Test("Ô cũ là trang: ô khác lên thì trang của ô được gỡ")
    func slideReleased() {
        let world = World()
        world.press(Self.item(1, .document(world.base.library.song.id)))
        let sent = world.press(Self.item(2, .media(world.second, layer: .overlay)))
        #expect(sent == [.setLayerMedia(.overlay, world.second), .clearLayer(.slide)])
        #expect(world.state.live == nil)
    }

    @Test("Lối tắt không đụng thứ đưa lên từ nơi khác; Gói dọn lớp không dùng và dừng nhạc")
    func packageClears() {
        let world = World()
        world.base.controller.send(.setLayerMedia(.overlay, world.third))
        world.base.controller.send(.playAudio(world.base.audio, loop: true))
        world.press(Self.item(1, .media(world.base.image, layer: .background)))
        #expect(world.state.overlayMedia == world.third)
        #expect(world.state.audio?.fadeOutUntil == nil)

        let fade = world.state.settings.audioFadeDuration
        let sent = world.press(Self.item(2, .media(world.second, layer: .background), kind: .package))
        #expect(
            sent == [
                .setLayerMedia(.background, world.second), .setLayerMedia(.overlay, nil), .stopAudio(fade: fade),
            ])
        #expect(world.state.overlayMedia == nil)
        #expect(world.state.backgroundOverride == world.second)
        // Gói mặc định Giữ khi bấm lại.
        #expect(world.press(Self.item(2, .media(world.second, layer: .background), kind: .package)).isEmpty)
    }

    @Test("Gói nhạc giữ nhạc của gói, gỡ lớp hình; Gói trang giữ trang, gỡ Nền ghim")
    func packageUses() {
        let world = World()
        world.base.controller.send(.setLayerMedia(.background, world.third))
        world.base.controller.send(.setLayerMedia(.overlay, world.second))
        let sent = world.press(Self.item(1, .media(world.base.audio, layer: .audio), kind: .package))
        #expect(
            sent == [
                .playAudio(world.base.audio, loop: true), .setLayerMedia(.background, nil),
                .setLayerMedia(.overlay, nil),
            ])
        world.base.controller.send(.setLayerMedia(.background, world.third))
        let slide = world.press(Self.item(2, .document(world.base.library.song.id), kind: .package))
        #expect(slide.contains(.setLayerMedia(.background, nil)))
        #expect(!slide.contains(.clearLayer(.slide)))
        #expect(world.state.live != nil)
    }

    @Test("Gói là Thao tác nhanh: lớp có trong các bước ở yên, lớp khác gỡ, bấm lại chạy lại")
    func packageMacro() {
        let world = World()
        let macroID = fixedID(950)
        world.base.library.provider.macros[macroID] = Macro(
            id: macroID, name: "Lớp phủ", steps: [.setLayerMedia(.overlay, world.second)])
        world.base.controller.send(.setLayerMedia(.background, world.third))
        let item = Self.item(1, .macro(macroID), kind: .package)
        let sent = world.press(item)
        #expect(sent == [.runMacro(macroID), .setLayerMedia(.background, nil)])
        #expect(world.state.overlayMedia == world.second)
        #expect(world.press(item) == [.runMacro(macroID)])
    }

    @Test("Ô không khả dụng: không làm gì, sổ giữ ô đang chạy")
    func unavailable() {
        let world = World()
        world.press(Self.item(1, .media(world.base.image, layer: .background)))
        let before = world.run
        #expect(world.press(Self.item(2, .media(world.base.missing, layer: .overlay))).isEmpty)
        #expect(world.run == before)
        #expect(world.state.backgroundOverride == world.base.image)
    }

    @Test("Loại ô: Gói ghi ra tệp, Lối tắt không ghi; tệp cũ và giá trị lạ đọc thành Lối tắt")
    func kindCoding() throws {
        let package = QuickItem(id: fixedID(1), target: .macro(fixedID(2)), kind: .package)
        let data = try JSONEncoder().encode(package)
        #expect(String(decoding: data, as: UTF8.self).contains("\"kind\":\"package\""))
        #expect(try JSONDecoder().decode(QuickItem.self, from: data).isPackage)

        let shortcut = QuickItem(id: fixedID(1), target: .macro(fixedID(2)), kind: .shortcut)
        #expect(shortcut.kind == nil)
        #expect(!String(decoding: try JSONEncoder().encode(shortcut), as: UTF8.self).contains("kind"))

        var json = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(shortcut)) as? [String: Any])
        json["kind"] = "bundle2030"
        let odd = try JSONDecoder().decode(QuickItem.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(odd.kind == nil)
        #expect(QuickRepress.default(for: .media("abcdef012345", layer: .overlay), kind: .package) == .nothing)
    }
}
