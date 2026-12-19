import Foundation

/// Đọc trả lời của máy chủ cho `POST /node/uplink/<id>` ở phía máy con (TM.12, thuần): gom byte tới hết phần đầu
/// (`\r\n\r\n`), lấy mã trạng thái và `Retry-After`. Byte sau phần đầu (máy chủ ghi lệnh `K` liền sau `101`) trả lại
/// cho bên gọi. Không tin máy chủ: phần đầu quá ``maxHead`` byte hay dòng trạng thái hỏng là lỗi; không ép mở.
public struct NodeUplinkResponse: Sendable {
    public static let maxHead = 8 * 1024

    public enum Result: Sendable, Hashable {
        /// Chưa đủ phần đầu.
        case needMore
        /// Đủ phần đầu: mã, `Retry-After` (giây) nếu có, byte thừa sau phần đầu.
        case head(status: Int, retryAfter: TimeInterval?, rest: Data)
        /// Phần đầu hỏng hay quá dài.
        case broken
    }

    private var buffer = Data()
    private var done = false

    public init() {}

    /// Thêm byte vừa đọc. Sau khi đã ra `head` hay `broken` thì luôn trả `broken`.
    public mutating func feed(_ bytes: Data) -> Result {
        guard !done else {
            return .broken
        }
        buffer.append(bytes)
        let marker = Data("\r\n\r\n".utf8)
        guard let range = buffer.range(of: marker) else {
            if buffer.count > Self.maxHead {
                done = true
                return .broken
            }
            return .needMore
        }
        done = true
        guard range.lowerBound <= Self.maxHead,
            let text = String(data: buffer[buffer.startIndex..<range.lowerBound], encoding: .utf8)
        else {
            return .broken
        }
        let rest = Data(buffer[range.upperBound...])
        let lines = text.components(separatedBy: "\r\n")
        guard let first = lines.first else {
            return .broken
        }
        let parts = first.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard parts.count >= 2, parts[0].hasPrefix("HTTP/1."), parts[1].count == 3, let status = Int(parts[1]),
            (100...599).contains(status)
        else {
            return .broken
        }
        var retryAfter: TimeInterval?
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else {
                continue
            }
            let name = line[line.startIndex..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if name == "retry-after", let seconds = Int(value), seconds >= 0 {
                retryAfter = TimeInterval(min(seconds, 3600))
            }
        }
        return .head(status: status, retryAfter: retryAfter, rest: rest)
    }
}
