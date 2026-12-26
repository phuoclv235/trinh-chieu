import CoreModel
import Foundation

#if canImport(CryptoKit)
    import CryptoKit
#endif

/// Băm và chép media theo luồng, không nạp cả tệp vào bộ nhớ.
enum MediaHasher {
    static let chunkSize = 1 << 20

    /// Chữ hex thường của 32 byte mã băm.
    static func hex(_ digest: [UInt8]) -> String {
        let table = Array("0123456789abcdef")
        var text = ""
        text.reserveCapacity(digest.count * 2)
        for byte in digest {
            text.append(table[Int(byte >> 4)])
            text.append(table[Int(byte & 0x0F)])
        }
        return text
    }

    /// Đọc `source` theo khối, băm SHA-256; nếu có `destination` thì ghi từng khối sang đó cùng lúc (một lượt đọc).
    /// - Returns: mã băm dạng hex thường và số byte.
    static func sha256(of source: URL, copyingTo destination: URL? = nil) throws -> (hex: String, byteCount: Int) {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        var output: FileHandle?
        if let destination {
            guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: destination.path])
            }
            output = try FileHandle(forWritingTo: destination)
        }
        defer { try? output?.close() }
        var hasher = Hasher256()
        var total = 0
        while let chunk = try input.read(upToCount: chunkSize), !chunk.isEmpty {
            hasher.update(chunk)
            try output?.write(contentsOf: chunk)
            total += chunk.count
        }
        try output?.synchronize()
        return (hex(hasher.finalize()), total)
    }
}

/// Bộ băm dùng cho media: CryptoKit trên Mac, ``StreamingSHA256`` trên Linux.
struct Hasher256 {
    #if canImport(CryptoKit)
        private var hasher = SHA256()
    #else
        private var hasher = StreamingSHA256()
    #endif

    mutating func update(_ data: Data) {
        hasher.update(data: data)
    }

    mutating func finalize() -> [UInt8] {
        #if canImport(CryptoKit)
            return Array(hasher.finalize())
        #else
            return hasher.finalize()
        #endif
    }
}

extension StreamingSHA256 {
    /// Cùng tên với CryptoKit để ``Hasher256`` gọi thống nhất.
    mutating func update(data: Data) {
        update(data)
    }
}
