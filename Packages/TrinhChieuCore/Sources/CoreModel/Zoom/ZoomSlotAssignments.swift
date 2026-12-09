import Foundation

/// Ai đang được gán vào Khe 1 đến 4 (TZ.6). Là trạng thái của máy, lưu trong cài đặt ứng dụng, không vào tệp chương
/// trình. Nhớ cả mã lẫn tên hiện: mã còn trong phòng thì theo mã (kể cả khi người đó đổi tên), mã mất thì tìm lại theo
/// tên hiện (người rời rồi vào lại có mã mới, Hệ thống mở lại sau crash).
public struct ZoomSlotAssignments: Sendable, Equatable, Codable {
    /// Người được gán vào một khe.
    public struct Entry: Sendable, Hashable, Codable {
        public var participantID: UInt32?
        public var displayName: String

        public init(participantID: UInt32?, displayName: String) {
            self.participantID = participantID
            self.displayName = InputSource.cleanName(displayName)
        }
    }

    public private(set) var entries: [Int: Entry]

    public init() {
        entries = [:]
    }

    public subscript(slot: Int) -> Entry? {
        entries[slot]
    }

    /// Gán `participant` vào `slot`. Người đó đang ở khe khác thì rời khe cũ (một người một khe). Khe sai số hay chính
    /// Cầu nối: bỏ qua.
    public mutating func assign(_ participant: ZoomParticipant, to slot: Int) {
        guard ZoomFeed.slots.contains(slot), !participant.isSelf else {
            return
        }
        for (other, entry) in entries where other != slot && entry.participantID == participant.id {
            entries[other] = nil
        }
        entries[slot] = Entry(participantID: participant.id, displayName: participant.displayName)
    }

    public mutating func clear(slot: Int) {
        entries[slot] = nil
    }

    public mutating func clearAll() {
        entries = [:]
    }

    /// Khe nào đang trỏ tới người nào có mặt trong `roster`. Khe theo thứ tự số: khe nhỏ được giành người trước khi
    /// hai khe cùng nhớ một tên. Không trả chính Cầu nối.
    ///
    /// 1. Mã đã nhớ còn trong phòng: dùng mã đó.
    /// 2. Không thì người có đúng tên hiện đã nhớ, chưa bị khe nào giành, đứng trước nhất trong danh sách.
    /// 3. Không ai khớp: khe không có trong kết quả (giao diện hiện "Đang chờ <tên>").
    public func resolve(with roster: ZoomRoster) -> [Int: UInt32] {
        let people = roster.participants.filter { !$0.isSelf }
        let present = Set(people.map(\.id))
        var result: [Int: UInt32] = [:]
        var taken: Set<UInt32> = []
        let ordered = entries.keys.sorted()
        for slot in ordered {
            if let id = entries[slot]?.participantID, present.contains(id), !taken.contains(id) {
                result[slot] = id
                taken.insert(id)
            }
        }
        for slot in ordered where result[slot] == nil {
            guard let entry = entries[slot], !entry.displayName.isEmpty else {
                continue
            }
            let match = people.first { person in
                person.displayName == entry.displayName && !taken.contains(person.id)
                    && !isRemembered(person.id, present: present, except: slot)
            }
            if let match {
                result[slot] = match.id
                taken.insert(match.id)
            }
        }
        return result
    }

    /// Ghi lại mã và tên hiện mới nhất theo `roster` (sau khi khớp lại theo tên, hay người đó đổi tên), để lần sau
    /// khớp đúng hơn.
    public mutating func refresh(with roster: ZoomRoster) {
        for (slot, id) in resolve(with: roster) {
            guard let person = roster[id] else {
                continue
            }
            entries[slot] = Entry(participantID: id, displayName: person.displayName)
        }
    }

    /// Mã `id` đang có mặt và được một khe khác nhớ đích danh: không được khớp theo tên cho khe này.
    private func isRemembered(_ id: UInt32, present: Set<UInt32>, except slot: Int) -> Bool {
        entries.contains { $0.key != slot && $0.value.participantID == id && present.contains(id) }
    }

    private enum CodingKeys: String, CodingKey {
        case slots
    }

    private struct Stored: Codable {
        var slot: Int
        var participantID: UInt32?
        var displayName: String
    }

    private struct Lossy: Decodable {
        var value: Stored?

        init(from decoder: any Decoder) throws {
            value = try? Stored(from: decoder)
        }
    }

    /// Khe sai số hay phần tử hỏng thì bỏ; khe trùng giữ phần tử đầu.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? container.decodeIfPresent([Lossy].self, forKey: .slots)) ?? []
        var entries: [Int: Entry] = [:]
        for item in raw {
            guard let stored = item.value, ZoomFeed.slots.contains(stored.slot), entries[stored.slot] == nil else {
                continue
            }
            entries[stored.slot] = Entry(participantID: stored.participantID, displayName: stored.displayName)
        }
        self.entries = entries
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let stored = entries.keys.sorted().compactMap { slot in
            entries[slot].map { Stored(slot: slot, participantID: $0.participantID, displayName: $0.displayName) }
        }
        try container.encode(stored, forKey: .slots)
    }

    /// Đọc từ cài đặt; dữ liệu hỏng thì về không gán khe nào (không làm hỏng việc mở ứng dụng).
    public static func decodeOrEmpty(_ data: Data?) -> ZoomSlotAssignments {
        guard let data, let value = try? JSONDecoder().decode(ZoomSlotAssignments.self, from: data) else {
            return ZoomSlotAssignments()
        }
        return value
    }
}
