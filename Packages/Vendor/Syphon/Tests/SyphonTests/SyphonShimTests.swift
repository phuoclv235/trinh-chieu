import Foundation
import Metal
import Syphon
import Testing

/// Lớp bọc máy chủ Syphon (TX.1 PR 3): tạo được không cần thư viện shader, chép được một khung BGRA, dừng nhiều lần
/// không lỗi, gửi sau khi dừng thì trả false thay vì sập.
@Suite("Syphon: lớp bọc máy chủ Metal", .enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct SyphonShimTests {
    private func makeTexture(_ device: any MTLDevice) -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: 64, height: 36, mipmapped: false)
        descriptor.usage = [.shaderRead, .renderTarget]
        descriptor.storageMode = .private
        return device.makeTexture(descriptor: descriptor)
    }

    @Test("Tạo máy chủ, chưa app nào nhận, chép một khung")
    func publishOneFrame() async throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let queue = try #require(device.makeCommandQueue())
        var message: NSString?
        let shim = try #require(
            TCSyphonPublisherShim.publisher(withName: "Thử", device: device, errorMessage: &message))
        #expect(message == nil)
        #expect(!shim.hasClients)

        let texture = try #require(makeTexture(device))
        let buffer = try #require(queue.makeCommandBuffer())
        #expect(shim.publishTexture(texture, on: buffer))
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            buffer.addCompletedHandler { _ in done.resume() }
            buffer.commit()
        }
        #expect(buffer.status == .completed)
        shim.stop()
        shim.stop()
    }

    @Test("Gửi sau khi dừng trả false")
    func publishAfterStop() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let queue = try #require(device.makeCommandQueue())
        let shim = try #require(
            TCSyphonPublisherShim.publisher(withName: "Thử dừng", device: device, errorMessage: nil))
        shim.stop()
        let texture = try #require(makeTexture(device))
        let buffer = try #require(queue.makeCommandBuffer())
        #expect(!shim.publishTexture(texture, on: buffer))
        #expect(!shim.hasClients)
    }

    @Test("Tạo rồi dừng nhiều máy chủ liên tục")
    func repeatedStartStop() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        for index in 0..<20 {
            let shim = try #require(
                TCSyphonPublisherShim.publisher(withName: "Lặp \(index)", device: device, errorMessage: nil))
            shim.stop()
        }
    }
}
