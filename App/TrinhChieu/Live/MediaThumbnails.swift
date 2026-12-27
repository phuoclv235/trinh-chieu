import CoreGraphics
import CoreModel
import Foundation
import ImageIO
import MediaImport
import Observation
import os

/// Ảnh thu nhỏ của thẻ media trong khung Media (T1.17), cạnh dài 320 px.
///
/// Thứ tự: ảnh đại diện người dùng chọn (`media-thumbs/<mã>.jpg`), rồi ảnh đệm `.cache/thumbs/<mã>.3s.jpg`; chưa có
/// thì tạo (ảnh: thu nhỏ, video: khung ở giây thứ 3, video ngắn hơn lấy khung giữa) rồi ghi vào đệm. Mỗi lần chỉ làm
/// một tệp, độ ưu tiên thấp, có thời hạn: tệp hỏng hay video treo chỉ làm thẻ đó không có ảnh, khung Media và đầu ra
/// không bị ảnh hưởng. Video trong khung không phát (T1.16: CPU khi đứng yên).
///
/// Đặt ảnh đại diện riêng (chọn tệp ảnh, lấy khung ở một thời điểm) cũng chạy ở nền có thời hạn, trên một bộ tạo ảnh
/// riêng, không đụng bộ phát của clip đang chiếu. Lỗi thì giữ ảnh cũ và thẻ hiện nhãn "Không lấy được ảnh" vài giây.
@MainActor @Observable final class MediaThumbnails {
    /// Thời hạn tạo một ảnh. Quá hạn: thẻ hiện hình mặc định, không thử lại trong lần chạy này.
    nonisolated static let deadline: Duration = .seconds(6)
    /// Giữ tối đa chừng này ảnh (khoảng 100 KB mỗi ảnh 320x180).
    static let capacity = 400

    /// Tăng mỗi khi có ảnh mới: thẻ đọc số này để vẽ lại.
    private(set) var revision = 0

    @ObservationIgnored private var images: [MediaID: CGImage] = [:]
    @ObservationIgnored private var order: [MediaID] = []
    /// Ảnh có kênh trong suốt (PNG có alpha): mặc định lên Lớp phủ.
    @ObservationIgnored private var alpha: [MediaID: Bool] = [:]
    @ObservationIgnored private var failed: Set<MediaID> = []
    /// Media đang dùng ảnh đại diện người dùng chọn (menu có "Dùng lại ảnh mặc định").
    @ObservationIgnored private var custom: Set<MediaID> = []
    /// Media đang đặt ảnh đại diện (thẻ hiện vòng chờ) và media vừa đặt lỗi (thẻ hiện nhãn lỗi vài giây).
    private(set) var settingCustom: Set<MediaID> = []
    private(set) var customFailed: Set<MediaID> = []
    @ObservationIgnored private var queue: [Request] = []
    @ObservationIgnored private var queued: Set<MediaID> = []
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(.media, "MediaThumbs")

    struct Request: Sendable {
        let id: MediaID
        let kind: MediaKind
        let file: URL
        let cache: URL
        /// Ảnh đại diện người dùng chọn; có thì dùng thay ảnh đệm.
        var custom: URL? = nil
    }

    func image(for id: MediaID) -> CGImage? {
        images[id]
    }

    /// Thẻ đang dùng ảnh đại diện người dùng chọn.
    func isCustom(_ id: MediaID) -> Bool {
        custom.contains(id)
    }

    /// Ảnh có kênh trong suốt; `nil` khi chưa đọc xong.
    func hasAlpha(_ id: MediaID) -> Bool? {
        alpha[id]
    }

    /// Xếp hàng tạo ảnh cho một media nếu chưa có. Gọi khi thẻ hiện ra.
    func request(_ info: MediaAssetInfo, file: URL?, libraryRoot: URL?) {
        guard images[info.id] == nil, !failed.contains(info.id), !queued.contains(info.id),
            info.kind != .audio, let file, let libraryRoot
        else { return }
        queued.insert(info.id)
        queue.append(
            Request(
                id: info.id, kind: info.kind, file: file,
                cache: MediaProbe.thumbnailURL(libraryRoot: libraryRoot, id: info.id),
                custom: MediaProbe.customThumbnailURL(libraryRoot: libraryRoot, id: info.id)))
        startWorker()
    }

    /// Nguồn của một ảnh đại diện riêng.
    enum CustomSource: Sendable {
        /// Tệp ảnh người dùng chọn.
        case image(URL)
        /// Khung của chính video ở giây này.
        case frame(video: URL, seconds: Double)
    }

    /// Đặt ảnh đại diện riêng cho một video. Chạy nền, có thời hạn; xong thì thẻ vẽ ảnh mới, lỗi thì giữ ảnh cũ.
    func setCustom(_ id: MediaID, from source: CustomSource, libraryRoot: URL?) {
        guard let libraryRoot, !settingCustom.contains(id) else { return }
        let destination = MediaProbe.customThumbnailURL(libraryRoot: libraryRoot, id: id)
        settingCustom.insert(id)
        customFailed.remove(id)
        Task { [weak self] in
            let image = await Self.withDeadline { await Self.writeCustom(source, to: destination) }
            self?.finishCustom(id, image: image ?? nil)
        }
    }

    /// Bỏ ảnh đại diện riêng, dùng lại ảnh tự tạo (giây thứ 3).
    func resetToDefault(_ info: MediaAssetInfo, file: URL?, libraryRoot: URL?) {
        guard let libraryRoot, custom.contains(info.id) else { return }
        let destination = MediaProbe.customThumbnailURL(libraryRoot: libraryRoot, id: info.id)
        custom.remove(info.id)
        images[info.id] = nil
        failed.remove(info.id)
        revision &+= 1
        Task { [weak self] in
            _ = await Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: destination) }.value
            self?.request(info, file: file, libraryRoot: libraryRoot)
        }
    }

    private func finishCustom(_ id: MediaID, image: CGImage?) {
        settingCustom.remove(id)
        guard let image else {
            customFailed.insert(id)
            logger.info("Không đặt được ảnh đại diện cho \(id.rawValue, privacy: .public)")
            revision &+= 1
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(4))
                self?.customFailed.remove(id)
            }
            return
        }
        custom.insert(id)
        failed.remove(id)
        store(id, image: image, hasAlpha: false)
    }

    /// Tạo ảnh vào tệp tạm cạnh đích rồi thay nguyên tử: lỗi giữa chừng không làm hỏng ảnh riêng đang có.
    nonisolated private static func writeCustom(_ source: CustomSource, to destination: URL) async -> CGImage? {
        let folder = destination.deletingLastPathComponent()
        let temporary = folder.appendingPathComponent(".\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let made: Bool
        switch source {
        case .image(let url):
            // Ảnh người dùng chọn có thể nằm trên ổ NAS: đọc qua bộ đọc có thời hạn rồi thu nhỏ trong bộ nhớ.
            guard case .success(let data) = await MediaFileAccess.images.read(url) else { return nil }
            made = MediaProbe.makeThumbnail(fromImageData: data, to: temporary)
        case .frame(let video, let seconds):
            made = await MediaProbe.makeThumbnail(for: video, kind: .video, to: temporary, at: seconds)
        }
        guard made, !Task.isCancelled, let image = readImage(temporary) else { return nil }
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
            } else {
                try FileManager.default.moveItem(at: temporary, to: destination)
            }
        } catch {
            return nil
        }
        return image
    }

    /// Bỏ các yêu cầu chưa làm (đổi bộ lọc, đổi thư viện).
    func cancelPending() {
        queue.removeAll()
        queued.removeAll()
    }

    private func startWorker() {
        guard worker == nil else { return }
        worker = Task(priority: .utility) { [weak self] in
            while let next = self?.dequeue() {
                let result = await Self.load(next)
                self?.finish(next.id, result: result)
                // TR.7 B6: đang họp thì nghỉ giữa hai ảnh, nhường máy cho hình và Cầu nối Zoom.
                await MeetingLoadProbe.shared.pauseIfUnderLoad()
            }
            self?.worker = nil
        }
    }

    private func dequeue() -> Request? {
        guard !queue.isEmpty else { return nil }
        return queue.removeFirst()
    }

    private func finish(_ id: MediaID, result: LoadResult?) {
        queued.remove(id)
        guard let result else {
            failed.insert(id)
            logger.info("Không tạo được ảnh thu nhỏ cho \(id.rawValue, privacy: .public)")
            return
        }
        if result.isCustom {
            custom.insert(id)
        } else {
            custom.remove(id)
        }
        store(id, image: result.image, hasAlpha: result.hasAlpha)
    }

    private func store(_ id: MediaID, image: CGImage, hasAlpha: Bool) {
        if images[id] == nil {
            order.append(id)
        }
        images[id] = image
        alpha[id] = hasAlpha
        if order.count > Self.capacity {
            let drop = order.removeFirst()
            images[drop] = nil
        }
        revision &+= 1
    }

    struct LoadResult: Sendable {
        let image: CGImage
        let hasAlpha: Bool
        var isCustom = false
    }

    /// Đọc ảnh đệm, không có thì tạo, trong thời hạn. Chạy ngoài luồng chính.
    /// Không dùng nhóm tác vụ: nhóm chờ mọi tác vụ con xong, nên một video treo sẽ giữ luôn hàng đợi. Ở đây ai xong
    /// trước (ảnh hoặc thời hạn) thì trả, tác vụ còn lại bị huỷ và kết quả của nó bị bỏ.
    nonisolated static func load(_ request: Request) async -> LoadResult? {
        await withDeadline { await make(request) } ?? nil
    }

    /// Chạy `body` ở nền; quá `timeout` (mặc định ``deadline``) thì trả `nil` và huỷ tác vụ, không chờ nó dừng hẳn.
    nonisolated static func withDeadline<Value: Sendable>(
        timeout: Duration = deadline, _ body: @escaping @Sendable () async -> Value
    ) async -> Value? {
        let gate = OnceGate<Value?>()
        return await withCheckedContinuation { continuation in
            gate.install(continuation)
            let work = Task.detached(priority: .utility) {
                gate.resume(with: await body())
            }
            Task.detached {
                try? await Task.sleep(for: timeout)
                if gate.resume(with: nil) {
                    work.cancel()
                }
            }
        }
    }

    nonisolated private static func make(_ request: Request) async -> LoadResult? {
        // Tệp gốc có thể nằm trên ổ NAS: mọi lần đọc tệp gốc qua bộ đọc có thời hạn (`MediaFileAccess`), không đọc
        // thẳng trên luồng của hồ async. Ổ treo chỉ làm thẻ này thiếu ảnh, không giữ luồng nào quá 5 giây.
        let hasAlpha = request.kind == .image ? await imageHasAlpha(request.file) : false
        if let custom = request.custom, let chosen = readImage(custom) {
            return LoadResult(image: chosen, hasAlpha: false, isCustom: true)
        }
        if let cached = readImage(request.cache) {
            return LoadResult(image: cached, hasAlpha: hasAlpha)
        }
        try? FileManager.default.createDirectory(
            at: request.cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        let madeThumbnail: Bool
        switch request.kind {
        case .image:
            guard case .success(let data) = await MediaFileAccess.images.read(request.file) else { return nil }
            madeThumbnail = MediaProbe.makeThumbnail(fromImageData: data, to: request.cache)
        case .video, .audio:
            madeThumbnail = await MediaProbe.makeThumbnail(for: request.file, kind: request.kind, to: request.cache)
        }
        guard madeThumbnail, let made = readImage(request.cache) else { return nil }
        return LoadResult(image: made, hasAlpha: hasAlpha)
    }

    nonisolated static func readImage(_ url: URL) -> CGImage? {
        // Ảnh đại diện riêng và ảnh đệm nằm trong thư viện trên ổ trong: hỏi có tệp trước, để ImageIO không ghi lỗi
        // "can't open" mỗi lần thẻ không có ảnh riêng (nhật ký Mac mini 14/12: thư mục `media-thumbs` chưa từng có).
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Ảnh có kênh trong suốt (đọc thuộc tính tệp, không giải mã ảnh).
    nonisolated static func imageHasAlpha(_ url: URL) async -> Bool {
        guard case .success(let header) = await MediaFileAccess.imageHeaders.read(url) else { return false }
        return MediaProbe.imageHasAlpha(headerData: header)
    }
}

/// Trả kết quả cho một continuation đúng một lần, ai gọi trước thắng.
final class OnceGate<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Never>?
    private var pending: Value?
    private var done = false

    func install(_ continuation: CheckedContinuation<Value, Never>) {
        lock.lock()
        if done, let pending {
            lock.unlock()
            continuation.resume(returning: pending)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    /// `true` nếu lần gọi này là lần trả kết quả.
    @discardableResult func resume(with value: Value) -> Bool {
        lock.lock()
        guard !done else {
            lock.unlock()
            return false
        }
        done = true
        let continuation = self.continuation
        self.continuation = nil
        if continuation == nil {
            pending = value
        }
        lock.unlock()
        continuation?.resume(returning: value)
        return true
    }
}
