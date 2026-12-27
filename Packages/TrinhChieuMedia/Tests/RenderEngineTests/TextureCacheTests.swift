import CoreModel
import Foundation
import Metal
import Testing
import os

@testable import RenderEngine

@Suite("TextureCache", .enabled(if: hasMetal))
struct TextureCacheTests {
    private func makeCache(byteLimit: Int = TextureCache.defaultByteLimit) throws -> TextureCache {
        let device = try #require(MTLCreateSystemDefaultDevice())
        return TextureCache(device: device, mediaLocator: TestMedia.locator, byteLimit: byteLimit)
    }

    @Test("Hỏi không chặn: lần đầu đang dựng, sau đó có texture")
    func asyncLookup() async throws {
        let cache = try makeCache()
        let key = TextureKey.color(SceneKit.navy)
        guard case .pending = cache.lookup(key, blocking: false) else {
            Issue.record("Lần đầu phải đang dựng")
            return
        }
        for _ in 0..<200 {
            if case .ready = cache.lookup(key, blocking: false) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Texture không xong sau 2 giây")
    }

    @Test("Hỏi chặn: có texture ngay, màu đã nhân alpha")
    func blockingLookup() throws {
        let cache = try makeCache()
        guard case .ready(let cached) = cache.lookup(.color(SceneKit.navy), blocking: true) else {
            Issue.record("Phải có texture ngay")
            return
        }
        #expect(cached.texture.width == 1)
        #expect(cache.byteCount == 4)
    }

    @Test("Vượt giới hạn dung lượng: bỏ texture dùng lâu nhất")
    func evictsLeastRecentlyUsed() throws {
        let cache = try makeCache(byteLimit: 8)
        let first = TextureKey.color(SceneKit.red)
        let second = TextureKey.color(SceneKit.blue)
        let third = TextureKey.color(SceneKit.green)
        _ = cache.lookup(first, blocking: true)
        _ = cache.lookup(second, blocking: true)
        _ = cache.lookup(first, blocking: true)  // dùng lại: `second` thành cũ nhất
        _ = cache.lookup(third, blocking: true)
        #expect(cache.byteCount == 8)
        guard case .pending = cache.lookup(second, blocking: false) else {
            Issue.record("`second` phải bị bỏ khỏi đệm")
            return
        }
    }

    @Test("Dò lỗi B5: đồng hồ đổi chữ mỗi giây trong 10 phút giữ tối đa 32 texture cho ô đó, chữ khác không bị bỏ")
    func clockTextStaysBounded() throws {
        let cache = try makeCache()
        let style = SceneKit.style()
        let other = TextBlockKey(
            TextBlock(string: "Ngài là nơi nương náu tôi", style: style, autoFit: .none, maxLines: nil),
            pixelWidth: 1200, pixelHeight: 400, scale: 1)
        _ = cache.lookup(.text(other), blocking: true)
        var last: TextBlockKey?
        for second in 0..<600 {
            let text = String(format: "10:%02d:%02d", second / 60, second % 60)
            let key = TextBlockKey(
                TextBlock(string: text, style: style, autoFit: .none, maxLines: nil),
                pixelWidth: 320, pixelHeight: 80, scale: 1)
            _ = cache.lookup(.text(key), blocking: true)
            last = key
        }
        let clock = try #require(last)
        #expect(cache.textCount(inSlotOf: clock) == TextureCache.textSlotLimit)
        guard case .ready = cache.lookup(.text(other), blocking: false) else {
            Issue.record("Chữ ở ô khác phải còn trong đệm")
            return
        }
        guard case .ready = cache.lookup(.text(clock), blocking: false) else {
            Issue.record("Chữ mới nhất phải còn trong đệm")
            return
        }
    }

    @Test("Ảnh mất: báo lỗi, không thử lại ngay")
    func missingImageFails() throws {
        let cache = try makeCache()
        let key = TextureKey.image(ImageKey(media: TestMedia.missingID, pixelWidth: 100, pixelHeight: 100, fit: .fill))
        guard case .failed = cache.lookup(key, blocking: true) else {
            Issue.record("Phải báo lỗi")
            return
        }
        guard case .failed = cache.lookup(key, blocking: false) else {
            Issue.record("Không thử lại ngay")
            return
        }
    }

    @Test("Ảnh giải mã đúng kích thước cần vẽ, không giải mã cả ảnh gốc")
    func decodesAtTargetSize() throws {
        let cache = try makeCache()
        let key = TextureKey.image(ImageKey(media: TestMedia.splitID, pixelWidth: 200, pixelHeight: 100, fit: .fit))
        guard case .ready(let cached) = cache.lookup(key, blocking: true) else {
            Issue.record("Phải có texture")
            return
        }
        #expect(cached.texture.width == 200)
        #expect(cached.texture.height == 100)
    }

    @Test("Cạnh dài cần giải mã theo cách đặt")
    func decodeLongEdge() {
        let image = CGSize(width: 4000, height: 2000)
        let frame = CGSize(width: 1000, height: 1000)
        #expect(ImageLoader.decodeLongEdge(imageSize: image, frame: frame, fit: .fit) == 1000)
        #expect(ImageLoader.decodeLongEdge(imageSize: image, frame: frame, fit: .fill) == 2000)
        // Ảnh nhỏ hơn khung: không phóng to khi giải mã.
        #expect(ImageLoader.decodeLongEdge(imageSize: CGSize(width: 400, height: 200), frame: frame, fit: .fill) == 400)
        // Ảnh toàn cảnh dài hơn trần texture: giải mã vừa 16384 điểm ảnh (M18).
        let panorama = CGSize(width: 30_000, height: 1_000)
        #expect(
            ImageLoader.decodeLongEdge(imageSize: panorama, frame: CGSize(width: 3840, height: 2160), fit: .fill)
                == 16_384)
    }

    /// Cổng chặn lần đọc giả lập ổ NAS treo, mở bằng tay.
    final class Gate: @unchecked Sendable {
        private let semaphore = DispatchSemaphore(value: 0)
        func wait() { semaphore.wait() }
        func open() { semaphore.signal() }
    }

    @Test("Ảnh trên ổ treo (TR.6): báo lỗi trong thời hạn, lần sau báo ngay; ổ trả lời lại thì ảnh lên")
    func imageOnHangingVolume() async throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let gate = Gate()
        let hanging = OSAllocatedUnfairLock(initialState: true)
        let reader = BoundedFileReader(timeout: 0.2) { url in
            if hanging.withLock({ $0 }) { gate.wait() }
            return try Data(contentsOf: url)
        }
        let health = SourceHealth()
        let cache = TextureCache(
            device: device, mediaLocator: TestMedia.locator, health: health, imageReader: reader)
        let key = TextureKey.image(ImageKey(media: TestMedia.splitID, pixelWidth: 200, pixelHeight: 100, fit: .fit))
        // Hỏi chặn (như dựng ngoài màn hình): trả lỗi nhờ hạn chót chứ không chờ mãi.
        guard case .failed = cache.lookup(key, blocking: true) else {
            Issue.record("Ổ treo phải báo lỗi")
            return
        }
        #expect(
            health.drain().contains {
                $0.issue == .imageFailed(TestMedia.splitID) && $0.message == "Không đọc được ổ chứa ảnh"
            })
        // Ổ vẫn treo: lần đọc khác trên cùng ổ báo ngay, không thêm luồng chờ.
        let other = TextureKey.image(ImageKey(media: TestMedia.splitID, pixelWidth: 100, pixelHeight: 50, fit: .fit))
        guard case .failed = cache.lookup(other, blocking: true) else {
            Issue.record("Ổ đang treo phải báo ngay")
            return
        }
        // Ổ trả lời lại: lần đọc kẹt trả về, gỡ dấu; ảnh lên khi hỏi lại.
        hanging.withLock { $0 = false }
        gate.open()
        var waited = 0
        while !reader.unresponsiveVolumes.isEmpty, waited < 500 {
            try await Task.sleep(for: .milliseconds(10))
            waited += 1
        }
        let fresh = TextureKey.image(ImageKey(media: TestMedia.splitID, pixelWidth: 210, pixelHeight: 100, fit: .fit))
        guard case .ready = cache.lookup(fresh, blocking: true) else {
            Issue.record("Ổ có lại thì ảnh phải lên")
            return
        }
    }
}
