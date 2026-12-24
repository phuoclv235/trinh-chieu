import Foundation

// Bộ điều tiết tách nền (TV.5 mục 3.5, `plans/giai-doan-3/TV.5-tach-nen-nguoi.md`): hàm thuần, không đồng hồ riêng.
// Nhận mẫu và thời điểm, trả bậc đang dùng. Một bộ cho mỗi camera. LED luôn được ưu tiên: máy bận thì tách nền nhường
// trước (phản ứng sau 2 giây áp lực, luồng gửi phụ TZ.18 sau 5 giây).

/// Bậc tách nền đang dùng, thấp tới cao.
public enum CutoutLevel: Int, Sendable, Comparable, Codable, CaseIterable {
    /// Vẽ nguyên khung.
    case bypassed = 0
    case fast = 1
    /// Balanced, tách cách một khung (15 mặt nạ mỗi giây).
    case balancedHalf = 2
    case balanced = 3

    public static func < (lhs: CutoutLevel, rhs: CutoutLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// Bậc cao nhất ứng với mức trần của camera.
    public init(ceiling: CutoutQuality) {
        switch ceiling {
        case .balanced: self = .balanced
        case .fast: self = .fast
        }
    }

    /// Có chạy bộ tách người không.
    public var separates: Bool {
        self != .bypassed
    }

    /// Mức của Vision ở bậc này; `nil` khi vẽ nguyên khung.
    public var quality: CutoutQuality? {
        switch self {
        case .bypassed: return nil
        case .fast: return .fast
        case .balancedHalf, .balanced: return .balanced
        }
    }

    /// Tách mỗi khung thứ mấy (1: mọi khung).
    public var frameStride: Int {
        self == .balancedHalf ? 2 : 1
    }
}

/// Một lần tách người (hoặc một nhịp đo khi đang vẽ nguyên khung: `duration` bằng 0).
public struct CutoutSample: Sendable, Hashable {
    /// Một lần tách mất bao lâu.
    public var duration: Duration
    /// Tuổi mặt nạ lúc khung gần nhất được vẽ.
    public var maskAge: Duration
    /// Vision trả lỗi hoặc quá thời hạn.
    public var failed: Bool
    public var pressure: OutputPressure

    public init(duration: Duration, maskAge: Duration = .zero, failed: Bool = false, pressure: OutputPressure = .normal)
    {
        self.duration = duration
        self.maskAge = maskAge
        self.failed = failed
        self.pressure = pressure
    }
}

/// Cảnh báo nhẹ cho màn điều khiển.
public enum CutoutNotice: String, Sendable, Hashable, Codable {
    case lowered
    case bypassed
    case suspended

    public var text: String {
        switch self {
        case .lowered:
            return UIText.t("Tách nền đang chạy mức nhẹ vì máy bận.")
        case .bypassed:
            return UIText.t("Tách nền tạm tắt vì máy bận, camera hiện nguyên khung.")
        case .suspended:
            return UIText.t(
                "Tách nền đã tắt cho buổi này vì máy bận nhiều lần. Đổi Mức sang Nhẹ ở Thiết lập camera để bật lại.")
        }
    }
}

/// Mọi con số của bộ điều tiết và bộ vẽ: giá trị khởi đầu suy từ số đo (TV.5 mục 1), chốt lại sau lần đo ở PR 2.
public struct CutoutTuning: Sendable, Hashable {
    /// Cửa sổ xét hạ bậc.
    public var window: Duration = .seconds(2)
    /// Ngân sách một lần tách ở `balanced`, `fast`; `balancedHalf` gấp đôi.
    public var budget: Duration = .milliseconds(33)
    /// Hạ khi trên tỉ lệ này số mẫu vượt ngân sách.
    public var overBudgetShare = 0.25
    /// Mặt nạ cũ hơn ngần này là chậm.
    public var staleMask: Duration = .milliseconds(100)
    /// Hạ khi trên tỉ lệ này số mẫu có mặt nạ chậm.
    public var staleShare = 0.5
    /// Số lần lỗi liên tiếp để hạ một bậc, và để về thẳng nguyên khung.
    public var failuresToLower = 3
    public var failuresToBypass = 10
    /// Quá tải liên tục ngần này thì về thẳng nguyên khung.
    public var overloadToBypass: Duration = .seconds(1)
    /// Yên ổn ngần này thì thử nâng một bậc; nâng hụt thì gấp đôi, tối đa ``maxRaiseWait``.
    public var raiseWait: Duration = .seconds(20)
    /// Từ nguyên khung thử lại sau ngần này (áp lực bình thường); hụt thì gấp đôi.
    public var bypassRetryWait: Duration = .seconds(30)
    public var maxRaiseWait: Duration = .seconds(300)
    /// Phải hạ lại trong ngần này sau khi nâng là nâng hụt.
    public var failedRaiseWindow: Duration = .seconds(10)
    /// Nâng giữ được ngần này thì thời gian chờ nâng về như đầu.
    public var heldRaise: Duration = .seconds(60)
    /// Về nguyên khung ngần này lần trong ``suspendWindow`` thì thôi thử tới khi bật lại.
    public var bypassesToSuspend = 3
    public var suspendWindow: Duration = .seconds(600)

    // Số cho bộ vẽ (PR 2 đọc).
    /// Bề ngang bản thu nhỏ đưa vào Vision, điểm ảnh.
    public var downscaleWidth = 512
    /// Tỉ lệ trộn mặt nạ mới với mặt nạ trước (làm mượt theo thời gian).
    public var maskBlend = 0.5
    /// Độ mềm viền, theo bề ngang mặt nạ.
    public var edgeSoftness = 0.012
    /// Co viền vào, theo bề ngang mặt nạ.
    public var edgeInset = 0.004
    /// Mờ dần khi đổi giữa tách và nguyên khung.
    public var crossfade: Duration = .milliseconds(300)

    public static let standard = CutoutTuning()

    public init() {}

    /// Mọi số nằm trong miền dùng được (dương, tỉ lệ trong 0...1).
    public var isValid: Bool {
        let durations = [
            window, budget, staleMask, overloadToBypass, raiseWait, bypassRetryWait, maxRaiseWait, failedRaiseWindow,
            heldRaise, suspendWindow,
        ]
        let shares = [overBudgetShare, staleShare, maskBlend]
        return durations.allSatisfy { $0 > .zero } && shares.allSatisfy { $0 > 0 && $0 <= 1 }
            && failuresToLower > 0 && failuresToBypass >= failuresToLower && bypassesToSuspend > 0
            && (64...4096).contains(downscaleWidth) && (0...0.1).contains(edgeSoftness) && (0...0.1).contains(edgeInset)
            && crossfade >= .zero && crossfade <= .seconds(2) && raiseWait <= maxRaiseWait
            && bypassRetryWait <= maxRaiseWait
    }
}

/// Bộ điều tiết tách nền của một camera.
public struct CutoutGovernor: Sendable {
    public let ceiling: CutoutLevel
    public let tuning: CutoutTuning
    public private(set) var level: CutoutLevel
    /// Đã thôi thử cho buổi này (tới khi ``reset(now:)``).
    public private(set) var isSuspended = false

    private struct Mark: Sendable {
        var at: Duration
        var overBudget: Bool
        var stale: Bool
    }

    private var marks: [Mark] = []
    /// Bắt đầu cửa sổ xét hạ (lần đổi bậc gần nhất hoặc lúc bắt đầu).
    private var windowStart: Duration?
    private var lastNow: Duration?
    private var lastChange: Duration?
    /// Lần gần nhất có điều kiện hạ nào chạm (dù chưa đủ để hạ).
    private var lastTrouble: Duration?
    private var failureStreak = 0
    private var failuresSinceChange = 0
    private var strainedSince: Duration?
    private var overloadedSince: Duration?
    private var normalSince: Duration?
    private var lastRaise: Duration?
    private var raiseWait: Duration
    private var bypassWait: Duration
    private var bypassEntries: [Duration] = []

    public init(ceiling: CutoutQuality, tuning: CutoutTuning = .standard) {
        self.ceiling = CutoutLevel(ceiling: ceiling)
        self.tuning = tuning
        level = self.ceiling
        raiseWait = tuning.raiseWait
        bypassWait = tuning.bypassRetryWait
    }

    public var notice: CutoutNotice? {
        if isSuspended { return .suspended }
        if level == .bypassed { return .bypassed }
        return level < ceiling ? .lowered : nil
    }

    /// Người dùng bật lại công tắc, đổi bố cục: về mức trần, quên lịch sử.
    public mutating func reset(now: Duration) {
        self = CutoutGovernor(ceiling: ceiling == .balanced ? .balanced : .fast, tuning: tuning)
        windowStart = now
        lastNow = now
        lastChange = now
    }

    public mutating func observe(_ sample: CutoutSample, now: Duration) {
        // Thời điểm đi lùi (đồng hồ đổi, gọi sai thứ tự): bắt đầu lại các cửa sổ, giữ bậc.
        if let lastNow, now < lastNow {
            restartWindows(now: now)
        }
        lastNow = now
        if windowStart == nil {
            windowStart = now
            lastChange = now
        }
        trackPressure(sample.pressure, now: now)
        guard !isSuspended else { return }

        if sample.failed {
            failureStreak += 1
            failuresSinceChange += 1
        } else {
            failureStreak = 0
            failuresSinceChange = 0
        }
        let duration = max(sample.duration, .zero)
        let budget = level == .balancedHalf ? tuning.budget * 2 : tuning.budget
        if level.separates {
            marks.append(
                Mark(at: now, overBudget: duration > budget, stale: max(sample.maskAge, .zero) > tuning.staleMask))
        }
        marks.removeAll { now - $0.at > tuning.window }

        // Hạ gấp: LED luôn được ưu tiên.
        let overloaded = overloadedSince.map { now - $0 >= tuning.overloadToBypass } ?? false
        if level != .bypassed && (overloaded || failureStreak >= tuning.failuresToBypass) {
            lower(to: .bypassed, now: now)
            return
        }

        let trouble = troubleTouched(now: now)
        if trouble {
            lastTrouble = now
        }
        if level != .bypassed, trouble, let start = windowStart, now - start >= tuning.window {
            let next = CutoutLevel(rawValue: level.rawValue - 1) ?? .bypassed
            lower(to: next, now: now)
            return
        }
        considerRaise(now: now)
    }

    // MARK: - Bên trong

    private mutating func restartWindows(now: Duration) {
        marks.removeAll()
        windowStart = now
        lastChange = now
        lastTrouble = nil
        lastRaise = nil
        strainedSince = nil
        overloadedSince = nil
        normalSince = nil
        bypassEntries.removeAll()
    }

    private mutating func trackPressure(_ pressure: OutputPressure, now: Duration) {
        if pressure >= .strained {
            strainedSince = strainedSince ?? now
            normalSince = nil
        } else {
            strainedSince = nil
            normalSince = normalSince ?? now
        }
        if pressure == .overloaded {
            overloadedSince = overloadedSince ?? now
        } else {
            overloadedSince = nil
        }
    }

    /// Có điều kiện hạ nào đang chạm không (chưa xét cửa sổ đã đủ dài).
    private func troubleTouched(now: Duration) -> Bool {
        if let strainedSince, now - strainedSince >= tuning.window {
            return true
        }
        if failuresSinceChange >= tuning.failuresToLower {
            return true
        }
        guard !marks.isEmpty else { return false }
        let count = Double(marks.count)
        let over = Double(marks.filter(\.overBudget).count)
        let stale = Double(marks.filter(\.stale).count)
        return over / count > tuning.overBudgetShare || stale / count > tuning.staleShare
    }

    private mutating func lower(to next: CutoutLevel, now: Duration) {
        // Nâng rồi phải hạ ngay: lần nâng sau chờ gấp đôi.
        if let lastRaise, now - lastRaise <= tuning.failedRaiseWindow {
            if level == .fast && next == .bypassed && isRetryFromBypass {
                bypassWait = min(bypassWait * 2, tuning.maxRaiseWait)
            } else {
                raiseWait = min(raiseWait * 2, tuning.maxRaiseWait)
            }
        }
        level = next
        lastRaise = nil
        isRetryFromBypass = false
        changed(now: now)
        if next == .bypassed {
            bypassEntries.append(now)
            bypassEntries.removeAll { now - $0 > tuning.suspendWindow }
            if bypassEntries.count >= tuning.bypassesToSuspend {
                isSuspended = true
            }
        }
    }

    /// Lần nâng gần nhất là từ nguyên khung lên `fast`.
    private var isRetryFromBypass = false

    private mutating func considerRaise(now: Duration) {
        guard let lastChange else { return }
        if let lastRaise, now - lastRaise >= tuning.heldRaise {
            // Nâng giữ được lâu: thời gian chờ về như đầu.
            raiseWait = tuning.raiseWait
            bypassWait = tuning.bypassRetryWait
            self.lastRaise = nil
            isRetryFromBypass = false
        }
        guard level < ceiling else { return }
        if level == .bypassed {
            guard let normalSince, now - normalSince >= bypassWait, now - lastChange >= bypassWait else { return }
            level = .fast
            isRetryFromBypass = true
        } else {
            let calmFrom = max(lastChange, lastTrouble ?? lastChange)
            guard now - calmFrom >= raiseWait else { return }
            level = CutoutLevel(rawValue: level.rawValue + 1) ?? ceiling
            isRetryFromBypass = false
        }
        lastRaise = now
        changed(now: now)
    }

    private mutating func changed(now: Duration) {
        lastChange = now
        windowStart = now
        marks.removeAll()
        failuresSinceChange = 0
        lastTrouble = nil
        // Áp lực đang kéo dài vẫn tính tiếp, nhưng phải đủ một cửa sổ mới sau lần đổi bậc.
        if strainedSince != nil {
            strainedSince = now
        }
    }
}
