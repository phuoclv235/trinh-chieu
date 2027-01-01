import CoreModel
import Foundation

/// Cài đặt Bản sao lưu chương trình (TS.4): tự xuất gói mang đi của chương trình sắp tới theo lịch tuần.
public struct BundleBackupSettings: Sendable, Hashable, Codable {
    public static let defaultTime = "20:00"
    public static let keepRange: ClosedRange<Int> = 1...52
    public static let idleRange: ClosedRange<Int> = 1...240

    public var enabled = false
    /// 1 = Chúa Nhật … 7 = thứ Bảy (như `Calendar`).
    public var weekday = 7
    /// `HH:mm` giờ máy.
    public var time = BundleBackupSettings.defaultTime
    /// Số bản giữ lại, kẹp ``keepRange``.
    public var keep = 4
    /// Rảnh bấy nhiêu phút mới xuất lại khi chương trình đổi sau lịch.
    public var idleMinutes = 10

    public init() {}

    public init(enabled: Bool, weekday: Int = 7, time: String = defaultTime, keep: Int = 4, idleMinutes: Int = 10) {
        self.enabled = enabled
        self.weekday = weekday
        self.time = time
        self.keep = keep
        self.idleMinutes = idleMinutes
        normalize()
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, weekday, time, keep, idleMinutes
    }

    /// Khoan dung: thiếu khoá dùng mặc định, giá trị ngoài dải kẹp lại, giờ sai dạng về ``defaultTime``.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? container.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        weekday = (try? container.decodeIfPresent(Int.self, forKey: .weekday)) ?? 7
        time = (try? container.decodeIfPresent(String.self, forKey: .time)) ?? Self.defaultTime
        keep = (try? container.decodeIfPresent(Int.self, forKey: .keep)) ?? 4
        idleMinutes = (try? container.decodeIfPresent(Int.self, forKey: .idleMinutes)) ?? 10
        normalize()
    }

    private mutating func normalize() {
        weekday = min(max(weekday, 1), 7)
        keep = min(max(keep, Self.keepRange.lowerBound), Self.keepRange.upperBound)
        idleMinutes = min(max(idleMinutes, Self.idleRange.lowerBound), Self.idleRange.upperBound)
        if Self.hourMinute(time) == nil {
            time = Self.defaultTime
        }
    }

    /// Giờ và phút của chuỗi `HH:mm` hợp lệ.
    public static func hourMinute(_ text: String) -> (hour: Int, minute: Int)? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 2, parts[1].count == 2, let hour = Int(parts[0]),
            let minute = Int(parts[1]), (0...23).contains(hour), (0...59).contains(minute)
        else { return nil }
        return (hour, minute)
    }
}

/// Một lần sao lưu đã xong. Lưu ở cài đặt máy, không trong thư viện.
public struct BundleBackupRecord: Sendable, Hashable, Codable {
    public var planID: UUID
    /// ``LibraryStore/backupFingerprint(of:)`` lúc xuất.
    public var planFingerprint: String
    public var fileName: String
    public var finishedAt: Date
    public var byteCount: Int64
    /// Media của chương trình không có tệp nên không vào gói.
    public var missingMedia: [MediaID]

    public init(
        planID: UUID, planFingerprint: String, fileName: String, finishedAt: Date, byteCount: Int64,
        missingMedia: [MediaID] = []
    ) {
        self.planID = planID
        self.planFingerprint = planFingerprint
        self.fileName = fileName
        self.finishedAt = finishedAt
        self.byteCount = byteCount
        self.missingMedia = missingMedia
    }

    private enum CodingKeys: String, CodingKey {
        case planID, planFingerprint, fileName, finishedAt, byteCount, missingMedia
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        planID = try container.decode(UUID.self, forKey: .planID)
        planFingerprint = try container.decode(String.self, forKey: .planFingerprint)
        fileName = try container.decode(String.self, forKey: .fileName)
        finishedAt = try container.decode(Date.self, forKey: .finishedAt)
        byteCount = (try? container.decodeIfPresent(Int64.self, forKey: .byteCount)) ?? 0
        missingMedia = (try? container.decodeIfPresent([MediaID].self, forKey: .missingMedia)) ?? []
    }
}

/// Việc nên làm lúc này.
public enum BundleBackupDecision: Sendable, Hashable {
    /// Chưa tới lịch; `next` là lần kế (`nil` khi đang tắt).
    case notDue(next: Date?)
    /// Không có chương trình nào từ hôm nay trở đi.
    case noPlan
    /// Chương trình đổi sau lịch, chờ người dùng rảnh tới mốc này.
    case waitIdle(until: Date)
    /// Đang nhóm.
    case busy
    case run(planID: UUID, fileName: String, reason: Reason)

    public enum Reason: String, Sendable {
        case scheduled, missedSchedule, planChanged, manual
    }
}

/// Chính sách thuần của Bản sao lưu chương trình (TS.4 mục 4): không đụng đĩa, mọi thời gian truyền vào.
public struct BundleBackupPolicy: Sendable {
    /// Nhãn cố định cuối tên tệp do Hệ thống đặt; chỉ tệp có nhãn này mới bị dọn.
    public static let label = " (sao lưu).tcbundle"
    /// Độ dài tối đa của tên tệp, byte UTF-8.
    public static let maxFileNameBytes = 120
    /// Trễ quá chừng này sau mốc lịch thì coi là lỡ lịch (máy tắt).
    public static let scheduledWindow: TimeInterval = 3_600

    public var settings: BundleBackupSettings
    public var calendar: Calendar

    public init(settings: BundleBackupSettings, calendar: Calendar = .current) {
        self.settings = settings
        self.calendar = calendar
    }

    /// Chương trình cần sao lưu: `date` gần nhất không trước hôm nay; trùng ngày thì `plannedStart` sớm nhất, rồi tên.
    public func targetPlan(in plans: [ServicePlan], today: Date) -> ServicePlan? {
        let todayKey = dayKey(today)
        return plans.filter { Self.isDayKey($0.date) && $0.date >= todayKey }.min { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date < rhs.date }
            let left = lhs.plannedStart ?? "99:99"
            let right = rhs.plannedStart ?? "99:99"
            if left != right { return left < right }
            if lhs.title != rhs.title { return lhs.title < rhs.title }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    /// Bảng Kiểm tra chỉ báo "chưa có bản sao lưu mới" khi `plan` đúng là chương trình mà "Sao lưu ngay" và lịch sẽ
    /// sao lưu (Phuoc 31/12: chương trình đã qua ngày bị báo mà bấm Sao lưu thì "không có gì để sao lưu").
    public func isBackupTarget(_ plan: ServicePlan, in plans: [ServicePlan], today: Date) -> Bool {
        targetPlan(in: plans, today: today)?.id == plan.id
    }

    public func decide(
        now: Date, plans: [ServicePlan], fingerprint: (ServicePlan) -> String, last: BundleBackupRecord?,
        isLive: Bool, lastUserActivity: Date
    ) -> BundleBackupDecision {
        guard settings.enabled else { return .notDue(next: nil) }
        guard !isLive else { return .busy }
        guard let slot = latestSlot(notAfter: now) else { return .notDue(next: nil) }
        guard let plan = targetPlan(in: plans, today: now) else { return .noPlan }
        let name = fileName(for: plan)
        // So mốc giờ của bản gần nhất với mốc lịch, không đếm khoảng cách: đồng hồ lùi không làm chạy hai lần.
        guard let last, last.finishedAt >= slot else {
            let reason: BundleBackupDecision.Reason =
                now.timeIntervalSince(slot) < Self.scheduledWindow ? .scheduled : .missedSchedule
            return .run(planID: plan.id, fileName: name, reason: reason)
        }
        if last.planID != plan.id || last.planFingerprint != fingerprint(plan) {
            let idleUntil = lastUserActivity.addingTimeInterval(TimeInterval(settings.idleMinutes) * 60)
            if now < idleUntil {
                return .waitIdle(until: idleUntil)
            }
            return .run(planID: plan.id, fileName: name, reason: .planChanged)
        }
        return .notDue(next: nextSlot(after: now))
    }

    /// Mốc lịch gần nhất không sau `now`.
    public func latestSlot(notAfter now: Date) -> Date? {
        guard let (hour, minute) = BundleBackupSettings.hourMinute(settings.time) else { return nil }
        let components = DateComponents(hour: hour, minute: minute, second: 0, weekday: settings.weekday)
        // `nextDate(after:)` bỏ chính `now`: đúng mốc lịch thì `now` là mốc.
        if calendar.date(now, matchesComponents: components) {
            return now
        }
        return calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime, direction: .backward)
    }

    /// Mốc lịch đã quá từ 24 giờ mà chưa có bản nào xong sau mốc đó (TS.4, cảnh báo nhẹ ở màn điều khiển); `nil` khi
    /// tự sao lưu tắt, giờ hỏng, chưa quá 24 giờ, hay đã có bản. Đồng hồ lùi (bản ghi ở tương lai) coi như đã có bản.
    public func overdueSlot(lastFinished: Date?, now: Date) -> Date? {
        guard settings.enabled, let slot = latestSlot(notAfter: now), now.timeIntervalSince(slot) >= Self.overdueAfter
        else {
            return nil
        }
        if let lastFinished, lastFinished >= slot {
            return nil
        }
        return slot
    }

    /// Quá chừng này sau mốc lịch mà chưa có bản thì báo.
    public static let overdueAfter: TimeInterval = 24 * 60 * 60

    /// Mốc lịch kế sau `now`.
    public func nextSlot(after now: Date) -> Date? {
        guard let (hour, minute) = BundleBackupSettings.hourMinute(settings.time) else { return nil }
        let components = DateComponents(hour: hour, minute: minute, second: 0, weekday: settings.weekday)
        return calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime)
    }

    /// "2026-12-20 Buổi nhóm sáng (sao lưu).tcbundle": ngày của chương trình + tên đã làm sạch + nhãn cố định.
    public func fileName(for plan: ServicePlan) -> String {
        let prefix = (Self.isDayKey(plan.date) ? plan.date : "0000-00-00") + " "
        var title = Self.sanitized(plan.title)
        let budget = Self.maxFileNameBytes - prefix.utf8.count - Self.label.utf8.count
        while title.utf8.count > budget, !title.isEmpty {
            title.removeLast()
        }
        title = title.trimmingCharacters(in: .whitespaces)
        if title.isEmpty { title = "Chuong-trinh" }
        return prefix + title + Self.label
    }

    /// Tệp nên xoá sau khi bản mới ghi xong: chỉ tệp có nhãn của Hệ thống và ngày đúng dạng; giữ `keep` bản mới nhất
    /// theo ngày trong tên; không bao giờ trả tệp vừa ghi.
    public func filesToPrune(existing: [String], justWritten: String) -> [String] {
        let label = Self.label.precomposedStringWithCanonicalMapping
        let written = justWritten.precomposedStringWithCanonicalMapping
        let ours = existing.filter { name in
            let normalized = name.precomposedStringWithCanonicalMapping
            return normalized.hasSuffix(label) && Self.isDayKey(String(normalized.prefix(10)))
                && normalized.dropFirst(10).first == " "
        }
        let sorted = ours.sorted { lhs, rhs in
            let left = String(lhs.prefix(10))
            let right = String(rhs.prefix(10))
            return left == right ? lhs > rhs : left > right
        }
        return sorted.dropFirst(settings.keep).filter { $0.precomposedStringWithCanonicalMapping != written }
    }

    /// Đủ chỗ khi trống >= ước lượng × 1,1 + 200 MB.
    public static func hasRoom(estimatedBytes: Int64, freeBytes: Int64) -> Bool {
        Double(freeBytes) >= Double(estimatedBytes) * 1.1 + 200 * 1_024 * 1_024
    }

    /// Bỏ ký tự cấm trong tên tệp và ký tự điều khiển, gộp khoảng trắng, chuẩn hoá NFC (giữ dấu tiếng Việt).
    static func sanitized(_ title: String) -> String {
        let forbidden: Set<Character> = ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]
        var result = ""
        var lastWasSpace = true
        for character in title.precomposedStringWithCanonicalMapping {
            let isControl = character.unicodeScalars.contains { $0.properties.generalCategory == .control }
            if forbidden.contains(character) || isControl || character.isWhitespace {
                if !lastWasSpace {
                    result.append(" ")
                    lastWasSpace = true
                }
                continue
            }
            result.append(character)
            lastWasSpace = false
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    private func dayKey(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        func pad(_ value: Int?, _ width: Int) -> String {
            let text = String(value ?? 0)
            return String(repeating: "0", count: max(0, width - text.count)) + text
        }
        return pad(parts.year, 4) + "-" + pad(parts.month, 2) + "-" + pad(parts.day, 2)
    }

    /// `yyyy-MM-dd` chỉ gồm chữ số đúng chỗ.
    static func isDayKey(_ text: String) -> Bool {
        let characters = Array(text)
        guard characters.count == 10, characters[4] == "-", characters[7] == "-" else { return false }
        return characters.enumerated().allSatisfy { index, character in
            index == 4 || index == 7 || character.isASCII && character.isNumber
        }
    }
}
