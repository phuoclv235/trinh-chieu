import Foundation
import Testing

@testable import CoreModel

/// Xoá chương trình buổi nhóm (2026-12-20): khi nào chặn.
@MainActor @Suite("ShowState: xoá chương trình")
struct PlanDeletionTests {
    @Test("Không có gì đang chiếu: xoá được mọi chương trình")
    func nothingLive() {
        let harness = ControllerHarness()
        #expect(harness.state.planDeletionBlock(harness.library.plan.id) == nil)
        #expect(harness.state.planDeletionBlock(UUID()) == nil)
    }

    @Test("Mục của chương trình đang lên màn: chặn; chương trình khác vẫn xoá được")
    func planItemOnAir() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.planItem(205), slideIndex: 0))
        #expect(harness.state.planDeletionBlock(harness.library.plan.id) == .onAir)
        #expect(harness.state.planDeletionBlock(UUID()) == nil)
    }

    @Test("Chiếu thẳng bộ trình chiếu, không qua mục: không chặn")
    func directPresentationOnAir() {
        let harness = ControllerHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.state.planDeletionBlock(harness.library.plan.id) == nil)
    }

    @Test("Đang khoá: chặn chương trình đang chạy, không chặn chương trình khác")
    func locked() {
        var state = ShowState()
        let running = UUID()
        state.activePlanID = running
        state.isLocked = true
        #expect(state.planDeletionBlock(running) == .locked)
        #expect(state.planDeletionBlock(UUID()) == nil)
        state.isLocked = false
        #expect(state.planDeletionBlock(running) == nil)
    }

    @Test("Mỗi lý do có câu giải thích")
    func messages() {
        #expect(!PlanDeletionBlock.locked.message.isEmpty)
        #expect(PlanDeletionBlock.onAir.message != PlanDeletionBlock.locked.message)
    }
}
