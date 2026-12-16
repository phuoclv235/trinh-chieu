import CCurtainShm
import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// Một vùng nhớ chung POSIX đã ánh xạ (TR.3 mục 1.2). Hệ thống tạo (đọc ghi), Màn chắn mở (chỉ đọc). Hình chỉ nằm
/// trong RAM, không ra đĩa. Gỡ ánh xạ khi giá trị được giải phóng; tên phải bỏ riêng (`unlink`).
///
/// Mọi lỗi trả `nil` hoặc `false`, không ném, không dừng tiến trình.
public final class CurtainSharedMemory: @unchecked Sendable {
    public let name: String
    public let byteCount: Int
    public let isWritable: Bool
    private let base: UnsafeMutableRawPointer

    private init(name: String, byteCount: Int, writable: Bool, base: UnsafeMutableRawPointer) {
        self.name = name
        self.byteCount = byteCount
        isWritable = writable
        self.base = base
    }

    deinit {
        munmap(base, byteCount)
    }

    /// Tạo mới cỡ `byteCount` (tên đã có thì lỗi `nil`, không ghi đè vùng của bên khác).
    public static func create(name: String, byteCount: Int) -> CurtainSharedMemory? {
        guard CurtainNames.isValidShmName(name), byteCount > 0 else { return nil }
        let fd = tc_shm_create(name, byteCount)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard let base = map(fd: fd, byteCount: byteCount, writable: true) else {
            _ = tc_shm_unlink(name)
            return nil
        }
        return CurtainSharedMemory(name: name, byteCount: byteCount, writable: true, base: base)
    }

    /// Mở vùng đã có, chỉ đọc. `nil` khi không có hoặc nhỏ hơn `minimumByteCount` (bên tạo nói sai cỡ).
    public static func openReadOnly(name: String, minimumByteCount: Int) -> CurtainSharedMemory? {
        guard CurtainNames.isValidShmName(name), minimumByteCount > 0 else { return nil }
        let fd = tc_shm_open_readonly(name)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, Int(info.st_size) >= minimumByteCount else { return nil }
        guard let base = map(fd: fd, byteCount: minimumByteCount, writable: false) else { return nil }
        return CurtainSharedMemory(name: name, byteCount: minimumByteCount, writable: false, base: base)
    }

    /// Bỏ tên (vùng nhớ vẫn sống tới khi mọi bên đã gỡ ánh xạ). Gọi nhiều lần không sao.
    @discardableResult
    public static func unlink(name: String) -> Bool {
        guard CurtainNames.isValidShmName(name) else { return false }
        return tc_shm_unlink(name) == 0
    }

    /// Con trỏ ghi; `nil` với vùng chỉ đọc.
    public var mutableBytes: UnsafeMutableRawPointer? { isWritable ? base : nil }

    /// Con trỏ đọc.
    public var bytes: UnsafeRawPointer { UnsafeRawPointer(base) }

    /// Chép `count` byte từ vị trí `offset` ra `destination`; `false` khi ra ngoài biên.
    public func copy(offset: Int, count: Int, into destination: UnsafeMutableRawPointer) -> Bool {
        guard offset >= 0, count >= 0, offset <= byteCount, count <= byteCount - offset else { return false }
        destination.copyMemory(from: base + offset, byteCount: count)
        return true
    }

    private static func map(fd: Int32, byteCount: Int, writable: Bool) -> UnsafeMutableRawPointer? {
        let protection = writable ? (PROT_READ | PROT_WRITE) : PROT_READ
        let pointer = mmap(nil, byteCount, protection, MAP_SHARED, fd, 0)
        guard let pointer, pointer != MAP_FAILED else { return nil }
        return pointer
    }
}
