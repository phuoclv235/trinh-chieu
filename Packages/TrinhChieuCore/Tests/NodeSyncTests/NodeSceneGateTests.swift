import CoreModel
import Foundation
import Testing

@testable import NodeSync

@Suite("TM.1: cổng nhận cảnh của máy con")
struct NodeSceneGateTests {
    private typealias F = NodeFixtures

    private let all: (MediaID) -> Bool = { _ in true }

    private func applied(_ decision: NodeSceneDecision) -> NodePresentedScene? {
        if case .apply(let scene) = decision {
            return scene
        }
        return nil
    }

    @Test("Đúng thứ tự thì áp; trùng và tới ngược thì bỏ")
    func ordering() throws {
        var gate = NodeSceneGate(assignedTargets: [.program])
        let first = gate.receive(F.json(F.scene(1, [F.textLayer("1")])), hasMedia: all)
        #expect(applied(first)?.revision == 1)
        let second = gate.receive(F.json(F.scene(2, [F.textLayer("2")])), hasMedia: all)
        #expect(applied(second)?.revision == 2)
        #expect(gate.receive(F.json(F.scene(2, [F.textLayer("2")])), hasMedia: all) == .dropStale)
        #expect(gate.receive(F.json(F.scene(1, [F.textLayer("1")])), hasMedia: all) == .dropStale)
        let fifth = try #require(applied(gate.receive(F.json(F.scene(5, [F.textLayer("5")])), hasMedia: all)))
        #expect(fifth.isComplete)
        #expect(fifth.scene == F.scene(5, [F.textLayer("5")]))
        #expect(gate.appliedRevisions == [.program: 5])
        #expect(gate.epoch == F.epochA)
    }

    @Test("Epoch mới với revision nhỏ hơn vẫn được nhận, cho mọi Đầu ra đích")
    func newEpoch() {
        var gate = NodeSceneGate(assignedTargets: [.program, .stage])
        _ = gate.receive(F.json(F.scene(50, [F.textLayer("a")])), hasMedia: all)
        _ = gate.receive(F.json(F.scene(40, [F.textLayer("s")]), target: .stage), hasMedia: all)
        let program = gate.receive(F.json(F.scene(1, [F.textLayer("b")]), epoch: F.epochB), hasMedia: all)
        #expect(applied(program)?.revision == 1)
        #expect(applied(program)?.epoch == F.epochB)
        let stage = gate.receive(F.json(F.scene(1, [F.textLayer("t")]), target: .stage, epoch: F.epochB), hasMedia: all)
        #expect(applied(stage)?.revision == 1)
        #expect(gate.epoch == F.epochB)
    }

    @Test("JSON hỏng: giữ cảnh, đếm, báo Đầu ra đích nếu đọc được phần đầu")
    func broken() throws {
        var gate = NodeSceneGate(assignedTargets: [.program])
        _ = gate.receive(F.json(F.scene(3, [F.textLayer("a")])), hasMedia: all)
        let good = F.json(F.scene(4, [F.textLayer("b")]))
        let truncated = String(good.prefix(good.count / 2))
        #expect(gate.receive(truncated, hasMedia: all) == .incompatible(nil))
        let hologram = good.replacingOccurrences(of: "\"type\":\"text\"", with: "\"type\":\"hologram\"")
        #expect(hologram != good)
        #expect(gate.receive(hologram, hasMedia: all) == .incompatible(.program))
        #expect(gate.receive("không phải JSON", hasMedia: all) == .incompatible(nil))
        #expect(gate.receive("", hasMedia: all) == .incompatible(nil))
        #expect(gate.incompatibleCount == 4)
        #expect(gate.appliedRevisions == [.program: 3])
        // Cảnh 4 đúng vẫn áp được sau các tin hỏng.
        #expect(applied(gate.receive(good, hasMedia: all))?.revision == 4)
    }

    @Test("Đầu ra không được gán")
    func unassigned() {
        var gate = NodeSceneGate(assignedTargets: [.stage])
        #expect(gate.receive(F.json(F.scene(1, [])), hasMedia: all) == .unassigned)
        gate.setAssignedTargets([.program])
        #expect(applied(gate.receive(F.json(F.scene(1, [])), hasMedia: all)) != nil)
        gate.setAssignedTargets([])
        #expect(gate.appliedRevisions.isEmpty)
        gate.setAssignedTargets([.program])
        // Gán lại khi cảnh chưa đổi: máy chủ gửi lại cảnh cùng revision, máy con phải vẽ lại (C3).
        #expect(applied(gate.receive(F.json(F.scene(1, [])), hasMedia: all))?.revision == 1)
        #expect(gate.appliedRevisions == [.program: 1])
        // Bản trùng tới sau đó vẫn bỏ.
        #expect(gate.receive(F.json(F.scene(1, [])), hasMedia: all) == .dropStale)
        #expect(applied(gate.receive(F.json(F.scene(2, [])), hasMedia: all))?.revision == 2)
        gate.setAssignedTargets([])
        gate.setAssignedTargets([.program])
        // Gán lại không nhận cảnh cũ hơn cảnh đã nhận.
        #expect(gate.receive(F.json(F.scene(1, [])), hasMedia: all) == .dropStale)
    }

    @Test("Thiếu ảnh nền: lớp nền giữ của cảnh trước, lớp chữ đổi ngay")
    func missingBackground() throws {
        var gate = NodeSceneGate(assignedTargets: [.program])
        let oldBackground = F.imageLayer("old")
        _ = gate.receive(F.json(F.scene(1, [oldBackground, F.textLayer("Câu 1")])), hasMedia: all)
        let hasOld: (MediaID) -> Bool = { $0 == "old" }
        let next = try #require(
            applied(gate.receive(F.json(F.scene(2, [F.imageLayer("new"), F.textLayer("Câu 2")])), hasMedia: hasOld)))
        #expect(next.scene.layers == [oldBackground, F.textLayer("Câu 2")])
        #expect(next.scene.revision == 2)
        #expect(next.pendingMedia == ["new"])
        #expect(!next.isComplete)
        #expect(gate.missingMedia == ["new"])
    }

    @Test("Chưa có cảnh trước thì bỏ lớp thiếu media")
    func missingWithoutPrevious() throws {
        var gate = NodeSceneGate(assignedTargets: [.program])
        let first = try #require(
            applied(
                gate.receive(
                    F.json(F.scene(1, [F.imageLayer("bg"), F.textLayer("Chúa Nhật"), F.videoLayer("clip")])),
                    hasMedia: { _ in false })))
        #expect(first.scene.layers == [F.textLayer("Chúa Nhật")])
        #expect(first.pendingMedia == ["bg", "clip"])
    }

    @Test("Media tới thì trả cảnh thật; đã có cảnh mới hơn thì không lùi")
    func mediaArrived() throws {
        var gate = NodeSceneGate(assignedTargets: [.program])
        var available: Set<MediaID> = []
        let real = F.scene(1, [F.imageLayer("bg"), F.textLayer("A")])
        _ = gate.receive(F.json(real), hasMedia: { available.contains($0) })
        #expect(gate.mediaArrived("other", hasMedia: { _ in true }).isEmpty)
        available.insert("bg")
        let updates = gate.mediaArrived("bg", hasMedia: { available.contains($0) })
        #expect(updates.count == 1)
        #expect(updates.first?.scene == real)
        #expect(updates.first?.isComplete == true)
        #expect(gate.missingMedia.isEmpty)

        // Cảnh 2 thiếu "bg2"; cảnh 3 tới (không thiếu gì) trước khi tệp tới.
        _ = gate.receive(
            F.json(F.scene(2, [F.imageLayer("bg2"), F.textLayer("B")])), hasMedia: { available.contains($0) })
        let third = F.scene(3, [F.imageLayer("bg"), F.textLayer("C")])
        _ = gate.receive(F.json(third), hasMedia: { available.contains($0) })
        available.insert("bg2")
        #expect(gate.mediaArrived("bg2", hasMedia: { available.contains($0) }).isEmpty)
        #expect(gate.appliedRevisions == [.program: 3])
    }

    @Test("Media tới dựng từ cảnh thật mới nhất, lớp vẫn thiếu giữ lớp đang vẽ")
    func partialArrival() throws {
        var gate = NodeSceneGate(assignedTargets: [.program])
        let oldBg = F.imageLayer("old")
        let oldClip = F.videoLayer("oldclip")
        _ = gate.receive(F.json(F.scene(1, [oldBg, oldClip, F.textLayer("1")])), hasMedia: all)
        var available: Set<MediaID> = ["old", "oldclip"]
        _ = gate.receive(
            F.json(F.scene(2, [F.imageLayer("bg"), F.videoLayer("clip"), F.textLayer("2")])),
            hasMedia: { available.contains($0) })
        available.insert("bg")
        let update = try #require(gate.mediaArrived("bg", hasMedia: { available.contains($0) }).first)
        #expect(update.scene.layers == [F.imageLayer("bg"), oldClip, F.textLayer("2")])
        #expect(update.pendingMedia == ["clip"])
    }

    @Test("Lớp có key: thay theo khe key, không theo kind")
    func keyedSlots() throws {
        var gate = NodeSceneGate(assignedTargets: [.program])
        let keyedOld = F.imageLayer("k-old", kind: .overlay, key: F.regionKey)
        let plainOverlay = F.imageLayer("plain", kind: .overlay)
        _ = gate.receive(F.json(F.scene(1, [plainOverlay, keyedOld])), hasMedia: all)
        let next = try #require(
            applied(
                gate.receive(
                    F.json(F.scene(2, [F.imageLayer("k-new", kind: .overlay, key: F.regionKey)])),
                    hasMedia: { $0 != "k-new" })))
        #expect(next.scene.layers == [keyedOld])
        #expect(NodeLayerSlot(keyedOld) == .key(F.regionKey))
        #expect(NodeLayerSlot(plainOverlay) == .kind(.overlay))
    }

    @Test("Mục nguồn vào được liệt kê, cảnh không bị sửa")
    func inputs() throws {
        var gate = NodeSceneGate(assignedTargets: [.program])
        let scene = F.scene(1, [F.inputLayer(.zoomWindow), F.inputLayer(.mainCamera), F.textLayer("x")])
        let result = try #require(applied(gate.receive(F.json(scene), hasMedia: all)))
        #expect(result.scene == scene)
        #expect(result.unsupportedInputs == [.zoomWindow, .mainCamera])
        #expect(result.isComplete)
        #expect(gate.unsupportedInputs == [.mainCamera, .zoomWindow])
    }

    @Test("Báo cáo dựng từ cổng và đồng hồ")
    func report() {
        var gate = NodeSceneGate(assignedTargets: [.program])
        _ = gate.receive(F.json(F.scene(9, [F.imageLayer("bg")])), hasMedia: { _ in false })
        _ = gate.receive("rác", hasMedia: all)
        let report = gate.makeReport(
            nodeID: NodeID(F.epochB), app: NodeAppInfo(version: "1", build: "2"), displays: [],
            missingFonts: ["Inter"], clock: ClockEstimator())
        #expect(report.applied == [.program: 9])
        #expect(report.missingMedia == ["bg"])
        #expect(report.incompatibleScenes == 1)
        #expect(report.epoch == F.epochA)
        #expect(report.clock == nil)
        #expect(report.missingFonts == ["Inter"])
    }

    @Test("Tin hỏng lẻ: báo cáo hết báo cảnh không đọc được khi đầu ra đó nhận cảnh đọc được, hoặc khi epoch đổi")
    func unreadableClears() {
        var gate = NodeSceneGate(assignedTargets: [.program])
        _ = gate.receive(F.json(F.scene(1, [])), hasMedia: all)
        _ = gate.receive("rác", hasMedia: all)
        #expect(gate.unreadableSceneCount == 1)
        _ = gate.receive(F.json(F.scene(2, [])), hasMedia: all)
        #expect(gate.unreadableSceneCount == 0)
        #expect(gate.incompatibleCount == 1)
    }

    @Test("Xáo thứ tự 200 cảnh: revision đang vẽ không bao giờ giảm trong một epoch", arguments: 0..<20)
    func shuffled(seed: Int) {
        var rng = SeededGenerator(seed: UInt64(seed) &* 1_000_003 &+ 1)
        var messages: [(UInt64, OutputTarget, String)] = []
        for revision in 1...200 {
            let target = OutputTarget.allCases[Int(revision) % 3]
            let scene = F.scene(
                UInt64(revision), [F.imageLayer(MediaID("m\(revision % 7)")), F.textLayer("\(revision)")])
            messages.append((UInt64(revision), target, F.json(scene, target: target)))
            // Một số tin trùng.
            if revision % 11 == 0 {
                messages.append((UInt64(revision), target, F.json(scene, target: target)))
            }
        }
        messages.shuffle(using: &rng)
        var gate = NodeSceneGate(assignedTargets: Set(OutputTarget.allCases))
        var drawn: [OutputTarget: UInt64] = [:]
        var monotonic = true
        for (_, target, json) in messages {
            let decision = gate.receive(json, hasMedia: { $0.rawValue != "m3" })
            if case .apply(let scene) = decision {
                if let previous = drawn[target], scene.scene.revision <= previous {
                    monotonic = false
                }
                drawn[target] = scene.scene.revision
            }
            if Int.random(in: 0..<10, using: &rng) == 0 {
                for update in gate.mediaArrived("m3", hasMedia: { _ in true }) {
                    if let previous = drawn[update.target], update.scene.revision < previous {
                        monotonic = false
                    }
                    drawn[update.target] = update.scene.revision
                }
            }
        }
        #expect(monotonic)
        #expect(gate.incompatibleCount == 0)
    }
}
