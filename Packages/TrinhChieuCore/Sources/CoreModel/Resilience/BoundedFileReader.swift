import Foundation

/// Lỗi của một lần đọc tệp có thời hạn.
public enum BoundedReadError: Error, Sendable, Equatable {
    /// Quá thời hạn (ổ ngoài hoặc NAS không phản hồi): coi là hỏng, lớp giữ khung cuối.
    case timedOut(seconds: Double)
    /// Ổ chứa tệp đang có một lần đọc kẹt chưa xong: không chồng thêm luồng chờ lên ổ đó.
    case volumeUnresponsive(volume: String)
    /// Tệp lớn hơn trần cho phép.
    case tooLarge(bytes: Int, limit: Int)
    /// Không đọc được (thiếu tệp, là thư mục, mất quyền...).
    case unreadable(reason: String)
}

/// Đọc tệp ở nền, có thời hạn (TR.6 mục 3.1, quy tắc độ bền 0 và 1).
///
/// - Mỗi lần đọc chạy trên một luồng riêng, không bao giờ trên luồng gọi; quá thời hạn (mặc định 5 giây) thì trả
///   ``BoundedReadError/timedOut(seconds:)`` ngay, lần đọc kẹt vẫn chạy tiếp ở nền cho tới khi hệ điều hành trả về.
/// - Khi một lần đọc trên một ổ (`/Volumes/<tên>`, hoặc ổ hệ thống) bị kẹt quá hạn, các lần đọc mới trên cùng ổ trả
///   ``BoundedReadError/volumeUnresponsive(volume:)`` ngay, để ổ NAS bị tháo không làm dồn hàng chục luồng chờ. Lần đọc
///   kẹt trả về (ổ có lại, hoặc hệ điều hành báo lỗi) thì ổ hết bị đánh dấu, đọc tiếp như thường.
/// - Không ánh xạ tệp vào bộ nhớ (`mappedIfSafe`): ổ bị tháo khi đang đọc vùng ánh xạ làm tiến trình sập (SIGBUS).
/// - Phần đọc thật đặt được (`readData`) để test giả lập ổ treo.
public final class BoundedFileReader: Sendable {
    public static let defaultTimeout: Double = 5
    public static let defaultMaxBytes = 512 * 1_024 * 1_024

    public let timeout: Double
    public let maxBytes: Int
    private let readData: @Sendable (URL) throws -> Data
    private let state = Guarded(State())
    /// Hàng đợi tuần tự riêng chỉ để hẹn giờ: không bao giờ bị chặn, nên hạn chót đến đúng lúc kể cả khi các luồng
    /// đọc đang kẹt.
    private let timerQueue = DispatchQueue(label: "TrinhChieu.BoundedFileReader.timer", qos: .userInitiated)

    private struct State {
        /// Số lần đọc đã quá hạn mà chưa trả về, theo ổ.
        var stuck: [String: Int] = [:]
    }

    public init(
        timeout: Double = BoundedFileReader.defaultTimeout, maxBytes: Int = BoundedFileReader.defaultMaxBytes,
        readData: @escaping @Sendable (URL) throws -> Data = { try Data(contentsOf: $0) }
    ) {
        self.timeout = timeout
        self.maxBytes = maxBytes
        self.readData = readData
    }

    /// Ổ chứa một đường dẫn: `/Volumes/<tên>` cho ổ gắn thêm, `/` cho ổ hệ thống.
    public static func volume(of url: URL) -> String {
        let parts = url.standardizedFileURL.path.split(separator: "/", omittingEmptySubsequences: true)
        if parts.count >= 2, parts[0] == "Volumes" {
            return "/Volumes/\(parts[1])"
        }
        return "/"
    }

    /// Các ổ đang có lần đọc kẹt (để màn điều khiển báo "Không đọc được ổ …").
    public var unresponsiveVolumes: Set<String> {
        state.withLock { Set($0.stuck.filter { $0.value > 0 }.keys) }
    }

    /// Đọc toàn bộ tệp, trả về trong vòng `timeout` giây.
    public func read(_ url: URL) async -> Result<Data, BoundedReadError> {
        await withCheckedContinuation { (continuation: CheckedContinuation<Result<Data, BoundedReadError>, Never>) in
            start(url) { continuation.resume(returning: $0) }
        }
    }

    /// Đọc toàn bộ tệp cho mã đồng bộ (giải mã ảnh trên hàng đợi nền): chặn luồng gọi tối đa `timeout` giây, không bao
    /// giờ lâu hơn dù ổ treo. Không gọi trên luồng chính.
    public func readNow(_ url: URL) -> Result<Data, BoundedReadError> {
        let done = DispatchSemaphore(value: 0)
        let outcome = Guarded<Result<Data, BoundedReadError>?>(nil)
        start(url) { result in
            outcome.withLock { $0 = result }
            done.signal()
        }
        done.wait()
        return outcome.withLock { $0 } ?? .failure(.timedOut(seconds: timeout))
    }

    /// Bắt đầu một lần đọc; `deliver` được gọi đúng một lần, trong vòng `timeout` giây.
    private func start(_ url: URL, deliver: @escaping @Sendable (Result<Data, BoundedReadError>) -> Void) {
        let volume = Self.volume(of: url)
        if state.withLock({ ($0.stuck[volume] ?? 0) > 0 }) {
            deliver(.failure(.volumeUnresponsive(volume: volume)))
            return
        }
        let once = Guarded(false)
        let timeout = self.timeout
        let maxBytes = self.maxBytes
        let readData = self.readData
        let state = self.state
        let finish: @Sendable (Result<Data, BoundedReadError>) -> Bool = { result in
            let first = once.withLock { done -> Bool in
                guard !done else { return false }
                done = true
                return true
            }
            if first { deliver(result) }
            return first
        }
        // Lần đọc chặn chạy trên luồng riêng, không chiếm luồng của hồ GCD hay hồ async: ổ NAS treo hàng phút chỉ giữ
        // đúng một luồng ngủ.
        let worker = Thread {
            let result: Result<Data, BoundedReadError>
            do {
                let data = try readData(url)
                result =
                    data.count > maxBytes
                    ? .failure(.tooLarge(bytes: data.count, limit: maxBytes)) : .success(data)
            } catch {
                result = .failure(.unreadable(reason: "\(error)"))
            }
            if !finish(result) {
                // Lần đọc này đã bị tính là kẹt: ổ đã trả lời, gỡ dấu.
                state.withLock { $0.stuck[volume, default: 1] -= 1 }
            }
        }
        worker.name = "TrinhChieu.BoundedFileReader"
        worker.qualityOfService = .userInitiated
        worker.start()
        timerQueue.asyncAfter(deadline: .now() + timeout) {
            // Giành lượt trả lời và đánh dấu kẹt trong cùng một khoá: lần đọc trả về ngay sau đó thấy lượt đã mất và gỡ
            // đúng dấu này. Đánh dấu trước khi trả lời, để lần đọc kế tiếp thấy ngay.
            let marked = once.withLock { done -> Bool in
                guard !done else { return false }
                done = true
                state.withLock { $0.stuck[volume, default: 0] += 1 }
                return true
            }
            if marked {
                deliver(.failure(.timedOut(seconds: timeout)))
            }
        }
    }
}

extension BoundedFileReader {
    /// Bộ kiểm tệp có mặt (TR.6 PR 2): chỉ hỏi hệ điều hành tệp còn đó không, không đọc nội dung, ở nền và có thời hạn.
    /// Dùng thay `FileManager.fileExists` trên luồng chính trước khi mở video, vì ổ NAS bị tháo có thể làm lời hỏi đó
    /// chờ hàng chục giây. Tệp có: `.success` (dữ liệu rỗng); thiếu hoặc là thư mục: `.unreadable`; ổ treo: `.timedOut`
    /// rồi `.volumeUnresponsive` cho tới khi ổ trả lời.
    public static func existenceProbe(timeout: Double = BoundedFileReader.defaultTimeout) -> BoundedFileReader {
        BoundedFileReader(timeout: timeout, maxBytes: 0) { url in
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
                throw ProbeError.missing
            }
            guard !isDirectory.boolValue else { throw ProbeError.directory }
            return Data()
        }
    }

    private enum ProbeError: Error, CustomStringConvertible {
        case missing
        case directory

        var description: String {
            switch self {
            case .missing: return UIText.t("Không tìm thấy tệp")
            case .directory: return UIText.t("Đường dẫn là thư mục")
            }
        }
    }
}

/// Lịch thử lại khi một tệp hỏng giữa chừng (TR.6 mục 3.1): tối đa 3 lần, cách nhau 1, 2, 5 giây; sau đó thôi, lớp giữ
/// khung cuối.
public struct RetrySchedule: Sendable, Equatable {
    public var delays: [Double]

    public init(delays: [Double] = [1, 2, 5]) {
        self.delays = delays
    }

    /// Chờ bao lâu trước lần thử lại sau lần thất bại thứ `failures` (tính từ 1); `nil` là thôi không thử nữa.
    public func delay(afterFailure failures: Int) -> Double? {
        guard failures >= 1, failures <= delays.count else { return nil }
        return delays[failures - 1]
    }
}

/// Giá trị có khoá `NSLock` (Thread Sanitizer hiểu được trên Linux, xem `LockedValue` của LibraryStore).
final class Guarded<Value>: @unchecked Sendable {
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
