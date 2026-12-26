import Foundation

/// Bộ quét che dữ liệu nhạy cảm của gói chẩn đoán (TR.9 mục 2.3), chạy lại trên mọi tệp chữ trước khi ghi ZIP.
///
/// Đây là lưới thứ hai: gói làm theo danh sách cho phép (``DiagnosticAllowlist``), nên bình thường không có gì để che.
/// Bộ quét bắt thứ lọt qua: khoá API (`sk-…`, `AIza…`), chuỗi JWT, số phòng Zoom (9 đến 11 chữ số cạnh chữ "zoom"),
/// địa chỉ email, đường dẫn thư mục người dùng (đổi thành `~`), tên máy (`máy-1`) và địa chỉ IP (`mạng-nội-bộ-1`,
/// `địa-chỉ-1`). Cùng một tên máy, một địa chỉ thì cùng nhãn trên mọi tệp của một gói (dùng một bộ quét cho cả gói).
public struct DiagnosticRedactor: Sendable {
    public enum Kind: String, Sendable, Hashable, CaseIterable, Comparable {
        case apiKey, token, zoomNumber, email, homePath, hostName, ipAddress

        public static func < (lhs: Kind, rhs: Kind) -> Bool {
            allCases.firstIndex(of: lhs) ?? 0 < allCases.firstIndex(of: rhs) ?? 0
        }

        /// Tên hiện ở `TOM-TAT.md` và hộp xem trước.
        public var vietnameseName: String {
            switch self {
            case .apiKey: return "khoá API"
            case .token: return "mã đăng nhập"
            case .zoomNumber: return "số phòng Zoom"
            case .email: return "địa chỉ email"
            case .homePath: return "đường dẫn thư mục người dùng"
            case .hostName: return "tên máy"
            case .ipAddress: return "địa chỉ IP"
            }
        }
    }

    /// Số chỗ đã che theo loại, cộng dồn qua mọi lần ``redact(_:)``.
    public private(set) var counts: [Kind: Int] = [:]
    public var total: Int { counts.values.reduce(0, +) }

    private var hostNames: [String]
    private var hostLabels: [String: String] = [:]
    private var ipLabels: [String: String] = [:]
    private var privateIPCount = 0
    private var publicIPCount = 0

    /// `hostNames`: tên máy đã biết (tên máy tính, tên Bonjour, tên máy con) để thay bằng nhãn.
    public init(hostNames: [String] = []) {
        self.hostNames = hostNames.filter { $0.count >= 2 }.sorted { $0.count > $1.count }
    }

    /// Mọi dạng của tên máy cần che, từ các nguồn không hỏi mạng (tên máy tính, `LocalHostName`, `gethostname()`):
    /// tên gốc, tên bỏ đuôi `.local` hay `.localdomain`, tên có thêm `.local`, và phần trước dấu chấm đầu tiên.
    /// Cùng một máy có thể trả tên dài hay ngắn tuỳ lần (26/12), nên gộp hết để gói không lọt tên. Bỏ tên dưới 3 ký tự
    /// và tên chung như `localhost`; tên dài đứng trước để che tên dài trước tên ngắn nằm trong nó.
    public static func hostNameVariants(_ sources: [String?]) -> [String] {
        var names = Set<String>()
        for source in sources {
            guard let raw = source?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { continue }
            names.insert(raw)
            var bare = raw
            for suffix in [".localdomain", ".local", "."] where bare.lowercased().hasSuffix(suffix) {
                bare = String(bare.dropLast(suffix.count))
            }
            names.insert(bare)
            if !bare.contains(".") && !bare.contains(" ") { names.insert(bare + ".local") }
            if let first = bare.split(separator: ".").first { names.insert(String(first)) }
        }
        let generic: Set<String> = ["localhost", "localhost.local", "local", "mac", "macbook", "imac"]
        return names.filter { $0.count >= 3 && !generic.contains($0.lowercased()) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
    }

    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        return try? NSRegularExpression(pattern: pattern, options: options)
    }

    private static let jwt = regex(#"eyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}"#)
    private static let apiKey = regex(#"(?<![A-Za-z0-9])(?:sk-[A-Za-z0-9_-]{16,}|AIza[0-9A-Za-z_-]{20,})"#)
    private static let email = regex(#"[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}"#)
    private static let homePath = regex(#"(?:/Users|/home)/[^/\s"'<>:]+"#)
    private static let localHost = regex(
        #"(?<![A-Za-z0-9.-])[A-Za-z0-9][A-Za-z0-9-]*\.(?:local|localdomain)(?![A-Za-z0-9-])"#)
    private static let ipv4 = regex(#"(?<![0-9.])(?:[0-9]{1,3}\.){3}[0-9]{1,3}(?![0-9.])"#)
    private static let digits = regex(#"(?<![0-9])[0-9](?:[0-9 -]{7,14})[0-9](?![0-9])"#)

    /// Trả `text` đã che.
    public mutating func redact(_ text: String) -> String {
        var result = text
        result = replace(Self.jwt, in: result, kind: .token, with: .fixed("[đã che]"))
        result = replace(Self.apiKey, in: result, kind: .apiKey, with: .fixed("[đã che]"))
        result = replace(Self.email, in: result, kind: .email, with: .fixed("[email]"))
        result = replace(Self.homePath, in: result, kind: .homePath, with: .fixed("~"))
        result = replaceZoomNumbers(result)
        for name in hostNames {
            let pattern = "(?<![A-Za-z0-9-])\(NSRegularExpression.escapedPattern(for: name))(?![A-Za-z0-9-])"
            result = replace(Self.regex(pattern, [.caseInsensitive]), in: result, kind: .hostName, with: .host)
        }
        result = replace(Self.localHost, in: result, kind: .hostName, with: .host)
        result = replace(Self.ipv4, in: result, kind: .ipAddress, with: .ip)
        return result
    }

    // MARK: - Thay thế

    private enum Replacement {
        case fixed(String)
        case host
        case ip
    }

    private mutating func replace(
        _ regex: NSRegularExpression?, in text: String, kind: Kind, with replacement: Replacement
    ) -> String {
        guard let regex else { return text }
        let source = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: source.length))
        guard !matches.isEmpty else { return text }
        var output = ""
        var cursor = 0
        var hits = 0
        for match in matches {
            let found = source.substring(with: match.range)
            let label: String
            switch replacement {
            case .fixed(let fixed): label = fixed
            case .host: label = self.label(forHost: found)
            case .ip:
                guard Self.octets(found) != nil, found != "127.0.0.1", found != "0.0.0.0" else { continue }
                label = self.label(forIP: found)
            }
            output += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            output += label
            cursor = match.range.location + match.range.length
            hits += 1
        }
        guard hits > 0 else { return text }
        output += source.substring(from: cursor)
        counts[kind, default: 0] += hits
        return output
    }

    /// Số 9 đến 11 chữ số (có thể có dấu cách, gạch) mà trong 32 ký tự trước hay sau, cùng dòng, có chữ "zoom".
    private mutating func replaceZoomNumbers(_ text: String) -> String {
        guard let regex = Self.digits else { return text }
        let source = text as NSString
        let lower = text.lowercased() as NSString
        guard lower.range(of: "zoom").location != NSNotFound else { return text }
        var output = text as NSString
        var hits = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)).reversed() {
            let found = source.substring(with: match.range)
            let digitCount = found.filter(\.isNumber).count
            guard (9...11).contains(digitCount) else { continue }
            // Cửa sổ 32 ký tự hai bên, không vượt quá dòng chứa số.
            let line = source.lineRange(for: match.range)
            let start = max(line.location, match.range.location - 32)
            let end = min(line.location + line.length, match.range.location + match.range.length + 32)
            let window = lower.substring(with: NSRange(location: start, length: end - start))
            guard window.contains("zoom") else { continue }
            output = output.replacingCharacters(in: match.range, with: "[số phòng]") as NSString
            hits += 1
        }
        if hits > 0 { counts[.zoomNumber, default: 0] += hits }
        return output as String
    }

    private mutating func label(forHost name: String) -> String {
        let key = name.lowercased()
        if let label = hostLabels[key] { return label }
        let label = "máy-\(hostLabels.count + 1)"
        hostLabels[key] = label
        return label
    }

    private mutating func label(forIP address: String) -> String {
        if let label = ipLabels[address] { return label }
        let label: String
        if Self.isPrivate(address) {
            privateIPCount += 1
            label = "mạng-nội-bộ-\(privateIPCount)"
        } else {
            publicIPCount += 1
            label = "địa-chỉ-\(publicIPCount)"
        }
        ipLabels[address] = label
        return label
    }

    private static func octets(_ address: String) -> [Int]? {
        let parts = address.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return nil }
        return parts
    }

    private static func isPrivate(_ address: String) -> Bool {
        guard let parts = octets(address) else { return false }
        switch (parts[0], parts[1]) {
        case (10, _), (192, 168), (169, 254): return true
        case (172, 16...31): return true
        case (100, 64...127): return true
        default: return false
        }
    }
}

/// Lọc cấu hình theo danh sách cho phép (TR.9 mục 2.3): chỉ trường được khai tên mới vào gói chẩn đoán.
///
/// Đường dẫn trường viết bằng dấu chấm, phần tử mảng là `[]`, ví dụ `outputs.[].resolution`. Trường lá chỉ được giữ
/// khi đúng đường dẫn có trong danh sách; một đường dẫn trỏ vào đối tượng hay mảng thì giữ cả nhánh đó (dùng cho nhánh
/// chỉ có số, cờ). Đối tượng không còn trường nào thì bỏ.
public enum DiagnosticAllowlist {
    /// `value` là kết quả của `JSONSerialization`. Trả `nil` khi không còn gì.
    public static func filter(_ value: Any, allowed: Set<String>) -> Any? {
        filter(value, path: "", allowed: allowed)
    }

    private static func filter(_ value: Any, path: String, allowed: Set<String>) -> Any? {
        if !path.isEmpty, allowed.contains(path) { return value }
        if let object = value as? [String: Any] {
            var kept: [String: Any] = [:]
            for (key, child) in object {
                let childPath = path.isEmpty ? key : "\(path).\(key)"
                if let filtered = filter(child, path: childPath, allowed: allowed) { kept[key] = filtered }
            }
            return kept.isEmpty ? nil : kept
        }
        if let array = value as? [Any] {
            let childPath = path.isEmpty ? "[]" : "\(path).[]"
            let kept = array.compactMap { filter($0, path: childPath, allowed: allowed) }
            return kept.isEmpty ? nil : kept
        }
        return nil
    }

    /// Lọc một tệp JSON; hỏng thì `nil` (gói ghi "không đọc được", không chép nguyên tệp).
    public static func filter(json data: Data, allowed: Set<String>) -> Data? {
        guard let object = try? JSONSerialization.jsonObject(with: data),
            let filtered = filter(object, allowed: allowed)
        else { return nil }
        return try? JSONSerialization.data(withJSONObject: filtered, options: [.prettyPrinted, .sortedKeys])
    }
}
