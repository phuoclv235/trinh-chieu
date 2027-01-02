import CoreModel
import Foundation
import NodeSync
import Security
import os

/// Chạy việc đọc đĩa, quét thư mục, mã hoá của Máy dự phòng (TM.11) ở hàng đợi nền ưu tiên thấp, có thời hạn: quá hạn thì
/// trả `fallback`, việc đang chạy vẫn chạy nốt mà không ai chờ. Không bao giờ chặn luồng chính.
enum StandbyBackground {
    private static let queue = DispatchQueue(
        label: "app.trinhchieu.node.standby", qos: .utility, attributes: .concurrent)

    static func run<T: Sendable>(
        timeout: TimeInterval, fallback: T, _ work: @escaping @Sendable () -> T
    ) async -> T {
        let once = StandbyOnce<T>()
        return await withCheckedContinuation { continuation in
            once.wait(continuation)
            queue.async { once.finish(work()) }
            queue.asyncAfter(deadline: .now() + timeout) { once.finish(fallback) }
        }
    }
}

/// Kết quả đầu tiên thắng.
private final class StandbyOnce<T: Sendable>: Sendable {
    private let waiter = OSAllocatedUnfairLock<CheckedContinuation<T, Never>?>(initialState: nil)

    func wait(_ continuation: CheckedContinuation<T, Never>) {
        waiter.withLock { $0 = continuation }
    }

    func finish(_ value: T) {
        let waiting = waiter.withLock { slot -> CheckedContinuation<T, Never>? in
            defer { slot = nil }
            return slot
        }
        waiting?.resume(returning: value)
    }
}

/// Các tệp nhỏ của Máy dự phòng, cạnh sổ trạng thái (`Application Support/TrinhChieu/Journal`): nhiệm kỳ máy này đang cầm
/// (`standby-term.json`) và dấu "mở lại làm máy dự phòng của máy kia" (`standby-return.json`). Ghi nguyên tử, ở nền, có
/// thời hạn. Hỏng thì theo `StandbyTermRecord.load` (không tự nhận mình đang cầm quyền).
///
/// Bản sao ở máy dự phòng nằm thư mục riêng `Standby` cạnh đó (``replicaDirectory``): ảnh chụp buổi nhóm của máy chính
/// không bao giờ trộn với sổ của chính máy này.
enum StandbyFiles {
    static let timeout: TimeInterval = 3
    static let termName = "standby-term.json"
    static let returnName = "standby-return.json"

    /// Gói cài đặt nhận từ máy chính (`StandbySettings`, không có khoá API).
    static let settingsName = "standby-settings.json"
    /// `StandbyTakeoverRecord`: vừa nhận điều khiển, lần mở kế mở thẳng buổi nhóm.
    static let takeoverName = "standby-takeover.json"
    /// `StandbySeenTerm`: nhiệm kỳ cao nhất từng thấy của máy chủ đã ghép.
    static let seenName = "standby-seen.json"

    static func url(_ name: String) -> URL {
        AppEnvironment.journalDirectory().appendingPathComponent(name)
    }

    /// Sổ của bản sao: `Application Support/TrinhChieu/Standby` (bản thử có đuôi mã gói như sổ thường).
    static var replicaDirectory: URL {
        let journal = AppEnvironment.journalDirectory()
        let name = journal.lastPathComponent.replacingOccurrences(of: "Journal", with: "Standby")
        return journal.deletingLastPathComponent().appendingPathComponent(name, isDirectory: true)
    }

    /// Thư viện bản sao mặc định: `Application Support/TrinhChieu/Thư viện dự phòng`.
    /// Tên không đổi theo ngôn ngữ (P3); máy đã có thư mục mang tên đã dịch của bản cũ thì dùng tiếp thư mục đó.
    static var defaultLibrary: URL {
        let base = replicaDirectory.deletingLastPathComponent()
        let fixed = base.appendingPathComponent(StandbyFolder.defaultName, isDirectory: true)
        let translated = base.appendingPathComponent(UIText.t(StandbyFolder.defaultName), isDirectory: true)
        let files = FileManager.default
        if translated != fixed, !files.fileExists(atPath: fixed.path), files.fileExists(atPath: translated.path) {
            return translated
        }
        return fixed
    }

    static func replicaURL(_ name: String) -> URL {
        replicaDirectory.appendingPathComponent(name)
    }

    /// Đọc một tệp nhỏ của bản sao; `nil` khi không có, đọc lỗi hay quá hạn.
    static func loadReplica(_ name: String) async -> Data? {
        let url = replicaURL(name)
        return await StandbyBackground.run(timeout: timeout, fallback: nil) { try? Data(contentsOf: url) }
    }

    static func saveReplica(_ data: Data?, _ name: String) async -> Bool {
        guard let data else { return false }
        return await write(data, to: replicaURL(name))
    }

    static func removeReplica(_ name: String) async {
        let url = replicaURL(name)
        _ = await StandbyBackground.run(timeout: timeout, fallback: false) {
            (try? FileManager.default.removeItem(at: url)) != nil
        }
    }

    static func loadTerm() async -> StandbyTermLoad {
        let url = url(termName)
        // Quá hạn là chưa biết, xử như tệp hỏng.
        let data = await StandbyBackground.run(timeout: timeout, fallback: Data() as Data?) {
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            return (try? Data(contentsOf: url)) ?? Data()
        }
        return StandbyTermRecord.load(data)
    }

    static func saveTerm(_ record: StandbyTermRecord) async -> Bool {
        let data = record.encoded()
        return await write(data, to: url(termName))
    }

    /// Dấu cho lần mở kế: máy này vào vai máy dự phòng của `marker.masterID`.
    static func saveReturn(_ marker: StandbyReturnMarker) async -> Bool {
        guard let data = try? NodeCoding.makeEncoder().encode(marker) else { return false }
        return await write(data, to: url(returnName))
    }

    /// Đọc ở Chế độ máy con (``StandbyReplica/prepare(masterID:)``); `nil` khi không có hay hỏng.
    static func loadReturn() async -> StandbyReturnMarker? {
        let url = url(returnName)
        return await StandbyBackground.run(timeout: timeout, fallback: nil) {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? NodeCoding.makeDecoder().decode(StandbyReturnMarker.self, from: data)
        }
    }

    static func clearReturn() async {
        let url = url(returnName)
        _ = await StandbyBackground.run(timeout: timeout, fallback: false) {
            (try? FileManager.default.removeItem(at: url)) != nil
        }
    }

    private static func write(_ data: Data, to url: URL) async -> Bool {
        await StandbyBackground.run(timeout: timeout, fallback: false) {
            do {
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
                return true
            } catch {
                return false
            }
        }
    }
}

/// Mã thiết bị của **chính máy chính** (32 byte ngẫu nhiên) trong Keychain, cạnh danh sách máy con: gửi kèm danh sách máy
/// con cho máy dự phòng để máy này vào được làm máy con của nó (mục 5.4 điều 3). Không vào `AppSettings`, `.tccfg`, nhật
/// ký.
enum StandbyMasterToken {
    static let account = "standby.master"
    private static let logger = Logger(.node, "StandbyMasterToken")

    private enum ReadResult: Sendable {
        case token(String)
        case missing
        /// Keychain từ chối, quá hạn hay mục hỏng: không tạo mã mới đè lên.
        case unavailable
    }

    static func load() async -> String? {
        if case .token(let token) = await read() { return token }
        return nil
    }

    /// Mã đang có, hay mã mới sinh và đã cất được.
    static func loadOrCreate() async -> String? {
        switch await read() {
        case .token(let token):
            return token
        case .unavailable:
            logger.warning("Đọc mã của máy chính không được; máy dự phòng tạm chưa có mã để máy này nối lại")
            return nil
        case .missing:
            let token = StandbyRegistry.newToken()
            let saved = await KeychainVault.inBackground(timeout: .seconds(4), fallback: false) {
                blockingAdd(token)
            }
            return saved ? token : nil
        }
    }

    private static func read() async -> ReadResult {
        await KeychainVault.inBackground(timeout: .seconds(4), fallback: ReadResult.unavailable) { blockingRead() }
    }

    private static var base: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: NodeKeychainStore.service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func blockingRead() -> ReadResult {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = KeychainGate.copyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return .missing }
        guard status == errSecSuccess, let data = result as? Data else { return .unavailable }
        let token = String(decoding: data, as: UTF8.self)
        return NodeRegistry.isWellFormedToken(token) ? .token(token) : .missing
    }

    private static func blockingAdd(_ token: String) -> Bool {
        KeychainGate.delete(base as CFDictionary)
        var item = base
        item[kSecValueData as String] = Data(token.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return KeychainGate.add(item as CFDictionary, nil) == errSecSuccess
    }
}
