/// Vòng đời các luồng bắt hình (TZ.4 PR 2): khi nào bắt đầu, dừng, thử lại. Hàm thuần của thời gian (giây trên đồng
/// hồ đơn điệu), không gọi ScreenCaptureKit; lớp bắt hình trên Mac làm theo các ``Action`` nó trả về.
///
/// - Nguồn được cần (``InputDemand``) mà chưa chạy: bắt đầu. Lời gọi bắt đầu quá ``callTimeoutSeconds`` thì coi như
///   hỏng.
/// - Hỏng, mất hình, chưa có cửa sổ: thử lại sau 1, 2, 5 giây rồi mỗi 5 giây, không bao giờ bỏ hẳn (quy tắc 0b: rớt
///   rồi có lại thì chạy tiếp, không bấm gì).
/// - Thôi cần: dừng sau ``lingerSeconds`` (lướt qua các trang không bật tắt luồng liên tục); cần lại trong lúc đó
///   thì chạy tiếp, không tạo luồng mới.
public struct CaptureSupervisor: Sendable, Equatable {
    /// Thôi cần bao lâu thì dừng luồng.
    public static let lingerSeconds = 2.0
    /// Nhịp thử lại theo số lần hỏng liền nhau; hết dãy thì giữ số cuối.
    public static let retryDelays: [Double] = [1, 2, 5]
    /// Thời hạn của một lời gọi ScreenCaptureKit (liệt kê, bắt đầu, dừng).
    public static let callTimeoutSeconds = 5.0
    /// Nguồn bắt hình mất hình: lớp giữ khung cuối tối đa chừng này giây rồi trống (trong suốt).
    public static let frameHoldSeconds = 5.0

    /// Vì sao nguồn đang chờ.
    public enum Reason: Sendable, Hashable {
        /// Chưa có cửa sổ, ứng dụng hay màn hình khớp (đóng, thu nhỏ, rút màn).
        case noTarget
        /// Lời gọi bắt đầu báo lỗi.
        case failed
        /// Lời gọi bắt đầu quá thời hạn.
        case timedOut
        /// Luồng đang chạy thì dừng (cửa sổ đóng, ứng dụng thoát).
        case lost
        /// Quyền Ghi màn hình (nguồn bắt hình) hoặc quyền Camera (TV.1) bị chặn hay thu hồi.
        case notPermitted
        /// Camera đang được ứng dụng khác dùng (TV.1 PR 2); vẫn thử lại theo nhịp cũ.
        case inUse
    }

    public enum Phase: Sendable, Hashable {
        /// Lời gọi bắt đầu đang chạy từ `since`.
        case starting(since: Double)
        case running
        /// Chờ tới `retryAt` rồi thử lại.
        case waiting(retryAt: Double, reason: Reason)
        /// Thôi cần nhưng vẫn chạy tới `stopAt`.
        case lingering(stopAt: Double)
    }

    public enum Action: Sendable, Hashable {
        case start(InputSourceID)
        /// Dừng luồng (hoặc huỷ lời gọi bắt đầu đang chạy) của nguồn.
        case stop(InputSourceID)
    }

    /// Kết quả báo một lần bắt đầu xong (``didStart(_:attempt:)``).
    public enum StartOutcome: Sendable, Hashable {
        /// Đúng lần đang chờ: nguồn chạy.
        case accepted
        /// Nguồn không còn được cần, hoặc lần này đã bị coi là quá hạn mà chưa có lần mới: dừng luồng vừa mở.
        case unwanted
        /// Đã có lần bắt đầu mới hơn cho nguồn này: bỏ qua, không dừng gì (lần mới đang dùng cùng luồng).
        case stale
    }

    public private(set) var phases: [InputSourceID: Phase] = [:]
    /// Số lần hỏng liền nhau, để chọn nhịp thử lại.
    private var failures: [InputSourceID: Int] = [:]
    /// Mã của lần bắt đầu gần nhất theo nguồn. Lướt nhanh qua lại trang làm hai lần bắt đầu chồng nhau: kết quả đến muộn
    /// của lần cũ không được coi là của lần mới (dò lỗi 25/12, R3).
    private var attempts: [InputSourceID: UInt64] = [:]
    private var lastAttempt: UInt64 = 0

    /// Mốc mất hình gần đây của từng nguồn (TR.9 PR 6), để nhận ra camera chập chờn.
    private var losses: [InputSourceID: [Double]] = [:]
    /// Cắm vào thì chờ chừng này giây rồi mới thử (TR.9 PR 6): camera USB khai báo nhiều đợt, mở ngay thì hay hỏng.
    /// Màn hình, cửa sổ để 0 (thử ngay như cũ).
    public var plugSettleSeconds: Double = 0
    /// Nguồn mất hình từ ``flapThreshold`` lần trong ``flapWindowSeconds`` giây thì chờ ``flappingSettleSeconds``.
    public static let flapThreshold = 3
    public static let flapWindowSeconds = 60.0
    public static let flappingSettleSeconds = 5.0

    public init(plugSettleSeconds: Double = 0) {
        self.plugSettleSeconds = plugSettleSeconds
    }

    /// Nguồn này đang chập chờn: mất hình nhiều lần trong một phút gần đây.
    public func isFlapping(_ id: InputSourceID, now: Double) -> Bool {
        (losses[id] ?? []).filter { now - $0 <= Self.flapWindowSeconds }.count >= Self.flapThreshold
    }

    /// Nhịp chờ sau `failures` lần hỏng liền nhau (0 là lần đầu): 1, 2, 5, 5… giây.
    public static func retryDelay(afterFailures failures: Int) -> Double {
        retryDelays[min(max(failures, 0), retryDelays.count - 1)]
    }

    /// Có còn vẽ khung cuối của nguồn mất hình từ `lostAt` không. `nil`: chưa mất hình.
    public static func holdsFrame(lostAt: Double?, now: Double, limit: Double = frameHoldSeconds) -> Bool {
        guard let lostAt else { return true }
        return now - lostAt < limit
    }

    /// Cập nhật theo danh sách nguồn đang cần (thứ tự ưu tiên của ``InputDemand``) lúc `now`. Gọi mỗi khi danh sách
    /// đổi và khi tới ``nextDeadline``.
    public mutating func update(demanded: [InputSourceID], now: Double) -> [Action] {
        var actions: [Action] = []
        let wanted = Set(demanded)
        for id in demanded {
            switch phases[id] {
            case nil:
                beginAttempt(id, now: now)
                actions.append(.start(id))
            case .lingering:
                phases[id] = .running
            case .waiting(let retryAt, _) where now >= retryAt:
                beginAttempt(id, now: now)
                actions.append(.start(id))
            case .starting(let since) where now - since >= Self.callTimeoutSeconds:
                actions.append(.stop(id))
                wait(id, reason: .timedOut, now: now)
            case .running, .waiting, .starting:
                break
            }
        }
        for id in phases.keys.sorted() where !wanted.contains(id) {
            switch phases[id] {
            case .running:
                phases[id] = .lingering(stopAt: now + Self.lingerSeconds)
            case .lingering(let stopAt) where now >= stopAt:
                forget(id)
                actions.append(.stop(id))
            case .starting:
                forget(id)
                actions.append(.stop(id))
            case .waiting:
                forget(id)
            case .lingering, nil:
                break
            }
        }
        return actions
    }

    /// Mã của lần bắt đầu đang chạy hay gần nhất của nguồn; lớp bắt hình đọc ngay khi nhận ``Action/start(_:)`` rồi
    /// trả lại ở ``didStart(_:attempt:)``, ``didFail(_:attempt:reason:now:)``.
    public func attempt(of id: InputSourceID) -> UInt64? {
        attempts[id]
    }

    /// Lời gọi bắt đầu xong. `false`: nguồn không còn được cần (hoặc lời gọi đã bị coi là quá hạn), lớp bắt hình phải
    /// dừng luồng vừa mở.
    public mutating func didStart(_ id: InputSourceID) -> Bool {
        didStart(id, attempt: nil) == .accepted
    }

    /// Lời gọi bắt đầu của lần `attempt` xong (`nil`: không phân biệt lần, như ``didStart(_:)``).
    public mutating func didStart(_ id: InputSourceID, attempt: UInt64?) -> StartOutcome {
        if let attempt, let current = attempts[id], attempt != current {
            return .stale
        }
        guard case .starting = phases[id] else {
            return .unwanted
        }
        phases[id] = .running
        failures[id] = nil
        return .accepted
    }

    /// Lời gọi bắt đầu hỏng (hoặc chưa có đích khớp, hoặc chưa được phép).
    public mutating func didFail(_ id: InputSourceID, reason: Reason, now: Double) {
        didFail(id, attempt: nil, reason: reason, now: now)
    }

    /// Lời gọi bắt đầu của lần `attempt` hỏng; lần cũ hơn lần đang chạy thì bỏ qua.
    public mutating func didFail(_ id: InputSourceID, attempt: UInt64?, reason: Reason, now: Double) {
        if let attempt, let current = attempts[id], attempt != current {
            return
        }
        guard case .starting = phases[id] else {
            return
        }
        wait(id, reason: reason, now: now)
    }

    private mutating func beginAttempt(_ id: InputSourceID, now: Double) {
        lastAttempt &+= 1
        attempts[id] = lastAttempt
        phases[id] = .starting(since: now)
    }

    /// Luồng đang chạy tự dừng (cửa sổ đóng, ứng dụng thoát, lỗi). Đang chờ dừng thì thôi luôn, không nối lại.
    public mutating func didLose(_ id: InputSourceID, now: Double) {
        switch phases[id] {
        case .running:
            let recent = (losses[id] ?? []).filter { now - $0 <= Self.flapWindowSeconds }
            losses[id] = recent + [now]
            wait(id, reason: .lost, now: now)
            if isFlapping(id, now: now), case .waiting(let retryAt, let reason) = phases[id] {
                phases[id] = .waiting(retryAt: max(retryAt, now + Self.flappingSettleSeconds), reason: reason)
            }
        case .lingering:
            forget(id)
        case .starting, .waiting, nil:
            break
        }
    }

    /// Việc lớp bắt hình phải làm sau ``restart(_:now:)``.
    public enum Restart: Sendable, Equatable {
        /// Dừng luồng đang chạy rồi mở lại theo cài đặt mới, với mã lần bắt đầu mới (``attempt(of:)``).
        case reopen
        /// Nguồn đang chờ dừng (thôi cần): dừng hẳn ngay, lần cần sau mở theo cài đặt mới.
        case stop
        /// Không có luồng nào mở: lần thử kế tiếp tự dùng cài đặt mới.
        case nothing
    }

    /// Cài đặt của nguồn đổi (đổi cửa sổ, tần số khung, thiết bị camera, lật gương; dò lỗi 25/12, M6). Trước đây luồng
    /// đang chạy giữ cài đặt cũ tới khi nguồn nghỉ quá ``lingerSeconds``. Đang mở hay đang chạy: bắt đầu lần mới ngay
    /// (kết quả của lần cũ thành cũ); đang chờ dừng: quên luôn; đang chờ thử lại: thử ngay, không đổi số lần hỏng.
    public mutating func restart(_ id: InputSourceID, now: Double) -> Restart {
        switch phases[id] {
        case .running, .starting:
            beginAttempt(id, now: now)
            return .reopen
        case .lingering:
            forget(id)
            return .stop
        case .waiting(_, let reason):
            phases[id] = .waiting(retryAt: now, reason: reason)
            return .nothing
        case nil:
            return .nothing
        }
    }

    /// Thiết bị vừa cắm vào (camera, màn hình): mọi nguồn đang chờ thử lại sau ``plugSettleSeconds`` (chờ đứng yên,
    /// TR.9), không đợi hết nhịp 5 giây; nguồn đang chập chờn chờ ``flappingSettleSeconds``. Chỉ kéo mốc sớm lại, không
    /// lùi. Không đổi số lần hỏng (cắm vào mà vẫn hỏng thì nhịp vẫn giãn như cũ).
    public mutating func retryWaitingNow(now: Double) {
        for (id, phase) in phases {
            guard case .waiting(let retryAt, let reason) = phase else { continue }
            let settle = isFlapping(id, now: now) ? Self.flappingSettleSeconds : plugSettleSeconds
            let target = now + max(0, settle)
            if retryAt > target { phases[id] = .waiting(retryAt: target, reason: reason) }
        }
    }

    /// Mốc gần nhất cần gọi lại ``update(demanded:now:)``; `nil`: không có việc hẹn giờ.
    public var nextDeadline: Double? {
        phases.values.compactMap { phase -> Double? in
            switch phase {
            case .starting(let since):
                return since + Self.callTimeoutSeconds
            case .waiting(let retryAt, _):
                return retryAt
            case .lingering(let stopAt):
                return stopAt
            case .running:
                return nil
            }
        }
        .min()
    }

    private mutating func wait(_ id: InputSourceID, reason: Reason, now: Double) {
        let count = failures[id] ?? 0
        phases[id] = .waiting(retryAt: now + Self.retryDelay(afterFailures: count), reason: reason)
        failures[id] = count + 1
    }

    private mutating func forget(_ id: InputSourceID) {
        phases[id] = nil
        failures[id] = nil
        losses[id] = nil
        // Giữ mã lần gần nhất: kết quả đến muộn sau khi thôi cần vẫn nhận ra là lần nào (`unwanted` nếu đúng lần đó).
    }
}
