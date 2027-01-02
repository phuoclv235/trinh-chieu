import ControlLink
import CoreModel
import Foundation
import Observation
import Security
import os

/// Giao lệnh ra thiết bị ngoài (N11.5, đặc tả `plans/giai-doan-5/N11-midi-osc-stream-deck.md` mục 2.7): nơi nhận
/// `DeviceCommandSink` của `ShowController`. Mỗi thiết bị một hàng đợi nối tiếp ngoài luồng chính, tối đa 16 lệnh (đầy
/// thì bỏ lệnh cũ nhất), mỗi lệnh hạn 2 giây. ``send(_:to:)`` chỉ xếp hàng rồi trả ngay: lệnh ra thiết bị không bao giờ
/// nằm trên đường đổi trang. Lỗi chỉ thành một dòng báo nhẹ (`WarningCenter.deviceProblem`), gộp lỗi lặp trong 30 giây.
@MainActor
@Observable
final class DeviceCommandDispatcher: DeviceCommandSink {
    /// Kết quả lần gửi gần nhất của một thiết bị (đèn ở Cài đặt › Thiết bị).
    struct Status: Equatable {
        var ok: Bool
        var text: String
        var at: Date
        /// Loại lỗi khi `ok` là `false`.
        var fault: DeviceSendFault?
    }

    static let maxPending = 16
    static let warningInterval: TimeInterval = 30

    private(set) var devices: [ExternalDevice] = []
    private(set) var status: [UUID: Status] = [:]

    @ObservationIgnored weak var warnings: WarningCenter?
    @ObservationIgnored private var queues: [UUID: DeviceQueue] = [:]
    @ObservationIgnored private var passwords: [UUID: String] = [:]
    @ObservationIgnored private var lastWarning: [UUID: Date] = [:]
    @ObservationIgnored private let logger = Logger(.remote, "DeviceCommand")

    /// Đổi danh sách thiết bị (Cài đặt, nhập `.tccfg`). Thiết bị bị gỡ thì hàng đợi của nó bỏ.
    func update(_ list: [ExternalDevice]) {
        guard list != devices else { return }
        devices = list
        let ids = Set(list.map(\.id))
        for id in queues.keys where !ids.contains(id) { queues[id] = nil }
        status = status.filter { ids.contains($0.key) }
        let secured = list.filter(\.link.usesPassword).map(\.id)
        let ma2 = Set(
            list.compactMap { device -> String? in
                guard case .grandMA2(let host, let port, _) = device.link else { return nil }
                return GrandMA2Links.address(host: host, port: port)
            })
        GrandMA2Links.shared.keep(only: ma2)
        Task { [weak self] in
            for id in secured {
                let password = await PJLinkPasswordStore.load(id)
                self?.passwords[id] = password
            }
        }
    }

    func device(_ id: UUID) -> ExternalDevice? {
        devices.first { $0.id == id }
    }

    func setPassword(_ password: String?, for id: UUID) {
        passwords[id] = password
    }

    // MARK: - DeviceCommandSink

    func send(_ command: DeviceCommand, to id: UUID) -> Bool {
        guard let device = device(id), device.link.accepts(command) else { return false }
        queue(for: device).enqueue(command, link: device.link, password: passwords[id])
        return true
    }

    /// Nút "Gửi thử" ở Cài đặt và ở hộp "Gửi lệnh ra thiết bị": chờ kết quả (tối đa 2 giây).
    func test(
        _ device: ExternalDevice, command: DeviceCommand? = nil, password: String? = nil, nudge: Bool = true
    ) async -> Status {
        let secret = password ?? passwords[device.id]
        let result: DeviceSendResult
        if let command {
            result = await DeviceTransport.send(command, link: device.link, password: secret)
        } else {
            result = await DeviceTransport.test(device.link, password: secret, nudge: nudge)
        }
        let status = Self.status(result, device: device)
        if self.device(device.id) != nil { self.status[device.id] = status }
        return status
    }

    /// Gửi một lệnh và chờ kết quả (tối đa 2 giây), lỗi thì báo nhẹ như ``send(_:to:)``: chuỗi "Lệnh thiết bị khi nhận
    /// quyền" cần lệnh trước xong rồi mới tới lệnh sau. `nil` khi máy này không có thiết bị đó.
    func deliver(_ command: DeviceCommand, to id: UUID) async -> Status? {
        guard let device = device(id), device.link.accepts(command) else { return nil }
        var password = passwords[id]
        if password == nil, device.link.usesPassword {
            // Vừa mở ứng dụng, danh sách mật khẩu có thể chưa đọc xong.
            password = await PJLinkPasswordStore.load(id)
        }
        let result = await DeviceTransport.send(command, link: device.link, password: password)
        report(result, device: id)
        return Self.status(result, device: device)
    }

    /// Sự kiện phát ra (ĐC14): OSC tới mọi thiết bị OSC có bật "Nhận sự kiện".
    func broadcast(_ events: [ShowEvent]) {
        guard !events.isEmpty else { return }
        for device in devices where device.receivesEvents {
            guard case .osc = device.link else { continue }
            for event in events.prefix(8) {
                queue(for: device).enqueue(.osc(ShowEventOSC.message(for: event)), link: device.link, password: nil)
            }
        }
    }

    // MARK: - Hàng đợi

    private func queue(for device: ExternalDevice) -> DeviceQueue {
        if let queue = queues[device.id] { return queue }
        let id = device.id
        let queue = DeviceQueue(maxPending: Self.maxPending) { [weak self] result in
            Task { @MainActor in self?.report(result, device: id) }
        }
        queues[id] = queue
        return queue
    }

    private func report(_ result: DeviceSendResult, device id: UUID) {
        guard let device = device(id) else { return }
        let status = Self.status(result, device: device)
        self.status[id] = status
        if status.ok {
            if lastWarning[id] != nil {
                lastWarning[id] = nil
                refreshWarning()
            }
            return
        }
        let now = Date()
        if let last = lastWarning[id], now.timeIntervalSince(last) < Self.warningInterval { return }
        lastWarning[id] = now
        logger.warning("Không gửi được lệnh tới thiết bị ngoài: \(status.text, privacy: .private)")
        refreshWarning()
    }

    private func refreshWarning() {
        let failing = devices.filter { lastWarning[$0.id] != nil }
        guard !failing.isEmpty else {
            warnings?.deviceProblem = nil
            return
        }
        let names = failing.map { "“\($0.name)”" }.joined(separator: ", ")
        warnings?.deviceProblem =
            UIText.s(
                "Không gửi được lệnh tới %@. Trình chiếu vẫn chạy bình thường; kiểm thiết bị đã bật, cùng mạng.",
                "\(names)")
    }

    static func status(_ result: DeviceSendResult, device: ExternalDevice) -> Status {
        switch result {
        case .ok(let reply):
            let text =
                reply.map { UIText.s("%@ trả lời “%@”.", "\(device.name)", "\($0)") }
                ?? UIText.s("Đã gửi tới %@.", "\(device.name)")
            return Status(ok: true, text: text, at: Date())
        case .failed(let reason, let fault):
            return Status(
                ok: false, text: UIText.s("Không gửi được tới %@: %@.", "\(device.name)", "\(reason)"), at: Date(),
                fault: fault)
        }
    }
}

/// Hàng đợi nối tiếp của một thiết bị: gửi từng lệnh, chờ xong (hay hết 2 giây) mới gửi lệnh sau.
/// D17: lệnh vào một `AsyncStream` theo đúng thứ tự gọi (trước đây mỗi lệnh một `Task` nên hai lệnh sát nhau có thể
/// tới ngược). Đầy hàng thì bỏ lệnh cũ nhất.
final class DeviceQueue: Sendable {
    private struct Job: Sendable {
        var command: DeviceCommand
        var link: ExternalDevice.Link
        var password: String?
    }

    private let continuation: AsyncStream<Job>.Continuation
    private let worker: Task<Void, Never>

    init(maxPending: Int, onResult: @escaping @Sendable (DeviceSendResult) -> Void) {
        let (stream, continuation) = AsyncStream.makeStream(
            of: Job.self, bufferingPolicy: .bufferingNewest(max(maxPending, 1)))
        self.continuation = continuation
        worker = Task.detached {
            for await job in stream {
                let result = await DeviceTransport.send(job.command, link: job.link, password: job.password)
                onResult(result)
            }
        }
    }

    deinit {
        continuation.finish()
        worker.cancel()
    }

    func enqueue(_ command: DeviceCommand, link: ExternalDevice.Link, password: String?) {
        continuation.yield(Job(command: command, link: link, password: password))
    }
}

/// Mật khẩu PJLink và mật khẩu người dùng Telnet của grandMA2 (TL.13) trong Keychain (mục `TrinhChieu.pjlink`, tài
/// khoản là mã thiết bị): không vào `AppSettings`, không ra `.tccfg`, không ghi nhật ký. Đọc ghi ở nền có thời hạn.
enum PJLinkPasswordStore {
    static let service = "TrinhChieu.pjlink"

    static func load(_ id: UUID) async -> String? {
        await KeychainVault.inBackground(timeout: .seconds(4), fallback: String?.none) {
            var query = base(id)
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: AnyObject?
            guard KeychainGate.copyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data
            else { return nil }
            let text = String(decoding: data, as: UTF8.self)
            return text.isEmpty ? nil : text
        }
    }

    /// Lưu (rỗng hay `nil` là xoá).
    static func save(_ password: String?, for id: UUID) async {
        _ = await KeychainVault.inBackground(timeout: .seconds(4), fallback: false) {
            KeychainGate.delete(base(id) as CFDictionary)
            guard let password, !password.isEmpty else { return true }
            var item = base(id)
            item[kSecValueData as String] = Data(password.utf8)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return KeychainGate.add(item as CFDictionary, nil) == errSecSuccess
        }
    }

    private static func base(_ id: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
        ]
    }
}

/// Phát Sự kiện ra (ĐC14, đặc tả mục 2.6): mỗi 100 ms so trạng thái với lần trước bằng `ShowEventDeriver`, gửi OSC tới
/// thiết bị ngoài có bật "Nhận sự kiện" và đẩy vào `/api/v1/events` của remote web. Chỉ số trang và tên mục, không có
/// chữ của trang.
@MainActor
final class ShowEventBroadcaster {
    private weak var environment: AppEnvironment?
    private var loop: Task<Void, Never>?
    private var last: ShowState?

    func start(_ environment: AppEnvironment) {
        guard loop == nil else { return }
        self.environment = environment
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                self?.tick()
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    private func tick() {
        guard let environment, let state = environment.show?.state else { return }
        defer { last = state }
        guard let old = last, old != state else { return }
        let wantsOSC = environment.devices.devices.contains(where: \.receivesEvents)
        let wantsWeb = environment.remoteWeb.isRunning
        guard wantsOSC || wantsWeb else { return }
        let lookup = ShowEventDeriver.Lookup(
            slideCount: { [weak environment] source in environment?.sequence(for: source)?.slides.count },
            itemTitle: { [weak environment] source in environment?.sequence(for: source)?.title },
            lookName: { [weak environment] id in environment?.library?.looks[id]?.name })
        let events = ShowEventDeriver.events(from: old, to: state, lookup: lookup)
        guard !events.isEmpty else { return }
        if wantsOSC { environment.devices.broadcast(events) }
        if wantsWeb { environment.remoteWeb.publish(events) }
    }
}

extension AppEnvironment {
    /// Lưu danh sách thiết bị ngoài (Cài đặt › Thiết bị) và áp ngay cho bộ gửi lệnh và Kiểm tra trước buổi nhóm.
    func setExternalDevices(_ list: [ExternalDevice]) {
        settings.value.externalDevices = Array(list.prefix(ExternalDevice.maxDevices))
        applyExternalDevices()
    }

    /// Áp danh sách trong cài đặt (cả sau khi nhập `.tccfg`).
    func applyExternalDevices() {
        let list = settings.value.externalDevices
        devices.update(list)
        content?.externalDevices = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

extension ExternalDevice.Link {
    /// Thiết bị có mật khẩu ở Keychain (``PJLinkPasswordStore``): máy chiếu PJLink, grandMA2.
    var usesPassword: Bool {
        switch self {
        case .pjlink, .grandMA2: true
        case .osc, .midi, .visca: false
        }
    }
}
