import Foundation

/// Một giá trị trong sổ, khoá viết tường minh: `{fixtureID, head, attribute, level | color}`.
public struct JournalValue: Sendable, Hashable, Codable {
    public var fixtureID: UUID
    public var head: Int?
    public var attribute: String
    public var level: Double?
    public var color: LightColor?

    init(key: AttributeKey, value: LightValue) {
        fixtureID = key.fixtureID
        head = key.head
        attribute = key.attribute.rawValue
        switch value {
        case .level(let level): self.level = level
        case .color(let color): self.color = color
        }
    }

    var pair: (AttributeKey, LightValue)? {
        let key = AttributeKey(fixtureID: fixtureID, head: head, attribute: LightAttribute(rawValue: attribute))
        if let color { return (key, .color(color.sanitized)) }
        if let level, level.isFinite { return (key, .level(unitClamp(level))) }
        return nil
    }
}

/// Một cảnh trong sổ: giá trị đã tính (gộp kế thừa và của chính cảnh), không chỉ mã cảnh.
public struct JournalScene: Sendable, Hashable, Codable {
    public var sceneID: UUID
    public var name: String
    public var values: [JournalValue]

    public init(sceneID: UUID, name: String, values: [AttributeKey: LightValue]) {
        self.sceneID = sceneID
        self.name = name
        self.values = values.map { JournalValue(key: $0.key, value: $0.value) }.sorted { lhs, rhs in
            (lhs.fixtureID.uuidString, lhs.head ?? -1, lhs.attribute)
                < (rhs.fixtureID.uuidString, rhs.head ?? -1, rhs.attribute)
        }
    }

    public var dictionary: [AttributeKey: LightValue] {
        var result: [AttributeKey: LightValue] = [:]
        for value in values {
            if let (key, light) = value.pair { result[key] = light }
        }
        return result
    }
}

/// Sổ trạng thái đèn `Journal/lighting.json` (TL.3 mục 7.2). Không ghi cảnh nền cũ đang bị thay, bản xem thử, mốc
/// thời gian phát.
public struct LightingJournalEntry: Sendable, Hashable, Codable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var savedAt: Date
    public var rigID: UUID?
    public var base: JournalScene?
    /// Chỉ lượt chưa nhả.
    public var overlays: [JournalScene]
    public var grandMaster: Double
    public var blackout: Bool

    public init(
        savedAt: Date, rigID: UUID?, base: JournalScene?, overlays: [JournalScene], grandMaster: Double,
        blackout: Bool
    ) {
        schemaVersion = Self.currentSchemaVersion
        self.savedAt = savedAt
        self.rigID = rigID
        self.base = base
        self.overlays = overlays
        self.grandMaster = grandMaster
        self.blackout = blackout
    }

    /// Ghi chép trạng thái phát hiện tại.
    public init(playback: LightingPlayback, rigID: UUID?, savedAt: Date) {
        self.init(
            savedAt: savedAt, rigID: rigID,
            base: playback.base.map { JournalScene(sceneID: $0.sceneID, name: $0.name, values: $0.values) },
            overlays: playback.overlays.filter { !$0.isReleasing }.map {
                JournalScene(sceneID: $0.sceneID, name: $0.name, values: $0.values)
            }, grandMaster: playback.grandMaster, blackout: playback.isBlackout)
    }

    /// Phần dùng để so "đã đổi chưa" (bỏ `savedAt`).
    var content: LightingJournalEntry {
        var copy = self
        copy.savedAt = Date(timeIntervalSince1970: 0)
        return copy
    }

    public var isEmpty: Bool { base == nil && overlays.isEmpty && !blackout }

    static func encode(_ entry: LightingJournalEntry) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(entry)
    }

    static func decode(_ data: Data) -> LightingJournalEntry? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let entry = try? decoder.decode(LightingJournalEntry.self, from: data),
            entry.schemaVersion <= currentSchemaVersion, entry.grandMaster.isFinite
        else { return nil }
        return entry
    }
}

/// Ghi sổ đèn cho bộ điều phối.
public protocol LightingJournaling: Sendable {
    /// Trả về ngay; các lần gọi trong `coalesceInterval` gộp thành một lần ghi.
    func record(_ entry: LightingJournalEntry)
    /// Ghi ngay bản đang chờ (khi thoát).
    func flush()
    /// Bản mới nhất đọc được (`lighting.json`, hỏng thì `lighting.prev.json`).
    func read() -> LightingJournalEntry?
}

/// Sổ đèn trên đĩa (theo mẫu `ShowJournal` nhưng không dùng chung mã để `Lighting` chỉ phụ thuộc Foundation). Ghi
/// nguyên tử trên hàng đợi nền; giữ bản trước ở `lighting.prev.json`; lỗi ghi nuốt và báo qua `warnings`.
public final class LightingJournal: LightingJournaling, @unchecked Sendable {
    public static let coalesceInterval = 0.5

    private let file: URL
    private let previous: URL
    private let queue = DispatchQueue(label: "trinhchieu.lighting.journal", qos: .utility)
    private let lock = NSLock()
    private var pending: LightingJournalEntry?
    private var scheduled = false
    private var issues: [String] = []
    private var writes = 0

    /// - Parameter directory: thư mục `Journal/` (cùng chỗ với `show.json`).
    public init(directory: URL) {
        file = directory.appendingPathComponent("lighting.json")
        previous = directory.appendingPathComponent("lighting.prev.json")
    }

    /// Lỗi ghi gần nhất (tối đa 10).
    public var warnings: [String] {
        lock.lock()
        defer { lock.unlock() }
        return issues
    }

    /// Số lần đã ghi ra đĩa (cho test).
    public var writeCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return writes
    }

    public func record(_ entry: LightingJournalEntry) {
        lock.lock()
        pending = entry
        let needsSchedule = !scheduled
        scheduled = true
        lock.unlock()
        guard needsSchedule else { return }
        queue.asyncAfter(deadline: .now() + Self.coalesceInterval) { [weak self] in self?.writePending() }
    }

    public func flush() {
        queue.sync { writePending() }
    }

    public func read() -> LightingJournalEntry? {
        for url in [file, previous] {
            if let data = FileManager.default.contents(atPath: url.path), let entry = LightingJournalEntry.decode(data)
            {
                return entry
            }
        }
        return nil
    }

    /// Chỉ chạy trên `queue`.
    private func writePending() {
        lock.lock()
        let entry = pending
        pending = nil
        scheduled = false
        lock.unlock()
        guard let entry else { return }
        do {
            let data = try LightingJournalEntry.encode(entry)
            let manager = FileManager.default
            try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let old = manager.contents(atPath: file.path), LightingJournalEntry.decode(old) != nil {
                try old.write(to: previous, options: .atomic)
            }
            try data.write(to: file, options: .atomic)
            lock.lock()
            writes += 1
            lock.unlock()
        } catch {
            lock.lock()
            issues.append(LightingUIText.s("Không ghi được sổ đèn: %@", "\(error.localizedDescription)"))
            if issues.count > 10 { issues.removeFirst(issues.count - 10) }
            lock.unlock()
        }
    }
}

/// Quyết định khi mở lại (TL.3 mục 7.3).
public enum LightingRecovery {
    /// Sổ dưới ngần này thì tự gửi lại.
    public static let maxAge: TimeInterval = 12 * 3_600
    /// Sổ ghi "ở tương lai" quá ngần này (đồng hồ máy bị chỉnh) thì không tự gửi.
    public static let futureTolerance: TimeInterval = 5 * 60

    /// Cách khôi phục khi mở.
    public enum Policy: Sendable, Hashable {
        /// Sổ mới (dưới 12 giờ) thì tự gửi lại; cũ thì mời.
        case automatic
        /// Luôn chỉ mời (bật lại công tắc sau khi bạn tự tắt, đổi thư viện).
        case offerOnly
    }

    public enum Decision: Sendable, Hashable {
        case restore(LightingPlayback)
        /// Chỉ mời chạy lại, kèm tên cảnh nền.
        case offer(name: String)
        case nothing
    }

    public static func decide(
        entry: LightingJournalEntry?, now: Date, clock: Double, policy: Policy = .automatic
    ) -> Decision {
        guard let entry, !entry.isEmpty else { return .nothing }
        let age = now.timeIntervalSince(entry.savedAt)
        guard policy == .automatic, age < maxAge, age > -futureTolerance else {
            return .offer(name: entry.base?.name ?? entry.overlays.first?.name ?? LightingUIText.t("Tắt đèn"))
        }
        return .restore(playback(entry, at: clock, fade: 0))
    }

    /// Trạng thái phát dựng từ sổ: mọi lượt bắt đầu lúc `clock` với quãng mờ `fade`.
    public static func playback(_ entry: LightingJournalEntry, at clock: Double, fade: Double) -> LightingPlayback {
        var playback = LightingPlayback(grandMaster: unitClamp(entry.grandMaster))
        if let base = entry.base {
            playback.base = RunningScene(
                sceneID: base.sceneID, name: base.name, own: base.dictionary, startedAt: clock, fadeIn: fade)
        }
        playback.overlays = entry.overlays.prefix(LightingPlayback.maxOverlays).map {
            RunningScene(sceneID: $0.sceneID, name: $0.name, own: $0.dictionary, startedAt: clock, fadeIn: fade)
        }
        if entry.blackout { playback.blackout = BlackoutRun(startedAt: clock, fadeIn: fade) }
        return playback
    }
}
