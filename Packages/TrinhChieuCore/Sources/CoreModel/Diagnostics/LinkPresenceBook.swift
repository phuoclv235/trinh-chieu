import Foundation

/// Sổ "vắng từ lúc nào" của các thiết bị chỉ được quan sát (TR.9 PR 6: camera, tiếng vào, bàn MIDI, dây USB-DMX, Cầu
/// nối Zoom). Bên gọi báo vắng, có lại mỗi khi thấy; sổ chỉ trả lời khi trạng thái thật sự đổi, để sổ sự kiện không
/// ghi lặp một lần rớt và lần có lại mang đúng thời lượng vắng. Có lại mà chưa từng vắng (lần nối đầu tiên) thì bỏ
/// qua. Hàm thuần; test được trên Linux.
public struct LinkPresenceBook: Sendable {
    private struct Key: Hashable {
        let role: DeviceRole
        let device: String
    }

    private var lostAt: [Key: Date] = [:]

    public init() {}

    /// Thiết bị vắng. `true` khi đây là lần vắng mới (cần ghi), `false` khi đã đang vắng.
    public mutating func lost(_ role: DeviceRole, device: String, at date: Date) -> Bool {
        let key = Key(role: role, device: device)
        guard lostAt[key] == nil else { return false }
        lostAt[key] = date
        return true
    }

    /// Thiết bị có lại: số giây đã vắng, hoặc `nil` nếu nó không đang vắng.
    public mutating func back(_ role: DeviceRole, device: String, at date: Date) -> Double? {
        let key = Key(role: role, device: device)
        guard let since = lostAt.removeValue(forKey: key) else { return nil }
        return max(0, date.timeIntervalSince(since))
    }

    /// Thiết bị của vai `role` đang vắng.
    public func missing(_ role: DeviceRole) -> Set<String> {
        Set(lostAt.keys.filter { $0.role == role }.map(\.device))
    }

    /// Thôi theo dõi một thiết bị (bỏ chọn, xoá nguồn): quên mốc vắng, không ghi có lại.
    public mutating func forget(_ role: DeviceRole, device: String) {
        lostAt[Key(role: role, device: device)] = nil
    }
}
