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

    // MARK: G1 lớp phủ Core Animation theo kéo góc

    @Test("Ma trận của lớp phủ: góc lớp (gốc dưới trái) tới đúng góc đã kéo, giữa vào giao hai đường chéo")
    func layerProjectionCorners() throws {
        let shape = quad([P(0.1, 0.05), P(0.95, 0.1), P(0.9, 0.92), P(0.05, 0.85)])
        let warp = OutputWarp(enabled: true, corners: shape)
        let (w, h) = (1920.0, 1080.0)
        let m = warp.layerProjection(width: w, height: h)
        // Góc trên trái của khung là (0, h) trong lớp không lật; tới (0,1·w, h − 0,05·h).
        let cases: [((Double, Double), P)] = [
            ((0, h), shape.topLeft), ((w, h), shape.topRight), ((w, 0), shape.bottomRight), ((0, 0), shape.bottomLeft),
        ]
        for ((x, y), corner) in cases {
            let mapped = try #require(m.apply(x: x, y: y))
            #expect(abs(mapped.x - corner.x * w) < 1e-6)
            #expect(abs(mapped.y - (h - corner.y * h)) < 1e-6)
        }
        // Mọi điểm: lớp phủ trùng chỗ hình Metal (shader lấy mẫu `H⁻¹` của điểm màn).
        let homography = warp.homography
        for (u, v) in [(0.5, 0.5), (0.25, 0.8), (0.9, 0.1)] {
            let metal = try #require(homography.apply(x: u, y: v))
            let layer = try #require(m.apply(x: u * w, y: (1 - v) * h))
            #expect(abs(layer.x - metal.x * w) < 1e-6)
            #expect(abs(layer.y - (1 - metal.y) * h) < 1e-6)
        }
    }

    @Test("Tắt kéo góc, cỡ hỏng: lớp phủ đứng yên")
    func layerProjectionIdentity() {
        let shape = quad([P(0.1, 0.1), P(0.9, 0.1), P(0.9, 0.9), P(0.1, 0.9)])
        #expect(OutputWarp(enabled: false, corners: shape).layerProjection(width: 100, height: 100) == .identity)
        #expect(OutputWarp(enabled: true, corners: shape).layerProjection(width: 0, height: 100) == .identity)
        #expect(OutputWarp(enabled: true, corners: shape).layerProjection(width: .nan, height: 100) == .identity)
        let still = OutputWarp(enabled: true).layerProjection(width: 1920, height: 1080)
        for (a, b) in zip(still.values, Matrix3x3.identity.values) { #expect(abs(a - b) < 1e-9) }
    }

    @Test("L19: bộ lấy mẫu mặt nạ cho cùng giá trị với từng điểm; tắt thì luôn 1")
    func maskSampler() {
        let warp = OutputWarp(
            enabled: true, edgeMask: EdgeInsets(top: 0.1, right: 0.05, bottom: 0.2, left: 0),
            blocks: [UnitRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)], feather: 0.03)
        let sample = warp.maskSampler()
        for x in stride(from: 0.0, through: 1.0, by: 0.05) {
            for y in stride(from: 0.0, through: 1.0, by: 0.05) {
                #expect(sample(x, y) == warp.maskCoverage(x: x, y: y))
            }
        }
        #expect(OutputWarp().maskSampler()(0.5, 0.0) == 1)
    }

    @Test("Mặt nạ của lớp phủ khớp shader: che mép, ô che, mép mềm")
    func maskCoverage() {
        let warp = OutputWarp(
            enabled: true, edgeMask: EdgeInsets(top: 0.1, right: 0, bottom: 0.2, left: 0),
            blocks: [UnitRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)], feather: 0)
        #expect(warp.hasMask)
        #expect(warp.maskCoverage(x: 0.5, y: 0.05) == 0)
        #expect(warp.maskCoverage(x: 0.5, y: 0.9) == 0)
        #expect(warp.maskCoverage(x: 0.5, y: 0.5) == 0)
        #expect(warp.maskCoverage(x: 0.2, y: 0.3) == 1)
        let soft = OutputWarp(
            enabled: true, edgeMask: EdgeInsets(top: 0.1, right: 0, bottom: 0, left: 0), feather: 0.04)
        let middle = soft.maskCoverage(x: 0.5, y: 0.12)
        #expect(middle > 0 && middle < 1)
        #expect(soft.maskCoverage(x: 0.5, y: 0.2) == 1)
        #expect(!OutputWarp(enabled: true).hasMask)
        #expect(!OutputWarp(enabled: false, blocks: [UnitRect(x: 0, y: 0, width: 0.5, height: 0.5)]).hasMask)
        #expect(
            OutputWarp(enabled: false, edgeMask: EdgeInsets(top: 0.3, right: 0, bottom: 0, left: 0))
                .maskCoverage(x: 0.5, y: 0.1) == 1)
    }
}
