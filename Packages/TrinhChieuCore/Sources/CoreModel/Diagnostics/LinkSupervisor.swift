import Foundation

/// Thông số luật giữ kết nối của một vai (TR.9 mục 4.2). Số mặc định là đề xuất, chỉnh theo từng loại thiết bị.
public struct LinkPolicy: Sendable, Hashable {
    /// Thiết bị có lại phải có mặt liên tục chừng này giây rồi mới gắn lại.
    public var settleSeconds: Double
    /// Rớt từ chừng này lần ...
    public var flapThreshold: Int
    /// ... trong chừng này giây thì vai thành "Chập chờn".
    public var flapWindowSeconds: Double
    /// Quãng chờ đứng yên khi đang chập chờn: lần đầu, rồi các lần rớt tiếp theo (giữ số cuối).
    public var flappingSettleSeconds: [Double]
    /// Hạn của một lần gắn; quá hạn tính là hỏng.
    public var attachTimeoutSeconds: Double
    /// Nhịp thử lại sau lần gắn hỏng thứ 1, 2, 3…; hết dãy thì giữ số cuối, không bao giờ bỏ hẳn (quy tắc 0b).
    public var retryDelays: [Double]
    /// Đứng yên (đã gắn, không rớt) chừng này giây thì thôi "Chập chờn".
    public var recoverSeconds: Double

    public init(
        settleSeconds: Double = 1, flapThreshold: Int = 3, flapWindowSeconds: Double = 60,
        flappingSettleSeconds: [Double] = [5, 15], attachTimeoutSeconds: Double = 5, retryDelays: [Double] = [1, 2, 5],
        recoverSeconds: Double = 120
    ) {
        self.settleSeconds = max(0, settleSeconds)
        self.flapThreshold = max(2, flapThreshold)
        self.flapWindowSeconds = max(1, flapWindowSeconds)
        self.flappingSettleSeconds = flappingSettleSeconds.isEmpty ? [5] : flappingSettleSeconds.map { max(0, $0) }
        self.attachTimeoutSeconds = max(0.1, attachTimeoutSeconds)
        self.retryDelays = retryDelays.isEmpty ? [5] : retryDelays.map { max(0, $0) }
        self.recoverSeconds = max(1, recoverSeconds)
    }

    /// Mặc định theo vai: màn hình chờ 1,5 giây vì macOS xếp lại màn nhiều đợt; mạng, máy con chờ lâu hơn.
    public static func standard(for role: DeviceRole) -> LinkPolicy {
        switch role {
        case .display: return LinkPolicy(settleSeconds: 1.5)
        case .network, .node: return LinkPolicy(settleSeconds: 2, attachTimeoutSeconds: 10)
        case .libraryDrive: return LinkPolicy(settleSeconds: 2, attachTimeoutSeconds: 10)
        case .audioOutput, .camera, .audioInput, .zoomBridge, .controlSurface, .dmxCable: return LinkPolicy()
        }
    }
}

/// Tình trạng một vai trên Bảng Tình trạng (TR.9 mục 2.2): đèn kèm chữ.
public enum LinkHealth: String, Sendable, Hashable, Codable, CaseIterable {
    /// Đã gắn, không chập chờn.
    case ok
    /// Thiết bị vắng.
    case absent
    /// Thiết bị có mặt, đang chờ đứng yên hay đang gắn lại.
    case reconnecting
    /// Rớt nhiều lần trong thời gian ngắn.
    case flapping

    public var vietnameseName: String {
        switch self {
        // giữ tiếng Việt: tên cho gói chẩn đoán
        case .ok: return "Ổn"
        // giữ tiếng Việt: tên cho gói chẩn đoán
        case .absent: return "Vắng"
        // giữ tiếng Việt: tên cho gói chẩn đoán
        case .reconnecting: return "Đang nối lại"
        // giữ tiếng Việt: tên cho gói chẩn đoán
        case .flapping: return "Chập chờn"
        }
    }
}

/// Việc bên gọi phải làm theo ``LinkSupervisor``.
public enum LinkAction: Sendable, Hashable {
    /// Đưa vai về trạng thái an toàn ngay: đầu ra giữ khung cuối, tiếng im, nguồn vào giữ hình cuối.
    case holdSafe
    /// Mở thiết bị (ở hàng đợi nền của vai) với số lần gắn `attempt`; xong thì báo ``LinkSupervisor/attachSucceeded``
    /// hay ``LinkSupervisor/attachFailed`` kèm đúng số này.
    case attach(attempt: Int)
    /// Huỷ lần gắn `attempt` đang chạy (quá hạn, thiết bị lại rớt, có việc mới thay).
    case cancel(attempt: Int)
    /// Lần gắn `attempt` xong nhưng đã bị thay: đóng ngay thứ vừa mở, không dùng.
    case discard(attempt: Int)
    /// Gắn xong: chạy tiếp từ trạng thái đang có (mở tiếng, ra hình).
    case resume
    /// Ghi một sự kiện vào Sổ sự kiện. Bộ luật chỉ biết đồng hồ đơn điệu, nên bên gọi gắn giờ thật:
    /// ``LinkAction/event(at:role:)``.
    case record(code: EventCode, count: Int = 1, duration: Double? = nil, status: Int? = nil)
    /// Vai bắt đầu chập chờn: một cảnh báo cho cả đợt, `drops` là số lần rớt trong cửa sổ.
    case warnFlapping(drops: Int)
    /// Cập nhật số lần rớt trên cảnh báo chập chờn đang hiện (không phải cảnh báo mới).
    case updateFlapping(drops: Int)
    /// Hết đợt chập chờn: gỡ cảnh báo; `drops` là tổng số lần rớt, `duration` là từ lần rớt đầu tới lần rớt cuối của
    /// đợt, `startedAgo` là số giây từ lần rớt đầu tới lúc đóng đợt (bản ghi sự cố gộp ghi lúc bắt đầu là lần rớt đầu).
    case flappingEnded(drops: Int, duration: Double, startedAgo: Double)
}

extension LinkAction {
    /// Sự kiện của Sổ sự kiện cho việc ``record(code:count:duration:status:)``, gắn giờ thật `date`; việc khác thì `nil`.
    public func event(at date: Date, role: DeviceRole) -> DiagnosticEvent? {
        guard case .record(let code, let count, let duration, let status) = self else { return nil }
        return DiagnosticEvent(at: date, code: code, role: role, duration: duration, count: count, status: status)
    }
}

/// Luật giữ kết nối chung của một vai thiết bị (TR.9 mục 4.2, phương án A).
///
/// Hàm thuần của thời gian (giây trên đồng hồ đơn điệu), cùng kiểu với ``CaptureSupervisor``: bên gọi báo "thấy thiết
/// bị", "mất thiết bị", "gắn xong", "gắn hỏng" và gọi ``tick(now:)`` khi tới ``nextDeadline``; bộ luật trả việc cần làm.
/// Không đọc đồng hồ, không đụng thiết bị, chạy test được trên Linux.
///
/// - **Đúng vai cũ:** chỉ nhận thiết bị có định danh bền ``boundKey``; thiết bị khác thì bỏ qua (quy tắc 0b).
/// - **Chờ đứng yên:** có lại phải có mặt liên tục ``LinkPolicy/settleSeconds`` rồi mới gắn.
/// - **Chập chờn:** rớt từ 3 lần trong 60 giây thì giữ an toàn, chờ đứng yên 5 giây rồi 15 giây; một cảnh báo cho cả
///   đợt; gắn yên 2 phút (tính từ lần gắn cuối) thì thôi. Chỉ lần rớt của thiết bị đã gắn (hay đang gắn) mới tính: cáp
///   chạm rồi rời trong lúc chờ đứng yên chưa từng có lại, không đẩy mức chờ lên (giả lập màn ảo 26/12: một lần chạm
///   làm chờ 15 giây).
/// - **Việc mới thay việc cũ, có thời hạn:** mỗi lúc tối đa một lần gắn; quá hạn là hỏng, thử lại theo nhịp 1, 2, 5.
public struct LinkSupervisor: Sendable, Equatable {
    public enum Phase: Sendable, Hashable {
        /// Đã gắn từ `since`.
        case attached(since: Double)
        /// Thiết bị vắng từ `since`.
        case absent(since: Double)
        /// Thiết bị có mặt, chờ tới `until` mới gắn.
        case settling(until: Double)
        /// Lần gắn `attempt` đang chạy, hạn `deadline`.
        case attaching(attempt: Int, deadline: Double)
        /// Lần gắn trước hỏng; thử lại lúc `retryAt`.
        case retrying(retryAt: Double)
    }

    public let role: DeviceRole
    public let boundKey: String
    public let policy: LinkPolicy
    public private(set) var phase: Phase
    /// Đang trong đợt chập chờn.
    public private(set) var isFlapping = false
    /// Số lần rớt của buổi (từ lúc tạo bộ luật), cho Bảng Tình trạng.
    public private(set) var dropsThisSession = 0

    private var recentDrops: [Double] = []
    private var lastDropAt: Double?
    private var flapStartedAt: Double?
    private var flapDrops = 0
    private var flapLevel = 0
    private var failures = 0
    private var nextAttempt = 1

    /// `attached`: thiết bị đang gắn sẵn lúc tạo bộ luật (mở app khi mọi thứ đã cắm).
    public init(role: DeviceRole, boundKey: String, attached: Bool, now: Double, policy: LinkPolicy? = nil) {
        self.role = role
        self.boundKey = boundKey
        self.policy = policy ?? .standard(for: role)
        phase = attached ? .attached(since: now) : .absent(since: now)
    }

    public var health: LinkHealth {
        if isFlapping { return .flapping }
        switch phase {
        case .attached: return .ok
        case .absent: return .absent
        case .settling, .attaching, .retrying: return .reconnecting
        }
    }

    /// Lần gắn đang chạy, nếu có.
    public var pendingAttempt: Int? {
        if case .attaching(let attempt, _) = phase { return attempt }
        return nil
    }

    /// Mốc kế tiếp bên gọi cần gọi ``tick(now:)``; `nil` khi chỉ chờ thiết bị.
    public var nextDeadline: Double? {
        var deadlines: [Double] = []
        switch phase {
        case .settling(let until): deadlines.append(until)
        case .attaching(_, let deadline): deadlines.append(deadline)
        case .retrying(let retryAt): deadlines.append(retryAt)
        case .attached, .absent: break
        }
        if isFlapping, case .attached(let since) = phase {
            deadlines.append(since + policy.recoverSeconds)
        }
        return deadlines.min()
    }

    // MARK: - Báo từ thiết bị

    /// Thấy thiết bị `key` có mặt (cắm vào, hệ thống liệt kê lại).
    public mutating func sawDevice(_ key: String, now: Double) -> [LinkAction] {
        guard key == boundKey else { return [] }
        switch phase {
        case .absent:
            phase = .settling(until: now + currentSettle)
            return tick(now: now)
        case .attached, .settling, .attaching, .retrying:
            return []
        }
    }

    /// Thiết bị `key` vắng (rút, rớt, hệ thống không liệt kê nữa).
    public mutating func lostDevice(_ key: String, now: Double) -> [LinkAction] {
        guard key == boundKey else { return [] }
        var actions: [LinkAction] = []
        switch phase {
        case .absent:
            return []
        case .attaching(let attempt, _):
            actions.append(.cancel(attempt: attempt))
        case .attached, .settling, .retrying:
            break
        }
        let wasAttached: Bool
        let wasUp: Bool
        switch phase {
        case .attached: (wasAttached, wasUp) = (true, true)
        case .attaching: (wasAttached, wasUp) = (false, true)
        case .absent, .settling, .retrying: (wasAttached, wasUp) = (false, false)
        }
        phase = .absent(since: now)
        failures = 0
        if wasAttached { actions.append(.holdSafe) }
        // Chạm rồi rời khi đang chờ đứng yên (hay đang chờ thử lại): thiết bị chưa có lại, không là một lần rớt mới.
        guard wasUp else { return actions }

        dropsThisSession += 1
        lastDropAt = now
        recentDrops.append(now)
        recentDrops.removeAll { now - $0 > policy.flapWindowSeconds }

        if isFlapping {
            flapDrops += 1
            flapLevel = min(flapLevel + 1, policy.flappingSettleSeconds.count - 1)
            actions.append(.updateFlapping(drops: flapDrops))
        } else if recentDrops.count >= policy.flapThreshold {
            isFlapping = true
            flapStartedAt = recentDrops.first ?? now
            flapDrops = recentDrops.count
            flapLevel = 0
            actions.append(.warnFlapping(drops: flapDrops))
            actions.append(.record(code: role.flappingCode, count: flapDrops))
        } else if wasAttached {
            actions.append(.record(code: role.lostCode))
        }
        return actions
    }

    /// Lần gắn `attempt` xong.
    public mutating func attachSucceeded(attempt: Int, now: Double) -> [LinkAction] {
        guard case .attaching(let current, _) = phase, current == attempt else { return [.discard(attempt: attempt)] }
        let absentFor = lastDropAt.map { now - $0 }
        phase = .attached(since: now)
        failures = 0
        var actions: [LinkAction] = [.resume]
        if !isFlapping, let absentFor {
            actions.append(.record(code: role.backCode, duration: absentFor))
        }
        return actions
    }

    /// Lần gắn `attempt` hỏng (`status` là mã lỗi hệ thống nếu có).
    public mutating func attachFailed(attempt: Int, now: Double, status: Int? = nil) -> [LinkAction] {
        guard case .attaching(let current, _) = phase, current == attempt else { return [] }
        return fail(now: now, status: status)
    }

    /// Gọi khi tới ``nextDeadline`` (và có thể gọi thêm bất cứ lúc nào).
    public mutating func tick(now: Double) -> [LinkAction] {
        var actions: [LinkAction] = []
        switch phase {
        case .settling(let until) where now >= until:
            actions += beginAttach(now: now)
        case .retrying(let retryAt) where now >= retryAt:
            actions += beginAttach(now: now)
        case .attaching(let attempt, let deadline) where now >= deadline:
            actions.append(.cancel(attempt: attempt))
            actions += fail(now: now, status: nil)
        case .attached(let since):
            if isFlapping, now - since >= policy.recoverSeconds {
                let last = lastDropAt ?? since
                let started = flapStartedAt ?? last
                actions.append(
                    .flappingEnded(
                        drops: flapDrops, duration: max(0, last - started), startedAgo: max(0, now - started)))
                isFlapping = false
                flapStartedAt = nil
                flapDrops = 0
                flapLevel = 0
                recentDrops.removeAll()
            }
        case .settling, .retrying, .attaching, .absent:
            break
        }
        return actions
    }

    // MARK: - Trong

    private var currentSettle: Double {
        isFlapping
            ? policy.flappingSettleSeconds[min(flapLevel, policy.flappingSettleSeconds.count - 1)]
            : policy.settleSeconds
    }

    private mutating func beginAttach(now: Double) -> [LinkAction] {
        let attempt = nextAttempt
        nextAttempt = nextAttempt == Int.max ? 1 : nextAttempt + 1
        phase = .attaching(attempt: attempt, deadline: now + policy.attachTimeoutSeconds)
        return [.attach(attempt: attempt)]
    }

    private mutating func fail(now: Double, status: Int?) -> [LinkAction] {
        failures += 1
        let delay = policy.retryDelays[min(failures, policy.retryDelays.count) - 1]
        phase = .retrying(retryAt: now + delay)
        guard failures == 1 else { return [] }
        // Một sự kiện cho chuỗi hỏng liền nhau (sổ gộp tiếp theo mã), không mỗi lần thử.
        let code = role == .audioOutput ? EventCode.audioOpenFailed : role.lostCode
        return [.record(code: code, status: status)]
    }
}
