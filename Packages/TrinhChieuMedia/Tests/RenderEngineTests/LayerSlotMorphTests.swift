import CoreModel
import Foundation
import Testing

@testable import RenderEngine

/// Nguồn giả có vùng bao: `place` khác mà `text` giữ nguyên là "chỉ đổi chỗ" (morph được).
private struct PlacedSource: LayerSource {
    let contentID: UUID
    var text = "a"
    var place: PixelRect

    var morphBounds: PixelRect? { place }
    func morphs(from previous: PlacedSource) -> Bool { previous.text == text && previous.place != place }
}

private typealias Slot = LayerSlot<PlacedSource, String>

private let medium = LayerMorph(pace: .medium)
private let left = PixelRect(x: 0, y: 0, width: 400, height: 200)
private let right = PixelRect(x: 800, y: 100, width: 800, height: 400)

private func name(_ source: PlacedSource) -> String { "\(source.text)@\(Int(source.place.x))" }

@Suite("LayerSlot morph")
struct LayerSlotMorphTests {
    @Test("Chỉ đổi chỗ: nội dung mới hiện ngay, vùng bao đi từ chỗ cũ, hết 0,6 giây thì đứng yên ở chỗ mới")
    func morphsToNewPlace() {
        var slot = Slot()
        let id = SceneKit.id(1)
        slot.update(source: PlacedSource(contentID: id, place: left), spec: .cut, time: 0, resolve: name)
        slot.update(
            source: PlacedSource(contentID: id, place: right), spec: .cut, time: 1, morphSpec: medium, resolve: name)
        guard case .morph(let content, let start) = slot.plan(at: 1) else {
            Issue.record("Phải morph")
            return
        }
        #expect(content == "a@800")
        #expect(start == left)
        guard case .morph(_, let middle) = slot.plan(at: 1.3) else {
            Issue.record("Giữa chừng vẫn morph")
            return
        }
        #expect(abs(middle.x - 400) < 0.001)
        #expect(slot.isMoving(at: 1.3))
        guard case .steady("a@800") = slot.plan(at: 1.6) else {
            Issue.record("Hết morph phải đứng yên")
            return
        }
        #expect(!slot.isMoving(at: 1.6))
    }

    @Test("Đổi Cảnh (mã nội dung khác) mà chỉ đổi chỗ: morph, không hoà tan")
    func morphsAcrossContentIDs() {
        var slot = Slot()
        slot.update(source: PlacedSource(contentID: SceneKit.id(1), place: left), spec: .cut, time: 0, resolve: name)
        slot.update(
            source: PlacedSource(contentID: SceneKit.id(2), place: right),
            spec: TransitionSpec(kind: .dissolve, duration: 1), time: 1, morphSpec: medium, resolve: name)
        #expect(slot.transition == nil)
        guard case .morph = slot.plan(at: 1.2) else {
            Issue.record("Phải morph")
            return
        }
    }

    @Test("Đổi hướng giữa chừng: đi tiếp từ chỗ đang đứng, không nhảy về")
    func retargetsFromCurrentSpot() {
        var slot = Slot()
        let id = SceneKit.id(1)
        slot.update(source: PlacedSource(contentID: id, place: left), spec: .cut, time: 0, resolve: name)
        slot.update(
            source: PlacedSource(contentID: id, place: right), spec: .cut, time: 1, morphSpec: medium, resolve: name)
        guard case .morph(_, let before) = slot.plan(at: 1.3) else {
            Issue.record("Phải morph")
            return
        }
        slot.update(
            source: PlacedSource(contentID: id, place: left), spec: .cut, time: 1.3, morphSpec: medium,
            resolve: name)
        guard case .morph(_, let after) = slot.plan(at: 1.3) else {
            Issue.record("Phải morph")
            return
        }
        #expect(abs(after.x - before.x) < 0.001 && abs(after.width - before.width) < 0.001)
    }

    @Test("Kéo tay: bám tay trong 0,09 giây, không chờ 0,6 giây")
    func followsHand() {
        var slot = Slot()
        let id = SceneKit.id(1)
        slot.update(source: PlacedSource(contentID: id, place: left), spec: .cut, time: 0, resolve: name)
        slot.update(
            source: PlacedSource(contentID: id, place: right), spec: .cut, time: 1,
            morphSpec: LayerMorph(pace: .medium, followsHand: true), resolve: name)
        guard case .steady = slot.plan(at: 1 + LayerMorph.followDuration) else {
            Issue.record("Đã tới tay")
            return
        }
    }

    @Test("Morph Tắt (không có morph trong cảnh): nhảy thẳng như trước")
    func offJumps() {
        var slot = Slot()
        let id = SceneKit.id(1)
        slot.update(source: PlacedSource(contentID: id, place: left), spec: .cut, time: 0, resolve: name)
        slot.update(source: PlacedSource(contentID: id, place: right), spec: .cut, time: 1, resolve: name)
        guard case .steady("a@800") = slot.plan(at: 1) else {
            Issue.record("Phải nhảy")
            return
        }
    }

    @Test("Chữ đổi (phụ đề dài ra) khi không morph: thay tại chỗ, không co giãn chữ")
    func contentChangeDoesNotMorph() {
        var slot = Slot()
        let id = SceneKit.id(1)
        slot.update(source: PlacedSource(contentID: id, place: left), spec: .cut, time: 0, resolve: name)
        slot.update(
            source: PlacedSource(contentID: id, text: "b", place: right), spec: .cut, time: 1, morphSpec: medium,
            resolve: name)
        guard case .steady("b@800") = slot.plan(at: 1) else {
            Issue.record("Phải thay tại chỗ")
            return
        }
    }

    @Test("F1 lần hai (cắt nốt ngay): morph về đích ngay")
    func finishNowEndsMorph() {
        var slot = Slot()
        let id = SceneKit.id(1)
        slot.update(source: PlacedSource(contentID: id, place: left), spec: .cut, time: 0, resolve: name)
        slot.update(
            source: PlacedSource(contentID: id, place: right), spec: .cut, time: 1, morphSpec: medium, resolve: name)
        slot.finishNow()
        guard case .steady("a@800") = slot.plan(at: 1.1) else {
            Issue.record("Phải tới đích")
            return
        }
    }
}
