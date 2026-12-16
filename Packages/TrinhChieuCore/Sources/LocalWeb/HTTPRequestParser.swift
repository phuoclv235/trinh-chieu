import Foundation

/// Một yêu cầu HTTP/1.x đã đọc xong (phần đầu và thân, nếu bộ đọc cho nhận thân).
public struct HTTPRequest: Sendable, Hashable {
    public var method: String
    /// Phần đường dẫn của đích, chưa giải mã phần trăm.
    public var path: String
    /// Các tham số truy vấn, khoá giữ nguyên; trùng khoá thì lấy cái đầu.
    public var query: [String: String]
    /// Tên tiêu đề viết thường; trùng tên thì lấy cái đầu.
    public var headers: [String: String]
    /// Thân yêu cầu; rỗng khi không có hoặc bộ đọc không nhận thân.
    public var body: [UInt8]

    public init(
        method: String, path: String, query: [String: String] = [:], headers: [String: String] = [:],
        body: [UInt8] = []
    ) {
        self.method = method
        self.path = path
        self.query = query
        self.headers = headers
        self.body = body
    }
}

/// Bộ đọc yêu cầu HTTP/1.1 kiểu nạp dần, thuần Swift, không đụng mạng (TP.7 mục 2.3; nhận thân từ giai đoạn 5, X1).
///
/// Đưa từng mẩu byte vào `feed`; trả `needMore` tới khi đủ phần đầu (và đủ thân), rồi `request` hoặc `reject` (mã lỗi
/// để trả và đóng kết nối). Sau `request` hay `reject`, bộ đọc giữ nguyên kết quả: tầng mạng đóng kết nối sau mỗi yêu
/// cầu (trừ `/events`). Giới hạn: dòng yêu cầu 2 KB, toàn bộ phần đầu 8 KB, 64 tiêu đề. Thân chỉ nhận khi `maxBody`
/// lớn hơn 0 (trang phụ đề không nhận thân: `Content-Length` khác 0 là `400`); thân quá `maxBody` là `413`; không nhận
/// `Transfer-Encoding` (`400`).
public struct HTTPRequestParser: Sendable {
    public enum Result: Sendable, Hashable {
        case needMore
        case request(HTTPRequest)
        /// Mã HTTP để trả (400, 413, 431, 505).
        case reject(Int)
    }

    public static let maxRequestLine = 2_048
    public static let maxHead = 8_192
    public static let maxHeaders = 64
    /// Thân lớn nhất của lệnh remote web (JSON một hành động).
    public static let remoteBodyLimit = 4_096
    /// Trần cứng của `maxBody`.
    public static let maxBodyLimit = 65_536

    /// Thân lớn nhất nhận được; 0 là không nhận thân.
    public let maxBody: Int
    private var buffer: [UInt8] = []
    private var finished: Result?

    public init(maxBody: Int = 0) {
        self.maxBody = min(max(maxBody, 0), Self.maxBodyLimit)
    }

    public mutating func feed(_ bytes: some Sequence<UInt8>) -> Result {
        if let finished {
            return finished
        }
        buffer.append(contentsOf: bytes)
        let result = parse()
        if result != .needMore {
            finished = result
            buffer = []
        }
        return result
    }

    private func parse() -> Result {
        guard let end = headEnd() else {
            if let problem = lineProblem() {
                return .reject(problem)
            }
            return buffer.count > Self.maxHead ? .reject(431) : .needMore
        }
        guard end <= Self.maxHead else {
            return .reject(431)
        }
        let lines = split(buffer[0..<end])
        guard let first = lines.first, first.count <= Self.maxRequestLine else {
            return .reject(400)
        }
        let head = parse(requestLine: first, headerLines: lines.dropFirst())
        guard case .request(var request) = head else {
            return head
        }
        if request.headers["transfer-encoding"] != nil {
            return .reject(400)
        }
        guard let lengthText = request.headers["content-length"] else {
            return head
        }
        guard !lengthText.isEmpty, lengthText.count <= 9, lengthText.allSatisfy({ $0.isASCII && $0.isNumber }),
            let length = Int(lengthText)
        else {
            return .reject(400)
        }
        if length == 0 {
            return head
        }
        guard maxBody > 0 else {
            return .reject(400)
        }
        guard length <= maxBody else {
            return .reject(413)
        }
        guard buffer.count - end >= length else {
            return .needMore
        }
        request.body = Array(buffer[end..<(end + length)])
        return .request(request)
    }

    /// Vị trí ngay sau `\r\n\r\n` kết thúc phần đầu.
    private func headEnd() -> Int? {
        guard buffer.count >= 4 else {
            return nil
        }
        var index = 0
        while index + 3 < buffer.count {
            if buffer[index] == 13, buffer[index + 1] == 10, buffer[index + 2] == 13, buffer[index + 3] == 10 {
                return index + 4
            }
            index += 1
        }
        return nil
    }

    /// Lỗi thấy được trước khi đủ phần đầu: `\r` hoặc `\n` lẻ, dòng yêu cầu quá dài.
    private func lineProblem() -> Int? {
        var index = 0
        while index < buffer.count {
            let byte = buffer[index]
            if byte == 10 && (index == 0 || buffer[index - 1] != 13) {
                return 400
            }
            if byte == 13 && index + 1 < buffer.count && buffer[index + 1] != 10 {
                return 400
            }
            if byte == 0 {
                return 400
            }
            index += 1
        }
        if let firstLineEnd = buffer.firstIndex(of: 13) {
            return firstLineEnd > Self.maxRequestLine ? 400 : nil
        }
        return buffer.count > Self.maxRequestLine ? 400 : nil
    }

    /// Tách phần đầu (kết thúc bằng `\r\n\r\n`) thành các dòng; `nil` nếu có `\r`, `\n` lẻ hoặc byte 0.
    private func split(_ head: ArraySlice<UInt8>) -> [ArraySlice<UInt8>] {
        var lines: [ArraySlice<UInt8>] = []
        var start = head.startIndex
        var index = head.startIndex
        while index < head.endIndex {
            if head[index] == 13, index + 1 < head.endIndex, head[index + 1] == 10 {
                lines.append(head[start..<index])
                index += 2
                start = index
            } else {
                index += 1
            }
        }
        // Phần đầu kết thúc bằng một dòng trống.
        if lines.last?.isEmpty == true {
            lines.removeLast()
        }
        return lines
    }

    private func parse(requestLine: ArraySlice<UInt8>, headerLines: ArraySlice<ArraySlice<UInt8>>) -> Result {
        guard isClean(requestLine), let text = String(bytes: requestLine, encoding: .ascii) else {
            return .reject(400)
        }
        let parts = text.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3, !parts[0].isEmpty, parts[0].allSatisfy(Self.isTokenCharacter) else {
            return .reject(400)
        }
        guard parts[2] == "HTTP/1.1" || parts[2] == "HTTP/1.0" else {
            return parts[2].hasPrefix("HTTP/") ? .reject(505) : .reject(400)
        }
        let target = String(parts[1])
        guard target.hasPrefix("/"), target.allSatisfy({ $0.isASCII && !$0.isWhitespace }) else {
            return .reject(400)
        }
        guard headerLines.count <= Self.maxHeaders else {
            return .reject(431)
        }
        var headers: [String: String] = [:]
        for line in headerLines {
            guard isClean(line), let first = line.first, first != 32, first != 9,
                let colon = line.firstIndex(of: 58)
            else {
                return .reject(400)
            }
            let nameBytes = line[line.startIndex..<colon]
            guard !nameBytes.isEmpty, let name = String(bytes: nameBytes, encoding: .ascii),
                name.allSatisfy(Self.isTokenCharacter)
            else {
                return .reject(400)
            }
            let valueBytes = line[(colon + 1)...]
            let value = String(decoding: valueBytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
            let key = name.lowercased()
            if headers[key] == nil {
                headers[key] = value
            }
        }
        let (path, query) = Self.splitTarget(target)
        return .request(HTTPRequest(method: String(parts[0]), path: path, query: query, headers: headers))
    }

    /// Không có byte điều khiển (trừ tab).
    private func isClean(_ bytes: ArraySlice<UInt8>) -> Bool {
        bytes.allSatisfy { $0 == 9 || ($0 >= 32 && $0 != 127) }
    }

    static func isTokenCharacter(_ character: Character) -> Bool {
        guard character.isASCII, let scalar = character.unicodeScalars.first else {
            return false
        }
        switch scalar.value {
        case 48...57, 65...90, 97...122:
            return true
        default:
            return "!#$%&'*+-.^_`|~".unicodeScalars.contains(scalar)
        }
    }

    static func splitTarget(_ target: String) -> (String, [String: String]) {
        let pieces = target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let path = String(pieces[0])
        var query: [String: String] = [:]
        if pieces.count == 2 {
            for pair in pieces[1].split(separator: "&") {
                let keyValue = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let key = String(keyValue[0])
                let value = keyValue.count == 2 ? String(keyValue[1]) : ""
                if !key.isEmpty, query[key] == nil, query.count < 16 {
                    query[key] = value
                }
            }
        }
        return (path, query)
    }
}
