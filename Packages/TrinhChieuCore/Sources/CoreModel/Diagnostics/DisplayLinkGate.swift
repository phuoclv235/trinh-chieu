import Foundation

/// Cổng gắn lại màn đầu ra theo luật giữ kết nối chung (TR.9 PR 5, ``LinkSupervisor``).
///
/// `OutputRouter` tính lại mỗi lần macOS báo đổi màn. Màn đã gán vừa có lại chưa được đưa cho bộ xếp ngay: phải có mặt
/// liên tục 1,5 giây (macOS xếp lại màn nhiều đợt, bộ chia HDMI khai từng cổng), và khi màn đó rớt từ 3 lần trong
/// 60 giây thì chờ 5 rồi 15 giây. Trong lúc chờ, màn được tính là vắng: đầu ra không gắn, gỡ liên tục vào một cổng
/// lỏng (thứ dễ làm treo trình điều khiển màn và làm màn khác giật theo).
///
/// Màn có sẵn lúc mở app hay màn mới gán thì gắn ngay. Hàm thuần của thời gian (giây đồng hồ đơn điệu); test trên Linux.
public struct DisplayLinkGate: Sendable {
    private var links: [String: LinkSupervisor] = [:]

    public init() {}

    /// Đối chiếu màn đã gán `assigned` với màn đang cắm `present`; trả các màn đã gán được phép gắn lúc này.
    public mutating func admit(assigned: Set<String>, present: Set<String>, now: Double) -> Set<String> {
        // Bỏ gán thì quên bộ luật của màn đó.
        links = links.filter { assigned.contains($0.key) }
        var ready: Set<String> = []
        for uuid in assigned.sorted() {
            let here = present.contains(uuid)
            guard var link = links[uuid] else {
                links[uuid] = LinkSupervisor(role: .display, boundKey: uuid, attached: here, now: now)
                if here { ready.insert(uuid) }
                continue
            }
            var actions = here ? link.sawDevice(uuid, now: now) : link.lostDevice(uuid, now: now)
            actions += link.tick(now: now)
            for action in actions {
                // Gắn đầu ra là việc của bên gọi ngay sau lời này (cùng lượt tính lại): coi như xong.
                if case .attach(let attempt) = action { _ = link.attachSucceeded(attempt: attempt, now: now) }
            }
            links[uuid] = link
            if here, case .attached = link.phase { ready.insert(uuid) }
        }
        return ready
    }

    /// Mốc sớm nhất bên gọi cần tính lại (chờ đứng yên xong); `nil` khi không màn nào đang chờ.
    public var nextDeadline: Double? {
        links.values.compactMap { link -> Double? in
            if case .settling(let until) = link.phase { return until }
            return nil
        }.min()
    }

    /// Màn đang chờ đứng yên (có mặt nhưng chưa được gắn).
    public var settling: Set<String> {
        Set(
            links.compactMap { uuid, link in
                if case .settling = link.phase { return uuid }
                return nil
            })
    }

    /// Màn đang chờ đứng yên lâu hơn thường lệ vì đang chập chờn, kèm số giây chờ còn lại tính từ `now`; để màn điều
    /// khiển giải thích vì sao màn đã cắm mà chưa lên hình (giả lập màn ảo 26/12: chờ 15 giây không một dòng nào).
    public func flappingWaits(now: Double) -> [String: Double] {
        var waits: [String: Double] = [:]
        for (uuid, link) in links where link.isFlapping {
            if case .settling(let until) = link.phase { waits[uuid] = max(0, until - now) }
        }
        return waits
    }

    /// Màn đang chập chờn.
    public var flapping: Set<String> {
        Set(links.filter { $0.value.isFlapping }.keys)
    }
}
