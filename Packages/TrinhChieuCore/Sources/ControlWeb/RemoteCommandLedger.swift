import Foundation

/// Kết quả một lệnh remote, gửi lại cho trang (`POST /remote/do`). Tên trường là hợp đồng với `app.js`.
public struct RemoteActionResult: Sendable, Hashable, Codable {
    /// `applied` hoặc `ignored`.
    public var result: String
    /// Vì sao bị bỏ qua: `locked`, `stale`, `unavailable`... `nil` khi đã chạy.
    public var reason: String?
    /// `seq` lớn nhất máy chủ đã nhận của thiết bị; chỉ gửi kèm `stale` để trang (vừa tải lại) đếm tiếp từ đó.
    public var lastSeq: Int?

    public init(result: String, reason: String? = nil, lastSeq: Int? = nil) {
        self.result = result
        self.reason = reason
        self.lastSeq = lastSeq
    }

    public static let applied = RemoteActionResult(result: "applied")

    public static func ignored(_ reason: String) -> RemoteActionResult {
        RemoteActionResult(result: "ignored", reason: reason)
    }

    /// Lệnh cùng `seq` đang chạy.
    public static let pending = RemoteActionResult.ignored("pending")

    public var isApplied: Bool { result == "applied" }
}

/// Chống bấm đúp và giới hạn tốc độ lệnh remote theo từng thiết bị (giai đoạn 5, mục 2.4). Thuần, có trần bộ nhớ.
///
/// Mỗi lệnh mang `seq` tăng dần theo thiết bị. Gặp lại một `seq` còn nhớ thì trả kết quả cũ, không chạy lần hai (trang
/// gửi lại khi mất mạng không làm nhảy hai trang). `seq` không lớn hơn số lớn nhất đã thấy mà không còn nhớ thì bỏ qua
/// (`stale`); trả lời `stale` mang `lastSeq` để trang vừa tải lại đếm tiếp từ đó.
public struct RemoteCommandLedger: Sendable {
    public struct Limits: Sendable, Hashable {
        /// Số `seq` nhớ mỗi thiết bị.
        public var remembered = 64
        /// Số lệnh tối đa mỗi thiết bị trong `window` giây.
        public var maxPerWindow = 20
        public var window: TimeInterval = 1

        public init() {}
    }

    public enum Decision: Sendable, Hashable {
        /// Chạy lệnh, rồi gọi `record`.
        case proceed
        /// Đã chạy rồi: trả lại kết quả này.
        case duplicate(RemoteActionResult)
        /// `seq` cũ hơn phần còn nhớ: bỏ qua.
        case stale
        /// Quá nhanh (HTTP 429).
        case rateLimited
    }

    struct DeviceLog: Sendable {
        var results: [Int: RemoteActionResult] = [:]
        var order: [Int] = []
        var highest = 0
        var recent: [Date] = []
    }

    public let limits: Limits
    private var logs: [String: DeviceLog] = [:]

    public init(limits: Limits = Limits()) {
        self.limits = limits
    }

    /// Xét một lệnh trước khi chạy. Lệnh `proceed` được tính vào giới hạn tốc độ.
    public mutating func check(device: String, seq: Int, now: Date) -> Decision {
        var log = logs[device] ?? DeviceLog()
        defer { logs[device] = log }
        if let previous = log.results[seq] {
            return .duplicate(previous)
        }
        if seq <= log.highest {
            return .stale
        }
        log.recent.removeAll { now.timeIntervalSince($0) >= limits.window || $0 > now }
        guard log.recent.count < limits.maxPerWindow else {
            return .rateLimited
        }
        log.recent.append(now)
        // Giữ chỗ ngay: lệnh trùng tới trong lúc lệnh này còn chạy nhận `pending`, không chạy lần hai.
        log.results[seq] = .pending
        log.order.append(seq)
        log.highest = max(log.highest, seq)
        trim(&log)
        return .proceed
    }

    /// Ghi kết quả của một lệnh đã chạy (hoặc bị bỏ qua vì Khoá...). Gặp lại `seq` này thì trả đúng kết quả này.
    public mutating func record(device: String, seq: Int, result: RemoteActionResult) {
        var log = logs[device] ?? DeviceLog()
        if log.results[seq] == nil {
            log.order.append(seq)
        }
        log.results[seq] = result
        log.highest = max(log.highest, seq)
        trim(&log)
        logs[device] = log
    }

    private func trim(_ log: inout DeviceLog) {
        while log.order.count > limits.remembered {
            let oldest = log.order.removeFirst()
            log.results[oldest] = nil
        }
    }

    /// `seq` lớn nhất đã chạy của thiết bị (0 khi chưa có); gửi trong `resync`.
    public func lastSeq(device: String) -> Int {
        logs[device]?.highest ?? 0
    }

    /// Thiết bị bị gỡ: quên sổ của nó.
    public mutating func forget(device: String) {
        logs[device] = nil
    }
}
