import CoreModel
import Foundation
import LiveCaption
import Security
import Synchronization
import os

/// Khoá API của dịch vụ phiên dịch, Zoom, Trợ lý soạn trong Keychain của máy (mục mật khẩu chung, dịch vụ
/// ``service``). Khoá không bao giờ ghi ra tệp, nhật ký hay thông báo lỗi.
///
/// Độ bền (Phuoc gặp ở bản 0.9.2): đọc một mục Keychain có thể khiến macOS hiện hộp hỏi quyền, và lời gọi
/// `SecItemCopyMatching` đứng chờ tới khi có người bấm. Vì vậy mọi lần đọc chạy ở luồng nền, có thời hạn
/// ``readTimeout``; quá hạn thì trả `nil` cho phần đang cần khoá (Zoom, phiên dịch báo lỗi nhẹ như khi thiếu khoá)
/// và bật ``waitingForPermission`` để thanh cảnh báo nhắc bạn bấm Cho phép. Lần đọc đứng chờ vẫn chạy tiếp ở nền;
/// khi có kết quả, Hệ thống nhớ lại để lần sau không phải hỏi nữa. Luồng chính không bao giờ gọi Keychain để đọc.
struct KeychainSecrets: SecretProviding {
    static let service = "TrinhChieu.interpretation"
    /// Nơi bản thử SpeechProbe (TP.0) lưu khoá; dùng lại khi chưa đặt khoá trong Hệ thống.
    static let probeService = "trinhchieu-probe"
    /// Thời hạn chờ một lần đọc. Đủ cho Keychain bình thường (vài mili giây), đủ ngắn để không ai tưởng app treo.
    static let readTimeout: Duration = .seconds(4)

    func secret(named name: String) async -> String? {
        await Self.value(name)
    }

    /// Giá trị khoá `name`, đọc ở nền có thời hạn. `nil` khi không có khoá hoặc Keychain chưa trả lời kịp.
    static func value(_ name: String, timeout: Duration = readTimeout) async -> String? {
        if let known = store.withLock({ $0.known[name] }) { return known }
        return await vault.read(name, timeout: timeout)
    }

    /// Khoá đã biết, không chạm Keychain (dùng được trên luồng chính). `nil` khi chưa đọc lần nào hoặc không có khoá.
    static func cachedValue(_ name: String) -> String? {
        store.withLock { $0.known[name] ?? nil }
    }

    /// Tên mọi khoá đã lưu dưới ``service`` (dùng khi xuất cấu hình, TC.1). Không đọc giá trị; chạy ở nền có thời hạn.
    static func storedNames() async -> [String] {
        await KeychainVault.inBackground(timeout: readTimeout, fallback: []) { blockingStoredNames() }
    }

    /// Lưu `value`; chuỗi rỗng thì xoá khoá. `true` khi thành công. Chỉ ghi vào mục của chính Hệ thống (``service``),
    /// loại mục macOS không hỏi quyền; khoá đã ghi được nhớ luôn nên lần đọc sau không chạm Keychain.
    /// Z11: sửa tại chỗ (`SecItemUpdate`), chỉ thêm khi chưa có, nên không có lúc khoá vắng giữa xoá và thêm; xoá khoá thì
    /// xoá cả mục cũ ở ``probeService`` để khoá đã xoá không hiện lại sau khi mở lại app.
    @discardableResult static func write(_ name: String, value: String) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: name,
        ]
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            KeychainGate.delete(base as CFDictionary)
            var probe = base
            probe[kSecAttrService as String] = probeService
            KeychainGate.delete(probe as CFDictionary)
            store.withLock { $0.known[name] = .some(nil) }
            return true
        }
        let data = Data(trimmed.utf8)
        var status = KeychainGate.update(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = base
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = KeychainGate.add(item as CFDictionary, nil)
        }
        let saved = status == errSecSuccess
        store.withLock { $0.known[name] = saved ? .some(trimmed) : nil }
        return saved
    }

    /// Như ``write(_:value:)`` nhưng chạy ở nền có thời hạn (Z11: đường vào phòng Zoom, làm mới phiên đăng nhập không
    /// gọi Keychain trên luồng chính). Quá hạn thì `false`.
    static func save(_ name: String, value: String) async -> Bool {
        await KeychainVault.inBackground(timeout: readTimeout, fallback: false) { write(name, value: value) }
    }

    /// Nhớ ngay giá trị mới (lần đọc sau lấy từ bộ nhớ), ghi Keychain ở nền. Dùng ở đường chạy trên luồng chính mà
    /// không cần chờ kết quả (Z11: lưu mã phòng Zoom lúc vào phòng).
    static func saveSoon(_ name: String, value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        store.withLock { $0.known[name] = .some(trimmed.isEmpty ? nil : trimmed) }
        Task.detached(priority: .userInitiated) {
            if await !save(name, value: value) {
                Logger(.zoom, "Keychain").error("Keychain chưa lưu được khoá \(name, privacy: .public)")
            }
        }
    }

    /// `true` khi có lần đọc quá hạn mà chưa xong (thường là macOS đang chờ bạn bấm hộp hỏi quyền Keychain).
    static var waitingForPermission: Bool { store.withLock { !$0.slow.isEmpty } }

    /// Gọi trên luồng chính mỗi khi ``waitingForPermission`` đổi. Gán một lần lúc mở app.
    nonisolated(unsafe) static var onWaitingChange: (@MainActor @Sendable (Bool) -> Void)?

    // MARK: - Bên trong

    struct Store {
        /// Kết quả đã biết: `.some(nil)` là Hệ thống vừa tự xoá khoá đó.
        var known: [String: String?] = [:]
        /// Tên khoá có lần đọc quá hạn mà chưa xong.
        var slow: Set<String> = []
    }

    static let store = Mutex(Store())
    private static let vault = KeychainVault()

    /// Đọc thật, CHẶN luồng đang gọi (có thể tới khi người dùng bấm hộp hỏi quyền). Chỉ gọi ở luồng nền.
    fileprivate static func blockingRead(_ name: String) -> String? {
        blockingRead(name, service: service) ?? blockingRead(name, service: probeService)
    }

    private static func blockingRead(_ name: String, service: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: name, kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard KeychainGate.copyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data
        else {
            return nil
        }
        let value = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    /// Gồm cả khoá ở mục cũ ``probeService``: máy cài từ bản thử (lệnh `security` hồi đầu) chỉ có khoá ở đó, Hệ thống
    /// vẫn đọc được nên phải xuất được (Phuoc gặp 11/12: chuyển sang Mac mini thiếu khoá Zoom).
    private static func blockingStoredNames() -> [String] {
        var seen = Set<String>()
        return (blockingStoredNames(service: service) + blockingStoredNames(service: probeService)).filter {
            seen.insert($0).inserted
        }
    }

    private static func blockingStoredNames(service: String) -> [String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var result: AnyObject?
        guard KeychainGate.copyMatching(query as CFDictionary, &result) == errSecSuccess,
            let items = result as? [[String: Any]]
        else { return [] }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }
}

/// Chạy lời gọi Keychain ở hàng đợi nền, mỗi khoá chỉ một lần đọc dở cùng lúc (đọc đứng chờ hộp hỏi quyền thì người
/// gọi sau chờ chung, không mở thêm hộp). Thời hạn hẹn bằng GCD để không phụ thuộc luồng Swift Concurrency.
final class KeychainVault: Sendable {
    private let queue = DispatchQueue(label: "app.trinhchieu.keychain", qos: .userInitiated, attributes: .concurrent)
    private let pending = Mutex<[String: KeychainPendingRead]>([:])
    private let logger = Logger(.app, "Keychain")

    func read(_ name: String, timeout: Duration) async -> String? {
        let (read, isNew) = pending.withLock { table -> (KeychainPendingRead, Bool) in
            if let existing = table[name] { return (existing, false) }
            let created = KeychainPendingRead()
            table[name] = created
            return (created, true)
        }
        if isNew {
            queue.async { [self] in
                let value = KeychainSecrets.blockingRead(name)
                let wasSlow = KeychainSecrets.store.withLock { store -> Bool in
                    // Chỉ nhớ khoá có thật: thiếu khoá (hoặc bị từ chối) thì lần sau đọc lại, để khoá thêm sau vẫn nhận.
                    if let value { store.known[name] = .some(value) }
                    return store.slow.remove(name) != nil
                }
                self.pending.withLock { _ = $0.removeValue(forKey: name) }
                read.finish(value)
                if wasSlow {
                    self.logger.notice("Keychain đã trả lời sau khi quá hạn")
                    KeychainSecrets.notifyWaitingChange()
                }
            }
        }
        return await read.wait(timeout: timeout, queue: queue) {
            let becameSlow = KeychainSecrets.store.withLock { store -> Bool in
                guard store.known[name] == nil else { return false }
                return store.slow.insert(name).inserted
            }
            if becameSlow {
                Logger(.app, "Keychain")
                    .warning("Đọc Keychain quá hạn (có thể macOS đang hỏi quyền)")
                KeychainSecrets.notifyWaitingChange()
            }
        }
    }

    /// Chạy `work` ở nền; quá `timeout` thì trả `fallback` (việc vẫn chạy nốt ở nền, kết quả bỏ).
    static func inBackground<T: Sendable>(
        timeout: Duration, fallback: T, _ work: @escaping @Sendable () -> T
    ) async -> T {
        let once = KeychainOnce<T>()
        return await withCheckedContinuation { continuation in
            once.set(continuation)
            DispatchQueue.global(qos: .userInitiated).async { once.resume(work()) }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout.gcdSeconds) { once.resume(fallback) }
        }
    }
}

extension KeychainSecrets {
    fileprivate static func notifyWaitingChange() {
        let waiting = waitingForPermission
        DispatchQueue.main.async {
            MainActor.assumeIsolated { onWaitingChange?(waiting) }
        }
    }
}

/// Một lần đọc dở: nhiều người chờ chung một kết quả, mỗi người có thời hạn riêng.
final class KeychainPendingRead: Sendable {
    private struct State {
        var value: String??
        var waiters: [KeychainOnce<String?>] = []
    }
    private let state = Mutex(State())

    func finish(_ value: String?) {
        let waiters = state.withLock { state -> [KeychainOnce<String?>] in
            state.value = .some(value)
            defer { state.waiters = [] }
            return state.waiters
        }
        for waiter in waiters { waiter.resume(value) }
    }

    func wait(timeout: Duration, queue: DispatchQueue, onTimeout: @escaping @Sendable () -> Void) async -> String? {
        let once = KeychainOnce<String?>()
        return await withCheckedContinuation { continuation in
            once.set(continuation)
            let ready = state.withLock { state -> String?? in
                if let value = state.value { return .some(value) }
                state.waiters.append(once)
                return nil
            }
            if let ready {
                once.resume(ready)
                return
            }
            queue.asyncAfter(deadline: .now() + timeout.gcdSeconds) {
                if once.resume(nil) { onTimeout() }
            }
        }
    }
}

/// Continuation chỉ được tiếp tục một lần, ai tới trước thắng (kết quả thật hoặc hết hạn).
final class KeychainOnce<T: Sendable>: Sendable {
    private let continuation = Mutex<CheckedContinuation<T, Never>?>(nil)

    func set(_ value: CheckedContinuation<T, Never>) {
        continuation.withLock { $0 = value }
    }

    /// `true` khi lần gọi này là lần tiếp tục continuation.
    @discardableResult func resume(_ value: T) -> Bool {
        guard
            let taken = continuation.withLock({ current -> CheckedContinuation<T, Never>? in
                defer { current = nil }
                return current
            })
        else { return false }
        taken.resume(returning: value)
        return true
    }
}

extension Duration {
    /// Số giây dạng `Double` (cho hẹn giờ GCD).
    fileprivate var gcdSeconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

/// Kết quả đọc một mục mật khẩu chung trong Keychain (dò lỗi 25/12, C4, D10): phân biệt "chưa có" với "đọc trục trặc",
/// để một lần đọc quá hạn hay bị từ chối (macOS hỏi quyền sau khi cài bản ký mới) không bị coi là danh sách rỗng rồi
/// bị ghi đè.
enum KeychainItemRead: Sendable, Equatable {
    case data(Data)
    /// Mục chưa từng được lưu (`errSecItemNotFound`).
    case missing
    /// Quá hạn, hoặc Keychain trả lỗi khác "không có": thử lại sau có thể đọc được.
    case unavailable

    /// Đọc ở nền có thời hạn; trục trặc thì đọc lại tối đa `attempts` lần, cách nhau `pause`. Không chặn luồng chính.
    static func load(
        service: String, account: String, attempts: Int = 3, timeout: Duration = .seconds(4),
        pause: Duration = .seconds(2)
    ) async -> KeychainItemRead {
        var result = KeychainItemRead.unavailable
        for attempt in 0..<max(1, attempts) {
            if attempt > 0 {
                try? await Task.sleep(for: pause)
                if Task.isCancelled { return .unavailable }
            }
            result = await KeychainVault.inBackground(timeout: timeout, fallback: KeychainItemRead.unavailable) {
                blocking(service: service, account: account)
            }
            if result != .unavailable { return result }
        }
        return result
    }

    private static func blocking(service: String, account: String) -> KeychainItemRead {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account, kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = KeychainGate.copyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { return .unavailable }
            return .data(data)
        case errSecItemNotFound:
            return .missing
        default:
            Logger(.app, "Keychain").warning("Đọc Keychain lỗi \(status, privacy: .public)")
            return .unavailable
        }
    }
}
