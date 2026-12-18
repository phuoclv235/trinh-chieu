import CoreModel
import Foundation
import Lighting
import Testing

@testable import TrinhChieu

/// TL.8 PR 3: chữ của hành động đèn ở danh sách, dấu dòng mục, ô "Sắp đổi" và ô thời gian mờ.
@Suite("Đèn: giao diện hành động đèn")
@MainActor
struct LightActionUITests {
    let base = UUID()
    let overlay = UUID()

    var lights: LightSceneDirectory {
        .available([
            base: LightSceneRef(id: base, name: "Thờ phượng", isOverlay: false),
            overlay: LightSceneRef(id: overlay, name: "Điệp khúc", isOverlay: true),
        ])
    }

    @Test("Công tắc tắt: dòng hành động đèn chữ mờ, không phải cảnh báo mất đích")
    func dimmedWhenOff() {
        let line = SlideActionText.lightLine(
            .runLightScene(base, fade: nil), sceneID: base, fade: nil, directory: .unavailable)
        #expect(line.isDimmed)
        #expect(!line.isMissing)
        #expect(line.text == "Đèn: Cảnh đèn (điều khiển đèn đang tắt)")
    }

    @Test("Câu nối ở dấu dòng mục và ô Sắp đổi: đèn sang, bật đèn chồng, nhả; công tắc tắt thì không nói gì")
    func entryLines() {
        #expect(
            SlideActionText.lightEntryLine(.runLightScene(base, fade: 3), directory: lights)?.text
                == "Đèn sang Cảnh Thờ phượng")
        #expect(
            SlideActionText.lightEntryLine(.runLightScene(overlay, fade: nil), directory: lights)?.text
                == "Bật đèn chồng Điệp khúc")
        #expect(
            SlideActionText.lightEntryLine(.releaseLightScene(overlay, fade: nil), directory: lights)?.text
                == "Nhả đèn chồng Điệp khúc")
        #expect(SlideActionText.lightEntryLine(.runLightScene(UUID(), fade: nil), directory: lights)?.isMissing == true)
        #expect(SlideActionText.lightEntryLine(.runLightScene(base, fade: nil), directory: .unavailable) == nil)
        #expect(SlideActionText.lightEntryLine(.setMediaMuted(true), directory: lights) == nil)
    }

    @Test("Ô thời gian mờ: tên các lựa chọn; thời gian mờ chỉ có ở hành động đèn")
    func fadeChoices() {
        #expect(
            ItemActionsEditing.lightFadeChoices.map(LightFadePicker.title) == [
                "Theo cảnh", "Cắt ngay", "1 giây", "2 giây", "3 giây", "5 giây", "10 giây",
            ])
        #expect(LightFadePicker.title(1.5) == "1,5 giây")
        #expect(SlideAction.runLightScene(base, fade: 2).lightFade == .some(2))
        #expect(SlideAction.releaseLightScene(base, fade: nil).lightFade == .some(nil))
        #expect(SlideAction.setMediaMuted(true).lightFade == nil)
    }

    @Test("Dải màu trong trình đơn là ảnh 22x10")
    func swatchImage() {
        let image = SceneSwatchImage.image([])
        #expect(image.size == SceneSwatchImage.size)
    }
}
