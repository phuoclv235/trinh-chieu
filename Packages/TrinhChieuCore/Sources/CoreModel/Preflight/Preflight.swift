import Foundation

/// Một phép kiểm trước buổi nhóm. Chạy ở nền trên dữ liệu đã chụp; ném lỗi hay quá hạn thì chỉ phép kiểm này hỏng.
public protocol PreflightCheck: Sendable {
    /// Tên ngắn để ghi vào dòng "chưa kiểm được" (dữ liệu, không phải câu chữ giao diện).
    var name: String { get }
    func run(_ content: PreflightContent) async throws -> [PreflightFinding]
}

/// Kiểm tra trước buổi nhóm (TD.8): chạy các phép kiểm song song, mỗi phép có thời hạn, gộp và sắp kết quả. Không bao
/// giờ ném, không bao giờ chặn chiếu, không tự sửa gì.
public struct Preflight: Sendable {
    public var checks: [any PreflightCheck]
    public var perCheckTimeout: Duration
    /// Chờ hết hạn một phép kiểm; test thay bằng đồng hồ giả để kiểm "đúng hạn" không phụ thuộc tải máy.
    var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    /// Các phép kiểm nhóm Nội dung (PR 1). PR 2 thêm nhóm Máy ở tầng Mac.
    public static let contentChecks: [any PreflightCheck] = [
        MissingContentCheck(), MediaFileCheck(), EmptyContentCheck(), ThemeLookCheck(), InputSourceCheck(),
        PlannedTimeCheck(),
    ]

    public init(checks: [any PreflightCheck] = Preflight.contentChecks, perCheckTimeout: Duration = .seconds(5)) {
        self.checks = checks
        self.perCheckTimeout = perCheckTimeout
    }

    /// Kiểm `content` ở nền. Phép kiểm quá hạn hoặc ném lỗi cho đúng một dòng ``PreflightFinding/Kind/checkIncomplete``
    /// mức Biết thôi; các phép khác vẫn chạy. Tổng thời gian không quá thời hạn một phép (các phép chạy song song).
    public func run(_ content: PreflightContent, now: Date) async -> PreflightReport {
        let timeout = perCheckTimeout
        let sleep = self.sleep
        let findings = await withTaskGroup(of: [PreflightFinding].self) { group in
            for check in checks {
                group.addTask {
                    await Self.runOne(check, content: content, timeout: timeout, sleep: sleep)
                }
            }
            var all: [PreflightFinding] = []
            for await found in group {
                all.append(contentsOf: found)
            }
            return all
        }
        var seen: Set<String> = []
        let unique = findings.filter { seen.insert($0.id).inserted }
        return PreflightReport(
            findings: PreflightReport.sorted(unique, itemOrder: content.itemOrder), checkedAt: now,
            itemCount: content.items.count)
    }

    /// Chụp dữ liệu của `plan` trên luồng chính rồi kiểm ở nền.
    @MainActor public func run(
        plan: ServicePlan, provider: any ShowContentProvider, looks: [OutputTarget: UUID] = [:],
        translations: Set<String>? = nil, plannedEnd: String? = nil, now: Date
    ) async -> PreflightReport {
        let content = PreflightContent.capture(
            plan: plan, provider: provider, looks: looks, translations: translations, plannedEnd: plannedEnd)
        return await run(content, now: now)
    }

    /// Chạy `work` trong một tác vụ riêng, chạy đua với thời hạn `timeout`. Quá hạn thì huỷ `work` và trả `nil` ngay,
    /// không chờ tác vụ treo không nhận huỷ (tầng Mac dùng khi giải mã thử từng tệp, TD.8 PR 2).
    public static func withDeadline<Value: Sendable>(
        _ timeout: Duration, priority: TaskPriority? = nil, _ work: @escaping @Sendable () async -> Value?
    ) async -> Value? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Value?, Never>) in
            let once = ResumeOnce(continuation)
            let task = Task(priority: priority) {
                once.resume(await work())
            }
            // Hẹn giờ bằng GCD trên hàng đợi riêng, không bằng `Task.sleep`: tác vụ treo không nhận huỷ (bộ giải mã kẹt,
            // ổ NAS treo) có thể giữ hết luồng của hồ async, khi đó đồng hồ dạng `Task` không được chạy và thời hạn mất
            // tác dụng đúng lúc cần nó nhất.
            // Xong trước hạn thì lần gọi này không làm gì (huỷ tác vụ đã xong, tiếp tục lần hai đều bị bỏ qua).
            Self.deadlineQueue.asyncAfter(deadline: .now() + Self.seconds(timeout)) {
                task.cancel()
                once.resume(nil)
            }
        }
    }

    /// Hàng đợi chỉ để hẹn giờ của ``withDeadline(_:priority:_:)``: không bao giờ bị chặn.
    private static let deadlineQueue = DispatchQueue(label: "TrinhChieu.Preflight.deadline", qos: .userInitiated)

    static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    private enum Outcome: Sendable {
        case found([PreflightFinding])
        case failed
    }

    /// Chạy một phép kiểm trong một tác vụ riêng, chạy đua với đồng hồ hẹn giờ. Phép kiểm treo không nhận huỷ thì bị
    /// bỏ lại (tác vụ riêng, không thuộc nhóm), báo cáo không phải chờ nó.
    private static func runOne(
        _ check: any PreflightCheck, content: PreflightContent, timeout: Duration,
        sleep: @escaping @Sendable (Duration) async throws -> Void
    ) async -> [PreflightFinding] {
        let outcome = await withCheckedContinuation { (continuation: CheckedContinuation<Outcome, Never>) in
            let once = ResumeOnce(continuation)
            let work = Task {
                do {
                    once.resume(.found(try await check.run(content)))
                } catch {
                    once.resume(.failed)
                }
            }
            let timer = Task {
                try? await sleep(timeout)
                guard !Task.isCancelled else {
                    return
                }
                work.cancel()
                once.resume(.failed)
            }
            // Phép kiểm xong trước hạn thì huỷ đồng hồ, không để tác vụ ngủ thừa.
            once.onResume { timer.cancel() }
        }
        switch outcome {
        case .found(let findings):
            return findings
        case .failed:
            return [PreflightFinding(kind: .checkIncomplete, severity: .info, subject: check.name)]
        }
    }
}

/// Tiếp tục một lần duy nhất dù hai tác vụ cùng gọi.
private final class ResumeOnce<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Never>?
    private var cleanup: (@Sendable () -> Void)?
    private var resumed = false

    init(_ continuation: CheckedContinuation<Value, Never>) {
        self.continuation = continuation
    }

    /// Việc dọn khi đã tiếp tục; đã tiếp tục rồi thì làm ngay.
    func onResume(_ body: @escaping @Sendable () -> Void) {
        lock.lock()
        let done = resumed
        if !done {
            cleanup = body
        }
        lock.unlock()
        if done {
            body()
        }
    }

    func resume(_ value: Value) {
        lock.lock()
        let pending = continuation
        let after = cleanup
        continuation = nil
        cleanup = nil
        resumed = true
        lock.unlock()
        pending?.resume(returning: value)
        if pending != nil {
            after?()
        }
    }
}
