import AppKit
import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Mờ dần khi xoá lớp trên Mac (TD.3 PR 2)")
@MainActor
struct ClearFadeTests {
    @Test("⇧F3 đến ⇧F6 là cắt ngay; ⇧F2 là bỏ ghim nền; ⇧F7 cắt nhạc; phím trơn vẫn là xoá mờ dần (T1.25)")
    func shiftKeysCut() {
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f3, modifiers: .shift) == .cutLayer(.slide))
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f4, modifiers: .shift) == .cutLayer(.zoom))
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f5, modifiers: [.shift, .function]) == .cutLayer(.clip))
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f6, modifiers: .shift) == .cutLayer(.overlay))
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f2, modifiers: .shift) == .unpinBackground)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f7, modifiers: .shift) == .cutAudio)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f3, modifiers: []) == .clearText)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f1, modifiers: .shift) == nil)
    }

    @Test("Thời lượng mờ máy nhớ: mặc định 0,8; kẹp 0 đến 3; giá trị hỏng về mặc định; khoá cũ 0,5 bị bỏ")
    func storedClearFade() {
        let defaults = UserDefaults.standard
        let key = AppEnvironment.clearFadeKey
        let saved = defaults.object(forKey: key)
        defer { defaults.set(saved, forKey: key) }
        let oldKey = "live.clearFade"
        let savedOld = defaults.object(forKey: oldKey)
        defer { defaults.set(savedOld, forKey: oldKey) }
        defaults.removeObject(forKey: key)
        defaults.set(0.5, forKey: oldKey)
        #expect(AppEnvironment.storedClearFade == 0.8)
        defaults.set(9.0, forKey: key)
        #expect(AppEnvironment.storedClearFade == 3)
        defaults.set(-1.0, forKey: key)
        #expect(AppEnvironment.storedClearFade == 0)
        defaults.set("nửa giây", forKey: key)
        #expect(AppEnvironment.storedClearFade == 0.8)
    }
}
