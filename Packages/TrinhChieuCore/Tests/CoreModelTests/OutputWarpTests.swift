import CorruptCorpus
import Foundation
import Testing

@testable import CoreModel

/// N8.1: Kéo góc, mặt nạ đầu ra.
@Suite("Kéo góc: ma trận chiếu, sửa giá trị hỏng, mã hoá")
struct OutputWarpTests {
    typealias P = OutputWarp.Point

    func quad(_ p: [P]) -> OutputWarp.Corners {
        OutputWarp.Corners(topLeft: p[0], topRight: p[1], bottomRight: p[2], bottomLeft: p[3])
    }

    @Test("Bốn góc mặc định là ma trận đơn vị; mặc định là không đổi gì")
    func identity() {
        #expect(OutputWarp.identity.homography == .identity)
        #expect(OutputWarp.identity.isIdentity)
        #expect(OutputWarp(enabled: true).isIdentity)
        #expect(!OutputWarp(enabled: true, edgeMask: EdgeInsets(top: 0.1, right: 0, bottom: 0, left: 0)).isIdentity)
        #expect(OutputWarp(enabled: false, edgeMask: EdgeInsets(top: 0.1, right: 0, bottom: 0, left: 0)).isIdentity)
    }

    @Test("1.000 tứ giác lồi ngẫu nhiên: bốn góc khung ánh xạ đúng, điểm giữa vào giao hai đường chéo")
    func randomQuads() throws {
        var random = SeededRandom(seed: 3)
        var tested = 0
        while tested < 1_000 {
            let shape = quad([
                P(Double.random(in: 0...0.3, using: &random), Double.random(in: 0...0.3, using: &random)),
                P(Double.random(in: 0.7...1, using: &random), Double.random(in: 0...0.3, using: &random)),
                P(Double.random(in: 0.7...1, using: &random), Double.random(in: 0.7...1, using: &random)),
                P(Double.random(in: 0...0.3, using: &random), Double.random(in: 0.7...1, using: &random)),
            ])
            guard OutputWarp.isUsable(shape) else { continue }
            tested += 1
            let matrix = OutputWarp(enabled: true, corners: shape).homography
            let unit = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0)]
            for (index, point) in unit.enumerated() {
                let mapped = try #require(matrix.apply(x: point.0, y: point.1))
                #expect(abs(mapped.x - shape.points[index].x) < 1e-9)
                #expect(abs(mapped.y - shape.points[index].y) < 1e-9)
            }
            // Giao hai đường chéo.
            let p = shape.points
            let d1x: Double = p[2].x - p[0].x
            let d1y: Double = p[2].y - p[0].y
            let d2x: Double = p[3].x - p[1].x
            let d2y: Double = p[3].y - p[1].y
            let denominator: Double = d1x * d2y - d1y * d2x
            let numerator: Double = (p[1].x - p[0].x) * d2y - (p[1].y - p[0].y) * d2x
            let t: Double = numerator / denominator
            let expectedX: Double = p[0].x + t * d1x
            let expectedY: Double = p[0].y + t * d1y
            let center = try #require(matrix.apply(x: 0.5, y: 0.5))
            #expect(abs(center.x - expectedX) < 1e-9)
            #expect(abs(center.y - expectedY) < 1e-9)
            // Ma trận nghịch đưa về khung.
            let back = try #require(matrix.inverted?.apply(x: center.x, y: center.y))
            #expect(abs(back.x - 0.5) < 1e-9 && abs(back.y - 0.5) < 1e-9)
        }
    }

    @Test("Sửa giá trị hỏng: lõm, tự cắt, ba điểm thẳng hàng, NaN, quá nhỏ về bốn góc khung")
    func repair() {
        let bad: [[P]] = [
            [P(0, 0), P(1, 0), P(0.3, 0.3), P(0, 1)],  // lõm
            [P(0, 0), P(1, 1), P(1, 0), P(0, 1)],  // tự cắt
            [P(0, 0), P(0.5, 0), P(1, 0), P(0, 1)],  // ba điểm thẳng hàng
            [P(.nan, 0), P(1, 0), P(1, 1), P(0, 1)],
            [P(0.4, 0.4), P(0.5, 0.4), P(0.5, 0.5), P(0.4, 0.5)],  // 1% diện tích
        ]
        for points in bad {
            #expect(OutputWarp(enabled: true, corners: quad(points)).repaired().corners == .frame)
        }
        let outside = OutputWarp(enabled: true, corners: quad([P(-0.2, -1), P(1.5, 0), P(1, 1), P(0, 1)])).repaired()
        #expect(outside.corners.topLeft == P(0, 0))
        #expect(outside.corners.topRight == P(1, 0))
        let many = OutputWarp(
            enabled: true, edgeMask: EdgeInsets(top: 0.9, right: -1, bottom: .nan, left: 0.1),
            blocks: Array(repeating: UnitRect(x: 0.9, y: 0.9, width: 0.5, height: 0.5), count: 12), feather: 1
        ).repaired()
        #expect(many.blocks.count == 8)
        let allClamped = many.blocks.allSatisfy { $0.isClamped }
        #expect(allClamped)
        #expect(many.edgeMask == EdgeInsets(top: 0.45, right: 0, bottom: 0, left: 0.1))
        #expect(many.feather == 0.05)
    }

    @Test("Dịch góc bằng điểm ảnh, kẹp trong khung; dịch làm hỏng tứ giác thì giữ nguyên")
    func nudge() {
        let canvas = PixelSize(width: 1920, height: 1080)
        let warp = OutputWarp(enabled: true)
        let moved = warp.nudged(.topLeft, dx: 10, dy: 1, canvas: canvas)
        #expect(abs(moved.corners.topLeft.x - 10.0 / 1920) < 1e-12)
        #expect(abs(moved.corners.topLeft.y - 1.0 / 1080) < 1e-12)
        #expect(warp.nudged(.topLeft, dx: -50, dy: -50, canvas: canvas).corners.topLeft == P(0, 0))
        let crossed = warp.nudged(.topLeft, dx: 1900, dy: 1070, canvas: canvas)
        #expect(crossed == warp)
        #expect(warp.nudged(.topLeft, dx: .nan, dy: 0, canvas: canvas) == warp)
    }

    @Test("Mã hoá khứ hồi; giải mã khoan dung; thiếu trường là mặc định")
    func coding() throws {
        let warp = OutputWarp(
            enabled: true, corners: quad([P(0.05, 0), P(0.95, 0.02), P(1, 1), P(0, 0.98)]),
            edgeMask: EdgeInsets(top: 0, right: 0.02, bottom: 0.1, left: 0),
            blocks: [UnitRect(x: 0.8, y: 0.8, width: 0.1, height: 0.1)], feather: 0.01)
        let data = try JSONEncoder().encode(warp)
        #expect(try JSONDecoder().decode(OutputWarp.self, from: data) == warp)
        let partial = try JSONDecoder().decode(
            OutputWarp.self,
            from: Data(#"{"enabled":true,"corners":[[0,0],[1,0]],"blocks":[[0,0,0.1,0.1],"rác"],"feather":"x"}"#.utf8))
        #expect(partial.corners == .frame)
        #expect(partial.blocks.count == 1)
        #expect(partial.feather == 0)
        #expect(try JSONDecoder().decode(OutputWarp.self, from: Data("{}".utf8)) == .identity)
        for variant in CorruptCorpus.variants(of: data) {
            _ = try? JSONDecoder().decode(OutputWarp.self, from: variant.data)
        }
    }
}
