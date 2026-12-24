import Foundation

/// Lỗi khi sửa Giàn đèn. Lời tiếng Việt để hiện thẳng.
public enum RigEditError: Error, Sendable, Hashable, LocalizedError {
    /// Không tìm được chế độ kênh trong loại đèn.
    case unknownMode
    /// Đường DMX không còn đủ chỗ liền nhau cho số đèn yêu cầu.
    case noRoom(universe: Int, needed: Int)
    /// Không có đèn với mã này.
    case unknownFixture
    /// Số đèn đã có đèn khác dùng.
    case numberTaken(Int)
    /// Số đèn phải từ 1 trở lên.
    case invalidNumber

    public var errorDescription: String? {
        switch self {
        case .unknownMode:
            return LightingUIText.t("Loại đèn không có chế độ kênh này.")
        case .noRoom(let universe, let needed):
            return LightingUIText.s("Đường DMX %@ không còn %@ kênh trống liền nhau.", "\(universe)", "\(needed)")
        case .unknownFixture:
            return LightingUIText.t("Không tìm thấy đèn này trong giàn.")
        case .numberTaken(let number):
            return LightingUIText.s("Số %@ đã có đèn khác dùng.", "\(number)")
        case .invalidNumber:
            return LightingUIText.t("Số đèn phải từ 1 trở lên.")
        }
    }
}

/// Chủ của một kênh DMX trên lưới địa chỉ.
public struct SlotOwner: Sendable, Hashable {
    public var fixtureID: UUID
    /// Vị trí trong đèn, 0 là kênh đầu.
    public var offset: Int
}

/// Phép sửa Giàn đèn (TL.1 mục 3). Hàm thuần trả giàn mới để làm Hoàn tác về sau; không đổi được thì ném lỗi và giàn
/// cũ giữ nguyên (không xếp nửa chừng).
public enum RigEditing {
    /// Thêm `count` đèn cùng loại và chế độ, xếp địa chỉ liền nhau từ chỗ trống đầu tiên đủ rộng (từ kênh `startingAt`
    /// trở đi) và đánh số tiếp theo số lớn nhất.
    ///
    /// - Parameter universe: Đường DMX; `nil` thì để đèn chưa có địa chỉ.
    /// - Returns: giàn mới và mã các đèn vừa thêm.
    public static func addFixtures(
        to rig: LightRig, profile: FixtureProfile, modeID: UUID, count: Int, universe: Int?, startingAt: Int = 1,
        profiles: RigValidator.ProfileLookup, name: String? = nil
    ) throws -> (rig: LightRig, added: [UUID]) {
        guard let mode = profile.mode(modeID) else { throw RigEditError.unknownMode }
        guard count > 0 else { return (rig, []) }
        var lookup = profiles
        lookup[profile.id] = profile
        var start: Int?
        if let universe {
            let needed = mode.channelCount * count
            guard
                let found = firstFreeAddress(
                    in: rig, universe: universe, width: needed, from: startingAt, profiles: lookup)
            else { throw RigEditError.noRoom(universe: universe, needed: needed) }
            start = found
        }
        var next = (rig.fixtures.map(\.number).max() ?? 0) + 1
        var result = rig
        var added: [UUID] = []
        let baseName = name ?? profile.name
        for index in 0..<count {
            let address = start.map { DMXAddress(universe: universe ?? 1, channel: $0 + index * mode.channelCount) }
            let fixture = Fixture(
                number: next, name: count == 1 ? baseName : "\(baseName) \(index + 1)", profileID: profile.id,
                modeID: mode.id, address: address)
            result.fixtures.append(fixture)
            added.append(fixture.id)
            next += 1
        }
        return (result, added)
    }

    /// Kênh đầu của khoảng trống liền nhau đầu tiên rộng `width` kênh trên Đường DMX, tìm từ kênh `from`.
    public static func firstFreeAddress(
        in rig: LightRig, universe: Int, width: Int, from: Int = 1, profiles: RigValidator.ProfileLookup,
        ignoring: Set<UUID> = []
    ) -> Int? {
        guard width >= 1, width <= 512 else { return nil }
        let map = universeMap(of: rig, universe: universe, profiles: profiles, ignoring: ignoring)
        var run = 0
        for channel in max(1, from)...512 {
            if map[channel - 1] == nil {
                run += 1
                if run == width { return channel - width + 1 }
            } else {
                run = 0
            }
        }
        return nil
    }

    /// 512 ô của một Đường DMX, ô `i` là kênh `i + 1`: đèn nào chiếm, `nil` là trống. Hai đèn chồng nhau thì ô giữ
    /// đèn đứng trước trong giàn (lỗi chồng do ``RigValidator`` báo).
    public static func universeMap(
        of rig: LightRig, universe: Int, profiles: RigValidator.ProfileLookup, ignoring: Set<UUID> = []
    ) -> [SlotOwner?] {
        var map = [SlotOwner?](repeating: nil, count: 512)
        for fixture in rig.fixtures where !ignoring.contains(fixture.id) {
            guard let address = fixture.address, address.universe == universe,
                let width = RigValidator.footprint(of: fixture, profiles: profiles)
            else { continue }
            for offset in 0..<width {
                let slot = address.channel - 1 + offset
                guard slot < 512 else { break }
                if map[slot] == nil { map[slot] = SlotOwner(fixtureID: fixture.id, offset: offset) }
            }
        }
        return map
    }

    /// Đổi địa chỉ một đèn (`nil`: gỡ địa chỉ). Không kiểm chồng: giàn được phép tạm sai, ``RigValidator`` báo.
    public static func readdress(_ rig: LightRig, fixture id: UUID, to address: DMXAddress?) throws -> LightRig {
        guard let index = rig.fixtures.firstIndex(where: { $0.id == id }) else { throw RigEditError.unknownFixture }
        var result = rig
        result.fixtures[index].address = address
        return result
    }

    /// Đổi số một đèn; số đã có đèn khác thì ném lỗi.
    public static func renumber(_ rig: LightRig, fixture id: UUID, to number: Int) throws -> LightRig {
        guard number >= 1 else { throw RigEditError.invalidNumber }
        guard let index = rig.fixtures.firstIndex(where: { $0.id == id }) else { throw RigEditError.unknownFixture }
        if rig.fixtures.contains(where: { $0.number == number && $0.id != id }) {
            throw RigEditError.numberTaken(number)
        }
        var result = rig
        result.fixtures[index].number = number
        return result
    }

    /// Gỡ các đèn khỏi giàn và khỏi mọi nhóm.
    public static func remove(_ rig: LightRig, fixtures ids: Set<UUID>) -> LightRig {
        var result = rig
        result.fixtures.removeAll { ids.contains($0.id) }
        for index in result.groups.indices {
            result.groups[index].members.removeAll { ids.contains($0.fixtureID) }
        }
        return result
    }

    /// Nhân bản một đèn: số mới tiếp theo số lớn nhất, địa chỉ ở chỗ trống đầu tiên sau đèn gốc trên cùng Đường DMX
    /// (không còn chỗ thì bản sao chưa có địa chỉ).
    public static func duplicate(
        _ rig: LightRig, fixture id: UUID, profiles: RigValidator.ProfileLookup
    ) throws -> (rig: LightRig, added: UUID) {
        guard let original = rig.fixture(id) else { throw RigEditError.unknownFixture }
        var copy = original
        copy.id = UUID()
        copy.number = (rig.fixtures.map(\.number).max() ?? 0) + 1
        copy.address = nil
        if let address = original.address, let width = RigValidator.footprint(of: original, profiles: profiles) {
            let channel =
                firstFreeAddress(
                    in: rig, universe: address.universe, width: width, from: address.channel, profiles: profiles)
                ?? firstFreeAddress(in: rig, universe: address.universe, width: width, profiles: profiles)
            copy.address = channel.map { DMXAddress(universe: address.universe, channel: $0) }
        }
        var result = rig
        result.fixtures.append(copy)
        return (result, copy.id)
    }
}
