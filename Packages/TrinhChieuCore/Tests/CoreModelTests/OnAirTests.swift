import Foundation
import Testing

@testable import CoreModel

/// Bộ trình chiếu nào đang lên màn (T1.14a mục 1).
@MainActor @Suite("ShowState: bộ đang lên màn")
struct OnAirTests {
    private func onAir(_ harness: ControllerHarness) -> Set<UUID> {
        harness.state.presentationsOnAir(provider: harness.library.provider)
    }

    @Test("Không có gì đang chiếu: rỗng")
    func nothingLive() {
        let harness = ControllerHarness()
        #expect(onAir(harness).isEmpty)
    }

    @Test("Chiếu trực tiếp một bộ")
    func directPresentation() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(onAir(harness) == [harness.library.song.id])
    }

    @Test("Chiếu qua mục chương trình")
    func throughPlanItem() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.planItem(205), slideIndex: 0))
        #expect(onAir(harness) == [harness.library.short.id])
    }

    @Test("Nền lấy từ trang của bộ A trong khi chữ là bộ B: cả hai đang lên màn")
    func backgroundFromAnotherPresentation() {
        let harness = ControllerHarness()
        // Trang b3 của bài hát có nền riêng; bộ ngắn không có nền nên nền giữ nguyên.
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 4))
        harness.controller.send(.goLive(.presentation(id: harness.library.short.id, arrangementID: nil), slideIndex: 0))
        #expect(harness.state.layers[.background] == .background(.color(SampleLibrary.red), origin: fixedID(5)))
        #expect(onAir(harness) == [harness.library.song.id, harness.library.short.id])
    }

    @Test("Xoá lớp chữ: nền lấy từ mẫu thì không còn bộ nào")
    func clearSlideLayer() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.clearLayer(.slide))
        #expect(harness.state.live == nil)
        #expect(onAir(harness).isEmpty)
    }

    @Test("Xoá lớp chữ khi nền còn lấy từ trang của bộ: bộ vẫn lên màn qua lớp nền")
    func clearSlideKeepsBackgroundOwner() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 4))
        harness.controller.send(.clearLayer(.slide))
        #expect(onAir(harness) == [harness.library.song.id])
        harness.controller.send(.clearLayer(.background))
        #expect(onAir(harness).isEmpty)
    }

    @Test("Xoá tất cả: hết")
    func clearAll() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 4))
        harness.controller.send(.clearAll)
        #expect(onAir(harness).isEmpty)
    }

    @Test("Đóng băng và Tập dượt không đổi kết quả")
    func freezeAndRehearsal() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        harness.controller.send(.setFreeze(true))
        #expect(onAir(harness) == [harness.library.song.id])
        harness.controller.send(.setFreeze(false))
        harness.controller.send(.setRehearsal(true))
        #expect(onAir(harness) == [harness.library.song.id])
    }

    @Test("Kinh Thánh và media không phải bộ trình chiếu")
    func scriptureAndMedia() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.planItem(206), slideIndex: 0))
        #expect(onAir(harness).isEmpty)
        harness.controller.send(.goLive(harness.library.planItem(207), slideIndex: 0))
        #expect(onAir(harness).isEmpty)
    }

    @Test("Nền nằm dưới nguồn vào đang ghim vẫn tính")
    func backgroundUnderInput() {
        let library = SampleLibrary()
        let state = ShowState(backgroundUnderInput: .background(.color(SampleLibrary.red), origin: fixedID(5)))
        #expect(state.presentationsOnAir(provider: library.provider) == [library.song.id])
    }

    @Test("Lớp nền lấy từ mẫu: không thuộc bộ nào")
    func themeOrigin() {
        let library = SampleLibrary()
        let state = ShowState(layers: [.background: .background(library.theme.background, origin: library.theme.id)])
        #expect(state.presentationsOnAir(provider: library.provider).isEmpty)
    }

    @Test("Nguồn trong bộ nhớ tra ngược mã trang sang mã bộ")
    func inMemoryLookup() {
        let library = SampleLibrary()
        #expect(library.provider.presentationID(containingSlide: fixedID(3)) == library.song.id)
        #expect(library.provider.presentationID(containingSlide: fixedID(20)) == library.short.id)
        #expect(library.provider.presentationID(containingSlide: fixedID(30)) == nil)
    }
}
