import Foundation

/// Một sự kiện của phòng phụ trong buổi nhóm (TM.18, mục 3.4). Không có trường nào chứa địa chỉ mạng.
public struct NodeJournalEntry: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Hashable, Codable, CaseIterable {
        case connected
        case lost
        case restored
        case weak
        case weakEnded
        case videoLevel
        case playoutChanged
        case audioLost
        case audioRestored
        case holdingShown
        case mediaMissing
        case readinessFailed
    }

    public var at: Date
    public var node: NodeID
    public var kind: Kind
    /// Kéo dài bao lâu (`restored`, `weakEnded`, `audioRestored`, và `weak` khi đã hết).
    public var seconds: Int?
    /// Số hay khoá ngắn: chiều cao hình, độ trễ phát, số media, dòng kiểm tra bị Lỗi.
    public var value: String?

    public init(at: Date, node: NodeID, kind: Kind, seconds: Int? = nil, value: String? = nil) {
        self.at = at
        self.node = node
        self.kind = kind
        self.seconds = seconds
        self.value = value
    }
}

/// Ảnh chụp tình trạng các máy con đường xa tại một nhịp, đủ để ``NodeServiceJournal`` so với nhịp trước. Máy nội bộ không
/// có mặt ở đây.
public struct NodeStatusSnapshot: Sendable, Equatable {
    public struct Node: Sendable, Equatable {
        /// Luồng sự kiện đang mở và nghe được máy con.
        public var online: Bool
        public var lastHeard: Date?
        public var weak = false
        public var videoHeight: Int?
        public var playoutMs: Int?
        /// Đáng lẽ có tiếng chương trình mà máy con báo không phát được, quá ân hạn.
        public var audioMissing = false
        public var holding = false
        /// Số giây mất liên lạc thì máy con hiện Trang chờ (cài đặt máy chủ), để ghi đúng giờ.
        public var holdingAfter: Int?
        public var missingMedia = 0

        public init(online: Bool, lastHeard: Date? = nil) {
            self.online = online
            self.lastHeard = lastHeard
        }
    }

    public var live: Bool
    public var nodes: [NodeID: Node]

    public init(live: Bool = false, nodes: [NodeID: Node] = [:]) {
        self.live = live
        self.nodes = nodes
    }

    /// `playouts`: độ trễ phát (mili giây) máy chủ đang đặt; `holding`: Trang chờ đang đặt.
    public init(
        live: Bool, statuses: [NodeStatus], playouts: [NodeID: Int] = [:], holding: NodeHoldingPage = .none, now: Date
    ) {
        self.live = live
        nodes = [:]
        for status in statuses where status.link == .far {
            var node = Node(online: status.connected && status.health != .offline, lastHeard: status.lastHeard)
            node.weak = status.linkGrade == .weak
            node.videoHeight = status.report?.presenting?.video
            node.playoutMs = playouts[status.nodeID]
            node.audioMissing =
                status.programAudioMissingSince.map {
                    now.timeIntervalSince($0) >= NodeWarningGate.programAudioGrace
                } ?? false
            node.holding = status.report?.holding == true
            node.holdingAfter = holding.isActive ? holding.afterSeconds : nil
            node.missingMedia = status.missingMediaCount
            nodes[status.nodeID] = node
        }
    }
}

/// Nhật ký phòng phụ của một buổi nhóm (TM.18): từ lúc bật LIVE tới khi LIVE tắt đủ ``endAfter`` giây. Sự kiện sinh ra từ so
/// sánh hai ảnh chụp tình trạng liên tiếp, không rải lệnh ghi khắp nơi. Thuần; ``NodeServiceJournalBook`` giữ nhiều buổi, tầng
/// ứng dụng lưu.
public struct NodeServiceJournal: Sendable, Hashable, Codable {
    public static let maxEntries = 500
    /// LIVE tắt liên tục chừng này giây là hết buổi.
    public static let endAfter: TimeInterval = 600
    /// Đường yếu, tốt lại, yếu lại trong chừng này giây chỉ là một lần.
    public static let mergeWithin: TimeInterval = 5
    static let maxNodes = 16

    /// Những gì đã ghi về một máy con, để lần xét sau biết cái gì mới. Lưu cùng nhật ký nên máy chủ mở lại giữa buổi vẫn ghi
    /// tiếp đúng.
    struct State: Sendable, Hashable, Codable {
        var online = false
        var lostAt: Date?
        var weakAt: Date?
        var audioLostAt: Date?
        var video: Int?
        var playout: Int?
        var mediaMissing = false
        var holdingNoted = false
    }

    public private(set) var startedAt: Date
    /// Lúc tắt LIVE lần cuối; `nil` khi buổi còn đang chạy.
    public private(set) var endedAt: Date?
    public private(set) var entries: [NodeJournalEntry] = []
    /// Lần cuối thấy LIVE bật.
    private(set) var lastLiveAt: Date
    private(set) var states: [NodeID: State] = [:]

    public init(startedAt: Date) {
        self.startedAt = startedAt
        lastLiveAt = startedAt
    }

    private enum CodingKeys: String, CodingKey {
        case startedAt
        case endedAt
        case entries
        case lastLiveAt
        case states
    }

    private struct LenientEntry: Decodable {
        var value: NodeJournalEntry?

        init(from decoder: any Decoder) throws {
            value = try? NodeJournalEntry(from: decoder)
        }
    }

    /// Mục hỏng hay loại lạ chỉ mất mục đó; quá trần thì giữ các mục mới nhất.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        endedAt = (try? container.decodeIfPresent(Date.self, forKey: .endedAt)) ?? nil
        let list = ((try? container.decodeIfPresent([LenientEntry].self, forKey: .entries)) ?? nil) ?? []
        entries = Array(list.compactMap(\.value).suffix(Self.maxEntries))
        lastLiveAt = ((try? container.decodeIfPresent(Date.self, forKey: .lastLiveAt)) ?? nil) ?? startedAt
        states = ((try? container.decodeIfPresent([NodeID: State].self, forKey: .states)) ?? nil) ?? [:]
    }

    // MARK: - Ghi

    /// So hai ảnh chụp liền nhau, thêm các sự kiện mới. Buổi đã kết thúc thì không ghi gì.
    public mutating func observe(previous: NodeStatusSnapshot, current: NodeStatusSnapshot, now: Date) {
        guard endedAt == nil else {
            return
        }
        if current.live {
            lastLiveAt = max(lastLiveAt, now)
        } else if now.timeIntervalSince(lastLiveAt) >= Self.endAfter {
            endedAt = lastLiveAt
            return
        }
        for id in current.nodes.keys.sorted() {
            guard let node = current.nodes[id], states[id] != nil || states.count < Self.maxNodes else {
                continue
            }
            observe(id, node, lastHeard: node.lastHeard ?? previous.nodes[id]?.lastHeard, now: now)
        }
    }

    private mutating func observe(_ id: NodeID, _ node: NodeStatusSnapshot.Node, lastHeard: Date?, now: Date) {
        // Máy con chưa nối lần nào trong buổi thì chưa có gì để ghi.
        guard node.online || states[id] != nil else {
            return
        }
        var state = states[id] ?? State()
        guard node.online else {
            if state.online {
                state.online = false
                let at = min(max(lastHeard ?? now, startedAt), now)
                state.lostAt = at
                state.holdingNoted = false
                if let weakAt = state.weakAt {
                    closeWeak(id, since: weakAt, seconds: Self.seconds(from: weakAt, to: at))
                    state.weakAt = nil
                }
                // Mất cả đường thì tiếng mất theo: một mục là đủ, nối lại thì xét tiếng từ đầu.
                state.audioLostAt = nil
                append(NodeJournalEntry(at: at, node: id, kind: .lost))
            }
            states[id] = state
            return
        }
        if !state.online {
            state.online = true
            if let lostAt = state.lostAt {
                append(
                    NodeJournalEntry(
                        at: now, node: id, kind: .restored, seconds: Self.seconds(from: lostAt, to: now)))
            } else {
                append(NodeJournalEntry(at: now, node: id, kind: .connected))
            }
        }
        if node.holding, !state.holdingNoted {
            state.holdingNoted = true
            // Lúc máy con hiện Trang chờ thì máy chủ không nghe được nó: tính giờ từ lúc mất.
            let at = state.lostAt.flatMap { lost in node.holdingAfter.map { lost.addingTimeInterval(Double($0)) } }
            append(NodeJournalEntry(at: min(at ?? now, now), node: id, kind: .holdingShown))
        }
        if node.weak, state.weakAt == nil {
            state.weakAt = openWeak(id, now: now)
        } else if !node.weak, let weakAt = state.weakAt {
            state.weakAt = nil
            let seconds = Self.seconds(from: weakAt, to: now)
            closeWeak(id, since: weakAt, seconds: seconds)
            if TimeInterval(seconds) >= Self.mergeWithin {
                append(NodeJournalEntry(at: now, node: id, kind: .weakEnded, seconds: seconds))
            }
        }
        if let height = node.videoHeight, height != state.video {
            // Mức đầu tiên là mốc so, không phải thay đổi.
            if state.video != nil {
                append(NodeJournalEntry(at: now, node: id, kind: .videoLevel, value: String(height)))
            }
            state.video = height
        }
        if let playout = node.playoutMs, playout != state.playout {
            if state.playout != nil {
                append(NodeJournalEntry(at: now, node: id, kind: .playoutChanged, value: String(playout)))
            }
            state.playout = playout
        }
        if node.audioMissing, state.audioLostAt == nil {
            state.audioLostAt = now
            append(NodeJournalEntry(at: now, node: id, kind: .audioLost))
        } else if !node.audioMissing, let since = state.audioLostAt {
            state.audioLostAt = nil
            append(
                NodeJournalEntry(
                    at: now, node: id, kind: .audioRestored, seconds: Self.seconds(from: since, to: now)))
        }
        if (node.missingMedia > 0) != state.mediaMissing {
            state.mediaMissing = node.missingMedia > 0
            if state.mediaMissing {
                append(NodeJournalEntry(at: now, node: id, kind: .mediaMissing, value: String(node.missingMedia)))
            }
        }
        states[id] = state
    }

    /// Ghi các dòng Lỗi của Kiểm tra trước buổi nhóm.
    public mutating func note(readiness findings: [NodeReadinessFinding], node: NodeID, now: Date) {
        guard endedAt == nil else {
            return
        }
        for finding in findings where finding.level == .error {
            append(NodeJournalEntry(at: now, node: node, kind: .readinessFailed, value: finding.check.rawValue))
        }
    }

    private static func seconds(from start: Date, to end: Date) -> Int {
        let value = end.timeIntervalSince(start)
        return value.isFinite ? Int(min(max(value, 0), 604_800).rounded()) : 0
    }

    /// Mở một đợt đường yếu; vừa hết đợt trước dưới ``mergeWithin`` giây thì mở tiếp đợt đó. Trả lúc bắt đầu của đợt.
    private mutating func openWeak(_ id: NodeID, now: Date) -> Date {
        if let start = entries.lastIndex(where: { $0.node == id && $0.kind == .weak }),
            let length = entries[start].seconds,
            now.timeIntervalSince(entries[start].at) - TimeInterval(length) < Self.mergeWithin,
            !entries[start...].contains(where: { $0.node == id && $0.kind == .lost })
        {
            entries[start].seconds = nil
            let since = entries[start].at
            entries.removeAll { $0.node == id && $0.kind == .weakEnded && $0.at >= since }
            return since
        }
        append(NodeJournalEntry(at: now, node: id, kind: .weak))
        return now
    }

    private mutating func closeWeak(_ id: NodeID, since: Date, seconds: Int) {
        if let index = entries.lastIndex(where: { $0.node == id && $0.kind == .weak && $0.at == since }) {
            entries[index].seconds = seconds
        }
    }

    private mutating func append(_ entry: NodeJournalEntry) {
        entries.append(entry)
        guard entries.count > Self.maxEntries else {
            return
        }
        // Đầy: hình lên xuống liền nhau của một máy chỉ giữ mức cuối, vẫn quá thì bỏ mục cũ nhất.
        var merged: [NodeJournalEntry] = []
        for entry in entries {
            if entry.kind == .videoLevel, let last = merged.last, last.kind == .videoLevel, last.node == entry.node {
                merged[merged.count - 1] = entry
            } else {
                merged.append(entry)
            }
        }
        entries = Array(merged.suffix(Self.maxEntries))
    }

    // MARK: - Đọc

    /// Văn bản tiếng Việt để đọc hay chép đi, một dòng một sự kiện theo giờ. Không có địa chỉ mạng, kể cả khi tên máy con
    /// có chứa.
    public func text(names: [NodeID: String], timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.dateComponents([.day, .month, .year], from: startedAt)
        var lines = [
            "Nhật ký phòng phụ, buổi nhóm ngày \(day.day ?? 0)/\(day.month ?? 0)/\(day.year ?? 0), từ "
                + NodeHostText.clockTime(startedAt, timeZone: timeZone)
                + (endedAt.map { " đến " + NodeHostText.clockTime($0, timeZone: timeZone) } ?? "")
        ]
        let sorted = entries.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }
        for (_, entry) in sorted {
            let name = names[entry.node].map(Self.withoutAddresses) ?? "Máy con"
            lines.append(
                NodeHostText.clockTime(entry.at, timeZone: timeZone) + " \(name): " + Self.describe(entry))
        }
        if entries.isEmpty {
            lines.append("Không có sự kiện nào.")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func describe(_ entry: NodeJournalEntry) -> String {
        let length = entry.seconds.map(NodeHostText.span)
        let number = entry.value.flatMap(Int.init)
        switch entry.kind {
        case .connected:
            return "đã nối"
        case .lost:
            return "mất liên lạc"
        case .restored:
            return "nối lại" + (length.map { " sau \($0)" } ?? "")
        case .weak:
            return "đường yếu" + (length.map { " \($0)" } ?? "")
        case .weakEnded:
            return "đường tốt lại" + (length.map { " sau \($0)" } ?? "")
        case .videoLevel:
            return "hình đổi sang " + (number.map { "\($0)p" } ?? "mức khác")
        case .playoutChanged:
            return "độ trễ phát đổi thành " + (number.map { "\($0) ms" } ?? "mức khác")
        case .audioLost:
            return "mất tiếng chương trình"
        case .audioRestored:
            return "có lại tiếng chương trình" + (length.map { " sau \($0)" } ?? "")
        case .holdingShown:
            return "hiện Trang chờ"
        case .mediaMissing:
            return "còn thiếu " + (number.map { "\($0) media" } ?? "media")
        case .readinessFailed:
            let check = entry.value.flatMap(NodeReadinessFinding.Check.init(rawValue:))
            return "kiểm tra báo Lỗi" + (check.map { " ở dòng " + NodeHostText.readinessTitle($0) } ?? "")
        }
    }

    /// Bỏ các từ trông như địa chỉ mạng khỏi tên máy con (người dùng có thể đặt tên bằng địa chỉ).
    static func withoutAddresses(_ name: String) -> String {
        let words = name.split(whereSeparator: \.isWhitespace).map { word -> String in
            let text = String(word)
            let dots = text.split(separator: ".", omittingEmptySubsequences: false)
            let numeric = dots.count >= 4 && dots.filter { $0.contains(where: \.isNumber) }.count >= 4
            let colons = text.filter { $0 == ":" }.count
            return numeric || colons >= 2 ? "…" : text
        }
        let cleaned = words.joined(separator: " ")
        return cleaned.isEmpty ? "Máy con" : cleaned
    }
}

/// Các buổi gần nhất (TM.18): mở buổi khi LIVE bật và có máy con đường xa đã ghép, nuôi buổi đang mở, giữ tối đa
/// ``maxServices`` buổi. Thuần.
public struct NodeServiceJournalBook: Sendable, Equatable, Codable {
    public static let maxServices = 10

    /// Cũ trước, mới sau.
    public private(set) var services: [NodeServiceJournal] = []
    private var previous = NodeStatusSnapshot()

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case services
    }

    private struct Lenient: Decodable {
        var value: NodeServiceJournal?

        init(from decoder: any Decoder) throws {
            value = try? NodeServiceJournal(from: decoder)
        }
    }

    /// Buổi hỏng chỉ mất buổi đó.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let list = try container.decode([Lenient].self, forKey: .services)
        services = Array(list.compactMap(\.value).suffix(Self.maxServices))
    }

    /// Buổi đang ghi.
    public var current: NodeServiceJournal? {
        services.last.flatMap { $0.endedAt == nil ? $0 : nil }
    }

    /// Một nhịp. Trả `true` khi có gì đáng lưu (thêm mục, mở hay kết thúc buổi).
    @discardableResult
    public mutating func observe(_ snapshot: NodeStatusSnapshot, now: Date) -> Bool {
        defer { previous = snapshot }
        var changed = false
        if let index = services.indices.last, services[index].endedAt == nil {
            let before = services[index]
            // Máy chủ tắt giữa buổi rồi mở lại quá lâu sau: buổi cũ kết thúc ở lúc LIVE cuối, không tính tiếp.
            var seen = snapshot
            if now.timeIntervalSince(before.lastLiveAt) >= NodeServiceJournal.endAfter {
                seen.live = false
            }
            services[index].observe(previous: previous, current: seen, now: now)
            changed = services[index].entries != before.entries || services[index].endedAt != nil
        }
        if current == nil, snapshot.live, !snapshot.nodes.isEmpty {
            var service = NodeServiceJournal(startedAt: now)
            service.observe(previous: previous, current: snapshot, now: now)
            services.append(service)
            services.removeFirst(max(services.count - Self.maxServices, 0))
            changed = true
        }
        return changed
    }

    /// Ghi dòng Lỗi của Kiểm tra vào buổi đang mở (kiểm tra trước khi bật LIVE thì chưa có buổi: không ghi).
    @discardableResult
    public mutating func note(readiness findings: [NodeReadinessFinding], node: NodeID, now: Date) -> Bool {
        guard current != nil, let index = services.indices.last else {
            return false
        }
        let count = services[index].entries.count
        services[index].note(readiness: findings, node: node, now: now)
        return services[index].entries.count != count
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.services == rhs.services
    }
}

/// Đọc, ghi ``NodeServiceJournalBook`` ra một tệp JSON (TM.18). Gọi ở hàng đợi nền. Ghi tệp tạm rồi đổi tên; lỗi chỉ trả về,
/// không ném ra ngoài: nhật ký hỏng hay đĩa đầy không được ảnh hưởng buổi nhóm.
public enum NodeServiceJournalStore {
    public static let fileName = "nhat-ky-phong-phu.json"
    /// Tệp lớn hơn chừng này byte là hỏng (10 buổi đầy mục dưới 2 MB).
    static let maxBytes = 8 * 1024 * 1024

    public enum LoadResult: Sendable, Equatable {
        case loaded(NodeServiceJournalBook)
        /// Chưa có tệp.
        case none
        /// Tệp hỏng: bỏ, bắt đầu sổ mới.
        case broken
    }

    public static func load(_ url: URL) -> LoadResult {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .none
        }
        guard let data = try? Data(contentsOf: url), data.count <= maxBytes,
            let book = try? JSONDecoder().decode(NodeServiceJournalBook.self, from: data)
        else {
            return .broken
        }
        return .loaded(book)
    }

    /// `false` khi không ghi được (đĩa đầy, không có quyền).
    public static func save(_ book: NodeServiceJournalBook, to url: URL) -> Bool {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(book) else {
            return false
        }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            // `.atomic` ghi tệp tạm cạnh đó rồi đổi tên.
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
