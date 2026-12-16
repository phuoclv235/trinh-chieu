import Foundation

/// Phía Hệ thống của một đầu ra: vùng nhớ chung hai ngăn và bộ chọn ngăn (TR.3 PR 2). Một hàng đợi chụp dùng một
/// giá trị (không khoá bên trong); `CurtainClient` của ứng dụng bọc nó trong khoá.
///
/// Thứ tự một lần chụp: `beginWrite()` lấy ngăn và con trỏ, chép byte, `finishWrite(slot:)` lấy tin `frame` để gửi.
public final class CurtainOutputBuffer: @unchecked Sendable {
    public let output: CurtainOutput
    private let memory: CurtainSharedMemory
    private var slots = CurtainSlots()

    /// Tạo vùng nhớ cho `output`; `nil` khi tạo không được (hết RAM, tên trùng).
    public init?(output: CurtainOutput) {
        guard output.isValid,
            let memory = CurtainSharedMemory.create(name: output.shmName, byteCount: output.sharedMemoryByteCount)
        else { return nil }
        self.output = output
        self.memory = memory
    }

    /// Ngăn được ghi bây giờ và con trỏ tới đầu ngăn; `nil` khi Màn chắn chưa báo chép xong ngăn kia (bỏ lần chụp).
    public func beginWrite() -> (slot: Int, bytes: UnsafeMutableRawPointer)? {
        guard let slot = slots.nextSlot(), let offset = output.offset(ofSlot: slot),
            let base = memory.mutableBytes
        else { return nil }
        return (slot, base + offset)
    }

    /// Ghi xong: công bố ngăn, trả tin để gửi Màn chắn.
    public func finishWrite(slot: Int) -> CurtainMessage? {
        guard let sequence = slots.publish(slot) else { return nil }
        return .frame(outputID: output.id, slot: slot, sequence: sequence)
    }

    /// Màn chắn báo `copied`.
    public func markCopied(through sequence: UInt64) {
        slots.markCopied(through: sequence)
    }

    /// Bỏ tên vùng nhớ (Màn chắn đã ánh xạ thì vẫn giữ được hình).
    public func unlink() {
        CurtainSharedMemory.unlink(name: output.shmName)
    }
}
