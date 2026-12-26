import Foundation
import Lighting

#if canImport(Glibc)
    import Glibc
#elseif canImport(Darwin)
    import Darwin
#endif

/// Cổng nối tiếp mở bằng POSIX (`open` + `termios`), không chờ, 8N1. Dùng cho dây ENTTEC DMX USB Pro: macOS có sẵn
/// driver FTDI nên dây hiện thành `/dev/cu.usbserial-<sê-ri>`, không cần cài gì.
public final class SerialPort: @unchecked Sendable {
    private let lock = NSLock()
    private var descriptor: Int32
    /// Phần cuối của khung trước chưa ghi được (bộ đệm đầy giữa khung). Ghi trước khung sau để luồng byte không bị cắt
    /// giữa gói (D25).
    private var leftover: [UInt8] = []
    public let path: String

    /// Mở cổng. Đường dẫn không có, tệp thường, thiết bị bận: ném ``DMXIOError`` ngay, không treo (`O_NONBLOCK`).
    public init(path: String) throws {
        self.path = path
        let opened = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard opened >= 0 else {
            descriptor = -1
            throw DMXIOError.fromErrno(errno, operation: LightingUIText.s("mở %@", "\(path)"))
        }
        descriptor = opened
        // Lỗi từ đây: deinit đóng.
        guard isatty(opened) == 1 else {
            throw DMXIOError(kind: .notSerialPort, code: ENOTTY, operation: LightingUIText.s("mở %@", "\(path)"))
        }
        var options = termios()
        guard tcgetattr(opened, &options) == 0 else {
            throw DMXIOError.fromErrno(errno, operation: LightingUIText.t("đọc cấu hình cổng"))
        }
        cfmakeraw(&options)
        // ENTTEC Pro không quan tâm tốc độ baud; đặt 57600 cho đúng mẫu của hãng.
        cfsetispeed(&options, speed_t(B57600))
        cfsetospeed(&options, speed_t(B57600))
        options.c_cflag |= tcflag_t(CS8 | CLOCAL | CREAD)
        options.c_cflag &= ~tcflag_t(PARENB | CSTOPB)
        guard tcsetattr(opened, TCSANOW, &options) == 0 else {
            throw DMXIOError.fromErrno(errno, operation: LightingUIText.t("đặt cấu hình cổng"))
        }
    }

    deinit {
        if descriptor >= 0 { Self.closeDescriptor(descriptor) }
    }

    /// Ghi hết `bytes` nếu bộ đệm còn chỗ. Không chờ: bộ đệm đầy ngay đầu khung thì trả ``DMXIOError/Kind/wouldBlock``
    /// và bỏ cả khung (khung sau thay khung này, không dồn). Đầy giữa khung thì giữ phần còn lại, lần ghi sau gửi nốt
    /// phần đó trước rồi mới tới khung mới, để thiết bị không nhận nửa gói nối vào gói sau.
    @discardableResult
    public func write(_ bytes: [UInt8]) -> DMXIOError? {
        lock.lock()
        defer { lock.unlock() }
        guard descriptor >= 0 else { return DMXIOError(kind: .deviceLost, code: EBADF, operation: "ghi \(path)") }
        if !leftover.isEmpty {
            switch writeSome(leftover) {
            case .failure(let error):
                return error
            case .success(let written):
                leftover.removeFirst(written)
                if !leftover.isEmpty { return DMXIOError(kind: .wouldBlock, code: EAGAIN, operation: "ghi \(path)") }
            }
        }
        switch writeSome(bytes) {
        case .failure(let error):
            return error
        case .success(let written):
            if written == bytes.count { return nil }
            if written > 0 { leftover = Array(bytes[written...]) }
            return DMXIOError(kind: .wouldBlock, code: EAGAIN, operation: "ghi \(path)")
        }
    }

    /// Ghi tới khi hết hoặc bộ đệm đầy; trả số byte đã ghi. Lỗi thật (không phải đầy) thì trả lỗi.
    private func writeSome(_ bytes: [UInt8]) -> Result<Int, DMXIOError> {
        var offset = 0
        while offset < bytes.count {
            let written = bytes.withUnsafeBytes { raw in
                Self.writeDescriptor(descriptor, raw.baseAddress.map { $0 + offset }, raw.count - offset)
            }
            if written < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK { return .success(offset) }
                return .failure(DMXIOError.fromErrno(errno, operation: "ghi \(path)"))
            }
            if written == 0 { return .success(offset) }
            offset += written
        }
        return .success(offset)
    }

    /// Đọc những byte đang có, không chờ (cho test).
    public func readAvailable(maximum: Int = 4_096) -> [UInt8] {
        lock.lock()
        defer { lock.unlock() }
        guard descriptor >= 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: maximum)
        let count = buffer.withUnsafeMutableBytes { Self.readDescriptor(descriptor, $0.baseAddress, $0.count) }
        return count > 0 ? Array(buffer.prefix(count)) : []
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        if descriptor >= 0 {
            Self.closeDescriptor(descriptor)
            descriptor = -1
        }
        leftover = []
    }

    /// Các cổng có thể là dây ENTTEC: `/dev/cu.usbserial-*` (macOS), `/dev/ttyUSB*` (Linux).
    public static func candidatePorts(directory: String = "/dev") -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory)) ?? []
        return names.filter { $0.hasPrefix("cu.usbserial") || $0.hasPrefix("ttyUSB") }.sorted()
            .map { "\(directory)/\($0)" }
    }

    private static func writeDescriptor(_ fd: Int32, _ pointer: UnsafeRawPointer?, _ count: Int) -> Int {
        #if canImport(Glibc)
            return Glibc.write(fd, pointer, count)
        #else
            return Darwin.write(fd, pointer, count)
        #endif
    }

    private static func readDescriptor(_ fd: Int32, _ pointer: UnsafeMutableRawPointer?, _ count: Int) -> Int {
        #if canImport(Glibc)
            return Glibc.read(fd, pointer, count)
        #else
            return Darwin.read(fd, pointer, count)
        #endif
    }

    private static func closeDescriptor(_ value: Int32) {
        #if canImport(Glibc)
            _ = Glibc.close(value)
        #else
            _ = Darwin.close(value)
        #endif
    }
}
