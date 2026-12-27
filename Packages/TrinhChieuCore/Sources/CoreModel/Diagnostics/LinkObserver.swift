import Foundation

/// Bộ nghe chập chờn (TR.9 PR 5, bước 1): chạy ``LinkSupervisor`` ở chế độ chỉ quan sát cho những thiết bị mà phần
/// gắn lại vẫn do mã cũ làm (màn đầu ra ở `OutputRouter`, loa ở `DeviceWatcher`). Bên gọi chỉ báo "vắng" và "có
/// lại"; bộ nghe coi có lại là đã gắn xong ngay, nên không giữ an toàn hay chờ đứng yên, chỉ nhận ra đợt chập chờn
/// (3 lần trong 60 giây), trả một cảnh báo gộp cho cả đợt, sự kiện `…-chập chờn` và bản ghi sự cố gộp khi đợt hết.
///
/// Khi `OutputRouter`, `DeviceWatcher` chuyển hẳn sang luật chung (bước 2) thì bên đó dùng ``LinkSupervisor`` thật
/// và thôi gọi bộ nghe này cho vai đó. Hàm thuần của thời gian; test được trên Linux.
public struct LinkObserver: Sendable {
    /// Việc bên gọi làm sau mỗi lần báo.
    public enum Output: Sendable, Hashable {
        /// Ghi sự kiện chập chờn (một lần cho đợt, có số lần rớt).
        case record(DiagnosticEvent)
        /// Hiện cảnh báo gộp một dòng cho vai (thay câu đang hiện nếu có).
        case warn(role: DeviceRole, text: String)
        /// Đợt chập chờn hết: một bản ghi sự cố gộp `deviceFlapping`; `startedAgo` là số giây từ lần rớt đầu tới lúc này
        /// (bản ghi lấy lúc bắt đầu là lần rớt đầu, không phải lúc đóng đợt).
        case ended(role: DeviceRole, drops: Int, duration: Double, startedAgo: Double)
    }

    private struct Key: Hashable {
        let role: DeviceRole
        let device: String
    }

    private var links: [Key: LinkSupervisor] = [:]
    private var flapStarted: [Key: Double] = [:]

    public init() {}

    /// Chính sách chỉ quan sát: không chờ đứng yên (mã cũ đã gắn lại), giữ ngưỡng chập chờn và thời gian hồi của vai.
    static func observePolicy(for role: DeviceRole) -> LinkPolicy {
        let standard = LinkPolicy.standard(for: role)
        return LinkPolicy(
            settleSeconds: 0, flapThreshold: standard.flapThreshold, flapWindowSeconds: standard.flapWindowSeconds,
            flappingSettleSeconds: [0], attachTimeoutSeconds: standard.attachTimeoutSeconds, retryDelays: [0],
            recoverSeconds: standard.recoverSeconds)
    }

    /// Thiết bị `device` của vai `role` vắng. `now` là giây đồng hồ đơn điệu, `date` là giờ thật cho sự kiện.
    public mutating func lost(_ role: DeviceRole, device: String, now: Double, date: Date) -> [Output] {
        let key = Key(role: role, device: device)
        var link =
            links[key]
            ?? LinkSupervisor(
                role: role, boundKey: device, attached: true, now: now, policy: Self.observePolicy(for: role))
        let actions = link.lostDevice(device, now: now)
        links[key] = link
        return outputs(actions, key: key, now: now, date: date)
    }

    /// Thiết bị có lại (mã cũ đã gắn lại).
    public mutating func back(_ role: DeviceRole, device: String, now: Double, date: Date) -> [Output] {
        let key = Key(role: role, device: device)
        guard var link = links[key] else { return [] }
        var actions = link.sawDevice(device, now: now)
        if let attempt = link.pendingAttempt {
            actions += link.attachSucceeded(attempt: attempt, now: now)
        }
        links[key] = link
        return outputs(actions, key: key, now: now, date: date)
    }

    /// Gọi định kỳ (hay tới ``nextDeadline``) để nhận ra đợt chập chờn đã hết.
    public mutating func tick(now: Double, date: Date) -> [Output] {
        var result: [Output] = []
        for key in links.keys.sorted(by: { ($0.role.rawValue, $0.device) < ($1.role.rawValue, $1.device) }) {
            guard var link = links[key] else { continue }
            let actions = link.tick(now: now)
            links[key] = link
            result += outputs(actions, key: key, now: now, date: date)
        }
        return result
    }

    /// Mốc sớm nhất cần gọi ``tick(now:date:)``; `nil` khi không có đợt chập chờn nào đang chờ hết.
    public var nextDeadline: Double? {
        links.values.compactMap(\.nextDeadline).min()
    }

    /// Vai đang chập chờn (một thiết bị của vai là đủ).
    public func isFlapping(_ role: DeviceRole) -> Bool {
        links.contains { $0.key.role == role && $0.value.isFlapping }
    }

    private mutating func outputs(_ actions: [LinkAction], key: Key, now: Double, date: Date) -> [Output] {
        var result: [Output] = []
        for action in actions {
            switch action {
            case .record(let code, _, _, _) where code == key.role.flappingCode:
                if let event = action.event(at: date, role: key.role) { result.append(.record(event)) }
            case .warnFlapping(let drops):
                flapStarted[key] = now
                result.append(.warn(role: key.role, text: warning(key, drops: drops, now: now)))
            case .updateFlapping(let drops):
                result.append(.warn(role: key.role, text: warning(key, drops: drops, now: now)))
            case .flappingEnded(let drops, let duration, let startedAgo):
                flapStarted[key] = nil
                result.append(.ended(role: key.role, drops: drops, duration: duration, startedAgo: startedAgo))
            case .record, .holdSafe, .attach, .cancel, .discard, .resume:
                // Rớt, có lại đơn lẻ do mã cũ ghi; chế độ quan sát không gắn gì.
                break
            }
        }
        return result
    }

    private func warning(_ key: Key, drops: Int, now: Double) -> String {
        let window = LinkPolicy.standard(for: key.role).flapWindowSeconds
        let started = flapStarted[key] ?? now
        let minutes = Int(saturating: ((now - started + window) / 60).rounded(.up))
        return HealthBoard.flappingWarning(role: key.role, drops: drops, minutes: minutes)
    }
}
