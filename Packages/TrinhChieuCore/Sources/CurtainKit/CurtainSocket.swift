import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// Ổ cắm Unix của Màn chắn (TR.3 mục 1.2): Màn chắn nghe, Hệ thống nối vào. Chỉ POSIX, không chặn khi ghi; mọi lỗi
/// trả `nil` hoặc `false`, không ném.
public enum CurtainSocket {
    /// Kết quả một lần ghi không chặn.
    public enum WriteResult: Equatable, Sendable {
        case sent
        /// Bộ đệm ổ cắm đầy: tin bị bỏ (bên gọi bỏ tin `frame`, không xếp hàng).
        case wouldBlock
        /// Bên kia đã đóng hoặc lỗi khác.
        case closed
    }

    /// Mở ổ cắm nghe ở `path`. Tệp cũ còn sót (Màn chắn trước đã chết) thì bỏ; đã có Màn chắn khác đang nghe thì
    /// `nil` (bên gọi thoát, không tranh). Quyền tệp 0600.
    public static func listen(path: String) -> Int32? {
        guard var address = socketAddress(path) else { return nil }
        if let other = connect(path: path) {
            close(other)
            return nil
        }
        _ = unlink(path)
        let fd = socket(AF_UNIX, socketStreamType, 0)
        guard fd >= 0 else { return nil }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0, chmod(path, 0o600) == 0, systemListen(fd, 4) == 0, setNonBlocking(fd) else {
            close(fd)
            return nil
        }
        setNoSigPipe(fd)
        return fd
    }

    /// Nối vào Màn chắn đang nghe ở `path`; `nil` khi chưa có ai nghe. Mô tả trả về đã ở chế độ không chặn.
    public static func connect(path: String) -> Int32? {
        guard var address = socketAddress(path) else { return nil }
        let fd = socket(AF_UNIX, socketStreamType, 0)
        guard fd >= 0 else { return nil }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                systemConnect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0, setNonBlocking(fd) else {
            close(fd)
            return nil
        }
        setNoSigPipe(fd)
        return fd
    }

    /// Nhận một kết nối đang chờ; `nil` khi không có, hoặc bên kia không cùng người dùng (đóng ngay).
    public static func accept(listener: Int32) -> Int32? {
        let fd = systemAccept(listener, nil, nil)
        guard fd >= 0 else { return nil }
        guard isSameUser(fd), setNonBlocking(fd) else {
            close(fd)
            return nil
        }
        setNoSigPipe(fd)
        return fd
    }

    /// Ghi cả dòng hoặc không ghi gì (không để nửa dòng làm hỏng luồng tin): kiểm chỗ trống không làm được với ổ
    /// cắm, nên ghi phần còn lại ở chế độ chặn có hạn khi đã lỡ ghi một phần.
    public static func write(_ line: [UInt8], to fd: Int32) -> WriteResult {
        var offset = 0
        var waited = 0
        while offset < line.count {
            let written = line[offset...].withUnsafeBytes { buffer in
                send(fd, buffer.baseAddress, buffer.count, sendFlags)
            }
            if written > 0 {
                offset += written
                continue
            }
            let error = errno
            if written < 0, error == EINTR { continue }
            if written < 0, error == EAGAIN || error == EWOULDBLOCK {
                if offset == 0 { return .wouldBlock }
                // Đã gửi một phần: chờ tối đa 100 ms cho phần còn lại, quá thì coi như hỏng kết nối.
                guard waited < 100 else { return .closed }
                waited += 1
                usleep(1_000)
                continue
            }
            return .closed
        }
        return .sent
    }

    /// Đọc những gì đang có. `nil` khi bên kia đã đóng hoặc lỗi; mảng rỗng khi chưa có gì.
    public static func read(from fd: Int32, maxBytes: Int = 65_536) -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: maxBytes)
        while true {
            let count = buffer.withUnsafeMutableBytes { recv(fd, $0.baseAddress, maxBytes, 0) }
            if count > 0 { return Array(buffer[0..<count]) }
            if count == 0 { return nil }
            let error = errno
            if error == EINTR { continue }
            return error == EAGAIN || error == EWOULDBLOCK ? [] : nil
        }
    }

    // MARK: - Nội bộ

    private static func socketAddress(_ path: String) -> sockaddr_un? {
        let bytes = Array(path.utf8)
        var address = sockaddr_un()
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard !bytes.isEmpty, bytes.count < capacity, bytes.count <= CurtainNames.maxSocketPathBytes else {
            return nil
        }
        address.sun_family = sa_family_t(AF_UNIX)
        #if canImport(Darwin)
            address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        #endif
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            for (index, byte) in bytes.enumerated() { raw[index] = byte }
            raw[bytes.count] = 0
        }
        return address
    }

    private static func setNonBlocking(_ fd: Int32) -> Bool {
        let flags = fcntl(fd, F_GETFL)
        return flags >= 0 && fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0
    }

    /// Bên kia chết thì `send` trả lỗi thay vì gửi tín hiệu SIGPIPE làm sập tiến trình.
    private static func setNoSigPipe(_ fd: Int32) {
        #if canImport(Darwin)
            var on: Int32 = 1
            _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        #endif
    }

    private static func isSameUser(_ fd: Int32) -> Bool {
        #if canImport(Darwin)
            var uid: uid_t = 0
            var gid: gid_t = 0
            return getpeereid(fd, &uid, &gid) == 0 && uid == getuid()
        #else
            // Linux chỉ chạy test; thư mục ổ cắm đã giới hạn quyền.
            return true
        #endif
    }

    #if canImport(Darwin)
        private static let socketStreamType = SOCK_STREAM
        private static let sendFlags: Int32 = 0
    #else
        private static let socketStreamType = Int32(SOCK_STREAM.rawValue)
        private static let sendFlags = Int32(MSG_NOSIGNAL)
    #endif
}

// Tên trùng với hàm tĩnh của `CurtainSocket`: gọi hàm của hệ điều hành qua tên riêng.
private func systemListen(_ fd: Int32, _ backlog: Int32) -> Int32 {
    listen(fd, backlog)
}

private func systemConnect(_ fd: Int32, _ address: UnsafePointer<sockaddr>, _ length: socklen_t) -> Int32 {
    connect(fd, address, length)
}

private func systemAccept(
    _ fd: Int32, _ address: UnsafeMutablePointer<sockaddr>?, _ length: UnsafeMutablePointer<socklen_t>?
) -> Int32 {
    accept(fd, address, length)
}
