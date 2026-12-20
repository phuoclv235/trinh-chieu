import CoreModel
import Foundation
import Testing

@Suite("Về đang chiếu (⌃⌘L)")
struct LiveRevealTests {
    let clip = MediaID("clip")
    let background = MediaID("nen")
    let overlay = MediaID("phu")

    @Test("Ưu tiên Clip, rồi Nền, rồi Lớp phủ; lớp trống bị bỏ qua")
    func order() {
        let all = LiveReveal.mediaTargets(clip: clip, background: background, overlay: overlay)
        #expect(all.map(\.layer) == [.clip, .background, .overlay])
        let noClip = LiveReveal.mediaTargets(clip: nil, background: background, overlay: overlay)
        #expect(LiveReveal.mediaTarget(among: noClip, after: nil)?.mediaID == background)
        #expect(LiveReveal.mediaTargets(clip: nil, background: nil, overlay: nil).isEmpty)
        #expect(LiveReveal.mediaTarget(among: [], after: .clip) == nil)
    }

    @Test("Bấm lặp sang lớp media kế rồi vòng lại; lớp cũ đã gỡ thì về lớp đầu")
    func cycling() {
        let all = LiveReveal.mediaTargets(clip: clip, background: background, overlay: overlay)
        #expect(LiveReveal.mediaTarget(among: all, after: nil)?.layer == .clip)
        #expect(LiveReveal.mediaTarget(among: all, after: .clip)?.layer == .background)
        #expect(LiveReveal.mediaTarget(among: all, after: .background)?.layer == .overlay)
        #expect(LiveReveal.mediaTarget(among: all, after: .overlay)?.layer == .clip)
        let onlyOverlay = LiveReveal.mediaTargets(clip: nil, background: nil, overlay: overlay)
        #expect(LiveReveal.mediaTarget(among: onlyOverlay, after: .clip)?.layer == .overlay)
    }

    @Test("Phím ⌃⌘L mặc định là Về đang chiếu; mã hoá đi về, không cho remote, không trùng phím")
    func controlAction() throws {
        let chord = KeyChord(KeyCode.l, [.control, .command])
        #expect(KeyBindingResolver.action(for: chord) == .revealLive)
        let data = try JSONEncoder().encode(ControlAction.revealLive)
        #expect(String(decoding: data, as: UTF8.self) == #"{"type":"revealLive"}"#)
        #expect(try JSONDecoder().decode(ControlAction.self, from: data) == .revealLive)
        #expect(!ControlAction.revealLive.isRemoteSafe)
        #expect(!ControlAction.revealLive.isAdvance)
        let binding = ControlBinding.key(KeyCode.l, [.control, .command], .revealLive)
        #expect(KeyBindingConflicts.check(binding, in: KeyBindingDefaults.table).isEmpty)
    }
}
