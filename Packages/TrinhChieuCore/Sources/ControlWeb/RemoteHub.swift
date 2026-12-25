import CoreModel
import Foundation
import LocalWeb

/// Phát trạng thái tới các remote đang nối (giai đoạn 5, mục 2.5). Mỗi quyền một luồng `SSEFanout` vì nội dung khác
/// nhau; trạng thái chỉ phát khi gói của quyền đó thật sự đổi. Không ném lỗi, bộ đệm có trần (theo `SSEFanout`).
public actor RemoteHub {
    public struct Subscription: Sendable, Hashable {
        public var deviceID: String
        public var role: RemoteRole
        public var listener: Int
    }

    private let fanouts: [RemoteRole: SSEFanout]
    private let now: @Sendable () -> Date
    private var input = RemoteStateInput()
    private var contentInput = RemoteContentInput()
    private var stateRev = 0
    private var contentRev = 0
    private var lastState: [RemoteRole: String] = [:]
    private var lastContent: String?
    private var subscriptions: Set<Subscription> = []

    public init(limits: SSEFanout.Limits = SSEFanout.Limits(), now: @escaping @Sendable () -> Date = { Date() }) {
        var fanouts: [RemoteRole: SSEFanout] = [:]
        for role in RemoteRole.allCases {
            fanouts[role] = SSEFanout(limits: limits, now: now)
        }
        self.fanouts = fanouts
        self.now = now
    }

    // MARK: - Cập nhật từ ứng dụng

    /// Trạng thái mới. Phát `state` cho quyền nào có gói đổi (bỏ qua `serverTime`).
    public func update(_ input: RemoteStateInput) async {
        self.input = input
        stateRev += 1
        for role in RemoteRole.allCases {
            let payload = RemoteStateBuilder.state(
                input, role: role, rev: 0, serverTime: Date(timeIntervalSince1970: 0))
            let key = RemoteStateBuilder.json(payload)
            guard lastState[role] != key else {
                continue
            }
            lastState[role] = key
            await publish(event: "state", data: stateJSON(role), role: role)
        }
        await refreshSnapshots()
    }

    /// Nội dung mới (chương trình, Bảng bấm nhanh...). Chỉ quyền "Điều khiển đầy đủ" nhận.
    public func updateContent(_ content: RemoteContentInput) async {
        contentInput = content
        let key = RemoteStateBuilder.json(RemoteStateBuilder.content(content, role: .operator, rev: 0))
        guard key != lastContent else {
            return
        }
        lastContent = key
        contentRev += 1
        if let payload = RemoteStateBuilder.content(content, role: .operator, rev: contentRev) {
            await publish(event: "content", data: RemoteStateBuilder.json(payload), role: .operator)
        }
        await refreshSnapshots()
    }

    /// Sự kiện phát ra (N11.2b): mỗi sự kiện một tin `show` cho mọi quyền (chỉ số trang, tên mục; không có chữ trang).
    /// Trang remote không nghe tin này; Bộ điều khiển đọc ở `/api/v1/events`.
    public func publish(showEvents events: [ShowEvent]) async {
        for event in events.prefix(32) {
            let data = RemoteStateBuilder.json(event)
            for role in RemoteRole.allCases {
                await publish(event: "show", data: data, role: role)
            }
        }
    }

    /// Gói `resync` cho một quyền (cũng là thân của `GET /remote/state`).
    public func resyncJSON(_ role: RemoteRole) -> String {
        RemoteStateBuilder.json(resyncPayload(role))
    }

    // MARK: - Người nghe

    /// Nối luồng của một thiết bị; `nil` khi đã đủ người nghe (HTTP 503).
    public func subscribe(device: RemoteDevice, lastEventID: Int?) async -> Subscription? {
        guard let fanout = fanouts[device.role] else {
            return nil
        }
        guard case .subscribed(let id) = await fanout.subscribe(lastEventID: lastEventID) else {
            return nil
        }
        let subscription = Subscription(deviceID: device.id, role: device.role, listener: id)
        subscriptions.insert(subscription)
        return subscription
    }

    public func unsubscribe(_ subscription: Subscription) async {
        subscriptions.remove(subscription)
        await fanouts[subscription.role]?.unsubscribe(subscription.listener)
    }

    /// Luồng sự kiện cho tầng mạng; dừng đọc thì huỷ đăng ký.
    public func messages(_ subscription: Subscription) -> AsyncStream<SSEMessage> {
        guard let fanout = fanouts[subscription.role] else {
            return AsyncStream { $0.finish() }
        }
        return fanout.messages(subscription.listener)
    }

    /// Thiết bị bị gỡ hoặc đổi quyền: gửi `revoked` rồi đóng mọi luồng của nó (trang đổi quyền thì nối lại).
    public func disconnect(deviceID: String, reason: String = "revoked") async {
        let matching = subscriptions.filter { $0.deviceID == deviceID }
        for subscription in matching {
            subscriptions.remove(subscription)
            let data = RemoteStateBuilder.json(["reason": reason])
            await fanouts[subscription.role]?.sendFinal(event: "revoked", data: data, to: subscription.listener)
        }
    }

    /// Remote tắt (D4, dò lỗi 25/12): đóng mọi luồng đang mở để chúng không treo im lặng giữ chỗ trong trần kết nối;
    /// trang trên điện thoại tự nối lại khi bật remote lại. Không gửi `revoked` nên trang không quên mã.
    public func closeAll() async {
        subscriptions = []
        for role in RemoteRole.allCases {
            await fanouts[role]?.closeAll(event: "closed", data: "{}")
        }
    }

    /// Lấy hết sự kiện đang chờ của một luồng mà không đợi (cho công cụ `remote-replay` và test).
    public func takePending(_ subscription: Subscription) async -> [SSEMessage] {
        await fanouts[subscription.role]?.takePending(subscription.listener) ?? []
    }

    /// Gửi dòng giữ kết nối; tầng mạng gọi định kỳ.
    public func sendKeepAlives() async {
        for fanout in fanouts.values {
            await fanout.sendKeepAlives()
        }
    }

    public var connectedDevices: Set<String> {
        Set(subscriptions.map(\.deviceID))
    }

    // MARK: - Bên trong

    private func stateJSON(_ role: RemoteRole) -> String {
        RemoteStateBuilder.json(RemoteStateBuilder.state(input, role: role, rev: stateRev, serverTime: now()))
    }

    private func resyncPayload(_ role: RemoteRole) -> RemoteStateBuilder.ResyncPayload {
        RemoteStateBuilder.ResyncPayload(
            role: role,
            state: RemoteStateBuilder.state(input, role: role, rev: stateRev, serverTime: now()),
            content: RemoteStateBuilder.content(contentInput, role: role, rev: contentRev)
        )
    }

    private func publish(event: String, data: String, role: RemoteRole) async {
        await fanouts[role]?.publish(event: event, data: data)
    }

    private func refreshSnapshots() async {
        for role in RemoteRole.allCases {
            await fanouts[role]?.setSnapshot(resyncJSON(role))
        }
    }
}
