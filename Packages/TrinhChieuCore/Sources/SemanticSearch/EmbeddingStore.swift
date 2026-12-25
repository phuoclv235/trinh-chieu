import Foundation

/// Một mục trong kho vectơ.
public struct EmbeddingRecord: Sendable, Hashable {
    /// Mã của mục ở thư viện (UUID bài hát, mã câu Kinh Thánh).
    public var id: String
    /// Loại mục (`song`, `verse`...); `nearest` lọc theo đây.
    public var kind: String
    /// Dấu sửa lúc nhúng; khác dấu hiện tại thì nhúng lại.
    public var stamp: String

    public init(id: String, kind: String, stamp: String) {
        self.id = id
        self.kind = kind
        self.stamp = stamp
    }
}

/// Lỗi của kho vectơ khi lưu.
public enum EmbeddingStoreError: Error, Sendable, Hashable {
    case writeFailed(String)
}

/// Kho vectơ trong bộ đệm `.cache/embeddings/<modelID>.tcvec` (TA.5 PR 2). Xoá đi dựng lại được; không phải định
/// dạng tệp của thư viện nên không có migration hay `.bak`.
///
/// Vectơ lượng tử hoá `Int8` (nhân 127), tìm bằng tích vô hướng vét cạn cộng dồn `Int32`. Độ bền: tệp thiếu, hỏng,
/// cắt cụt, sai chữ ký, sai mô hình hay số chiều thì bắt đầu rỗng (tệp cũ đổi tên `.bad`); mọi thứ có trần.
public actor EmbeddingStore {
    public static let magic = Array("TCVEC1".utf8)
    public static let maxCount = 200_000
    public static let maxDimension = 1_024
    public static let maxFileBytes = 256 * 1_024 * 1_024
    static let maxField = 1_024

    public nonisolated let fileURL: URL
    public nonisolated let modelID: String
    public nonisolated let dimension: Int

    private var records: [EmbeddingRecord] = []
    private var rowOf: [String: Int] = [:]
    private var vectors: [Int8] = []

    public init(fileURL: URL, modelID: String, dimension: Int) {
        self.fileURL = fileURL
        self.modelID = String(modelID.prefix(Self.maxField))
        self.dimension = min(max(dimension, 1), Self.maxDimension)
    }

    public var count: Int { records.count }

    // MARK: - Nạp, lưu

    /// Nạp tệp. Thiếu thì rỗng; hỏng hay không khớp mô hình thì rỗng và đổi tên tệp cũ thành `.bad`.
    public func load() async {
        records = []
        rowOf = [:]
        vectors = []
        let manager = FileManager.default
        guard manager.fileExists(atPath: fileURL.path) else {
            return
        }
        let size = (try? manager.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber)?.intValue ?? -1
        guard size >= 0, size <= Self.maxFileBytes, let data = try? Data(contentsOf: fileURL),
            let parsed = Self.decode(data, modelID: modelID, dimension: dimension)
        else {
            quarantine()
            return
        }
        records = parsed.records
        vectors = parsed.vectors
        for (index, record) in records.enumerated() {
            rowOf[record.id] = index
        }
    }

    /// Ghi nguyên tử (tệp tạm rồi đổi tên).
    public func save() async throws {
        let data = Self.encode(modelID: modelID, dimension: dimension, records: records, vectors: vectors)
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            throw EmbeddingStoreError.writeFailed(String(describing: error))
        }
    }

    // MARK: - Sửa

    /// Dấu sửa của các mục một loại, để chỉ nhúng phần chênh.
    public func stamps(kind: String) -> [String: String] {
        var result: [String: String] = [:]
        for record in records where record.kind == kind {
            result[record.id] = record.stamp
        }
        return result
    }

    /// Thêm hoặc thay. Vectơ sai số chiều bị bỏ; vượt trần `maxCount` thì mục mới bị bỏ. Trả số mục đã ghi.
    @discardableResult
    public func upsert(_ items: [(EmbeddingRecord, [Float])]) -> Int {
        var written = 0
        for (record, vector) in items where vector.count == dimension {
            let quantized = Self.quantize(vector)
            if let row = rowOf[record.id] {
                records[row] = record
                vectors.replaceSubrange(row * dimension..<(row + 1) * dimension, with: quantized)
            } else {
                guard records.count < Self.maxCount else { continue }
                rowOf[record.id] = records.count
                records.append(record)
                vectors.append(contentsOf: quantized)
            }
            written += 1
        }
        return written
    }

    /// Xoá theo mã (đổi chỗ với dòng cuối, không dịch cả mảng).
    public func remove(ids: [String]) {
        for id in ids {
            guard let row = rowOf.removeValue(forKey: id) else { continue }
            let last = records.count - 1
            if row != last {
                records[row] = records[last]
                rowOf[records[row].id] = row
                let source = last * dimension
                for offset in 0..<dimension {
                    vectors[row * dimension + offset] = vectors[source + offset]
                }
            }
            records.removeLast()
            vectors.removeLast(dimension)
        }
    }

    /// Xoá mọi mục một loại (vd. đổi bản dịch Kinh Thánh).
    public func removeAll(kind: String) {
        remove(ids: records.filter { $0.kind == kind }.map(\.id))
    }

    // MARK: - Tìm

    /// Các mục gần `query` nhất (tích vô hướng, vectơ độ dài 1 nên là cosin), điểm giảm dần; bằng điểm thì mã nhỏ
    /// trước. `kinds` rỗng là mọi loại.
    public func nearest(
        to query: [Float], kinds: Set<String>, limit: Int, minimumScore: Float = 0.25
    ) -> [(id: String, score: Float)] {
        guard limit > 0, query.count == dimension, !records.isEmpty else {
            return []
        }
        let q = Self.quantize(query)
        let scale: Float = 1 / (127 * 127)
        // Lọc loại một lần cho cả kho (so chuỗi mỗi dòng là phần đắt nhất khi kho lớn).
        let wanted: [Bool]? = kinds.isEmpty ? nil : records.map { kinds.contains($0.kind) }
        let threshold = Int32((minimumScore * 127 * 127).rounded(.down))
        var scored: [(row: Int, sum: Int32)] = []
        let dimension = self.dimension
        vectors.withUnsafeBufferPointer { buffer in
            q.withUnsafeBufferPointer { qb in
                guard let base = buffer.baseAddress, let qBase = qb.baseAddress else { return }
                for row in 0..<records.count {
                    if let wanted, !wanted[row] { continue }
                    var sum: Int32 = 0
                    let vector = base + row * dimension
                    for offset in 0..<dimension {
                        sum &+= Int32(vector[offset]) &* Int32(qBase[offset])
                    }
                    if sum >= threshold {
                        scored.append((row, sum))
                    }
                }
            }
        }
        scored.sort { $0.sum != $1.sum ? $0.sum > $1.sum : records[$0.row].id < records[$1.row].id }
        return scored.prefix(limit).map { (records[$0.row].id, Float($0.sum) * scale) }
    }

    // MARK: - Bên trong

    private func quarantine() {
        let bad = fileURL.appendingPathExtension("bad")
        let manager = FileManager.default
        try? manager.removeItem(at: bad)
        try? manager.moveItem(at: fileURL, to: bad)
    }

    static func quantize(_ vector: [Float]) -> [Int8] {
        vector.map { value in
            guard value.isFinite else { return 0 }
            return Int8(max(-127, min(127, (value * 127).rounded())))
        }
    }

    /// Đầu tệp: chữ ký, số chiều (UInt32), số dòng (UInt32), độ dài và chữ `modelID`; rồi mỗi dòng mã, loại, dấu sửa
    /// (mỗi trường UInt16 độ dài + UTF-8); rồi `số dòng × số chiều` byte `Int8`. Số đọc ghi theo little-endian.
    static func encode(modelID: String, dimension: Int, records: [EmbeddingRecord], vectors: [Int8]) -> Data {
        var data = Data(magic)
        appendUInt32(&data, UInt32(dimension))
        appendUInt32(&data, UInt32(records.count))
        appendString(&data, modelID)
        for record in records {
            appendString(&data, record.id)
            appendString(&data, record.kind)
            appendString(&data, record.stamp)
        }
        vectors.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }

    static func decode(
        _ data: Data, modelID: String, dimension: Int
    ) -> (records: [EmbeddingRecord], vectors: [Int8])? {
        var reader = ByteReader(bytes: [UInt8](data))
        guard reader.take(magic.count) == magic, let storedDimension = reader.uint32(),
            let count = reader.uint32(), Int(storedDimension) == dimension, Int(count) <= maxCount,
            reader.string() == modelID
        else { return nil }
        var records: [EmbeddingRecord] = []
        records.reserveCapacity(Int(count))
        var seen = Set<String>()
        for _ in 0..<Int(count) {
            guard let id = reader.string(), let kind = reader.string(), let stamp = reader.string(),
                seen.insert(id).inserted
            else { return nil }
            records.append(EmbeddingRecord(id: id, kind: kind, stamp: stamp))
        }
        let total = Int(count) * dimension
        guard reader.remaining == total else {
            return nil
        }
        // K25: chép thẳng phần vectơ một lần (không qua mảng tạm rồi đổi kiểu từng byte).
        let start = reader.offset
        let vectors = [Int8](unsafeUninitializedCapacity: total) { buffer, initialized in
            reader.bytes.withUnsafeBytes { raw in
                let source = UnsafeRawBufferPointer(rebasing: raw[start..<(start + total)])
                UnsafeMutableRawBufferPointer(buffer).copyMemory(from: source)
            }
            initialized = total
        }
        return (records, vectors)
    }

    private static func appendUInt32(_ data: inout Data, _ value: UInt32) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    private static func appendString(_ data: inout Data, _ text: String) {
        // Cắt theo ký tự (không cắt giữa một ký tự UTF-8): 4 byte mỗi ký tự là trần.
        let clipped = text.utf8.count <= maxField ? text : String(text.prefix(maxField / 4))
        let bytes = Array(clipped.utf8)
        withUnsafeBytes(of: UInt16(bytes.count).littleEndian) { data.append(contentsOf: $0) }
        data.append(contentsOf: bytes)
    }
}

/// Đọc byte có kiểm biên: hết dữ liệu thì `nil`, không bao giờ đọc tràn.
struct ByteReader {
    let bytes: [UInt8]
    var offset = 0

    var remaining: Int { bytes.count - offset }

    mutating func take(_ count: Int) -> [UInt8]? {
        guard count >= 0, count <= remaining else { return nil }
        defer { offset += count }
        return Array(bytes[offset..<offset + count])
    }

    mutating func uint32() -> UInt32? {
        guard let raw = take(4) else { return nil }
        return UInt32(raw[0]) | UInt32(raw[1]) << 8 | UInt32(raw[2]) << 16 | UInt32(raw[3]) << 24
    }

    mutating func string() -> String? {
        guard let raw = take(2) else { return nil }
        let length = Int(raw[0]) | Int(raw[1]) << 8
        guard length <= EmbeddingStore.maxField, let text = take(length) else { return nil }
        return String(bytes: text, encoding: .utf8)
    }
}
