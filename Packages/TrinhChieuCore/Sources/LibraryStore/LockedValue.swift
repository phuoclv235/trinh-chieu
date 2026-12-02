import Foundation

/// Giá trị có khoá, thay `Synchronization.Mutex` (TR.1). Trên Linux, `Mutex` khoá bằng futex trực tiếp nên Thread
/// Sanitizer không thấy quan hệ trước sau và báo tranh chấp giả; `NSLock` (pthread) thì TSan hiểu. Cùng cách dùng
/// `withLock` như `Mutex`.
final class LockedValue<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) {
        self.value = value
    }

    func withLock<Result>(_ body: (inout Value) throws -> Result) rethrows -> Result {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }
}
