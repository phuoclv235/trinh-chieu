import Foundation
import Testing

@testable import TrinhChieu

/// Giữ màn hình thức khi có đầu ra (N4, 2026-12-25).
@Suite("Giữ màn hình thức khi có đầu ra")
@MainActor struct DisplayAwakeTests {
    /// Đếm số lần xin và trả.
    @MainActor final class Counter {
        var begun = 0
        var ended = 0
    }

    private func make() -> (DisplayAwake, Counter) {
        let counter = Counter()
        let awake = DisplayAwake(
            begin: {
                counter.begun += 1
                return NSObject()
            },
            end: { _ in counter.ended += 1 })
        return (awake, counter)
    }

    @Test("Có đầu ra thì xin một lần, tính lại nhiều lần không xin thêm; hết đầu ra thì trả")
    func holdsWhileOutputsExist() {
        let (awake, counter) = make()
        awake.update(DisplayAwake.Demand())
        #expect(!awake.isHeld && counter.begun == 0)
        awake.update(DisplayAwake.Demand(displayOutputs: 1))
        awake.update(DisplayAwake.Demand(displayOutputs: 2))
        #expect(awake.isHeld && counter.begun == 1 && counter.ended == 0)
        awake.update(DisplayAwake.Demand())
        awake.update(DisplayAwake.Demand())
        #expect(!awake.isHeld && counter.ended == 1)
        awake.update(DisplayAwake.Demand(displayOutputs: 1))
        #expect(awake.isHeld && counter.begun == 2)
    }

    @Test("Live tắt mà giữ LED đen, hay chỉ mở Cửa sổ phát, cũng giữ thức")
    func otherReasons() {
        #expect(DisplayAwake.Demand(holdsBlack: true).needsAwake)
        #expect(DisplayAwake.Demand(broadcastWindow: true).needsAwake)
        #expect(!DisplayAwake.Demand().needsAwake)
    }

    @Test("Đang giữ LED đen rồi bật Live lại: không nhả giữa chừng")
    func switchingReasonsKeepsHold() {
        let (awake, counter) = make()
        awake.update(DisplayAwake.Demand(holdsBlack: true))
        awake.update(DisplayAwake.Demand(displayOutputs: 1))
        #expect(awake.isHeld && counter.begun == 1 && counter.ended == 0)
    }
}
