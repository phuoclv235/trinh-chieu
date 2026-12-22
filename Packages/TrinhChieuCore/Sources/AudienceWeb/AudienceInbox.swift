import Foundation

/// Một lời nhắn của người dự (TI.1 PR 2). Chỉ ở bộ nhớ: không ghi đĩa, không vào nhật ký.
public struct AudienceMessage: Sendable, Hashable, Codable, Identifiable {
    public enum Kind: String, Sendable, Hashable, Codable, CaseIterable {
        /// Câu hỏi.
        case question
        /// Điều cảm tạ.
        case thanks
        /// Nan đề cầu nguyện.
        case prayer
    }

    public enum Status: String, Sendable, Hashable, Codable {
        case waiting, read, hidden
    }

    public var id: UUID
    public var kind: Kind
    /// Đã làm sạch, tối đa ``AudienceInbox/maxText`` ký tự, tối đa ``AudienceInbox/maxLines`` dòng.
    public var text: String
    /// Tên người gửi (không bắt buộc), tối đa ``AudienceInbox/maxName`` ký tự.
    public var name: String?
    public var receivedAt: Date
    public var status: Status
    /// Băm của địa chỉ, mã buổi và muối riêng của lần chạy; không bao giờ là địa chỉ thô.
    public var senderKey: String

    public init(
        id: UUID = UUID(), kind: Kind, text: String, name: String?, receivedAt: Date, status: Status = .waiting,
        senderKey: String
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.name = name
        self.receivedAt = receivedAt
        self.status = status
        self.senderKey = senderKey
    }
}

/// Hộp lời nhắn hội chúng (TI.1 mục 4). Không lời nhắn nào tự lên LED: người trực đọc, chép hoặc bỏ.
///
/// Không lọc nội dung tự động; chặn gửi dồn theo người gửi (nhịp 10 giây, 3 lần mỗi 5 phút, 15 lần mỗi buổi) và trần
/// số lời nhắn chờ. Người gửi bị chặn vẫn nhận "đã gửi" (không lưu), để không thúc họ thử cách khác.
public actor AudienceInbox {
    public struct Limits: Sendable, Hashable {
        public var maxWaiting: Int
        public var perSenderPer5Minutes: Int
        public var perSenderPerSession: Int
        public var minSecondsBetween: TimeInterval

        public init(
            maxWaiting: Int = 200, perSenderPer5Minutes: Int = 3, perSenderPerSession: Int = 15,
            minSecondsBetween: TimeInterval = 10
        ) {
            self.maxWaiting = max(maxWaiting, 1)
            self.perSenderPer5Minutes = max(perSenderPer5Minutes, 1)
            self.perSenderPerSession = max(perSenderPerSession, 1)
            self.minSecondsBetween = minSecondsBetween.isFinite ? max(minSecondsBetween, 0) : 10
        }
    }

    public enum SubmitResult: Sendable, Hashable {
        case accepted(UUID)
        /// Đang đóng nhận hoặc sai mã buổi (HTTP 403).
        case closed
        /// Gửi quá nhịp; thử lại sau chừng này giây (HTTP 429).
        case tooSoon(retryAfter: Int)
        /// Đã gửi đủ số lần của buổi (HTTP 429).
        case tooMany
        /// Hộp đầy (HTTP 503).
        case full
        /// Sai dạng (HTTP 400); kèm tên trường.
        case invalid(String)
    }

    public static let maxText = 500
    public static let maxName = 40
    public static let maxLines = 6
    public static let window: TimeInterval = 300
    /// Trần mọi lời nhắn giữ trong bộ nhớ (kể cả đã đọc, đã ẩn); vượt thì bỏ lời nhắn cũ nhất không còn chờ.
    public static let maxKept = 1_000

    public let limits: Limits
    private let now: @Sendable () -> Date
    private var sessionCode: String?
    private var salt = UUID().uuidString
    private var items: [AudienceMessage] = []
    private var history: [String: [Date]] = [:]
    private var sessionCounts: [String: Int] = [:]
    private var muted = Set<String>()
    private var watchers: [UUID: AsyncStream<Int>.Continuation] = [:]

    public init(limits: Limits = Limits(), now: @escaping @Sendable () -> Date = { Date() }) {
        self.limits = limits
        self.now = now
    }

    // MARK: - Mở, đóng

    /// Mở nhận lời nhắn với mã buổi (6 ký tự, đổi mỗi lần mở, nằm trong mã QR). Mở buổi mới thì khoá người gửi đổi
    /// (muối mới), nhịp và danh sách chặn làm lại; lời nhắn cũ giữ nguyên.
    public func open(sessionCode: String) {
        self.sessionCode = Self.normalizedCode(sessionCode)
        salt = UUID().uuidString
        history = [:]
        sessionCounts = [:]
        muted = []
    }

    public func close() {
        sessionCode = nil
    }

    public var isOpen: Bool { sessionCode != nil }

    /// Mã buổi ngẫu nhiên 6 ký tự (chữ hoa và số, bỏ ký tự dễ nhầm 0, O, 1, I).
    public static func randomCode() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var generator = SystemRandomNumberGenerator()
        return String((0..<6).map { _ in alphabet[Int.random(in: 0..<alphabet.count, using: &generator)] })
    }

    // MARK: - Nhận

    public func submit(kind: String, text: String, name: String?, code: String?, peerAddress: String) -> SubmitResult {
        guard let sessionCode, let code, Self.normalizedCode(code) == sessionCode else {
            return .closed
        }
        guard let kind = AudienceMessage.Kind(rawValue: kind) else {
            return .invalid("kind")
        }
        let cleaned = Self.cleanText(text)
        guard !cleaned.isEmpty else {
            return .invalid("text")
        }
        let cleanName = name.map(Self.cleanName).flatMap { $0.isEmpty ? nil : $0 }
        let key = senderKey(peerAddress)
        let time = now()

        if muted.contains(key) {
            return .accepted(UUID())
        }
        if let existing = items.first(where: {
            $0.senderKey == key && $0.status == .waiting && $0.kind == kind && $0.text == cleaned
        }) {
            return .accepted(existing.id)
        }
        if (sessionCounts[key] ?? 0) >= limits.perSenderPerSession {
            return .tooMany
        }
        let recent = (history[key] ?? []).filter { time.timeIntervalSince($0) < Self.window }
        if let last = recent.last, time.timeIntervalSince(last) < limits.minSecondsBetween {
            return .tooSoon(retryAfter: Self.seconds(limits.minSecondsBetween - time.timeIntervalSince(last)))
        }
        if recent.count >= limits.perSenderPer5Minutes, let oldest = recent.first {
            return .tooSoon(retryAfter: Self.seconds(Self.window - time.timeIntervalSince(oldest)))
        }
        guard waitingCount < limits.maxWaiting else {
            return .full
        }
        let message = AudienceMessage(kind: kind, text: cleaned, name: cleanName, receivedAt: time, senderKey: key)
        items.append(message)
        history[key] = recent + [time]
        sessionCounts[key, default: 0] += 1
        trim()
        notify()
        return .accepted(message.id)
    }

    // MARK: - Màn điều khiển

    /// Mọi lời nhắn, cũ trước.
    public func messages() -> [AudienceMessage] {
        items
    }

    public var waitingCount: Int {
        items.reduce(0) { $0 + ($1.status == .waiting ? 1 : 0) }
    }

    public func setStatus(_ status: AudienceMessage.Status, id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].status != status else {
            return
        }
        items[index].status = status
        notify()
    }

    /// Ẩn mọi lời nhắn chờ của người gửi lời nhắn này và chặn họ tới hết buổi.
    public func muteSender(of id: UUID) {
        guard let key = items.first(where: { $0.id == id })?.senderKey else {
            return
        }
        muted.insert(key)
        for index in items.indices where items[index].senderKey == key && items[index].status == .waiting {
            items[index].status = .hidden
        }
        notify()
    }

    public func clear() {
        items = []
        notify()
    }

    /// Số lời nhắn đang chờ mỗi khi đổi (giá trị hiện tại gửi ngay khi nghe).
    public var updates: AsyncStream<Int> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Int>.makeStream(bufferingPolicy: .bufferingNewest(1))
        continuation.yield(waitingCount)
        watchers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeWatcher(id) }
        }
        return stream
    }

    // MARK: - Bên trong

    private func removeWatcher(_ id: UUID) {
        watchers.removeValue(forKey: id)
    }

    private func notify() {
        let count = waitingCount
        for continuation in watchers.values {
            continuation.yield(count)
        }
    }

    private func trim() {
        guard items.count > Self.maxKept else { return }
        var excess = items.count - Self.maxKept
        items.removeAll { message in
            guard excess > 0, message.status != .waiting else { return false }
            excess -= 1
            return true
        }
    }

    /// Khoá người gửi: FNV-1a 64 của muối riêng lần mở, mã buổi và địa chỉ. Không đảo ngược ra địa chỉ.
    func senderKey(_ address: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in (salt + "|" + (sessionCode ?? "") + "|" + Self.canonicalAddress(address)).utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return "s" + String(hash, radix: 16)
    }

    /// Một máy một dạng địa chỉ: bỏ vùng (`%en0`), bỏ tiền tố IPv4 trong IPv6 (`::ffff:`), viết thường. Không thế thì
    /// một điện thoại đổi qua lại hai dạng sẽ được tính là hai người gửi và vượt nhịp chặn gửi dồn.
    static func canonicalAddress(_ address: String) -> String {
        var text = address.trimmingCharacters(in: .whitespaces).lowercased()
        if let zone = text.firstIndex(of: "%") {
            text = String(text[..<zone])
        }
        if text.hasPrefix("::ffff:"), text.dropFirst(7).contains(".") {
            text = String(text.dropFirst(7))
        }
        return text
    }

    static func seconds(_ interval: TimeInterval) -> Int {
        max(1, Int(interval.rounded(.up)))
    }

    static func normalizedCode(_ code: String) -> String {
        String(code.trimmingCharacters(in: .whitespaces).uppercased().prefix(16))
    }

    /// NFC; bỏ ký tự điều khiển (trừ xuống dòng) và ký tự định dạng (đổi hướng chữ, ký tự ẩn); gộp khoảng trắng; tối đa
    /// 6 dòng (dòng thừa nối vào dòng cuối); tối đa 500 ký tự.
    static func cleanText(_ raw: String) -> String {
        let lines = String(raw.prefix(maxText * 4)).precomposedStringWithCanonicalMapping
            .split(whereSeparator: \.isNewline)
            .map { cleanLine(String($0)) }
            .filter { !$0.isEmpty }
        var kept = Array(lines.prefix(maxLines))
        if lines.count > maxLines, !kept.isEmpty {
            kept[kept.count - 1] += " " + lines[maxLines...].joined(separator: " ")
        }
        return String(kept.joined(separator: "\n").prefix(maxText))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func cleanName(_ raw: String) -> String {
        String(cleanLine(String(raw.prefix(maxName * 4)).precomposedStringWithCanonicalMapping).prefix(maxName))
            .trimmingCharacters(in: .whitespaces)
    }

    static func cleanLine(_ line: String) -> String {
        var scalars = String.UnicodeScalarView()
        var lastWasSpace = true
        for scalar in line.unicodeScalars {
            if scalar == "\t" {
                if !lastWasSpace { scalars.append(" ") }
                lastWasSpace = true
                continue
            }
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .unassigned, .privateUse, .surrogate:
                continue
            case .spaceSeparator:
                if !lastWasSpace { scalars.append(" ") }
                lastWasSpace = true
            default:
                scalars.append(scalar)
                lastWasSpace = scalar.properties.isWhitespace
            }
        }
        return String(scalars).trimmingCharacters(in: .whitespaces)
    }
}
