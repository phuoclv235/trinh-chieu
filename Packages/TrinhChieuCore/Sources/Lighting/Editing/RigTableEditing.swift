import Foundation

/// Lời gợi ý dời một đèn đang chồng địa chỉ sang chỗ trống (Cài đặt › Đèn, nút "Dời … sang …").
public struct AddressMove: Sendable, Hashable {
    /// Đèn được dời (đèn đứng sau trong cặp chồng).
    public var fixtureID: UUID
    /// Đèn kia trong cặp chồng.
    public var otherID: UUID
    public var from: DMXAddress
    public var to: DMXAddress
}

/// Phép sửa của bảng Giàn đèn và Nhóm đèn ở Cài đặt › Đèn (TL.5 PR 3). Hàm thuần: trả giàn mới để Hoàn tác được; lỗi
/// thì ném và giàn cũ giữ nguyên.
extension RigEditing {
    /// Đổi tên đèn (khoảng trắng hai đầu bị bỏ).
    public static func rename(_ rig: LightRig, fixture id: UUID, to name: String) throws -> LightRig {
        guard let index = rig.fixtures.firstIndex(where: { $0.id == id }) else { throw RigEditError.unknownFixture }
        var result = rig
        result.fixtures[index].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return result
    }

    /// "Giữ khi tắt": Tắt đèn không đụng tới đèn này (đèn hội trường).
    public static func setKeepsOnBlackout(_ rig: LightRig, fixture id: UUID, _ keeps: Bool) throws -> LightRig {
        guard let index = rig.fixtures.firstIndex(where: { $0.id == id }) else { throw RigEditError.unknownFixture }
        var result = rig
        result.fixtures[index].keepsOnBlackout = keeps
        return result
    }

    /// Đọc địa chỉ gõ tay: "1.019", "1/19", "19" (Đường DMX 1). Rỗng là gỡ địa chỉ (`.some(nil)`); sai là `nil`.
    public static func parseAddress(_ text: String) -> DMXAddress?? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .some(nil) }
        let parts = trimmed.split(whereSeparator: { $0 == "." || $0 == "/" || $0 == ":" }).map(String.init)
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == parts.count else { return nil }
        switch numbers.count {
        case 1:
            guard DMXAddress.channelRange.contains(numbers[0]) else { return nil }
            return .some(DMXAddress(universe: 1, channel: numbers[0]))
        case 2:
            guard DMXAddress.universeRange.contains(numbers[0]), DMXAddress.channelRange.contains(numbers[1]) else {
                return nil
            }
            return .some(DMXAddress(universe: numbers[0], channel: numbers[1]))
        default:
            return nil
        }
    }

    /// Mỗi cặp đèn chồng địa chỉ một lời gợi ý: dời đèn đứng sau sang chỗ trống đầu tiên đủ rộng từ kênh của nó (hết
    /// chỗ thì tìm từ kênh 1). Không còn chỗ thì không gợi ý cặp đó.
    public static func overlapMoves(rig: LightRig, profiles: RigValidator.ProfileLookup) -> [AddressMove] {
        var moves: [AddressMove] = []
        var moved = Set<UUID>()
        var working = rig
        for issue in RigValidator.issues(rig: rig, profiles: profiles) where issue.kind == .addressOverlap {
            guard issue.fixtureIDs.count == 2 else { continue }
            let order = rig.fixtures.map(\.id)
            let pair = issue.fixtureIDs.sorted { (order.firstIndex(of: $0) ?? 0) < (order.firstIndex(of: $1) ?? 0) }
            let mover = pair[1]
            guard !moved.contains(mover), let fixture = working.fixture(mover), let address = fixture.address,
                let width = RigValidator.footprint(of: fixture, profiles: profiles)
            else { continue }
            let channel =
                firstFreeAddress(
                    in: working, universe: address.universe, width: width, from: address.channel, profiles: profiles,
                    ignoring: [mover])
                ?? firstFreeAddress(
                    in: working, universe: address.universe, width: width, profiles: profiles, ignoring: [mover])
            guard let channel else { continue }
            let target = DMXAddress(universe: address.universe, channel: channel)
            moves.append(AddressMove(fixtureID: mover, otherID: pair[0], from: address, to: target))
            moved.insert(mover)
            if let updated = try? readdress(working, fixture: mover, to: target) { working = updated }
        }
        return moves
    }

    /// Vấn đề hiện ở Cài đặt › Đèn của bản gọn: bỏ vấn đề về `rig.routes` (đường xuất do máy quyết, TL.5 mục 3.3).
    public static func visibleIssues(rig: LightRig, profiles: RigValidator.ProfileLookup) -> [RigIssue] {
        RigValidator.issues(rig: rig, profiles: profiles).filter {
            $0.kind != .universeWithoutRoute && $0.kind != .duplicateDestination
        }
    }

    // MARK: - Nhóm đèn

    /// "Gom nhóm tự động": thay mọi nhóm bằng nhóm gom theo khả năng của đèn (đèn màu, hai màu, trắng).
    public static func regroup(_ rig: LightRig, profiles: RigValidator.ProfileLookup) -> LightRig {
        var result = rig
        result.groups = GroupSuggestions.groups(for: rig, profiles: profiles)
        return result
    }

    /// Thêm nhóm rỗng; tên trống thì đặt "Nhóm N".
    public static func addGroup(_ rig: LightRig, name: String) -> (rig: LightRig, added: UUID) {
        var result = rig
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let group = FixtureGroup(
            name: trimmed.isEmpty ? LightingUIText.s("Nhóm %@", "\(rig.groups.count + 1)") : trimmed, members: [])
        result.groups.append(group)
        return (result, group.id)
    }

    /// Đổi tên nhóm; tên trống thì giữ tên cũ.
    public static func renameGroup(_ rig: LightRig, group id: UUID, to name: String) -> LightRig {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = rig.groups.firstIndex(where: { $0.id == id }) else { return rig }
        var result = rig
        result.groups[index].name = trimmed
        return result
    }

    /// Xoá nhóm (đèn vẫn ở giàn). Cảnh đèn còn nhắc nhóm này thì phần đó bị bỏ qua khi chạy.
    public static func removeGroup(_ rig: LightRig, group id: UUID) -> LightRig {
        var result = rig
        result.groups.removeAll { $0.id == id }
        return result
    }

    /// Cột "Nhóm" của bảng: đưa đèn vào đúng một nhóm (`nil`: không nhóm nào). Giữ thứ tự theo số đèn.
    public static func setGroup(_ rig: LightRig, fixture id: UUID, group groupID: UUID?) throws -> LightRig {
        guard rig.fixture(id) != nil else { throw RigEditError.unknownFixture }
        var result = rig
        for index in result.groups.indices {
            result.groups[index].members.removeAll { $0.fixtureID == id }
        }
        guard let groupID, let target = result.groups.firstIndex(where: { $0.id == groupID }) else { return result }
        result.groups[target].members.append(HeadRef(fixtureID: id))
        let numbers = Dictionary(result.fixtures.map { ($0.id, $0.number) }, uniquingKeysWith: { first, _ in first })
        result.groups[target].members.sort { (numbers[$0.fixtureID] ?? 0) < (numbers[$1.fixtureID] ?? 0) }
        return result
    }

    /// Nhóm đầu tiên chứa đèn (cột "Nhóm").
    public static func group(of fixture: UUID, in rig: LightRig) -> FixtureGroup? {
        rig.groups.first { group in group.members.contains { $0.fixtureID == fixture } }
    }
}
