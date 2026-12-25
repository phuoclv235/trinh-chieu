import Foundation
import Lighting

#if canImport(Glibc)
    import Glibc
    private let datagram = Int32(SOCK_DGRAM.rawValue)
#elseif canImport(Darwin)
    import Darwin
    private let datagram = SOCK_DGRAM
#endif

/// Lỗi vào ra của đường DMX, kèm mã lỗi hệ thống và lời gợi ý tiếng Việt.
public struct DMXIOError: Error, Sendable, Hashable, LocalizedError {
    public enum Kind: String, Sendable, Hashable {
        /// macOS chặn gửi vào mạng cục bộ: chưa có quyền Mạng cục bộ.
        case localNetworkDenied
        /// Mất cáp, mạng tắt.
        case networkDown
        /// Địa chỉ sai.
        case badAddress
        /// Không có thiết bị ở đường dẫn.
        case deviceMissing
        /// Đường dẫn không phải cổng nối tiếp.
        case notSerialPort
        /// Thiết bị bị rút khi đang dùng.
        case deviceLost
        /// Cổng đang bị phần mềm khác giữ.
        case deviceBusy
        /// Bộ đệm gửi đầy: bỏ khung này.
        case wouldBlock
        case other
    }

    public var kind: Kind
    public var code: Int32
    public var operation: String

    public init(kind: Kind, code: Int32, operation: String) {
        self.kind = kind
        self.code = code
        self.operation = operation
    }

    /// Phân loại theo `errno` (TL.2 mục 2.1: tách quyền Mạng cục bộ khỏi mất cáp).
    public static func fromErrno(_ code: Int32, operation: String) -> DMXIOError {
        let kind: Kind
        switch code {
        case EHOSTUNREACH, EPERM, EACCES: kind = .localNetworkDenied
        case ENETDOWN, ENETUNREACH: kind = .networkDown
        case EADDRNOTAVAIL, EINVAL: kind = .badAddress
        case ENOENT: kind = .deviceMissing
        case ENOTTY: kind = .notSerialPort
        case ENXIO, EIO, ENODEV, EBADF: kind = .deviceLost
        case EBUSY: kind = .deviceBusy
        case EAGAIN, ENOBUFS: kind = .wouldBlock
        default: kind = .other
        }
        return DMXIOError(kind: kind, code: code, operation: operation)
    }

    public var errorDescription: String? {
        let detail = LightingUIText.s("%@: mã lỗi %@", "\(operation)", "\(code)")
        switch kind {
        case .localNetworkDenied:
            return LightingUIText.s(
                "Hệ thống chưa được gửi vào mạng cục bộ (%@). Bật quyền Mạng cục bộ trong Cài đặt hệ thống › ",
                "\(detail)")
                + LightingUIText.t("Quyền riêng tư và bảo mật.")
        case .networkDown:
            return LightingUIText.s("Mất mạng: kiểm dây mạng hoặc Wi-Fi (%@).", "\(detail)")
        case .badAddress:
            return LightingUIText.s("Địa chỉ không hợp lệ (%@).", "\(detail)")
        case .deviceMissing:
            return LightingUIText.s("Không thấy thiết bị (%@). Kiểm dây USB.", "\(detail)")
        case .notSerialPort:
            return LightingUIText.s("Đường dẫn không phải cổng nối tiếp (%@).", "\(detail)")
        case .deviceLost:
            return LightingUIText.s("Thiết bị bị rút hoặc mất kết nối (%@). Cắm lại là Hệ thống tự nhận.", "\(detail)")
        case .deviceBusy:
            return LightingUIText.s(
                "Thiết bị đang bị phần mềm khác dùng (%@). Thoát phần mềm đó rồi Hệ thống tự nhận.", "\(detail)")
        case .wouldBlock:
            return LightingUIText.s("Bộ đệm gửi đầy, bỏ một khung (%@).", "\(detail)")
        case .other:
            return LightingUIText.s("Lỗi vào ra (%@).", "\(detail)")
        }
    }
}

/// Đổi chuỗi IPv4 thành `in_addr`; `nil` nếu sai.
func ipv4(_ text: String) -> in_addr? {
    var address = in_addr()
    guard inet_pton(AF_INET, text, &address) == 1 else { return nil }
    return address
}

func socketAddress(_ host: in_addr, port: UInt16) -> sockaddr_in {
    var address = sockaddr_in()
    #if canImport(Darwin)
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    #endif
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = port.bigEndian
    address.sin_addr = host
    return address
}

func describe(_ address: sockaddr_in) -> String {
    var copy = address.sin_addr
    var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
    guard inet_ntop(AF_INET, &copy, &buffer, socklen_t(buffer.count)) != nil else { return "?" }
    return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
}

/// Ổ cắm UDP gửi không chờ: unicast, multicast, broadcast. Không ném khi gửi; trả lỗi để người gọi ghi sức khoẻ.
public final class UDPSender: @unchecked Sendable {
    private let lock = NSLock()
    private var descriptor: Int32
    /// P1: câu "gửi tới …" đã dịch, dựng một lần cho mỗi địa chỉ; gửi hỏng 40 lần mỗi giây không dựng lại.
    private var sendOperation: (host: String, text: String)?
    private var badAddressOperation: (host: String, text: String)?
    private static let lostOperation = LightingUIText.t("gửi")

    /// - Parameter interface: địa chỉ IPv4 của giao diện mạng để gửi multicast (`nil`: để hệ điều hành chọn).
    public init(interface: String? = nil) throws {
        descriptor = socket(AF_INET, datagram, 0)
        guard descriptor >= 0 else { throw DMXIOError.fromErrno(errno, operation: "socket") }
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_BROADCAST, &on, socklen_t(MemoryLayout<Int32>.size))
        var ttl: UInt8 = 8
        setsockopt(descriptor, Int32(IPPROTO_IP), IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout<UInt8>.size))
        let flags = fcntl(descriptor, F_GETFL, 0)
        _ = fcntl(descriptor, F_SETFL, flags | O_NONBLOCK)
        if let interface {
            // Lỗi sau khi đã có ổ cắm: deinit tự đóng.
            guard var address = ipv4(interface) else {
                throw DMXIOError(
                    kind: .badAddress, code: EINVAL, operation: LightingUIText.s("giao diện %@", "\(interface)"))
            }
            let result = setsockopt(
                descriptor, Int32(IPPROTO_IP), IP_MULTICAST_IF, &address, socklen_t(MemoryLayout<in_addr>.size))
            if result != 0 {
                throw DMXIOError.fromErrno(errno, operation: LightingUIText.s("chọn giao diện %@", "\(interface)"))
            }
        }
    }

    deinit {
        if descriptor >= 0 { Self.closeDescriptor(descriptor) }
    }

    /// Gửi một gói tới `host:port`. Không chờ; trả `nil` khi gửi được.
    @discardableResult
    public func send(_ bytes: [UInt8], to host: String, port: UInt16) -> DMXIOError? {
        guard let address = ipv4(host) else {
            lock.lock()
            defer { lock.unlock() }
            if badAddressOperation?.host != host {
                badAddressOperation = (host, LightingUIText.s("địa chỉ %@", "\(host)"))
            }
            return DMXIOError(kind: .badAddress, code: EINVAL, operation: badAddressOperation?.text ?? host)
        }
        var target = socketAddress(address, port: port)
        lock.lock()
        defer { lock.unlock() }
        guard descriptor >= 0 else {
            return DMXIOError(kind: .deviceLost, code: EBADF, operation: Self.lostOperation)
        }
        let sent = bytes.withUnsafeBytes { buffer in
            withUnsafePointer(to: &target) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(
                        descriptor, buffer.baseAddress, buffer.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard sent < 0 else { return nil }
        let code = errno
        if sendOperation?.host != host {
            sendOperation = (host, LightingUIText.s("gửi tới %@", "\(host)"))
        }
        return DMXIOError.fromErrno(code, operation: sendOperation?.text ?? host)
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        if descriptor >= 0 {
            Self.closeDescriptor(descriptor)
            descriptor = -1
        }
    }

    private static func closeDescriptor(_ value: Int32) {
        #if canImport(Glibc)
            _ = Glibc.close(value)
        #else
            _ = Darwin.close(value)
        #endif
    }
}

/// Ổ cắm UDP nhận (cho test vòng lặp, lệnh `listen`, dò bộ chuyển và dò nguồn tranh).
public final class UDPReceiver: @unchecked Sendable {
    private let descriptor: Int32
    /// Cổng thật đã gắn (khi xin cổng 0).
    public let port: UInt16

    /// - Parameters:
    ///   - port: 0 để hệ điều hành chọn.
    ///   - multicastGroups: nhóm multicast cần tham gia (sACN).
    public init(port: UInt16, bindAddress: String = "0.0.0.0", multicastGroups: [String] = []) throws {
        let descriptor = socket(AF_INET, datagram, 0)
        guard descriptor >= 0 else { throw DMXIOError.fromErrno(errno, operation: "socket") }
        self.descriptor = descriptor
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        #if canImport(Darwin)
            setsockopt(descriptor, SOL_SOCKET, SO_REUSEPORT, &on, socklen_t(MemoryLayout<Int32>.size))
        #endif
        guard let host = ipv4(bindAddress) else {
            UDPReceiver.closeDescriptor(descriptor)
            throw DMXIOError(
                kind: .badAddress, code: EINVAL, operation: LightingUIText.s("địa chỉ %@", "\(bindAddress)"))
        }
        var address = socketAddress(host, port: port)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            let code = errno
            UDPReceiver.closeDescriptor(descriptor)
            throw DMXIOError.fromErrno(code, operation: LightingUIText.s("gắn cổng %@", "\(port)"))
        }
        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &actual) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &length) }
        }
        self.port = UInt16(bigEndian: actual.sin_port)
        for group in multicastGroups {
            guard let groupAddress = ipv4(group) else { continue }
            var request = ip_mreq(imr_multiaddr: groupAddress, imr_interface: in_addr(s_addr: INADDR_ANY))
            setsockopt(
                descriptor, Int32(IPPROTO_IP), IP_ADD_MEMBERSHIP, &request, socklen_t(MemoryLayout<ip_mreq>.size))
        }
    }

    deinit { Self.closeDescriptor(descriptor) }

    /// Nhận một gói, chờ tối đa `timeout` giây. `nil` khi hết giờ hoặc lỗi.
    public func receive(timeout: Double) -> (bytes: [UInt8], from: String)? {
        var descriptorSet = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        let milliseconds = Int32(max(0, min(timeout, 60)) * 1_000)
        guard poll(&descriptorSet, 1, milliseconds) > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: 2_048)
        var source = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let count = buffer.withUnsafeMutableBytes { raw in
            withUnsafeMutablePointer(to: &source) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(descriptor, raw.baseAddress, raw.count, 0, $0, &length)
                }
            }
        }
        guard count > 0 else { return nil }
        return (Array(buffer.prefix(count)), describe(source))
    }

    private static func closeDescriptor(_ value: Int32) {
        #if canImport(Glibc)
            _ = Glibc.close(value)
        #else
            _ = Darwin.close(value)
        #endif
    }
}
