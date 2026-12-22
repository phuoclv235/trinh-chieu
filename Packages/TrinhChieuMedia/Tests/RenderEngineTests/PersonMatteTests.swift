import CoreModel
import CoreVideo
import Foundation
import Metal
import QuartzCore
import Testing

@testable import RenderEngine

/// Tách nền người (TV.5 PR 2): phép tính thuần và bộ tách chạy thật với Vision trên một khung tổng hợp.
@Suite("Tách nền người: bộ tách")
struct PersonMatteTests {
    @Test("Trộn theo thời gian: một nửa mới một nửa cũ; cỡ khác thì lấy mặt nạ mới")
    func blend() {
        var previous: [UInt8] = [0, 255, 100]
        MatteMath.blend(previous: &previous, new: [255, 0, 100], weight: 0.5)
        #expect(previous == [127, 127, 100])
        var other: [UInt8] = [1, 2]
        MatteMath.blend(previous: &other, new: [9, 9, 9], weight: 0.5)
        #expect(other == [9, 9, 9])
    }

    @Test("Mờ dần 0,3 giây khi bật và khi thôi")
    func strength() {
        #expect(MatteMath.strength(active: true, since: 10, time: 10, fade: 0.3) == 0)
        #expect(abs(MatteMath.strength(active: true, since: 10, time: 10.15, fade: 0.3) - 0.5) < 0.001)
        #expect(MatteMath.strength(active: true, since: 10, time: 11, fade: 0.3) == 1)
        #expect(MatteMath.strength(active: false, since: 10, time: 11, fade: 0.3) == 0)
        #expect(MatteMath.strength(active: true, since: 10, time: 9, fade: 0.3) == 0)
    }

    @Test("Ngưỡng viền nằm trong 0...1, ngưỡng dưới nhỏ hơn ngưỡng trên")
    func edge() {
        let edge = MatteMath.edge(tuning: .standard)
        #expect(edge.lo >= 0 && edge.hi <= 1 && edge.lo < edge.hi)
    }

    @Test("Chạy thật: camera giả có khung, xin tách thì có mặt nạ lên dần; hết nhu cầu thì dừng")
    func engineProducesMatte() async throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let source = try #require(FakePixelSource(width: 640, height: 360))
        let id = InputSourceID("camera-a")
        // Test này kiểm đường ống ra mặt nạ, không kiểm bộ điều tiết: ngân sách rộng để máy bận (chạy chung cả bộ test)
        // không làm bộ điều tiết về nguyên khung, mặt nạ có mà mức trộn về 0 (CI-39 lần 2).
        var tuning = CutoutTuning.standard
        tuning.budget = .seconds(10)
        tuning.staleMask = .seconds(60)
        tuning.overloadToBypass = .seconds(300)
        #expect(tuning.isValid)
        let engine = PersonMatteEngine(device: device, tuning: tuning) { requested in requested == id ? source : nil }
        engine.setDemand([id], ceilings: [id: .fast])
        var matte: InputMatte?
        // Lần đầu Vision nạp mô hình (0,06 đến 1 giây khi máy rảnh) và chạy chung cả bộ test thì lâu hơn nhiều: hạn
        // 30 giây chỉ là chốt chống treo, có mặt nạ là thoát ngay (CI-39).
        let deadline = ContinuousClock.now + .seconds(30)
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
            matte = engine.latestMatte(for: id, at: CACurrentMediaTime() + 1)
            if let matte, matte.strength > 0 { break }
        }
        let found = try #require(matte)
        #expect(found.texture.pixelFormat == .r8Unorm)
        #expect(found.strength > 0)
        #expect(engine.latestMatte(for: InputSourceID("camera-b"), at: CACurrentMediaTime()) == nil)
        engine.stopAll()
        #expect(engine.latestMatte(for: id, at: CACurrentMediaTime()) == nil)
    }

    @Test("Camera không có khung: không có mặt nạ, không sập")
    func noFrames() async throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let id = InputSourceID("camera-a")
        let engine = PersonMatteEngine(device: device) { _ in nil }
        engine.setDemand([id], ceilings: [:])
        try await Task.sleep(for: .milliseconds(300))
        #expect(engine.latestMatte(for: id, at: CACurrentMediaTime()) == nil)
        engine.stopAll()
    }
}

/// Camera giả: một khung BGRA xám cố định, mốc giờ mới mỗi lần đọc (như camera đang chạy).
private final class FakePixelSource: PixelBufferFrameSource, @unchecked Sendable {
    let buffer: CVPixelBuffer

    init?(width: Int, height: Int) {
        var buffer: CVPixelBuffer?
        let attributes: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]]
        guard
            CVPixelBufferCreate(
                kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &buffer)
                == kCVReturnSuccess, let buffer
        else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer) {
            memset(base, 0x80, CVPixelBufferGetBytesPerRow(buffer) * height)
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        self.buffer = buffer
    }

    func latestPixelBuffer() -> CameraPixelFrame? {
        CameraPixelFrame(buffer: buffer, timestamp: CACurrentMediaTime())
    }
}
