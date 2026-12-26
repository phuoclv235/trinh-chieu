import Foundation

/// Ma trận 3x3 theo hàng, cho phép chiếu phẳng (homography) của Kéo góc (N8).
public struct Matrix3x3: Sendable, Hashable {
    /// 9 số theo hàng: `[a, b, c, d, e, f, g, h, i]`.
    public var values: [Double]

    /// Thiếu số thì bù bằng ma trận đơn vị (không bao giờ sập vì mảng ngắn).
    public init(_ values: [Double]) {
        let identity: [Double] = [1, 0, 0, 0, 1, 0, 0, 0, 1]
        self.values = (0..<9).map { $0 < values.count ? values[$0] : identity[$0] }
    }

    public static let identity = Matrix3x3([1, 0, 0, 0, 1, 0, 0, 0, 1])

    /// Ảnh của điểm `(x, y)`; `nil` khi điểm rơi ra vô cực.
    public func apply(x: Double, y: Double) -> (x: Double, y: Double)? {
        let v = values
        let w = v[6] * x + v[7] * y + v[8]
        guard abs(w) > 1e-12, w.isFinite else { return nil }
        return ((v[0] * x + v[1] * y + v[2]) / w, (v[3] * x + v[4] * y + v[5]) / w)
    }

    /// Ma trận nghịch (shader dùng để từ điểm trên màn tìm điểm của khung); `nil` khi suy biến.
    public var inverted: Matrix3x3? {
        let m = values
        let c00 = m[4] * m[8] - m[5] * m[7]
        let c01 = m[5] * m[6] - m[3] * m[8]
        let c02 = m[3] * m[7] - m[4] * m[6]
        let det = m[0] * c00 + m[1] * c01 + m[2] * c02
        guard abs(det) > 1e-15, det.isFinite else { return nil }
        let inv = [
            c00, m[2] * m[7] - m[1] * m[8], m[1] * m[5] - m[2] * m[4],
            c01, m[0] * m[8] - m[2] * m[6], m[2] * m[3] - m[0] * m[5],
            c02, m[1] * m[6] - m[0] * m[7], m[0] * m[4] - m[1] * m[3],
        ].map { $0 / det }
        return Matrix3x3(inv)
    }
}

/// Kéo góc và mặt nạ của một màn đầu ra thật (N8, `plans/giai-doan-2/N8-keo-goc-mat-na.md`). Thuộc về một màn ở một
/// địa điểm, nên lưu trong cài đặt máy theo màn, **không** nằm trong `RenderScene` hay thư viện. Toạ độ theo tỉ lệ
/// khung (0...1), gốc trên trái. Mã hoá khoan dung; giá trị hỏng được sửa bằng ``repaired()``.
public struct OutputWarp: Sendable, Hashable, Codable {
    /// Một điểm theo tỉ lệ khung. Mã hoá JSON thành `[x, y]`.
    public struct Point: Sendable, Hashable, Codable {
        public var x: Double
        public var y: Double

        public init(_ x: Double, _ y: Double) {
            self.x = x
            self.y = y
        }

        public init(from decoder: any Decoder) throws {
            var container = try decoder.unkeyedContainer()
            self.init(try container.decode(Double.self), try container.decode(Double.self))
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.unkeyedContainer()
            try container.encode(x)
            try container.encode(y)
        }
    }

    public enum Corner: Int, Sendable, Hashable, CaseIterable {
        case topLeft, topRight, bottomRight, bottomLeft
    }

    /// Bốn góc theo thứ tự trên trái, trên phải, dưới phải, dưới trái. Mã hoá thành mảng bốn điểm.
    public struct Corners: Sendable, Hashable, Codable {
        public var topLeft: Point
        public var topRight: Point
        public var bottomRight: Point
        public var bottomLeft: Point

        public init(topLeft: Point, topRight: Point, bottomRight: Point, bottomLeft: Point) {
            self.topLeft = topLeft
            self.topRight = topRight
            self.bottomRight = bottomRight
            self.bottomLeft = bottomLeft
        }

        /// Bốn góc của khung.
        public static let frame = Corners(
            topLeft: Point(0, 0), topRight: Point(1, 0), bottomRight: Point(1, 1), bottomLeft: Point(0, 1))

        public var points: [Point] { [topLeft, topRight, bottomRight, bottomLeft] }

        public subscript(corner: Corner) -> Point {
            get { points[corner.rawValue] }
            set {
                switch corner {
                case .topLeft: topLeft = newValue
                case .topRight: topRight = newValue
                case .bottomRight: bottomRight = newValue
                case .bottomLeft: bottomLeft = newValue
                }
            }
        }

        public init(from decoder: any Decoder) throws {
            let list = try decoder.singleValueContainer().decode([Point].self)
            guard list.count == 4 else {
                throw DecodingError.dataCorrupted(
                    DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Cần đúng 4 góc"))
            }
            self.init(topLeft: list[0], topRight: list[1], bottomRight: list[2], bottomLeft: list[3])
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(points)
        }
    }

    public static let maxBlocks = 8
    public static let maxEdgeMask = 0.45
    public static let maxFeather = 0.05
    /// Tứ giác nhỏ hơn chừng này phần diện tích khung thì coi là hỏng.
    public static let minimumArea = 0.05

    public var enabled: Bool
    public var corners: Corners
    /// Che mép, mỗi cạnh 0...0,45 của khung (trước khi kéo góc).
    public var edgeMask: EdgeInsets
    /// Ô che chữ nhật, tối đa 8.
    public var blocks: [UnitRect]
    /// Làm mềm mép che, 0...0,05.
    public var feather: Double

    public init(
        enabled: Bool = false, corners: Corners = .frame, edgeMask: EdgeInsets = .zero, blocks: [UnitRect] = [],
        feather: Double = 0
    ) {
        self.enabled = enabled
        self.corners = corners
        self.edgeMask = edgeMask
        self.blocks = blocks
        self.feather = feather
    }

    public static let identity = OutputWarp()

    /// Không đổi gì trên màn: đường vẽ không thêm lượt nào (tiêu chí nghiệm thu: LED không chậm đi).
    public var isIdentity: Bool {
        guard enabled else { return true }
        let repaired = self.repaired()
        return repaired.corners == .frame && repaired.edgeMask == .zero && repaired.blocks.isEmpty
    }

    /// Bản dùng được: góc kẹp trong khung; tứ giác lõm, tự cắt, có ba điểm thẳng hàng, có `NaN` hoặc diện tích dưới
    /// 5% khung thì về bốn góc của khung; che mép kẹp 0...0,45; ô che kẹp trong khung, tối đa 8; mép mềm kẹp 0...0,05.
    public func repaired() -> OutputWarp {
        var result = self
        let clampedCorners = Corners(
            topLeft: Self.clamp(corners.topLeft), topRight: Self.clamp(corners.topRight),
            bottomRight: Self.clamp(corners.bottomRight), bottomLeft: Self.clamp(corners.bottomLeft))
        let anyNaN = corners.points.contains { !$0.x.isFinite || !$0.y.isFinite }
        result.corners = !anyNaN && Self.isUsable(clampedCorners) ? clampedCorners : .frame
        func edge(_ value: Double) -> Double { value.isFinite ? min(max(value, 0), Self.maxEdgeMask) : 0 }
        result.edgeMask = EdgeInsets(
            top: edge(edgeMask.top), right: edge(edgeMask.right), bottom: edge(edgeMask.bottom),
            left: edge(edgeMask.left))
        result.blocks = Array(blocks.prefix(Self.maxBlocks).map(\.clamped))
        result.feather = feather.isFinite ? min(max(feather, 0), Self.maxFeather) : 0
        return result
    }

    /// Ma trận chiếu từ khung vuông đơn vị sang tứ giác của bốn góc (đã sửa). Bốn góc của khung là ma trận đơn vị.
    public var homography: Matrix3x3 {
        Self.squareToQuad(repaired().corners)
    }

    /// Dịch một góc theo điểm ảnh (phím mũi tên 1, giữ `⇧` 10) trên khung `canvas`. Kết quả hỏng (lõm, tự cắt) thì giữ
    /// nguyên góc cũ.
    public func nudged(_ corner: Corner, dx: Double, dy: Double, canvas: PixelSize) -> OutputWarp {
        guard canvas.width > 0, canvas.height > 0, dx.isFinite, dy.isFinite else { return self }
        var moved = self
        let point = corners[corner]
        moved.corners[corner] = Self.clamp(Point(point.x + dx / canvas.width, point.y + dy / canvas.height))
        return Self.isUsable(moved.corners) ? moved : self
    }

    // MARK: Lớp phủ Core Animation (G1)

    /// Có che mép hay ô che (sau ``repaired()``): lớp phủ cần mặt nạ.
    public var hasMask: Bool {
        guard enabled else { return false }
        let fixed = repaired()
        return fixed.edgeMask != .zero || !fixed.blocks.isEmpty
    }

    /// Độ phủ mặt nạ tại điểm `(x, y)` của khung (tỉ lệ, gốc trên trái, trước khi kéo góc): 1 là hiện, 0 là che. Chép
    /// đúng `warp_mask` trong `Compose.metal`, để lớp phủ Core Animation (phụ đề hiệu ứng) bị che y như hình Metal.
    public func maskCoverage(x: Double, y: Double) -> Double {
        guard enabled else { return 1 }
        return Self.coverage(repaired(), x: x, y: y)
    }

    /// Như ``maskCoverage(x:y:)`` cho nhiều điểm: chuẩn hoá cấu hình một lần (L19: dựng ảnh mặt nạ gọi hàng chục nghìn
    /// điểm, chuẩn hoá lại từng điểm tốn 14 đến 38 ms).
    public func maskSampler() -> @Sendable (Double, Double) -> Double {
        guard enabled else { return { _, _ in 1 } }
        let fixed = repaired()
        return { x, y in Self.coverage(fixed, x: x, y: y) }
    }

    private static func coverage(_ fixed: OutputWarp, x: Double, y: Double) -> Double {
        let f = max(fixed.feather, 1e-5)
        let e = fixed.edgeMask
        let horizontal: Double = Self.smoothstep(e.left, e.left + f, x) * Self.smoothstep(e.right, e.right + f, 1 - x)
        let vertical: Double = Self.smoothstep(e.top, e.top + f, y) * Self.smoothstep(e.bottom, e.bottom + f, 1 - y)
        var keep = horizontal * vertical
        for block in fixed.blocks {
            let right = block.x + block.width
            let bottom = block.y + block.height
            let insideX: Double = Self.smoothstep(block.x - f, block.x, x) * Self.smoothstep(right + f, right, x)
            let insideY: Double = Self.smoothstep(block.y - f, block.y, y) * Self.smoothstep(bottom + f, bottom, y)
            let inside = insideX * insideY
            keep *= 1 - inside
        }
        return keep
    }

    /// Ma trận chiếu cho một lớp Core Animation rộng `width`, cao `height` điểm, gốc dưới trái (lớp không lật của
    /// macOS), neo ở gốc: điểm của lớp phủ đi tới đúng chỗ hình Metal của cùng điểm trên màn đã kéo góc. Ma trận theo
    /// hàng, nhân với vectơ cột `[x, y, 1]`. Tắt kéo góc hay cỡ hỏng: ma trận đơn vị.
    public func layerProjection(width: Double, height: Double) -> Matrix3x3 {
        guard enabled, width > 0, height > 0, width.isFinite, height.isFinite else { return .identity }
        let h = homography.values
        // A: điểm lớp → tỉ lệ khung gốc trên trái; B = A⁻¹. Kết quả B · H · A.
        let a = [1 / width, 0, 0, 0, -1 / height, 1, 0, 0, 1]
        let b = [width, 0, 0, 0, -height, height, 0, 0, 1]
        let result = Self.multiply(b, Self.multiply(h, a))
        guard result.allSatisfy(\.isFinite) else { return .identity }
        return Matrix3x3(result)
    }

    static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        guard edge0 != edge1 else { return x < edge0 ? 0 : 1 }
        let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    static func multiply(_ l: [Double], _ r: [Double]) -> [Double] {
        var result = [Double](repeating: 0, count: 9)
        for row in 0..<3 {
            for column in 0..<3 {
                var sum = 0.0
                for k in 0..<3 { sum += l[row * 3 + k] * r[k * 3 + column] }
                result[row * 3 + column] = sum
            }
        }
        return result
    }

    // MARK: Bên trong

    static func clamp(_ point: Point) -> Point {
        Point(point.x.isFinite ? min(max(point.x, 0), 1) : 0, point.y.isFinite ? min(max(point.y, 0), 1) : 0)
    }

    /// Lồi, không tự cắt, không có ba điểm thẳng hàng, đủ diện tích.
    static func isUsable(_ corners: Corners) -> Bool {
        let p = corners.points
        var sign = 0.0
        for index in 0..<4 {
            let a = p[index]
            let b = p[(index + 1) % 4]
            let c = p[(index + 2) % 4]
            let cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
            guard cross.isFinite, abs(cross) > 1e-9 else { return false }
            if sign == 0 {
                sign = cross
            } else if (sign > 0) != (cross > 0) {
                return false
            }
        }
        return area(p) >= minimumArea
    }

    static func area(_ p: [Point]) -> Double {
        var sum = 0.0
        for index in 0..<p.count {
            let a = p[index]
            let b = p[(index + 1) % p.count]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) / 2
    }

    /// Heckbert: ánh xạ (0,0), (1,0), (1,1), (0,1) tới bốn góc.
    static func squareToQuad(_ corners: Corners) -> Matrix3x3 {
        let (x0, y0) = (corners.topLeft.x, corners.topLeft.y)
        let (x1, y1) = (corners.topRight.x, corners.topRight.y)
        let (x2, y2) = (corners.bottomRight.x, corners.bottomRight.y)
        let (x3, y3) = (corners.bottomLeft.x, corners.bottomLeft.y)
        let sx = x0 - x1 + x2 - x3
        let sy = y0 - y1 + y2 - y3
        if abs(sx) < 1e-12, abs(sy) < 1e-12 {
            return Matrix3x3([x1 - x0, x3 - x0, x0, y1 - y0, y3 - y0, y0, 0, 0, 1])
        }
        let dx1 = x1 - x2
        let dx2 = x3 - x2
        let dy1 = y1 - y2
        let dy2 = y3 - y2
        let det = dx1 * dy2 - dx2 * dy1
        guard abs(det) > 1e-15 else { return .identity }
        let g = (sx * dy2 - dx2 * sy) / det
        let h = (dx1 * sy - sx * dy1) / det
        return Matrix3x3([
            x1 - x0 + g * x1, x3 - x0 + h * x3, x0,
            y1 - y0 + g * y1, y3 - y0 + h * y3, y0,
            g, h, 1,
        ])
    }

    // MARK: Mã hoá khoan dung

    private enum CodingKeys: String, CodingKey {
        case enabled, corners, edgeMask, blocks, feather
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        struct LossyRect: Decodable {
            var value: UnitRect?
            init(from decoder: any Decoder) throws { value = try? UnitRect(from: decoder) }
        }
        self.init(
            enabled: (try? container.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false,
            corners: (try? container.decodeIfPresent(Corners.self, forKey: .corners)) ?? .frame,
            edgeMask: (try? container.decodeIfPresent(EdgeInsets.self, forKey: .edgeMask)) ?? .zero,
            blocks: ((try? container.decodeIfPresent([LossyRect].self, forKey: .blocks)) ?? []).compactMap(\.value),
            feather: (try? container.decodeIfPresent(Double.self, forKey: .feather)) ?? 0)
        self = repaired()
    }
}
