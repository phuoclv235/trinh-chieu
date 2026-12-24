import CoreVideo
import Foundation
import Metal
import Syphon
import os

/// Một máy chủ Syphon cho một Hình chia sẻ (TX.1 PR 3): nhận đệm BGRA từ vòng vẽ bề mặt và chép sang IOSurface của
/// Syphon trên hàng đợi lệnh **riêng**, không dùng hàng đợi của màn LED hay của vòng vẽ bề mặt.
///
/// - Chưa app nào nhận thì bỏ khung ngay (không tạo texture, không gửi lệnh GPU).
/// - Lần chép trước chưa xong thì bỏ khung này: app nhận treo không làm dồn việc.
/// - Đệm trùng lần trước (khung đứng yên, T1.16) thì không chép lại: Syphon giữ khung cuối cho app nhận.
/// - Mọi lời gọi Syphon đi qua ``TCSyphonPublisherShim`` (bắt ngoại lệ Objective-C).
///
/// Tạo và dừng trên luồng chính: Syphon đăng ký thông báo phân tán theo vòng chạy của luồng tạo, luồng nền không có
/// vòng chạy thì app mở sau không tìm thấy máy chủ. `send` gọi được từ mọi luồng.
final class SyphonPublisher: @unchecked Sendable {
    let name: String
    private let shim: TCSyphonPublisherShim
    private let commands: any MTLCommandQueue
    private let textureCache: CVMetalTextureCache
    private let lock = NSLock()
    private var inFlight = false
    private var lastBuffer: CVPixelBuffer?
    private var stopped = false
    private let logger = Logger(.output, "Syphon")

    private init(name: String, shim: TCSyphonPublisherShim, commands: any MTLCommandQueue, cache: CVMetalTextureCache) {
        self.name = name
        self.shim = shim
        self.commands = commands
        self.textureCache = cache
    }

    /// Tạo máy chủ tên `name`. Lỗi trả lời nhắn (ghi nhật ký) thay vì ném.
    @MainActor
    static func make(name: String) -> Result<SyphonPublisher, SyphonPublisherError> {
        guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue() else {
            return .failure(SyphonPublisherError(message: String(localized: "Không có GPU Metal")))
        }
        commands.label = "TrinhChieu.Syphon"
        var cache: CVMetalTextureCache?
        guard CVMetalTextureCacheCreate(nil, nil, device, nil, &cache) == kCVReturnSuccess, let cache else {
            return .failure(SyphonPublisherError(message: String(localized: "Không tạo được bộ đệm texture")))
        }
        var message: NSString?
        guard let shim = TCSyphonPublisherShim.publisher(withName: name, device: device, errorMessage: &message) else {
            return .failure(
                SyphonPublisherError(message: (message as String?) ?? String(localized: "Syphon không mở máy chủ")))
        }
        return .success(SyphonPublisher(name: name, shim: shim, commands: commands, cache: cache))
    }

    /// Có app đang nhận. Rẻ: chỉ đọc cờ của Syphon.
    var hasClients: Bool {
        lock.withLock { stopped } ? false : shim.hasClients
    }

    /// Khung đã chép gần nhất (cho ô xem trước trong Cài đặt), `nil` khi chưa chép khung nào.
    var latestFrame: CVPixelBuffer? {
        lock.withLock { lastBuffer }
    }

    /// Chép một khung. Gọi trên hàng đợi của vòng vẽ bề mặt; không chờ GPU.
    func send(_ buffer: CVPixelBuffer) {
        let accepted = lock.withLock { () -> Bool in
            guard !stopped, !inFlight, buffer !== lastBuffer else { return false }
            inFlight = true
            return true
        }
        guard accepted else { return }
        guard shim.hasClients, let texture = texture(for: buffer), let metal = CVMetalTextureGetTexture(texture),
            let commandBuffer = commands.makeCommandBuffer()
        else {
            lock.withLock { inFlight = false }
            return
        }
        commandBuffer.label = "Syphon \(name)"
        guard shim.publishTexture(metal, on: commandBuffer) else {
            lock.withLock { inFlight = false }
            logger.error("Syphon từ chối khung của \(self.name, privacy: .public)")
            return
        }
        // Giữ đệm và texture tới khi GPU chép xong.
        let held = HeldFrame(buffer: buffer, texture: texture)
        commandBuffer.addCompletedHandler { [weak self] finished in
            guard let self else { return }
            let completed = finished.status == .completed
            self.lock.withLock {
                self.inFlight = false
                if completed {
                    self.lastBuffer = held.buffer
                }
            }
        }
        commandBuffer.commit()
    }

    /// Dừng máy chủ: app nhận báo mất nguồn. Gọi nhiều lần không sao.
    @MainActor
    func stop() {
        let first = lock.withLock { () -> Bool in
            defer { stopped = true }
            return !stopped
        }
        guard first else { return }
        lock.withLock { lastBuffer = nil }
        shim.stop()
        CVMetalTextureCacheFlush(textureCache, 0)
    }

    private func texture(for buffer: CVPixelBuffer) -> CVMetalTexture? {
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        var texture: CVMetalTexture?
        let status = CVMetalTextureCacheCreateTextureFromImage(
            nil, textureCache, buffer, nil, .bgra8Unorm, width, height, 0, &texture)
        return status == kCVReturnSuccess ? texture : nil
    }
}

/// Đệm và texture của một lần chép, giữ sống tới khi GPU xong. Chỉ đọc sau khi tạo.
private final class HeldFrame: @unchecked Sendable {
    let buffer: CVPixelBuffer
    let texture: CVMetalTexture

    init(buffer: CVPixelBuffer, texture: CVMetalTexture) {
        self.buffer = buffer
        self.texture = texture
    }
}

/// Lý do không mở được máy chủ Syphon (chỉ để ghi nhật ký; giao diện dùng câu chung ``SharedOutputText/startFailed``).
struct SyphonPublisherError: Error, Sendable {
    var message: String
}
