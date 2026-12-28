import CoreModel
import Foundation
import Testing

@testable import RenderEngine

/// Nguồn giả: cùng `contentID` nhưng khác `version` là "cùng nội dung, dựng lại".
private struct FakeSource: LayerSource {
    let contentID: UUID
    var version = 0
    /// Thời lượng hoà tan khi cùng nội dung đổi cách hiện (giả lập phông Zoom).
    var fade: Double = 0
    /// Chuyển động riêng của lớp (TB.5).
    var motion: LayerMotion?
    /// Hiệu ứng chữ (TE.1).
    var textMotion: TextMotion?

    func inPlaceFade(from previous: FakeSource) -> Double { fade }
}

private typealias Slot = LayerSlot<FakeSource, String>

private let dissolve = TransitionSpec(kind: .dissolve, duration: 1)
private let sourceA = FakeSource(contentID: SceneKit.id(1))
private let sourceB = FakeSource(contentID: SceneKit.id(2))
private let sourceC = FakeSource(contentID: SceneKit.id(3))

private func name(_ source: FakeSource) -> String {
    "\(source.contentID.uuidString.suffix(1))v\(source.version)"
}

@Suite("LayerSlot")
struct LayerSlotTests {
    @Test("Dựng lại tại chỗ (video mở muộn, M4): thay nội dung đích, không chuyển cảnh; đang hoà tan thì thay đích")
    func reresolveInPlace() {
        var slot = Slot()
        slot.update(source: sourceA, spec: .cut, time: 0, resolve: name)
        slot.reresolve { _ in "1 có video" }
        guard case .steady(let content) = slot.plan(at: 1) else {
            Issue.record("Phải hiện ổn định")
            return
        }
        #expect(content == "1 có video")
        #expect(slot.transition == nil)

        slot.update(source: sourceB, spec: dissolve, time: 10, resolve: name)
        slot.reresolve { _ in "2 có video" }
        guard case .dissolve(let from, let to, _) = slot.plan(at: 10.5) else {
            Issue.record("Phải đang hoà tan")
            return
        }
        #expect(from == "1 có video")
        #expect(to == "2 có video")

        // Dựng chưa xong thì giữ nội dung cũ.
        slot.reresolve { _ in nil }
        guard case .steady(let after) = slot.plan(at: 12) else {
            Issue.record("Phải hiện ổn định")
            return
        }
        #expect(after == "2 có video")
    }

    @Test("Cắt: thay ngay")
    func cutReplaces() {
        var slot = Slot()
        slot.update(source: sourceA, spec: .cut, time: 0, resolve: name)
        slot.update(source: sourceB, spec: .cut, time: 1, resolve: name)
        guard case .steady(let content) = slot.plan(at: 1) else {
            Issue.record("Phải hiện ổn định")
            return
        }
        #expect(content == "2v0")
        #expect(slot.transition == nil)
    }

    @Test("Hoà tan: giữa chừng trộn đều, hết thời lượng thì hiện lớp mới")
    func dissolveProgresses() {
        var slot = Slot()
        slot.update(source: sourceA, spec: .cut, time: 0, resolve: name)
        slot.update(source: sourceB, spec: dissolve, time: 10, resolve: name)
        guard case .dissolve(let from, let to, let t) = slot.plan(at: 10.5) else {
            Issue.record("Phải đang hoà tan")
            return
        }
        #expect(from == "1v0")
        #expect(to == "2v0")
        #expect(abs(t - 0.5) < 1e-9)
        guard case .dissolve(_, _, let early) = slot.plan(at: 10.25) else {
            Issue.record("Phải đang hoà tan")
            return
        }
        // Hàm êm: đầu chậm hơn tuyến tính.
        #expect(early < 0.25)
        slot.finishTransitionIfDone(at: 11)
        #expect(slot.transition == nil)
        guard case .steady(let content) = slot.plan(at: 11) else {
            Issue.record("Phải hiện ổn định")
            return
        }
        #expect(content == "2v0")
    }

    @Test("Lớp mới chưa dựng xong: giữ lớp cũ, không vẽ lớp trống; dựng xong mới bắt đầu hoà tan")
    func holdsOldLayerUntilReady() {
        var slot = Slot()
        slot.update(source: sourceA, spec: .cut, time: 0, resolve: name)
        slot.update(source: sourceB, spec: dissolve, time: 1) { _ in nil }
        guard case .steady(let held) = slot.plan(at: 1) else {
            Issue.record("Phải giữ lớp cũ")
            return
        }
        #expect(held == "1v0")
        slot.update(source: sourceB, spec: dissolve, time: 2, resolve: name)
        guard case .dissolve(_, _, let t) = slot.plan(at: 2) else {
            Issue.record("Phải bắt đầu hoà tan khi dựng xong")
            return
        }
        #expect(t == 0)
    }

    @Test("Cùng contentID, nội dung dựng lại: thay tại chỗ, không chuyển cảnh")
    func sameContentIDNoTransition() {
        var slot = Slot()
        slot.update(source: sourceA, spec: .cut, time: 0, resolve: name)
        var changed = sourceA
        changed.version = 1
        slot.update(source: changed, spec: dissolve, time: 1, resolve: name)
        #expect(slot.transition == nil)
        guard case .steady(let content) = slot.plan(at: 1) else {
            Issue.record("Phải hiện ổn định")
            return
        }
        #expect(content == "1v1")
    }

    @Test("Lớp biến mất khỏi cảnh: hoà tan ra trống rồi rảnh")
    func layerRemoved() {
        var slot = Slot()
        slot.update(source: sourceA, spec: .cut, time: 0, resolve: name)
        slot.update(source: nil, spec: dissolve, time: 1, resolve: name)
        guard case .dissolve(let from, let to, _) = slot.plan(at: 1.5) else {
            Issue.record("Phải đang hoà tan")
            return
        }
        #expect(from == "1v0")
        #expect(to == nil)
        slot.update(source: nil, spec: dissolve, time: 2, resolve: name)
        #expect(slot.isIdle)
        guard case .nothing = slot.plan(at: 2) else {
            Issue.record("Không còn gì để vẽ")
            return
        }
    }

    @Test("Cảnh mới đến giữa lúc hoà tan: xuất phát từ lớp đang tới")
    func retargetMidTransition() {
        var slot = Slot()
        slot.update(source: sourceA, spec: .cut, time: 0, resolve: name)
        slot.update(source: sourceB, spec: dissolve, time: 1, resolve: name)
        slot.update(source: sourceC, spec: dissolve, time: 1.5, resolve: name)
        guard case .dissolve(let from, let to, let t) = slot.plan(at: 1.5) else {
            Issue.record("Phải đang hoà tan")
            return
        }
        #expect(from == "2v0")
        #expect(to == "3v0")
        #expect(t == 0)
    }

    @Test("Cảnh đầu tiên với hoà tan: hiện dần từ trống")
    func firstSceneFadesIn() {
        var slot = Slot()
        slot.update(source: sourceA, spec: dissolve, time: 0, resolve: name)
        guard case .dissolve(let from, let to, _) = slot.plan(at: 0.5) else {
            Issue.record("Phải đang hoà tan")
            return
        }
        #expect(from == nil)
        #expect(to == "1v0")
    }

    @Test("Hoà tan thời lượng 0 coi như cắt")
    func zeroDurationDissolveIsCut() {
        var slot = Slot()
        slot.update(source: sourceA, spec: .cut, time: 0, resolve: name)
        slot.update(source: sourceB, spec: TransitionSpec(kind: .dissolve, duration: 0), time: 1, resolve: name)
        #expect(slot.transition == nil)
    }

    @Test("smoothstep: 0, 0.5, 1 giữ nguyên; ngoài đoạn bị kẹp")
    func smoothstepValues() {
        #expect(smoothstep(0) == 0)
        #expect(smoothstep(0.5) == 0.5)
        #expect(smoothstep(1) == 1)
        #expect(smoothstep(-1) == 0)
        #expect(smoothstep(2) == 1)
    }

    @Test("Cùng nội dung, đổi cách hiện có thời lượng hoà tan (phông Zoom): hoà tan ngắn, cắt cũng vậy")
    func inPlaceFadeDissolves() {
        var slot = Slot()
        slot.update(source: sourceA, spec: .cut, time: 0, resolve: name)
        var blurred = sourceA
        blurred.version = 1
        blurred.fade = 0.4
        slot.update(source: blurred, spec: .cut, time: 5, resolve: name)
        guard case .dissolve(let from, let to, _) = slot.plan(at: 5.2) else {
            Issue.record("Phải đang hoà tan")
            return
        }
        #expect(from == "1v0")
        #expect(to == "1v1")
        slot.finishTransitionIfDone(at: 5.4)
        guard case .steady(let content) = slot.plan(at: 5.4) else {
            Issue.record("Phải hiện ổn định")
            return
        }
        #expect(content == "1v1")
    }

    @Test("Lớp thật: chỉ bật hoặc tắt làm mờ thì hoà tan; đổi mức mờ hay đổi phần tử thì thay tại chỗ")
    func layerTargetFadesOnlyOnBlurToggle() {
        let frame = PixelRect(x: 0, y: 0, width: 10, height: 10)
        let items: [RenderItem] = [.color(RGBA(red: 0, green: 0, blue: 0), frame: frame)]
        func target(_ blur: Double?, items: [RenderItem] = items) -> LayerTarget {
            LayerTarget(
                layer: RenderLayer(
                    kind: .background, contentID: SceneKit.id(9), items: items,
                    effects: blur.map { LayerEffects(opacity: 0.55, blurRadius: $0) }),
                scale: 1)
        }
        #expect(target(28).inPlaceFade(from: target(nil)) == LayerTarget.blurFade)
        #expect(target(nil).inPlaceFade(from: target(28)) == LayerTarget.blurFade)
        #expect(target(40).inPlaceFade(from: target(28)) == 0)
        #expect(target(nil).inPlaceFade(from: target(nil)) == 0)
        #expect(target(28, items: []).inPlaceFade(from: target(nil)) == 0)
    }

    // MARK: - Chuyển động riêng (TB.5)

    @Test("Chuyển động riêng: đổi số chạy chuyển động của lớp dù cảnh là cắt")
    func motionOverridesCut() {
        let roll = LayerMotion(kind: .roll, duration: 0.5)
        var slot = Slot()
        var first = sourceA
        first.motion = roll
        var second = sourceB
        second.motion = roll
        slot.update(source: first, spec: .cut, time: 0, resolve: name)
        // Lớp mới xuất hiện cũng chạy chuyển động (từ trống).
        guard case .motion(.roll, nil, "1v0", _) = slot.plan(at: 0.1) else {
            Issue.record("Lớp mới phải chạy chuyển động")
            return
        }
        slot.update(source: first, spec: .cut, time: 1, resolve: name)
        slot.update(source: second, spec: .cut, time: 2, resolve: name)
        guard case .motion(.roll, "1v0", "2v0", let progress) = slot.plan(at: 2.25) else {
            Issue.record("Phải đang chuyển động")
            return
        }
        // Chưa qua đường cong: LayerMotionPose tự áp.
        #expect(abs(progress - 0.5) < 1e-9)
        guard case .steady("2v0") = slot.plan(at: 2.6) else {
            Issue.record("Hết thời lượng phải hiện số mới")
            return
        }
    }

    @Test("Chuyển động riêng: lớp biến mất dùng thời lượng ẩn của lớp đang đi")
    func motionHide() {
        var shown = sourceA
        shown.motion = LayerMotion(kind: .zoom, duration: 0.52)
        var slot = Slot()
        slot.update(source: shown, spec: .cut, time: 0, resolve: name)
        slot.update(source: nil, spec: .cut, time: 5, resolve: name)
        #expect(abs((slot.transition?.duration ?? 0) - 0.38) < 1e-9)
        guard case .motion(.zoom, "1v0", nil, _) = slot.plan(at: 5.1) else {
            Issue.record("Phải đang ẩn theo chuyển động")
            return
        }
        slot.finishTransitionIfDone(at: 5.4)
        #expect(slot.isIdle)
    }

    @Test("Chuyển động riêng: cùng nội dung dựng lại thì thay tại chỗ, không chạy lại")
    func motionSameContent() {
        var shown = sourceA
        shown.motion = LayerMotion(kind: .pop, duration: 0.42)
        var slot = Slot()
        slot.update(source: shown, spec: .cut, time: 0, resolve: name)
        slot.finishTransitionIfDone(at: 1)
        var rebuilt = shown
        rebuilt.version = 1
        slot.update(source: rebuilt, spec: .cut, time: 2, resolve: name)
        #expect(slot.transition == nil)
        guard case .steady("1v1") = slot.plan(at: 2) else {
            Issue.record("Phải thay tại chỗ")
            return
        }
    }

    @Test("Chuyển động thời lượng 0 thì thay ngay")
    func motionZeroDuration() {
        var shown = sourceA
        shown.motion = LayerMotion(kind: .dissolve, duration: 0)
        var slot = Slot()
        slot.update(source: shown, spec: dissolve, time: 0, resolve: name)
        #expect(slot.transition == nil)
        guard case .steady("1v0") = slot.plan(at: 0) else {
            Issue.record("Phải thay ngay")
            return
        }
    }
}

@Suite("LayerSlot: cắt nốt ngay (F1 lần hai)")
struct LayerSlotCutNowTests {
    @Test("Đang mờ về trống: cảnh `cut` của Đồng hồ, lời nhắn không làm đứt; finishNow thì trống ngay")
    func onlyFinishNowCuts() {
        var slot = Slot()
        slot.update(source: sourceA, spec: .cut, time: 0, resolve: name)
        slot.update(source: nil, spec: dissolve, time: 5, resolve: name)
        slot.update(source: nil, spec: .cut, time: 5.3, resolve: name)
        guard case .dissolve(let from, _, _) = slot.plan(at: 5.4) else {
            Issue.record("Phải còn đang mờ")
            return
        }
        #expect(from == "1v0")
        slot.finishNow()
        #expect(slot.isIdle)
        // Không có gì đang chạy: không đổi gì.
        slot.update(source: sourceB, spec: .cut, time: 6, resolve: name)
        slot.finishNow()
        guard case .steady("2v0") = slot.plan(at: 6) else {
            Issue.record("Phải giữ lớp đang hiện")
            return
        }
    }

    @Test("Chỉ số mới mới tính là cắt; cảnh đầu, số giữ nguyên, mất số thì không")
    func tracker() {
        var tracker = CutSerialTracker()
        let serials: [UInt64?] = [nil, nil, 1, 1, 2, nil, 1]
        var cuts: [Bool] = []
        for serial in serials { cuts.append(tracker.isNewCut(serial)) }
        #expect(cuts == [false, false, true, false, true, false, true])
        var late = CutSerialTracker()
        let first = late.isNewCut(4)
        let again = late.isNewCut(4)
        #expect(!first && !again)
    }
}

@Suite("LayerSlot: hiệu ứng chữ (TE.1)")
struct LayerSlotTextMotionTests {
    static let rise = TextMotion(kind: .rise)

    fileprivate static func source(_ number: Int, motion: TextMotion? = rise) -> FakeSource {
        FakeSource(contentID: SceneKit.id(number), textMotion: motion)
    }

    @Test("Đổi trang có hiệu ứng: kế hoạch text, thời lượng theo số dòng, hết thì hiện ổn định")
    func runsAndSettles() {
        var slot = Slot()
        slot.update(source: Self.source(1), spec: dissolve, time: 0, resolve: name)
        slot.update(source: Self.source(2), spec: dissolve, time: 10, lineCount: { _ in 4 }, resolve: name)
        guard case .text(let run, let from, let to, let elapsed) = slot.plan(at: 10.3) else {
            Issue.record("Phải chạy hiệu ứng chữ")
            return
        }
        #expect(run.motion == Self.rise && from == "1v0" && to == "2v0")
        #expect(abs(elapsed - 0.3) < 1e-9)
        // 0,8 x 0,32 (trang cũ ra) + 0,5 + 3 x 0,08 = 0,996 giây.
        let duration = slot.transition?.duration ?? 0
        #expect(abs(duration - 0.996) < 1e-9)
        slot.finishTransitionIfDone(at: 11)
        guard case .steady(let content) = slot.plan(at: 11) else {
            Issue.record("Phải hiện ổn định")
            return
        }
        #expect(content == "2v0")
    }

    @Test("Bấm nhanh dưới 0,25 giây: thay ngay, kể cả lần bấm thứ ba liên tiếp")
    func burstSnaps() {
        var slot = Slot()
        slot.update(source: Self.source(1), spec: dissolve, time: 0, resolve: name)
        slot.update(source: Self.source(2), spec: dissolve, time: 5, resolve: name)
        #expect(slot.transition?.textRun != nil)
        slot.update(source: Self.source(3), spec: dissolve, time: 5.1, resolve: name)
        #expect(slot.transition == nil)
        slot.update(source: Self.source(4), spec: dissolve, time: 5.2, resolve: name)
        #expect(slot.transition == nil)
        guard case .steady(let content) = slot.plan(at: 5.2) else {
            Issue.record("Phải hiện ổn định")
            return
        }
        #expect(content == "4v0")
        slot.update(source: Self.source(5), spec: dissolve, time: 9, resolve: name)
        #expect(slot.transition?.textRun != nil)
    }

    @Test("Xoá chữ khi trang có hiệu ứng: mờ đúng thời lượng xoá lớp (0,8 giây), không phải 0,2 giây")
    func clearFadesOut() {
        var slot = Slot()
        slot.update(source: Self.source(1), spec: dissolve, time: 0, resolve: name)
        slot.finishTransitionIfDone(at: 2)
        let clear = TransitionSpec(kind: .dissolve, duration: ShowSettings.defaultClearFade)
        slot.update(source: nil, spec: clear, time: 3, resolve: name)
        #expect(slot.transition?.duration == 0.8)
        guard case .text(let run, let from, let to, _) = slot.plan(at: 3.7) else {
            Issue.record("Phải còn đang ra ở 0,7 giây")
            return
        }
        #expect(run.motion == Self.rise && run.clear == 0.8 && from == "1v0" && to == nil)
        slot.finishTransitionIfDone(at: 3.81)
        #expect(slot.isIdle)
    }

    @Test("Xoá chữ cắt ngay (⇧F3, thiết lập 0) khi trang có hiệu ứng: mất ngay")
    func clearCuts() {
        var slot = Slot()
        slot.update(source: Self.source(1), spec: dissolve, time: 0, resolve: name)
        slot.update(source: nil, spec: .cut, time: 3, resolve: name)
        #expect(slot.isIdle)
    }

    @Test("Xoá chữ ngay sau khi đổi trang vẫn mờ; trang kế bấm liền sau khi xoá thì hiện ngay")
    func clearAndBurst() {
        var slot = Slot()
        slot.update(source: Self.source(1), spec: dissolve, time: 5, resolve: name)
        slot.update(source: nil, spec: dissolve, time: 5.1, resolve: name)
        #expect(slot.transition?.duration == dissolve.duration)
        slot.update(source: Self.source(2), spec: dissolve, time: 5.2, resolve: name)
        guard case .steady("2v0") = slot.plan(at: 5.2) else {
            Issue.record("Bấm nhanh phải hiện ngay")
            return
        }
    }

    @Test("Đổi trang khi trang trước còn đang vào: nhớ lượt vào dở; trang đầu tiên vào ngay, không chờ")
    func interruptedEntry() {
        var slot = Slot()
        slot.update(source: Self.source(1), spec: dissolve, time: 0, resolve: name)
        #expect(slot.transition?.textRun?.hasOutgoing == false)
        #expect(slot.transition?.textRun?.interrupted == nil)
        slot.update(source: Self.source(2), spec: dissolve, time: 0.3, resolve: name)
        #expect(slot.transition?.textRun?.hasOutgoing == true)
        #expect(slot.transition?.textRun?.interrupted == .init(motion: Self.rise, elapsed: 0.3))
        slot.update(source: Self.source(3), spec: dissolve, time: 9, resolve: name)
        #expect(slot.transition?.textRun?.interrupted == nil)
    }

    @Test("Trang mới không có hiệu ứng: về hoà tan của cảnh")
    func withoutMotionDissolves() {
        var slot = Slot()
        slot.update(source: Self.source(1), spec: dissolve, time: 0, resolve: name)
        slot.update(source: Self.source(2, motion: nil), spec: dissolve, time: 3, resolve: name)
        #expect(slot.transition?.textRun == nil)
        guard case .dissolve = slot.plan(at: 3.5) else {
            Issue.record("Phải hoà tan")
            return
        }
    }
}
