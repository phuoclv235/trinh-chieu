import CoreModel
import CryptoKit
import Foundation
import Observation
import os

/// Cài, cập nhật gói Cầu nối Zoom ngay trong ứng dụng (TZ.16, `plans/giai-doan-1b/TZ.16-cai-cau-noi-trong-app.md`).
///
/// Nguồn gói: bản phát hành `kit-<phiên bản>` trên kho GitHub riêng tư (mã truy cập chỉ đọc cất trong Keychain, đi theo
/// tệp cấu hình `.tccfg`), hoặc tệp `.zip` bạn chọn (ổ USB, NAS). Các bước: kiểm chỗ trống, tải ở nền (có tiến độ,
/// huỷ được), kiểm tổng SHA-256, giải nén bằng `ditto`, gỡ cờ cách ly, kiểm phiên bản và chữ ký cùng nhà phát triển,
/// rồi mới thay thư mục `ZoomBridge` một lần (đổi tên). Bước nào lỗi thì xoá thư mục tạm, gói cũ giữ nguyên.
///
/// Độ bền (`plans/do-ben/README.md` mục 5): mọi việc tệp và mạng chạy ngoài luồng chính; giải nén có thời hạn; lỗi chỉ
/// hiện thành lời báo ở dòng Cầu nối, không làm phiền phần trình chiếu.
@MainActor @Observable final class ZoomBridgeKitInstaller {
    enum Phase: Equatable {
        case idle
        case contacting
        /// `total` 0 khi kho không báo cỡ tệp.
        case downloading(received: Int64, total: Int64)
        case verifying
        case installing
    }

    /// Tên mục Keychain của mã truy cập kho (dưới ``KeychainSecrets/service``, nên xuất, nhập cùng `.tccfg`).
    nonisolated static let tokenName = "zoomKitToken"
    /// Thời hạn giải nén (gói ~650 MB, ổ SSD mất chừng 10 đến 20 giây).
    nonisolated static let extractTimeout: Duration = .seconds(180)

    private(set) var status: ZoomBridgeKitStatus = .missing
    private(set) var phase: Phase = .idle
    private(set) var failure: ZoomBridgeKitFailure?
    private(set) var hasToken = false
    /// Vừa cài xong trong phiên này (dòng Cầu nối báo "Đã cài").
    private(set) var justInstalled = false
    /// Đang ở phòng Zoom: không thay gói khi Cầu nối đang chạy. Gán lúc mở app.
    @ObservationIgnored var meetingActive: @MainActor () -> Bool = { false }

    var isBusy: Bool { phase != .idle }
    let expectedVersion = ZoomBridgeKitVersion.expected
    var repository: String { ZoomBridgeKit.defaultRepository }

    @ObservationIgnored private var job: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(.zoom, "ZoomBridgeKit")

    /// Đọc lại gói trên máy và mã truy cập (ở nền). Gọi lúc mở app, khi mở dòng Cầu nối, sau khi Cầu nối báo thiếu gói.
    func refresh() {
        Task {
            let presence = await Self.readPresence()
            status = ZoomBridgeKitStatus.evaluate(presence, expected: expectedVersion)
            hasToken = await KeychainSecrets.value(Self.tokenName) != nil
        }
    }

    /// Lưu mã truy cập kho; chuỗi rỗng thì xoá. `false` khi Keychain không cho lưu.
    @discardableResult func saveToken(_ token: String) -> Bool {
        let saved = KeychainSecrets.write(Self.tokenName, value: token)
        if saved {
            hasToken = !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if failure == .tokenMissing || failure == .unauthorized { failure = nil }
        }
        return saved
    }

    /// Tải gói đúng phiên bản từ kho riêng tư rồi cài.
    func installFromRepository() {
        start { (installer: ZoomBridgeKitInstaller) async throws(ZoomBridgeKitFailure) in
            guard let token = await KeychainSecrets.value(Self.tokenName) else { throw .tokenMissing }
            let repo = installer.repository
            let version = installer.expectedVersion
            try await Self.ensureFreeSpace()
            let staging = try Self.makeStaging()
            do throws(ZoomBridgeKitFailure) {
                let asset = try await KitDownloader.findAsset(repository: repo, version: version, token: token)
                let zip = staging.appendingPathComponent(asset.name)
                installer.phase = .downloading(received: 0, total: asset.size)
                try await KitDownloader.download(asset, token: token, to: zip) { received, total in
                    Task { @MainActor in
                        if case .downloading = installer.phase {
                            installer.phase = .downloading(received: received, total: total > 0 ? total : asset.size)
                        }
                    }
                }
                installer.phase = .verifying
                if let expected = asset.sha256 {
                    let actual = try await Self.sha256(of: zip)
                    guard actual == expected else {
                        installer.logger.error(
                            "Tổng kiểm lệch: kho \(expected, privacy: .public), tệp \(actual, privacy: .public)")
                        throw .checksumMismatch
                    }
                }
                try await installer.installArchive(zip, staging: staging)
            } catch {
                Self.removeInBackground(staging)
                throw error
            }
        }
    }

    /// Cài từ tệp `.zip` bạn chọn (ổ USB, NAS, AirDrop).
    func installFromFile(_ file: URL) {
        start { (installer: ZoomBridgeKitInstaller) async throws(ZoomBridgeKitFailure) in
            try await Self.ensureFreeSpace()
            let staging = try Self.makeStaging()
            do throws(ZoomBridgeKitFailure) {
                installer.phase = .verifying
                try await installer.installArchive(file, staging: staging)
            } catch {
                Self.removeInBackground(staging)
                throw error
            }
        }
    }

    /// Huỷ việc đang làm; thư mục tạm được xoá, gói cũ giữ nguyên.
    func cancel() {
        job?.cancel()
    }

    // MARK: - Bên trong

    private func start(_ work: @escaping @MainActor (ZoomBridgeKitInstaller) async throws(ZoomBridgeKitFailure) -> Void)
    {
        guard !isBusy else { return }
        guard !meetingActive() else {
            failure = .meetingActive
            return
        }
        failure = nil
        justInstalled = false
        phase = .contacting
        job = Task { [weak self] in
            guard let self else { return }
            do throws(ZoomBridgeKitFailure) {
                try await work(self)
                self.justInstalled = true
                self.logger.notice("Đã cài Cầu nối Zoom bản \(self.expectedVersion, privacy: .public)")
            } catch {
                if !Task.isCancelled {
                    self.failure = error
                    self.logger.error("Cài Cầu nối lỗi: \(error.message, privacy: .public)")
                }
            }
            self.phase = .idle
            self.job = nil
            let presence = await Self.readPresence()
            self.status = ZoomBridgeKitStatus.evaluate(presence, expected: self.expectedVersion)
        }
    }

    /// Giải nén, kiểm, rồi thay thư mục Cầu nối.
    private func installArchive(_ zip: URL, staging: URL) async throws(ZoomBridgeKitFailure) {
        let unpacked = staging.appendingPathComponent("unpacked", isDirectory: true)
        try await Self.extract(zip, to: unpacked)
        try Task.checkCancellation(or: .installFailed(String(localized: "đã huỷ")))
        let located = await Task.detached(priority: .utility) { Self.locateKit(in: unpacked) }.value
        guard let app = located else { throw .notAKit }
        await Self.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path], timeout: .seconds(60))
        let found = await Task.detached(priority: .utility) { ZoomBridgeKitVersion.installedVersion(of: app) }.value
        guard found == expectedVersion else { throw .versionMismatch(found: found, expected: expectedVersion) }
        let signature = await Task.detached(priority: .utility) { KitLoader.signatureProblem(at: app) }.value
        if let signature { throw .signatureInvalid(signature) }
        try Task.checkCancellation(or: .installFailed(String(localized: "đã huỷ")))
        guard !meetingActive() else { throw .meetingActive }
        phase = .installing
        let kitDirectory = ZoomBridgeIdentity.kitDirectory
        let newDirectory = staging.appendingPathComponent("ZoomBridge", isDirectory: true)
        // Z29: mọi việc tệp ở nền, không trên luồng chính.
        let swapped = await Task.detached(priority: .utility) {
            Result { () throws(ZoomBridgeKitFailure) in
                do {
                    try FileManager.default.createDirectory(at: newDirectory, withIntermediateDirectories: true)
                    try FileManager.default.moveItem(
                        at: app, to: newDirectory.appendingPathComponent("ZoomBridgeHost.app"))
                } catch {
                    throw .installFailed(error.localizedDescription)
                }
                try Self.swap(newDirectory, into: kitDirectory, staging: staging)
            }
        }.value
        try swapped.get()
        Self.removeInBackground(staging)
    }

    /// Thay `kitDirectory` bằng `newDirectory`: gói cũ đổi tên vào thư mục tạm (xoá sau), gói mới đổi tên vào chỗ.
    /// Bước hai lỗi thì trả gói cũ về chỗ.
    nonisolated private static func swap(_ newDirectory: URL, into kitDirectory: URL, staging: URL)
        throws(ZoomBridgeKitFailure)
    {
        let manager = FileManager.default
        let old = staging.appendingPathComponent("cu", isDirectory: true)
        let hadOld = manager.fileExists(atPath: kitDirectory.path)
        do {
            try manager.createDirectory(at: kitDirectory.deletingLastPathComponent(), withIntermediateDirectories: true)
            if hadOld { try manager.moveItem(at: kitDirectory, to: old) }
        } catch {
            throw .installFailed(error.localizedDescription)
        }
        do {
            try manager.moveItem(at: newDirectory, to: kitDirectory)
        } catch {
            if hadOld { try? manager.moveItem(at: old, to: kitDirectory) }
            throw .installFailed(error.localizedDescription)
        }
    }

    nonisolated static func readPresence() async -> ZoomBridgeKitPresence {
        await Task.detached(priority: .utility) {
            let app = ZoomBridgeIdentity.kitApp
            guard FileManager.default.fileExists(atPath: app.path) else { return ZoomBridgeKitPresence.missing }
            return .installed(version: ZoomBridgeKitVersion.installedVersion(of: app))
        }.value
    }

    /// Thư mục tạm cạnh thư mục Cầu nối (cùng ổ, để đổi tên là xong ngay). Dọn luôn thư mục tạm còn sót.
    nonisolated private static func makeStaging() throws(ZoomBridgeKitFailure) -> URL {
        let parent = ZoomBridgeIdentity.kitDirectory.deletingLastPathComponent()
        let manager = FileManager.default
        if let leftovers = try? manager.contentsOfDirectory(atPath: parent.path) {
            for name in leftovers where name.hasPrefix(".ZoomBridge-tam-") {
                removeInBackground(parent.appendingPathComponent(name))
            }
        }
        let staging = parent.appendingPathComponent(".ZoomBridge-tam-\(UUID().uuidString)", isDirectory: true)
        do {
            try manager.createDirectory(at: staging, withIntermediateDirectories: true)
        } catch {
            throw .installFailed(error.localizedDescription)
        }
        return staging
    }

    nonisolated private static func ensureFreeSpace() async throws(ZoomBridgeKitFailure) {
        let available = await Task.detached(priority: .utility) { () -> Int64? in
            let parent = ZoomBridgeIdentity.kitDirectory.deletingLastPathComponent()
            var probe = parent
            while !FileManager.default.fileExists(atPath: probe.path), probe.pathComponents.count > 1 {
                probe = probe.deletingLastPathComponent()
            }
            let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            return values?.volumeAvailableCapacityForImportantUsage
        }.value
        if let available, available < ZoomBridgeKit.requiredFreeBytes {
            throw .notEnoughSpace(neededBytes: ZoomBridgeKit.requiredFreeBytes, availableBytes: available)
        }
    }

    /// Gói nằm ở gốc tệp nén (`ZoomBridgeHost.app`) hoặc trong thư mục `ZoomBridge/` (nén cả thư mục).
    nonisolated static func locateKit(in folder: URL) -> URL? {
        for relative in ["ZoomBridgeHost.app", "ZoomBridge/ZoomBridgeHost.app"] {
            let candidate = folder.appendingPathComponent(relative, isDirectory: true)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory), isDirectory.boolValue
            {
                return candidate
            }
        }
        return nil
    }

    nonisolated private static func extract(_ zip: URL, to folder: URL) async throws(ZoomBridgeKitFailure) {
        // `ditto` giữ liên kết tượng trưng của framework và thuộc tính mở rộng, nên chữ ký trong gói còn nguyên.
        let status = await run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path], timeout: extractTimeout)
        if Task.isCancelled { throw .installFailed(String(localized: "đã huỷ")) }
        guard status == 0 else { throw .notAKit }
    }

    /// Chạy một công cụ hệ thống ngoài luồng chính, có thời hạn; huỷ hoặc quá hạn thì dừng nó. Trả mã thoát, `nil`
    /// khi không chạy được hoặc bị dừng.
    @discardableResult nonisolated static func run(_ tool: String, _ arguments: [String], timeout: Duration) async
        -> Int32?
    {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let box = ProcessBox(process)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Int32?, Never>) in
                let once = OnceFlag()
                process.terminationHandler = { finished in
                    let code = finished.terminationReason == .exit ? finished.terminationStatus : nil
                    if once.claim() { continuation.resume(returning: code) }
                }
                do {
                    try process.run()
                } catch {
                    if once.claim() { continuation.resume(returning: nil) }
                    return
                }
                Task.detached {
                    try? await Task.sleep(for: timeout)
                    box.terminate()
                }
            }
        } onCancel: {
            box.terminate()
        }
    }

    nonisolated private static func sha256(of file: URL) async throws(ZoomBridgeKitFailure) -> String {
        let result = await Task.detached(priority: .utility) { sha256Hex(ofFileAt: file) }.value
        guard let result else { throw .installFailed(String(localized: "không đọc được tệp tải về")) }
        return result
    }

    /// SHA-256 dạng hex thường của tệp, đọc từng khúc 8 MB. `nil` khi không mở hoặc không đọc được tệp.
    ///
    /// `FileHandle.read(upToCount:)` của Apple trả `nil` (không phải `Data` rỗng) khi tới cuối tệp: phải coi đó là hết
    /// tệp. Bản 0.9.7 coi `nil` là lỗi nên mọi lần tải từ kho đều báo "Tệp tải về bị hỏng" (Phuoc gặp 2026-12-15).
    nonisolated static func sha256Hex(ofFileAt file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        // Z29: mỗi khúc trong một autoreleasepool, không thì các khúc 8 MB dồn lại tới hết vòng (vài trăm MB).
        var failed = false
        var done = false
        while !done && !failed {
            autoreleasepool {
                let chunk: Data?
                do {
                    chunk = try handle.read(upToCount: 8 << 20)
                } catch {
                    failed = true
                    return
                }
                guard let chunk, !chunk.isEmpty else {
                    done = true
                    return
                }
                hasher.update(data: chunk)
            }
        }
        if failed { return nil }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func removeInBackground(_ url: URL) {
        Task.detached(priority: .background) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

extension Task where Success == Never, Failure == Never {
    /// Ném `failure` khi tác vụ hiện tại đã bị huỷ.
    fileprivate static func checkCancellation(or failure: ZoomBridgeKitFailure) throws(ZoomBridgeKitFailure) {
        if Task.isCancelled { throw failure }
    }
}

/// Tiến trình con dùng chung giữa luồng chờ, bộ hẹn giờ và lệnh huỷ.
private final class ProcessBox: @unchecked Sendable {
    private let process: Process
    private let lock = NSLock()

    init(_ process: Process) { self.process = process }

    func terminate() {
        lock.lock()
        defer { lock.unlock() }
        if process.isRunning { process.terminate() }
    }
}

/// Cờ chỉ bật được một lần (để `continuation` chỉ được trả một lần).
private final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }
}

/// Hỏi kho GitHub riêng tư và tải tệp gói.
enum KitDownloader {
    static func findAsset(repository: String, version: String, token: String) async throws(ZoomBridgeKitFailure)
        -> ZoomBridgeKitAsset
    {
        let tag = ZoomBridgeKit.releaseTag(version: version)
        guard ZoomBridgeKit.isValidVersion(version), let repo = ZoomBridgeKit.normalizedRepository(repository),
            let url = URL(string: "https://api.github.com/repos/\(repo)/releases/tags/\(tag)")
        else { throw .notPublished(tag) }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw .network(error.localizedDescription)
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if let failure = ZoomBridgeKitFailure.forHTTPStatus(code, tag: tag) { throw failure }
        return try ZoomBridgeKitAsset.find(inRelease: data, version: version)
    }

    /// Tải tệp về `destination`. `progress(nhận, tổng)` gọi ở luồng nền.
    static func download(
        _ asset: ZoomBridgeKitAsset, token: String, to destination: URL,
        progress: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws(ZoomBridgeKitFailure) {
        var request = URLRequest(url: asset.apiURL)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let delegate = DownloadDelegate(destination: destination, progress: progress)
        let configuration = URLSessionConfiguration.ephemeral
        // Không có dữ liệu 60 giây thì coi là mất mạng; tổng thời gian không giới hạn cứng (tệp ~250 MB).
        configuration.timeoutIntervalForRequest = 60
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.downloadTask(with: request)
        let result: Result<Int, Error> = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                delegate.setContinuation(continuation)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
        switch result {
        case .success(200..<300):
            return
        case .success(let code):
            try? FileManager.default.removeItem(at: destination)
            throw code == 401 || code == 403 ? .unauthorized : .http(code)
        case .failure(let error):
            if (error as? URLError)?.code == .cancelled { throw .installFailed(String(localized: "đã huỷ")) }
            throw .network(error.localizedDescription)
        }
    }
}

/// Đại diện phiên tải: chuyển tệp tải xong vào chỗ, báo tiến độ, bỏ mã truy cập khi GitHub chuyển hướng sang máy chủ
/// lưu tệp (đường dẫn đã ký sẵn; gửi kèm mã thì máy chủ đó từ chối).
private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let progress: @Sendable (Int64, Int64) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Result<Int, Error>, Never>?
    private var moveError: Error?
    private var lastReport = Date.distantPast

    init(destination: URL, progress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.destination = destination
        self.progress = progress
    }

    func setContinuation(_ continuation: CheckedContinuation<Result<Int, Error>, Never>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        var next = request
        if request.url?.host != task.originalRequest?.url?.host {
            next.setValue(nil, forHTTPHeaderField: "Authorization")
        }
        completionHandler(next)
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        let now = Date()
        lock.lock()
        let due = now.timeIntervalSince(lastReport) >= 0.25
        if due { lastReport = now }
        lock.unlock()
        if due { progress(totalBytesWritten, max(0, totalBytesExpectedToWrite)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // Tệp tạm của URLSession bị xoá ngay khi hàm này trả về: phải chuyển trước.
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
        } catch {
            lock.lock()
            moveError = error
            lock.unlock()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let pending = continuation
        continuation = nil
        let moved = moveError
        lock.unlock()
        if let error {
            pending?.resume(returning: .failure(error))
        } else if let moved {
            pending?.resume(returning: .failure(moved))
        } else {
            pending?.resume(returning: .success((task.response as? HTTPURLResponse)?.statusCode ?? 0))
        }
    }
}
