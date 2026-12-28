import Foundation
import Testing

@testable import CoreModel

/// TD.3 PR 1: xoá lớp mờ dần bằng chuyển cảnh mờ chéo của lần xuất ngay sau lệnh. Từ 2026-12-28 mặc định 0,8 giây và
/// F1 cũng mờ (bấm F1 lần nữa khi đang mờ là cắt). Mẫu của `ResolverLibrary` có chuyển cảnh riêng (khác 0,8 giây).
@MainActor @Suite("TD.3: mờ dần khi xoá lớp")
struct ClearFadeTests {
    static let half = TransitionSpec(kind: .dissolve, duration: ShowSettings.defaultClearFade)

    /// Đang chiếu trang đầu bài hát (có nền và chữ).
    static func live() -> ResolverHarness {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        return harness
    }

    // MARK: - Mã hoá

    @Test("JSON cũ không có fade giải mã được thành nil; fade khứ hồi")
    func coding() throws {
        let json = #"{"layer":"slide","type":"clearLayer"}"#
        let old = try JSONDecoder().decode(ShowCommand.self, from: Data(json.utf8))
        #expect(old == .clearLayer(.slide, fade: nil))
        let command = ShowCommand.clearLayer(.background, fade: 0)
        let data = try ShowCommand.makeEncoder().encode(command)
        #expect(String(decoding: data, as: UTF8.self) == #"{"fade":0,"layer":"background","type":"clearLayer"}"#)
        #expect(try JSONDecoder().decode(ShowCommand.self, from: data) == command)
    }

    @Test("Thiết lập lưu trước TD.3 thiếu clearFadeDuration: mặc định 0,8 giây")
    func settingsDefault() throws {
        let settings = try JSONDecoder().decode(ShowSettings.self, from: Data(#"{"advanceToNextItem":false}"#.utf8))
        #expect(settings.clearFadeDuration == 0.8)
        #expect(!settings.advanceToNextItem)
        let data = try JSONEncoder().encode(ShowSettings(clearFadeDuration: 1.2))
        #expect(try JSONDecoder().decode(ShowSettings.self, from: data).clearFadeDuration == 1.2)
    }

    @Test("Thời lượng hiệu lực: lệnh trước, thiết lập sau; kẹp 0...3; không phải số là cắt")
    func effectiveDuration() {
        let settings = ShowSettings(clearFadeDuration: 0.8)
        #expect(settings.clearFade(nil) == 0.8)
        #expect(settings.clearFade(0) == 0)
        #expect(settings.clearFade(2) == 2)
        #expect(settings.clearFade(9) == 3)
        #expect(settings.clearFade(-1) == 0)
        #expect(settings.clearFade(.nan) == 0)
        #expect(ShowSettings(clearFadeDuration: 7).clearFade(nil) == 3)
    }

    // MARK: - Chuyển cảnh

    @Test("Xoá chữ: cảnh ngay sau lệnh mờ chéo 0,8 giây; lớp trống ngay trong trạng thái; cảnh kế trở lại bình thường")
    func clearSlideFades() throws {
        let harness = Self.live()
        let normal = harness.program.transition
        #expect(normal != Self.half)
        #expect(harness.controller.send(.clearLayer(.slide)) == .applied)
        #expect(harness.program.transition == Self.half)
        #expect(harness.controller.state.layers[.slide] == nil)
        #expect(harness.layer(.slide) == nil)
        #expect(harness.controller.state.isFadingOut(.slide, at: harness.clock.now))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 1))
        #expect(harness.program.transition == normal)
    }

    @Test("fade 0 là cắt; fade lệnh thắng thiết lập")
    func explicitFade() {
        let harness = Self.live()
        harness.controller.send(.clearLayer(.slide, fade: 0))
        #expect(harness.program.transition == .cut)
        #expect(harness.controller.state.lastClear == nil)
        let other = Self.live()
        other.controller.send(.clearLayer(.background, fade: 1.5))
        #expect(other.program.transition == TransitionSpec(kind: .dissolve, duration: 1.5))
    }

    @Test("Thiết lập 0: xoá lớp cắt như trước TD.3")
    func zeroSettingCuts() {
        let harness = Self.live()
        harness.controller.updateSettings(ShowSettings(clearFadeDuration: 0))
        harness.controller.send(.clearLayer(.slide))
        #expect(harness.program.transition == .cut)
    }

    @Test("F1 (clearAll) mờ theo thiết lập (Phuoc 2026-12-28); mọi lớp tính là đang mờ")
    func clearAllFades() {
        let harness = Self.live()
        #expect(harness.controller.send(.clearAll) == .applied)
        #expect(harness.program.transition == Self.half)
        #expect(harness.controller.state.layers.isEmpty && harness.controller.state.live == nil)
        let clear = harness.controller.state.lastClear
        #expect(clear?.isAll == true && clear?.duration == 0.8)
        for layer in [LayerKind.slide, .background, .overlay, .clip, .zoom] {
            #expect(harness.controller.state.isFadingOut(layer, at: harness.clock.now))
        }
        #expect(!harness.controller.state.isFadingOut(.slide, at: harness.clock.now.addingTimeInterval(0.9)))
    }

    @Test("F1 lần hai khi đang mờ: cắt ngay (phím cứu nguy)")
    func clearAllTwiceCuts() {
        let harness = Self.live()
        harness.controller.send(.clearAll)
        let count = harness.sink.outputs.count
        harness.clock.now = harness.clock.now.addingTimeInterval(0.3)
        #expect(harness.controller.send(.clearAll) == .ignored(.nothingLive))
        #expect(harness.sink.outputs.count == count + 1)
        #expect(harness.program.transition == .cut)
        #expect(harness.controller.state.lastClear == nil)
    }

    @Test("Cắt nốt ngay: chỉ F1 hay phím xoá lần hai mới đổi cutSerial; Đồng hồ, lời nhắn giữa lượt mờ thì không")
    func cutSerialOnlyOnSecondPress() {
        let harness = Self.live()
        #expect(harness.program.cutSerial == nil)
        harness.controller.send(.clearAll)
        #expect(harness.program.cutSerial == nil)
        // Các lần xuất kèm `cut` không liên quan: lượt mờ phải chạy tiếp.
        harness.controller.send(.setStageMessage("Mời đứng"))
        #expect(harness.program.transition == .cut)
        #expect(harness.program.cutSerial == nil)
        harness.controller.send(.setTimer(1, .countdown(duration: 60)))
        harness.controller.send(.startTimer(1))
        #expect(harness.program.cutSerial == nil)
        harness.controller.send(.clearAll)
        #expect(harness.program.cutSerial == 1)
        #expect(harness.sink.outputs.last?.broadcast.cutSerial == 1)
        #expect(harness.sink.outputs.last?.stage.cutSerial == 1)
        // Cảnh sau mang tiếp số cũ: không cắt lại, và lần cắt không mất khi cảnh này đè lên trước lúc vẽ.
        harness.controller.send(.setStageMessage(nil))
        #expect(harness.program.cutSerial == 1)
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.clearLayer(.slide))
        #expect(harness.program.cutSerial == 1)
        harness.controller.send(.clearLayer(.slide))
        #expect(harness.program.cutSerial == 2)
    }

    @Test("cutSerial không ghi ra JSON khi chưa cắt lần nào; cảnh cũ giải mã được")
    func cutSerialCoding() throws {
        let scene = RenderScene.empty(canvas: .fullHD)
        let data = try JSONEncoder().encode(scene)
        #expect(!String(decoding: data, as: UTF8.self).contains("cutSerial"))
        #expect(try JSONDecoder().decode(RenderScene.self, from: data) == scene)
        var cut = scene
        cut.cutSerial = 3
        #expect(try JSONDecoder().decode(RenderScene.self, from: JSONEncoder().encode(cut)).cutSerial == 3)
    }

    @Test("Đang mờ sau F1, bấm xoá một lớp: cắt ngay lớp đó")
    func layerKeyDuringClearAllCuts() {
        let harness = Self.live()
        harness.controller.send(.clearAll)
        #expect(harness.controller.send(.clearLayer(.background)) == .ignored(.nothingLive))
        #expect(harness.program.transition == .cut)
    }

    @Test("F1 khi thiết lập 0: cắt như trước")
    func clearAllZeroCuts() {
        let harness = Self.live()
        harness.controller.updateSettings(ShowSettings(clearFadeDuration: 0))
        #expect(harness.controller.send(.clearAll) == .applied)
        #expect(harness.program.transition == .cut)
        #expect(harness.controller.state.lastClear == nil)
    }

    @Test("Xoá lớp cuối có mờ dần rồi bấm F1 khi đang mờ: bỏ qua nhưng cắt ngay")
    func clearAllDuringFadeCuts() {
        let harness = ResolverHarness()
        #expect(harness.controller.send(.setLayerMedia(.overlay, harness.library.photo)) == .applied)
        harness.controller.send(.clearLayer(.overlay))
        #expect(harness.controller.state.layers.isEmpty && harness.controller.state.live == nil)
        #expect(harness.program.transition == Self.half)
        let count = harness.sink.outputs.count
        #expect(harness.controller.send(.clearAll) == .ignored(.nothingLive))
        #expect(harness.sink.outputs.count == count + 1)
        #expect(harness.program.transition == .cut)
        #expect(harness.controller.state.lastClear == nil)
    }

    @Test("Bấm xoá lần hai khi đang mờ: vẫn bỏ qua, nhưng xuất lại cảnh với chuyển cảnh cắt")
    func secondPressCuts() {
        let harness = Self.live()
        harness.controller.send(.clearLayer(.slide))
        let count = harness.sink.outputs.count
        harness.clock.now = harness.clock.now.addingTimeInterval(0.2)
        #expect(harness.controller.send(.clearLayer(.slide)) == .ignored(.nothingLive))
        #expect(harness.sink.outputs.count == count + 1)
        #expect(harness.program.transition == .cut)
        #expect(harness.controller.state.lastClear == nil)
    }

    @Test("Bấm xoá lần hai sau khi đã mờ xong: bỏ qua, không xuất gì")
    func secondPressAfterFade() {
        let harness = Self.live()
        harness.controller.send(.clearLayer(.slide))
        let count = harness.sink.outputs.count
        harness.clock.now = harness.clock.now.addingTimeInterval(0.9)
        #expect(!harness.controller.state.isFadingOut(.slide, at: harness.clock.now))
        #expect(harness.controller.send(.clearLayer(.slide)) == .ignored(.nothingLive))
        #expect(harness.sink.outputs.count == count)
    }

    @Test("Đang mờ lớp chữ, xoá lớp nền: lớp nền mờ theo lệnh mới; lớp chữ không còn tính là đang mờ")
    func otherLayerDuringFade() {
        let harness = Self.live()
        harness.controller.send(.clearLayer(.slide))
        harness.controller.send(.clearLayer(.background, fade: 1))
        #expect(harness.program.transition == TransitionSpec(kind: .dissolve, duration: 1))
        #expect(!harness.controller.state.isFadingOut(.slide, at: harness.clock.now))
        #expect(harness.controller.state.isFadingOut(.background, at: harness.clock.now))
    }

    @Test("Đang Đóng băng: xoá lớp đổi trạng thái, đầu ra giữ hình như cũ")
    func frozenKeepsOutput() {
        let harness = Self.live()
        harness.controller.send(.setFreeze(true))
        let held = harness.program
        #expect(harness.controller.send(.clearLayer(.slide)) == .applied)
        #expect(harness.program == held)
        #expect(harness.controller.state.layers[.slide] == nil)
    }
}
