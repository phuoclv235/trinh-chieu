import Foundation
import Testing

@testable import CoreModel

@Suite("Dáng chuyển động riêng của lớp (TB.5)")
struct LayerMotionPoseTests {
    @Test("Đường cong của mẫu: kẹp hai đầu, tăng dần, nhanh đầu")
    func easing() {
        #expect(LayerMotionPose.ease(0) == 0)
        #expect(LayerMotionPose.ease(1) == 1)
        #expect(LayerMotionPose.ease(-3) == 0)
        #expect(LayerMotionPose.ease(7) == 1)
        #expect(LayerMotionPose.ease(.nan) == 1)
        var previous = 0.0
        for step in 1...20 {
            let value = LayerMotionPose.ease(Double(step) / 20)
            #expect(value >= previous)
            previous = value
        }
        // cubic-bezier(0.2, 0.8, 0.2, 1): nửa thời gian đã đi gần hết quãng đường.
        #expect(LayerMotionPose.ease(0.5) > 0.85)
    }

    @Test("Mọi kiểu về đúng dáng nghỉ ở cuối, lớp đi mờ hết")
    func endpoints() {
        for kind in LayerMotion.Kind.allCases {
            let incoming = LayerMotionPose.pose(kind, role: .incoming, progress: 1, height: 100)
            #expect(abs(incoming.offsetY) < 1e-9)
            #expect(abs(incoming.scale - 1) < 1e-9)
            #expect(abs(incoming.opacity - 1) < 1e-9)
            let outgoing = LayerMotionPose.pose(kind, role: .outgoing, progress: 1, height: 100)
            #expect(outgoing.opacity < 1e-9)
            let start = LayerMotionPose.pose(kind, role: .outgoing, progress: 0, height: 100)
            if kind != .pop {
                #expect(abs(start.opacity - 1) < 1e-9)
                #expect(abs(start.offsetY) < 1e-9)
            }
        }
    }

    @Test("Cuộn: số mới từ dưới khung ô lên, số cũ trượt lên ra, cắt trong khung")
    func roll() {
        let incoming = LayerMotionPose.pose(.roll, role: .incoming, progress: 0, height: 100)
        #expect(abs(incoming.offsetY - 105) < 1e-9)
        #expect(incoming.clipsToBounds)
        let outgoing = LayerMotionPose.pose(.roll, role: .outgoing, progress: 1, height: 100)
        #expect(abs(outgoing.offsetY + 105) < 1e-9)
        #expect(outgoing.clipsToBounds)
    }

    @Test("Nảy từ 150%, Phóng từ 82%, Trồi 18% chiều cao")
    func startPoses() {
        #expect(abs(LayerMotionPose.pose(.pop, role: .incoming, progress: 0, height: 50).scale - 1.5) < 1e-9)
        #expect(LayerMotionPose.pose(.pop, role: .outgoing, progress: 0, height: 50).opacity == 0)
        #expect(abs(LayerMotionPose.pose(.zoom, role: .incoming, progress: 0, height: 50).scale - 0.82) < 1e-9)
        #expect(abs(LayerMotionPose.pose(.zoom, role: .outgoing, progress: 1, height: 50).scale - 0.82) < 1e-9)
        #expect(abs(LayerMotionPose.pose(.rise, role: .incoming, progress: 0, height: 50).offsetY - 9) < 1e-9)
        let dissolve = LayerMotionPose.pose(.dissolve, role: .incoming, progress: 0, height: 50)
        #expect(dissolve.opacity == 0 && dissolve.scale == 1 && dissolve.offsetY == 0 && !dissolve.clipsToBounds)
    }

    @Test("Chiều cao không phải số thì không dời")
    func badHeight() {
        let pose = LayerMotionPose.pose(.roll, role: .incoming, progress: 0, height: .infinity)
        #expect(pose.offsetY == 0)
    }

    @Test("Áp dáng: phóng quanh tâm vùng bao rồi dời dọc")
    func apply() {
        let bounds = PixelRect(x: 0, y: 0, width: 100, height: 100)
        let rect = PixelRect(x: 0, y: 0, width: 50, height: 50)
        let pose = LayerMotionPose(offsetY: 10, scale: 2)
        let moved = pose.apply(to: rect, in: bounds)
        #expect(moved == PixelRect(x: -50, y: -40, width: 100, height: 100))
        #expect(LayerMotionPose.identity.apply(to: rect, in: bounds) == rect)
    }

    @Test("Vùng bao các mục, bỏ khung không phải số")
    func bounds() {
        let items: [RenderItem] = [
            .color(.white, frame: PixelRect(x: 10, y: 20, width: 30, height: 40)),
            .color(.white, frame: PixelRect(x: 50, y: 5, width: 10, height: 10)),
            .color(.white, frame: PixelRect(x: .nan, y: 0, width: 1, height: 1)),
        ]
        #expect(LayerMotionPose.bounds(of: items) == PixelRect(x: 10, y: 5, width: 50, height: 55))
        #expect(LayerMotionPose.bounds(of: []) == nil)
    }
}
