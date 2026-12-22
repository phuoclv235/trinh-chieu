import Foundation

// Tệp nguy hiểm: thân `POST /node/standby/request-handover` và mã lỗi của nó là hợp đồng giữa hai máy (TM.11, mục 5.4,
// 5.5). Thêm vào kiểu tương thích ngược, không tăng `NodeProtocolVersion.current`.

/// Thân `POST /node/standby/request-handover`: máy dự phòng (thường là máy chính cũ vừa quay lại) xin máy đang điều khiển
/// giao quyền. Gửi lại cùng `id` là hỏi thăm yêu cầu đó, không phải yêu cầu mới.
/// `{"id":"…","reason":"reclaim"}`
public struct StandbyHandoverRequest: Sendable, Hashable, Codable {
    public enum Reason: String, Sendable, Hashable, Codable {
        /// Máy chính cũ lấy lại quyền điều khiển.
        case reclaim
        /// Lý do của bản mới hơn, máy này chưa biết.
        case other
    }

    /// Yêu cầu chờ người trực chừng này giây rồi tự hết hạn.
    public static let lifetime: TimeInterval = 60

    public var id: UUID
    public var reason: Reason
    /// Rút yêu cầu này. Chỉ ghi ra JSON khi rút.
    public var isCancelled: Bool

    public init(id: UUID, reason: Reason = .reclaim, isCancelled: Bool = false) {
        self.id = id
        self.reason = reason
        self.isCancelled = isCancelled
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case reason
        case isCancelled = "cancel"
    }

    /// `id` bắt buộc; phần còn lại đọc khoan dung.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        let name = (try? container.decodeIfPresent(String.self, forKey: .reason)) ?? nil
        reason = name.flatMap(Reason.init(rawValue:)) ?? .other
        isCancelled = ((try? container.decodeIfPresent(Bool.self, forKey: .isCancelled)) ?? nil) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(reason, forKey: .reason)
        if isCancelled {
            try container.encode(true, forKey: .isCancelled)
        }
    }
}

/// Yêu cầu đang chờ người trực ở máy đang điều khiển (``NodeHub/pendingHandoverRequest(now:)``).
public struct StandbyPendingRequest: Sendable, Hashable {
    public var id: UUID
    /// Tên máy xin quyền, theo danh sách máy con.
    public var name: String
    public var reason: StandbyHandoverRequest.Reason
    public var receivedAt: Date

    /// Số giây còn lại; 0 là hết hạn. Đồng hồ lùi quá xa cũng là hết hạn, để hộp hỏi không treo mãi.
    public func secondsLeft(now: Date) -> TimeInterval {
        let elapsed = now.timeIntervalSince(receivedAt)
        guard abs(elapsed) < StandbyHandoverRequest.lifetime else {
            return 0
        }
        return StandbyHandoverRequest.lifetime - max(elapsed, 0)
    }
}

/// Vì sao yêu cầu không (còn) được giữ: khoá `error` của trả lời `409`.
public enum StandbyRequestRefusal: String, Sendable, Hashable {
    /// `ack` cuối chưa báo bản sao đủ.
    case notReady = "not-ready"
    /// Đang có một lần bàn giao khác.
    case handover
    /// Người trực bấm "Để sau", hay máy xin đã rút.
    case declined
    case expired
}

/// Sổ yêu cầu của `NodeHub`: tối đa một yêu cầu chờ, nhớ yêu cầu vừa đóng để lượt hỏi thăm sau biết kết quả.
struct StandbyRequestDesk: Sendable {
    private(set) var pending: StandbyPendingRequest?
    private var closed: (id: UUID, why: StandbyRequestRefusal)?

    mutating func current(now: Date) -> StandbyPendingRequest? {
        if let found = pending, found.secondsLeft(now: now) <= 0 {
            close(found.id, .expired)
        }
        return pending
    }

    /// `nil` là đang chờ người trực. `blocked`: lý do chưa nhận được yêu cầu **mới** lúc này.
    mutating func receive(
        _ request: StandbyHandoverRequest, name: String, blocked: StandbyRequestRefusal?, now: Date
    ) -> StandbyRequestRefusal? {
        let waiting = current(now: now)
        if request.isCancelled {
            close(request.id, .declined)
            return nil
        }
        if let closed, closed.id == request.id {
            return closed.why
        }
        if waiting?.id == request.id {
            return nil
        }
        if let blocked {
            return blocked
        }
        pending = StandbyPendingRequest(id: request.id, name: name, reason: request.reason, receivedAt: now)
        return nil
    }

    mutating func close(_ id: UUID, _ why: StandbyRequestRefusal) {
        if pending?.id == id {
            pending = nil
        }
        closed = (id, why)
    }
}

/// Ý định "Lấy lại quyền điều khiển" của máy chính cũ khi nó đang làm máy dự phòng: chờ bản sao đủ, gửi yêu cầu, hỏi thăm
/// tới khi máy kia giao quyền (đường `handover` sẵn có) hay từ chối. Thuần, đồng hồ đơn điệu truyền vào. Hỏng thế nào thì
/// máy này vẫn là máy dự phòng như thường.
public struct StandbyReclaim: Sendable, Hashable {
    public enum Phase: Sendable, Hashable {
        /// Chờ bản sao đủ.
        case copying
        /// Máy kia đã nhận yêu cầu, chờ người trực ở đó.
        case waiting
        /// Người trực chưa giao, hay yêu cầu hết hạn.
        case refused
        /// Máy kia chạy bản cũ, không có đường này.
        case unsupported
    }

    public enum Answer: Sendable, Hashable {
        case accepted
        /// Máy kia chưa thấy bản sao đủ, hay chưa chọn máy này làm máy dự phòng.
        case notReady
        case refused
        case unsupported
        /// Lỗi mạng hay máy kia đang bận: hỏi lại.
        case failed

        /// Từ trả lời HTTP; `status` là `nil` khi không tới.
        public init(status: Int?, body: String) {
            switch status {
            case 200, 202:
                self = .accepted
            case 403:
                self = .notReady
            case 404, 405:
                self = .unsupported
            case 409:
                let error = NodeCoding.decode([String: String].self, from: body)?["error"] ?? ""
                self =
                    switch StandbyRequestRefusal(rawValue: error) {
                    case .notReady: .notReady
                    case .declined, .expired: .refused
                    case .handover, nil: .failed
                    }
            default:
                self = .failed
            }
        }
    }

    /// Khoảng cách giữa hai lượt gửi (giây).
    public static let interval: TimeInterval = 2
    /// Dấu ý định đọc lại từ đĩa chỉ còn hiệu lực trong chừng này giây: ứng dụng mở lại vào tuần sau thì không tự xin
    /// quyền giữa buổi nhóm.
    public static let maxAge: TimeInterval = 3_600

    public private(set) var phase = Phase.copying
    public private(set) var id: UUID
    private var isSending = false
    private var nextAt: TimeInterval = 0

    public init(id: UUID) {
        self.id = id
    }

    /// Đọc lại từ dấu quay lại; `nil` khi dấu không xin quyền, của máy chủ khác hay đã quá cũ.
    public init?(resuming marker: StandbyReturnMarker?, masterID: UUID?, now: Date, id: UUID) {
        guard let marker, marker.wantsControl == true, marker.masterID == masterID,
            abs(now.timeIntervalSince(marker.at)) < Self.maxAge
        else {
            return nil
        }
        self.init(id: id)
    }

    /// Máy kia có thể đang giữ yêu cầu này: thôi thì phải báo rút.
    public var isAsking: Bool { phase == .waiting || isSending }

    /// Gọi đều khi đang nối và theo máy kia; trả yêu cầu cần gửi ngay. Gửi xong báo ``answered(_:id:uptime:)``.
    public mutating func tick(ready: Bool, uptime: TimeInterval) -> StandbyHandoverRequest? {
        guard !isSending, uptime >= nextAt, phase == .waiting || (phase == .copying && ready) else {
            return nil
        }
        isSending = true
        return StandbyHandoverRequest(id: id)
    }

    /// Trả lời của lượt gửi mang `id` khác yêu cầu hiện tại thì bỏ.
    public mutating func answered(_ answer: Answer, id: UUID, uptime: TimeInterval) {
        guard id == self.id, isSending else {
            return
        }
        isSending = false
        nextAt = uptime + Self.interval
        switch answer {
        case .accepted: phase = .waiting
        case .notReady: phase = .copying
        case .refused: phase = .refused
        case .unsupported: phase = .unsupported
        case .failed: break
        }
    }

    /// Nút "Gửi lại": một yêu cầu mới.
    public mutating func retry(id: UUID) {
        self = StandbyReclaim(id: id)
    }
}
