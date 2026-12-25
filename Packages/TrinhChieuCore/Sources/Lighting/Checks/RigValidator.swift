import Foundation

/// Một lỗi của Giàn đèn, theo mẫu `LookIssue`: mức độ và lời tiếng Việt đầy đủ.
public struct RigIssue: Sendable, Hashable, Identifiable {
    /// Thứ tự khai báo là thứ tự hiện trong mỗi mức.
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        /// Hai đèn dùng chung ít nhất một kênh DMX.
        case addressOverlap
        /// Đèn tràn quá kênh 512 của Đường DMX.
        case addressOverflow
        /// Đèn trỏ tới loại đèn không còn.
        case missingProfile
        /// Đèn trỏ tới chế độ kênh không còn trong loại đèn.
        case missingMode
        /// Hai đèn trùng số.
        case duplicateNumber
        /// Đường DMX có đèn mà không có đường xuất nào đang bật.
        case universeWithoutRoute
        /// Hai đường xuất gửi tới cùng một đích.
        case duplicateDestination
        /// Nhóm đèn trỏ tới đèn không còn trong giàn.
        case groupMemberMissing
    }

    public enum Severity: String, Sendable, Hashable {
        /// Chặn: đèn ra sai (hai đèn tranh kênh, không ra đèn được).
        case blocking
        /// Nên sửa: vẫn chạy được nhưng có chỗ không như ý.
        case warning
    }

    public var kind: Kind
    public var severity: Severity
    /// Các đèn liên quan, để giao diện tô đỏ.
    public var fixtureIDs: [UUID]
    public var message: String

    /// Ổn định giữa các lần kiểm.
    public var id: String {
        "\(kind.rawValue)-" + fixtureIDs.map(\.uuidString).joined(separator: ",") + "-\(message)"
    }
}

/// Kiểm một Giàn đèn (TL.1 mục 3). Hàm thuần, chạy được mỗi lần sửa.
public enum RigValidator {
    /// Loại đèn tra theo mã: loại dựng sẵn cộng loại người dùng.
    public typealias ProfileLookup = [UUID: FixtureProfile]

    public static func issues(rig: LightRig, profiles: ProfileLookup) -> [RigIssue] {
        var result: [RigIssue] = []
        result += profileIssues(rig: rig, profiles: profiles)
        result += addressIssues(rig: rig, profiles: profiles)
        result += numberIssues(rig: rig)
        result += routeIssues(rig: rig)
        result += groupIssues(rig: rig)
        let order = Dictionary(
            RigIssue.Kind.allCases.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return result.enumerated().sorted { lhs, rhs in
            let left = (lhs.element.severity == .blocking ? 0 : 1, order[lhs.element.kind] ?? 0, lhs.offset)
            let right = (rhs.element.severity == .blocking ? 0 : 1, order[rhs.element.kind] ?? 0, rhs.offset)
            return left < right
        }.map(\.element)
    }

    /// Số kênh đèn chiếm, `nil` khi không tra được loại hay chế độ.
    public static func footprint(of fixture: Fixture, profiles: ProfileLookup) -> Int? {
        profiles[fixture.profileID]?.mode(fixture.modeID)?.channelCount
    }

    private static func label(_ fixture: Fixture) -> String {
        fixture.name.isEmpty
            ? LightingUIText.s("Đèn %@", "\(fixture.number)")
            : LightingUIText.s("Đèn %@ \"%@\"", "\(fixture.number)", "\(fixture.name)")
    }

    private static func profileIssues(rig: LightRig, profiles: ProfileLookup) -> [RigIssue] {
        rig.fixtures.compactMap { fixture in
            guard let profile = profiles[fixture.profileID] else {
                return RigIssue(
                    kind: .missingProfile, severity: .blocking, fixtureIDs: [fixture.id],
                    message: LightingUIText.s("%@ trỏ tới loại đèn không còn trong thư viện.", "\(label(fixture))"))
            }
            guard profile.mode(fixture.modeID) != nil else {
                return RigIssue(
                    kind: .missingMode, severity: .blocking, fixtureIDs: [fixture.id],
                    message: LightingUIText.s(
                        "%@ dùng chế độ kênh không còn trong loại %@.", "\(label(fixture))", "\(profile.displayName)"))
            }
            return nil
        }
    }

    private static func addressIssues(rig: LightRig, profiles: ProfileLookup) -> [RigIssue] {
        var result: [RigIssue] = []
        var placed: [(fixture: Fixture, universe: Int, range: ClosedRange<Int>)] = []
        for fixture in rig.fixtures {
            guard let address = fixture.address, let width = footprint(of: fixture, profiles: profiles) else {
                continue
            }
            let last = address.channel + width - 1
            if last > 512 {
                result.append(
                    RigIssue(
                        kind: .addressOverflow, severity: .blocking, fixtureIDs: [fixture.id],
                        message: LightingUIText.s(
                            "%@ ở %@ cần %@ kênh, tràn quá kênh 512 ", "\(label(fixture))", "\(address)", "\(width)")
                            + LightingUIText.s("(tới kênh %@).", "\(last)")))
            }
            placed.append((fixture, address.universe, address.channel...min(last, 512)))
        }
        // Xếp theo đường rồi kênh đầu: chỉ so mỗi đèn với các đèn bắt đầu trước khi nó kết thúc.
        placed.sort { ($0.universe, $0.range.lowerBound) < ($1.universe, $1.range.lowerBound) }
        for (index, current) in placed.enumerated() {
            for other in placed[(index + 1)...] {
                guard other.universe == current.universe, other.range.lowerBound <= current.range.upperBound else {
                    break
                }
                let shared =
                    max(
                        current.range.lowerBound, other.range.lowerBound)...min(
                        current.range.upperBound, other.range.upperBound)
                let span =
                    shared.count == 1
                    ? LightingUIText.s("kênh %@", "\(shared.lowerBound)")
                    : LightingUIText.s("kênh %@–%@", "\(shared.lowerBound)", "\(shared.upperBound)")
                result.append(
                    RigIssue(
                        kind: .addressOverlap, severity: .blocking, fixtureIDs: [current.fixture.id, other.fixture.id],
                        message: "\(label(current.fixture)) (\(current.universe).\(current.range.lowerBound)–"
                            + LightingUIText.s(
                                "%@) và %@ (%@.", "\(current.range.upperBound)", "\(label(other.fixture))",
                                "\(other.universe)")
                            + LightingUIText.s(
                                "%@–%@) cùng dùng %@ của Đường DMX ", "\(other.range.lowerBound)",
                                "\(other.range.upperBound)", "\(span)")
                            + "\(current.universe)."))
            }
        }
        return result
    }

    private static func numberIssues(rig: LightRig) -> [RigIssue] {
        Dictionary(grouping: rig.fixtures, by: \.number).filter { $0.value.count > 1 }.sorted { $0.key < $1.key }.map {
            number, fixtures in
            RigIssue(
                kind: .duplicateNumber, severity: .warning, fixtureIDs: fixtures.map(\.id),
                message: LightingUIText.s(
                    "%@ đèn cùng số %@: gõ số đèn sẽ không biết chọn đèn nào.", "\(fixtures.count)", "\(number)"))
        }
    }

    private static func routeIssues(rig: LightRig) -> [RigIssue] {
        var result: [RigIssue] = []
        let enabled = Set(rig.routes.filter(\.isEnabled).map(\.universe))
        let used = Dictionary(grouping: rig.fixtures.filter { $0.address != nil }, by: { $0.address?.universe ?? 0 })
        for universe in used.keys.sorted() where !enabled.contains(universe) {
            result.append(
                RigIssue(
                    kind: .universeWithoutRoute, severity: .warning, fixtureIDs: used[universe, default: []].map(\.id),
                    message:
                        LightingUIText.s(
                            "Đường DMX %@ có %@ đèn nhưng chưa có đường xuất ", "\(universe)",
                            "\(used[universe, default: []].count)")
                        + LightingUIText.t("nào đang bật: các đèn này sẽ không sáng.")))
        }
        var seen: [OutputDestination: OutputRoute] = [:]
        for route in rig.routes where route.isEnabled {
            if let first = seen[route.destination] {
                result.append(
                    RigIssue(
                        kind: .duplicateDestination, severity: .blocking, fixtureIDs: [],
                        message: LightingUIText.s(
                            "Đường DMX %@ và %@ cùng gửi tới ", "\(first.universe)", "\(route.universe)")
                            + LightingUIText.s("%@: đèn sẽ nháy giữa hai nguồn.", "\(route.destination.summary)")))
            } else {
                seen[route.destination] = route
            }
        }
        return result
    }

    private static func groupIssues(rig: LightRig) -> [RigIssue] {
        let known = Set(rig.fixtures.map(\.id))
        return rig.groups.compactMap { group in
            let missing = group.members.filter { !known.contains($0.fixtureID) }.count
            guard missing > 0 else { return nil }
            return RigIssue(
                kind: .groupMemberMissing, severity: .warning, fixtureIDs: [],
                message: LightingUIText.s(
                    "Nhóm \"%@\" còn trỏ tới %@ đèn đã gỡ khỏi giàn.", "\(group.name)", "\(missing)"))
        }
    }
}
