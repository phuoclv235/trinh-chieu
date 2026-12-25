import Foundation
import Lighting

/// Trạng thái đường xuất của máy cho giao diện (TL.5 mục 4.3), tính bằng hàm thuần ``make(resolution:health:armed:now:wallNow:)``.
public enum LightingLinkStatus: Sendable, Hashable {
    /// Không thấy dây USB-DMX nào.
    case noCable
    /// Thấy cổng nhưng chưa chắc là dây USB-DMX: chờ bạn bấm "Dùng dây này".
    case unconfirmed([String])
    /// Nhiều dây: bạn chọn trong Cài đặt.
    case choose([String])
    /// Đã có dây, chưa gửi vì chưa chạy cảnh nào.
    case ready(String)
    /// Đang gửi.
    case sending(String)
    /// Đang gửi thì rớt dây từ lúc này.
    case dropped(String, since: Date)
    /// Cổng đang bị phần mềm khác giữ.
    case busy(String)

    /// Lời tiếng Việt cho ô Đèn và Cài đặt.
    public var message: String {
        switch self {
        case .noCable: return LightingUIText.t("Chưa thấy dây USB-DMX. Cắm dây vào Mac là Hệ thống tự nhận.")
        case .unconfirmed(let names):
            return LightingUIText.s("Thấy cổng %@ nhưng chưa chắc là dây USB-DMX.", names.joined(separator: ", "))
        case .choose: return LightingUIText.t("Thấy nhiều dây USB-DMX. Chọn dây dùng cho đèn trong Cài đặt › Đèn.")
        case .ready(let name):
            return LightingUIText.s("Dây %@ sẵn sàng. Bấm một cảnh là Hệ thống bắt đầu gửi.", "\(name)")
        case .sending(let name): return LightingUIText.s("Đang gửi qua dây %@.", "\(name)")
        case .dropped(_, let since):
            return LightingUIText.s(
                "Rớt dây USB-DMX lúc %@. Đèn giữ cảnh cuối. Cắm lại là Hệ thống tự gửi tiếp.", "\(Self.timeText(since))"
            )
        case .busy(let name):
            return LightingUIText.s(
                "Dây %@ đang bị phần mềm khác dùng. Thoát phần mềm đó rồi Hệ thống tự nhận.", "\(name)")
        }
    }

    /// Đáng báo ở màn điều khiển (rớt dây, dây bị giữ). Chưa cắm dây lúc chưa dùng đèn không phải vấn đề.
    public var isProblem: Bool {
        switch self {
        case .dropped, .busy: return true
        default: return false
        }
    }

    /// - Parameters:
    ///   - health: sức khoẻ đường gửi máy; `nil` khi vòng gửi chưa dựng đường gửi (chưa chạy cảnh nào).
    ///   - armed: đã giao ảnh chụp có nguồn cho vòng gửi.
    ///   - now: giờ đơn điệu cùng gốc với `health` (để đổi `since` ra giờ đồng hồ).
    ///   - previous: trạng thái lần trước. Vẫn rớt cùng dây thì giữ giờ rớt cũ (D11, dò lỗi 25/12): tính lại mỗi nhịp
    ///     làm giờ rớt trôi theo giờ hiện tại và trạng thái đổi mỗi 250 ms (nhật ký ghi ~4 dòng mỗi giây).
    public static func make(
        resolution: CableResolution, health: TransportHealth?, armed: Bool, now: Double, wallNow: Date,
        previous: LightingLinkStatus? = nil
    ) -> LightingLinkStatus {
        let next = compute(resolution: resolution, health: health, armed: armed, now: now, wallNow: wallNow)
        if case .dropped(let name, _) = next, case .dropped(let oldName, let since)? = previous, name == oldName {
            return .dropped(name, since: since)
        }
        return next
    }

    private static func compute(
        resolution: CableResolution, health: TransportHealth?, armed: Bool, now: Double, wallNow: Date
    ) -> LightingLinkStatus {
        func wall(_ since: Double) -> Date { wallNow.addingTimeInterval(min(0, since - now)) }
        switch resolution {
        case .none:
            return .noCable
        case .needsConfirmation(let candidates):
            return .unconfirmed(candidates.map(\.name))
        case .ambiguous(let candidates):
            return .choose(candidates.map(\.name))
        case .missing(let name):
            guard armed else { return .noCable }
            if case .down(_, let since) = health { return .dropped(name, since: wall(since)) }
            return .dropped(name, since: wallNow)
        case .use(let candidate):
            guard armed, let health else { return .ready(candidate.name) }
            switch health {
            case .ok, .degraded: return .sending(candidate.name)
            case .down(.deviceBusy, _): return .busy(candidate.name)
            case .down(_, let since): return .dropped(candidate.name, since: wall(since))
            }
        }
    }

    /// Giờ:phút theo múi giờ của máy, ví dụ "9:14".
    public static func timeText(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }
}
