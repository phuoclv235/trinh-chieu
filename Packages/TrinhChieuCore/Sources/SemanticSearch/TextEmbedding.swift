import Foundation
import VietText

/// Bộ nhúng chữ thành vectơ cho tìm theo nghĩa (TA.5 PR 2). Bộ thật (`NLContextualEmbedding`, API) cắm vào ở ứng dụng.
public protocol TextEmbedding: Sendable {
    /// Vào tên tệp kho; đổi mô hình là kho mới.
    var modelID: String { get }
    var dimension: Int { get }
    /// Vectơ đã chuẩn hoá độ dài 1, mỗi chữ một vectơ cùng thứ tự. Ném lỗi thì mẻ đó bị bỏ qua, lần sau thử lại.
    func embed(_ texts: [String]) async throws -> [[Float]]
}

/// Bộ nhúng tất định không cần mô hình: băm từ và cặp từ đã gộp dấu vào `dimension` ô (dấu theo một bit khác của
/// mã băm), trọng số `1 + log(tần suất)`, chuẩn hoá độ dài 1. Dùng cho test trên Linux và làm dự phòng khi không có
/// bộ nhúng thật. Chữ không có từ nào thì ra vectơ 0 (không khớp gì).
public struct HashingEmbedding: TextEmbedding {
    public static let dimensionRange = 16...1_024
    public let dimension: Int

    public init(dimension: Int = 256) {
        self.dimension = min(max(dimension, Self.dimensionRange.lowerBound), Self.dimensionRange.upperBound)
    }

    public var modelID: String { "hash\(dimension)" }

    public func embed(_ texts: [String]) async throws -> [[Float]] {
        texts.map(vector)
    }

    /// Vectơ của một chữ (đồng bộ, thuần).
    public func vector(_ text: String) -> [Float] {
        let words = Self.words(text)
        var counts: [String: Int] = [:]
        for word in words {
            counts[word, default: 0] += 1
        }
        if words.count > 1 {
            for index in 1..<words.count {
                counts[words[index - 1] + " " + words[index], default: 0] += 1
            }
        }
        var vector = [Float](repeating: 0, count: dimension)
        for (feature, count) in counts {
            let hash = Self.fnv1a(feature)
            let slot = Int(hash % UInt64(dimension))
            let sign: Float = (hash >> 63) == 0 ? 1 : -1
            // Cặp từ nhẹ hơn từ đơn: giữ nghĩa chung, thứ tự chỉ là gợi ý.
            let weight: Float = feature.contains(" ") ? 0.5 : 1
            vector[slot] += sign * weight * (1 + log(Float(count)))
        }
        return VectorMath.normalized(vector)
    }

    static func words(_ text: String) -> [String] {
        VietText.foldLoose(String(text.prefix(20_000)))
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
    }

    static func fnv1a(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return hash
    }
}

/// Phép tính vectơ nhỏ dùng chung.
public enum VectorMath {
    /// Chuẩn hoá độ dài 1; vectơ 0, có NaN hay vô cực thì ra vectơ 0 cùng chiều.
    public static func normalized(_ vector: [Float]) -> [Float] {
        var sum: Float = 0
        for value in vector {
            guard value.isFinite else { return [Float](repeating: 0, count: vector.count) }
            sum += value * value
        }
        guard sum > 0, sum.isFinite else { return [Float](repeating: 0, count: vector.count) }
        let scale = 1 / sum.squareRoot()
        return vector.map { $0 * scale }
    }

    public static func dot(_ a: [Float], _ b: [Float]) -> Float {
        var sum: Float = 0
        for index in 0..<min(a.count, b.count) {
            sum += a[index] * b[index]
        }
        return sum
    }
}

/// Trộn nhiều danh sách xếp hạng theo thứ hạng nghịch đảo (RRF).
public enum RankFusion {
    public static let k = 60.0

    /// Điểm của một mục là tổng `1 / (k + hạng)` qua các danh sách (hạng từ 1; mục trùng trong một danh sách chỉ tính
    /// lần đầu). Bằng điểm thì giữ thứ tự gặp đầu tiên (danh sách trước, hạng trước). Không trùng, tối đa `limit`.
    public static func merge(_ lists: [[String]], limit: Int) -> [String] {
        guard limit > 0 else { return [] }
        var score: [String: Double] = [:]
        var firstSeen: [String: Int] = [:]
        var order = 0
        for list in lists {
            var seen = Set<String>()
            for (rank, id) in list.enumerated() where seen.insert(id).inserted {
                score[id, default: 0] += 1 / (k + Double(rank + 1))
                if firstSeen[id] == nil {
                    firstSeen[id] = order
                    order += 1
                }
            }
        }
        return score.keys
            .sorted { lhs, rhs in
                let left = score[lhs] ?? 0
                let right = score[rhs] ?? 0
                return left != right ? left > right : (firstSeen[lhs] ?? 0) < (firstSeen[rhs] ?? 0)
            }
            .prefix(limit).map { $0 }
    }
}
