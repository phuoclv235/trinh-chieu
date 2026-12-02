import CoreGraphics
import CoreModel
import Foundation
import ImageIO
import MediaImport
import Observation
import os

/// Ảnh thu nhỏ của thẻ media trong khung Media (T1.17), cạnh dài 320 px.
///
/// Đọc `.cache/thumbs/<mã>.jpg` của thư viện; chưa có thì tạo (ảnh: thu nhỏ, video: khung ở giây thứ 1) rồi ghi vào
/// đó. Mỗi lần chỉ làm một tệp, độ ưu tiên thấp, có thời hạn: tệp hỏng hay video treo chỉ làm thẻ đó không có ảnh,
/// khung Media và đầu ra không bị ảnh hưởng. Video trong khung không phát (T1.16: CPU khi đứng yên).
@MainActor @Observable final class MediaThumbnails {
    /// Thời hạn tạo một ảnh. Quá hạn: thẻ hiện hình mặc định, không thử lại trong lần chạy này.
    static let deadline: Duration = .seconds(6)
    /// Giữ tối đa chừng này ảnh (khoảng 100 KB mỗi ảnh 320x180).
    static let capacity = 400

    /// Tăng mỗi khi có ảnh mới: thẻ đọc số này để vẽ lại.
    private(set) var revision = 0

    @ObservationIgnored private var images: [MediaID: CGImage] = [:]
    @ObservationIgnored private var order: [MediaID] = []
    /// Ảnh có kênh trong suốt (PNG có alpha): mặc định lên Lớp phủ.
    @ObservationIgnored private var alpha: [MediaID: Bool] = [:]
    @ObservationIgnored private var failed: Set<MediaID> = []
    @ObservationIgnored private var queue: [Request] = []
    @ObservationIgnored private var queued: Set<MediaID> = []
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(subsystem: "app.trinhchieu.TrinhChieu", category: "MediaThumbs")

    struct Request: Sendable {
        let id: MediaID
        let kind: MediaKind
        let file: URL
        let cache: URL
    }

    func image(for id: MediaID) -> CGImage? {
        images[id]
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
                cache: MediaProbe.thumbnailURL(libraryRoot: libraryRoot, id: info.id)))
        startWorker()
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
        images[id] = result.image
        alpha[id] = result.hasAlpha
        order.append(id)
        if order.count > Self.capacity {
            let drop = order.removeFirst()
            images[drop] = nil
        }
        revision &+= 1
    }

    struct LoadResult: Sendable {
        let image: CGImage
        let hasAlpha: Bool
    }

    /// Đọc ảnh đệm, không có thì tạo, trong thời hạn. Chạy ngoài luồng chính.
    /// Không dùng nhóm tác vụ: nhóm chờ mọi tác vụ con xong, nên một video treo sẽ giữ luôn hàng đợi. Ở đây ai xong
    /// trước (ảnh hoặc thời hạn) thì trả, tác vụ còn lại bị huỷ và kết quả của nó bị bỏ.
    nonisolated static func load(_ request: Request) async -> LoadResult? {
        let gate = OnceGate<LoadResult?>()
        return await withCheckedContinuation { continuation in
            gate.install(continuation)
            let work = Task.detached(priority: .utility) {
                gate.resume(with: await make(request))
            }
            Task.detached {
                try? await Task.sleep(for: deadline)
                if gate.resume(with: nil) {
                    work.cancel()
                }
            }
        }
    }

    nonisolated private static func make(_ request: Request) async -> LoadResult? {
        let hasAlpha = request.kind == .image && imageHasAlpha(request.file)
        if let cached = readImage(request.cache) {
            return LoadResult(image: cached, hasAlpha: hasAlpha)
        }
        try? FileManager.default.createDirectory(
            at: request.cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard await MediaProbe.makeThumbnail(for: request.file, kind: request.kind, to: request.cache),
            let made = readImage(request.cache)
        else { return nil }
        return LoadResult(image: made, hasAlpha: hasAlpha)
    }

    nonisolated static func readImage(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Ảnh có kênh trong suốt (đọc thuộc tính tệp, không giải mã ảnh).
    nonisolated static func imageHasAlpha(_ url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return false }
        return (properties[kCGImagePropertyHasAlpha] as? Bool) ?? false
    }
}

/// Trả kết quả cho một continuation đúng một lần, ai gọi trước thắng.
private final class OnceGate<Value: Sendable>: @unchecked Sendable {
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
