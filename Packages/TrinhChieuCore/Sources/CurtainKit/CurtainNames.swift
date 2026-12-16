import Foundation

/// Tên ổ cắm Unix và vùng nhớ chung của Màn chắn. Băm FNV-1a để tên ổn định giữa các lần chạy và các máy.
public enum CurtainNames {
    /// `sun_path` của macOS dài 104 byte kể cả ký tự kết thúc; chừa biên.
    public static let maxSocketPathBytes = 100

    /// 8 ký tự hex băm từ mã gói, để bản thử và bản thật không giẫm nhau.
    public static func bundleHash(_ bundleID: String) -> String {
        var hash: UInt32 = 0x811C_9DC5
        for byte in bundleID.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 0x0100_0193
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 8 - hex.count) + hex
    }

    /// `tc-curtain-<băm>.sock`.
    public static func socketFileName(bundleID: String) -> String {
        "tc-curtain-\(bundleHash(bundleID)).sock"
    }

    /// Đường dẫn ổ cắm trong `directory`; `nil` khi dài quá `maxSocketPathBytes` (Hệ thống tắt Màn chắn và cảnh báo).
    public static func socketPath(directory: String, bundleID: String) -> String? {
        let base = directory.hasSuffix("/") ? String(directory.dropLast()) : directory
        let path = base + "/" + socketFileName(bundleID: bundleID)
        return path.utf8.count <= maxSocketPathBytes ? path : nil
    }

    /// `/tc<băm>-<đầu ra>-<lần>`: `outputIndex` theo thứ tự gắn, `generation` tăng mỗi lần đổi cỡ để tên cũ và mới
    /// không trùng. Luôn hợp lệ (tối đa 31 byte).
    public static func shmName(bundleID: String, outputIndex: Int, generation: UInt32) -> String {
        let index = UInt32(truncatingIfNeeded: max(0, outputIndex)) % 1_000
        return "/tc\(bundleHash(bundleID))-\(index)-\(String(generation, radix: 16))"
    }

    public static func isValidShmName(_ name: String) -> Bool {
        let bytes = Array(name.utf8)
        guard bytes.count >= 2, bytes.count <= CurtainProtocol.maxShmNameBytes, bytes[0] == UInt8(ascii: "/") else {
            return false
        }
        return bytes.dropFirst().allSatisfy { byte in
            (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
                || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
                || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) || byte == UInt8(ascii: "-")
                || byte == UInt8(ascii: "_") || byte == UInt8(ascii: ".")
        }
    }
}
