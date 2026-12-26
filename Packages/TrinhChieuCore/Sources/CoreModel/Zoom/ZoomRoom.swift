import Foundation

/// Phòng Zoom đã lưu (TZ.8): tên gợi nhớ và số phòng. Mật khẩu **không** nằm ở đây mà ở Keychain, khoá
/// ``passcodeKey``; tệp chỉ ghi ``hasPasscode`` để giao diện hiện "mật khẩu đã cất". Lưu ở cài đặt máy (không vào thư
/// viện), có trong Xuất / Nhập cấu hình nhưng không kèm mật khẩu.
public struct ZoomRoom: Sendable, Hashable, Codable, Identifiable {
    public static let maxNameLength = 80
    /// Số phòng Zoom có 9 đến 11 chữ số.
    public static let digitCount: ClosedRange<Int> = 9...11

    public var id: UUID
    public var name: String
    /// Chỉ chữ số, 9 đến 11 số.
    public var meetingNumber: String
    public var hasPasscode: Bool
    public var lastJoined: Date?

    /// `nil` khi số phòng không hợp lệ.
    public init?(
        id: UUID = UUID(), name: String, meetingNumber: String, hasPasscode: Bool = false, lastJoined: Date? = nil
    ) {
        guard let number = Self.normalizedNumber(meetingNumber) else {
            return nil
        }
        self.id = id
        self.meetingNumber = number
        self.name = Self.normalizedName(name) ?? Self.formatted(number)
        self.hasPasscode = hasPasscode
        self.lastJoined = lastJoined
    }

    /// Khoá Keychain giữ mật khẩu của phòng.
    public var passcodeKey: String { Self.passcodeKeyPrefix + id.uuidString }
    /// Đầu tên khoá Keychain của mật mã phòng.
    public static let passcodeKeyPrefix = "zoom.room."

    /// Số phòng nhóm như Zoom hiện: 9 số "123 456 789", 10 số "123 456 7890", 11 số "812 3456 7890".
    public var formattedNumber: String { Self.formatted(meetingNumber) }

    public static func formatted(_ digits: String) -> String {
        let chars = Array(digits)
        let groups: [Int]
        switch chars.count {
        case 11: groups = [3, 4, 4]
        case 10: groups = [3, 3, 4]
        case 9: groups = [3, 3, 3]
        default: return digits
        }
        var parts: [String] = []
        var start = 0
        for size in groups {
            parts.append(String(chars[start..<start + size]))
            start += size
        }
        return parts.joined(separator: " ")
    }

    /// Bỏ dấu cách, gạch, chấm; còn lại phải toàn chữ số và đủ 9 đến 11 số.
    public static func normalizedNumber(_ text: String) -> String? {
        var digits = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "0"..."9":
                digits.unicodeScalars.append(scalar)
            case " ", "-", ".", "\u{00A0}", "\t":
                continue
            default:
                return nil
            }
        }
        return digitCount.contains(digits.count) ? digits : nil
    }

    public static func normalizedName(_ name: String) -> String? {
        let cleaned = InputSource.cleanName(name)
        guard !cleaned.isEmpty else {
            return nil
        }
        return String(cleaned.prefix(maxNameLength))
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case meetingNumber
        case hasPasscode
        case lastJoined
    }

    /// Đọc khoan dung: `id` và số phòng hợp lệ là bắt buộc, phần còn lại hỏng thì về mặc định.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let number = try container.decode(String.self, forKey: .meetingNumber)
        guard
            let room = ZoomRoom(
                id: id, name: (try? container.decodeIfPresent(String.self, forKey: .name)) ?? "",
                meetingNumber: number,
                hasPasscode: (try? container.decodeIfPresent(Bool.self, forKey: .hasPasscode)) ?? false,
                lastJoined: try? container.decodeIfPresent(Date.self, forKey: .lastJoined))
        else {
            throw DecodingError.dataCorruptedError(
                forKey: .meetingNumber, in: container, debugDescription: "Số phòng Zoom không hợp lệ")
        }
        self = room
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(meetingNumber, forKey: .meetingNumber)
        try container.encode(hasPasscode, forKey: .hasPasscode)
        try container.encodeIfPresent(lastJoined, forKey: .lastJoined)
    }
}

/// Danh sách phòng Zoom đã lưu của máy này. Số phòng là duy nhất (lưu lại cùng số thì cập nhật phòng cũ, giữ mã để
/// không mất mật khẩu đã cất); tên trùng thì thêm số; tối đa ``maxRooms``.
public struct ZoomRoomBook: Sendable, Hashable, Codable {
    public static let maxRooms = 50
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    /// Theo thứ tự người trực sắp (thứ tự hiện trong danh sách).
    public private(set) var rooms: [ZoomRoom]

    public init(schemaVersion: Int = Self.currentSchemaVersion, rooms: [ZoomRoom] = []) {
        self.schemaVersion = schemaVersion
        self.rooms = []
        for room in rooms {
            save(room)
        }
    }

    public subscript(id: UUID) -> ZoomRoom? {
        rooms.first { $0.id == id }
    }

    public func room(number: String) -> ZoomRoom? {
        guard let digits = ZoomRoom.normalizedNumber(number) else {
            return nil
        }
        return rooms.first { $0.meetingNumber == digits }
    }

    /// Phòng vào gần nhất đứng đầu (để gợi ý); phòng chưa vào lần nào giữ thứ tự danh sách ở cuối.
    public var recent: [ZoomRoom] {
        let joined = rooms.filter { $0.lastJoined != nil }
            .sorted { ($0.lastJoined ?? .distantPast) > ($1.lastJoined ?? .distantPast) }
        return joined + rooms.filter { $0.lastJoined == nil }
    }

    /// Thêm mới, hoặc cập nhật phòng cùng mã hay cùng số phòng. Trả phòng đã lưu (mã có thể là mã phòng cũ cùng số,
    /// nên mật khẩu phải cất theo ``ZoomRoom/passcodeKey`` của phòng trả về). Đủ ``maxRooms`` thì `nil`.
    @discardableResult
    public mutating func save(_ room: ZoomRoom) -> ZoomRoom? {
        var room = room
        let existing =
            rooms.firstIndex { $0.id == room.id } ?? rooms.firstIndex { $0.meetingNumber == room.meetingNumber }
        if let index = existing {
            room.id = rooms[index].id
            room.lastJoined = room.lastJoined ?? rooms[index].lastJoined
            room.hasPasscode = room.hasPasscode || rooms[index].hasPasscode
        }
        // Cùng số với một phòng khác (đổi số của phòng đang sửa sang số đã có): bỏ phòng kia, giữ phòng đang sửa.
        rooms.removeAll { $0.meetingNumber == room.meetingNumber && $0.id != room.id }
        room.name = uniqueName(room.name, excluding: room.id)
        if let index = rooms.firstIndex(where: { $0.id == room.id }) {
            rooms[index] = room
            return room
        }
        guard rooms.count < Self.maxRooms else {
            return nil
        }
        rooms.append(room)
        return room
    }

    public mutating func remove(_ id: UUID) {
        rooms.removeAll { $0.id == id }
    }

    /// Đặt dấu "có mật khẩu" của một phòng đã lưu. ``save(_:)`` chỉ thêm dấu (lần vào không gõ mật khẩu không làm mất
    /// mật khẩu cũ), nên bỏ mật khẩu phải qua hàm này (L18).
    public mutating func setHasPasscode(_ value: Bool, for id: UUID) {
        guard let index = rooms.firstIndex(where: { $0.id == id }) else {
            return
        }
        rooms[index].hasPasscode = value
    }

    public mutating func move(_ id: UUID, to index: Int) {
        guard let from = rooms.firstIndex(where: { $0.id == id }) else {
            return
        }
        let room = rooms.remove(at: from)
        rooms.insert(room, at: min(max(index, 0), rooms.count))
    }

    public mutating func markJoined(_ id: UUID, at date: Date) {
        guard let index = rooms.firstIndex(where: { $0.id == id }) else {
            return
        }
        rooms[index].lastJoined = date
    }

    func uniqueName(_ name: String, excluding id: UUID) -> String {
        let taken = Set(rooms.filter { $0.id != id }.map(\.name))
        guard taken.contains(name) else {
            return name
        }
        var number = 2
        while true {
            let suffix = " \(number)"
            let candidate = String(name.prefix(ZoomRoom.maxNameLength - suffix.count)) + suffix
            if !taken.contains(candidate) {
                return candidate
            }
            number += 1
        }
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case rooms
    }

    private struct Lossy: Decodable {
        let value: ZoomRoom?
        init(from decoder: any Decoder) throws {
            value = try? ZoomRoom(from: decoder)
        }
    }

    /// Phòng hỏng thì bỏ riêng phòng đó; thiếu phiên bản thì coi là 1.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? container.decodeIfPresent([Lossy].self, forKey: .rooms)) ?? []
        let version = (try? container.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? Self.currentSchemaVersion
        self.init(schemaVersion: version, rooms: raw.compactMap(\.value))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(rooms, forKey: .rooms)
    }
}

/// Đọc lời mời Zoom người trực dán vào ô "Số phòng hoặc lời mời" (TZ.8): đường dẫn `zoom.us/j/<số>`, dòng "Meeting
/// ID", "ID cuộc họp", "Mã cuộc họp", hoặc chỉ số phòng; mật khẩu từ dòng "Passcode", "Password", "Mật mã", "Mật khẩu".
///
/// Tham số `pwd=` trong đường dẫn là mã băm, không phải mật khẩu: không dùng, chỉ bật ``passcodeOnlyInLink`` để giao
/// diện nhắc người trực gõ mật khẩu.
public struct ZoomInvite: Sendable, Hashable {
    public var meetingNumber: String
    public var passcode: String?
    /// Lời mời có `pwd=` trong đường dẫn nhưng không có dòng mật khẩu.
    public var passcodeOnlyInLink: Bool

    public init(meetingNumber: String, passcode: String? = nil, passcodeOnlyInLink: Bool = false) {
        self.meetingNumber = meetingNumber
        self.passcode = passcode
        self.passcodeOnlyInLink = passcodeOnlyInLink
    }

    /// Nhãn đứng trước số phòng (so không phân biệt hoa thường).
    static let numberLabels = ["meeting id", "id cuộc họp", "mã cuộc họp", "mã phòng", "id phòng", "webinar id"]
    static let passcodeLabels = ["passcode", "password", "mật mã", "mật khẩu", "mã khoá", "mã khóa"]
    static let linkMarkers = ["/j/", "/s/", "/w/", "/wc/join/", "/wc/", "confno="]
    static let maxLength = 20_000

    /// `nil` khi không tìm được số phòng hợp lệ.
    public static func parse(_ text: String) -> ZoomInvite? {
        let text = String(text.prefix(maxLength))
        if let only = ZoomRoom.normalizedNumber(text.trimmedSpaces) {
            return ZoomInvite(meetingNumber: only)
        }
        var number: String?
        var passcode: String?
        var hashedInLink = false
        for rawLine in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = String(rawLine)
            let lower = line.lowercased()
            if number == nil, let fromLink = numberInLink(lower) {
                number = fromLink
            }
            if lower.contains("pwd=") {
                hashedInLink = true
            }
            if number == nil, let value = value(after: numberLabels, in: line, lower: lower),
                let digits = ZoomRoom.normalizedNumber(leadingNumber(value))
            {
                number = digits
            }
            if passcode == nil, let value = value(after: passcodeLabels, in: line, lower: lower) {
                let word = value.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
                if !word.isEmpty {
                    passcode = String(word.prefix(64))
                }
            }
        }
        guard let number else {
            return nil
        }
        return ZoomInvite(
            meetingNumber: number, passcode: passcode, passcodeOnlyInLink: passcode == nil && hashedInLink)
    }

    /// Số ngay sau dấu hiệu đường dẫn ("/j/81234567890?pwd=…").
    static func numberInLink(_ lower: String) -> String? {
        for marker in linkMarkers {
            guard let range = lower.range(of: marker) else {
                continue
            }
            let digits = lower[range.upperBound...].prefix { $0.isASCII && $0.isNumber }
            if let number = ZoomRoom.normalizedNumber(String(digits)) {
                return number
            }
        }
        return nil
    }

    /// Phần sau dấu ":" (hoặc khoảng trắng) của dòng bắt đầu bằng một nhãn.
    static func value(after labels: [String], in line: String, lower: String) -> String? {
        let trimmedLower = lower.trimmedSpaces
        for label in labels where trimmedLower.hasPrefix(label) {
            let trimmed = line.trimmedSpaces
            var rest = trimmed.dropFirst(label.count)
            rest = rest.drop { $0 == " " || $0 == ":" || $0 == "：" || $0 == "\t" }
            return String(rest)
        }
        return nil
    }

    /// Phần đầu toàn chữ số, dấu cách, gạch ("812 3456 7890  (Chúa Nhật)" → "812 3456 7890").
    static func leadingNumber(_ value: String) -> String {
        String(value.prefix { ($0.isASCII && $0.isNumber) || $0 == " " || $0 == "-" || $0 == "\u{00A0}" })
    }
}

extension String {
    /// Bỏ khoảng trắng đầu cuối (stdlib, nhanh hơn `trimmingCharacters` trên Linux).
    fileprivate var trimmedSpaces: String {
        let isSpace: (Character) -> Bool = { $0.isWhitespace }
        guard let first = firstIndex(where: { !isSpace($0) }), let last = lastIndex(where: { !isSpace($0) }) else {
            return ""
        }
        return String(self[first...last])
    }
}
