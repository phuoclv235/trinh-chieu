import Foundation

/// Một lỗi của loại đèn.
public struct ProfileIssue: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        /// Loại đèn không có chế độ nào.
        case noModes
        /// Chế độ không có kênh nào.
        case emptyMode
        /// Kênh hay kênh mịn nằm ngoài số kênh của chế độ.
        case channelOutOfRange
        /// Hai kênh (hay kênh mịn) dùng chung một vị trí.
        case channelCollision
        /// Hai khoảng có tên của cùng kênh chồng nhau.
        case rangeOverlap
        /// Kênh của đầu không có trong chế độ (`head` từ `headCount` trở lên).
        case headOutOfRange
        /// Hai chế độ cùng mã.
        case duplicateModeID
    }

    public var kind: Kind
    public var modeID: UUID?
    public var message: String

    public var id: String { "\(kind.rawValue)-\(modeID?.uuidString ?? "")-\(message)" }
}

/// Kiểm một loại đèn trước khi dùng hay lưu (TL.1 mục 3).
public enum ProfileValidator {
    public static func issues(profile: FixtureProfile) -> [ProfileIssue] {
        guard !profile.modes.isEmpty else {
            return [
                ProfileIssue(
                    kind: .noModes, modeID: nil,
                    message: LightingUIText.s("Loại đèn %@ chưa có chế độ kênh nào.", "\(profile.displayName)"))
            ]
        }
        var result: [ProfileIssue] = []
        var seenModes = Set<UUID>()
        for mode in profile.modes {
            if !seenModes.insert(mode.id).inserted {
                result.append(
                    ProfileIssue(
                        kind: .duplicateModeID, modeID: mode.id,
                        message: LightingUIText.s("Hai chế độ trùng mã (%@).", "\(mode.name)")))
            }
            result += issues(mode: mode)
        }
        return result
    }

    public static func issues(mode: FixtureMode) -> [ProfileIssue] {
        guard !mode.channels.isEmpty else {
            return [
                ProfileIssue(
                    kind: .emptyMode, modeID: mode.id,
                    message: LightingUIText.s("Chế độ \"%@\" chưa có kênh nào.", "\(mode.name)"))
            ]
        }
        var result: [ProfileIssue] = []
        var owners: [Int: String] = [:]
        for channel in mode.channels {
            let label = channelLabel(channel)
            if let head = channel.head, head >= mode.headCount {
                result.append(
                    ProfileIssue(
                        kind: .headOutOfRange, modeID: mode.id,
                        message: LightingUIText.s(
                            "Kênh %@ thuộc đầu %@ nhưng chế độ \"%@\" chỉ có ", "\(label)", "\(head + 1)",
                            "\(mode.name)")
                            + LightingUIText.s("%@ đầu.", "\(mode.headCount)")))
            }
            for offset in [channel.offset] + (channel.fineOffset.map { [$0] } ?? []) {
                guard (0..<mode.channelCount).contains(offset) else {
                    result.append(
                        ProfileIssue(
                            kind: .channelOutOfRange, modeID: mode.id,
                            message: LightingUIText.s(
                                "Kênh %@ ở vị trí %@, ngoài %@ kênh của ", "\(label)", "\(offset + 1)",
                                "\(mode.channelCount)")
                                + LightingUIText.s("chế độ \"%@\".", "\(mode.name)")))
                    continue
                }
                if let other = owners[offset] {
                    result.append(
                        ProfileIssue(
                            kind: .channelCollision, modeID: mode.id,
                            message:
                                LightingUIText.s(
                                    "Kênh %@ và %@ cùng ở vị trí %@ của chế độ \"%@\".", "\(label)", "\(other)",
                                    "\(offset + 1)", "\(mode.name)")))
                } else {
                    owners[offset] = label
                }
            }
            let sorted = channel.ranges.sorted { ($0.from, $0.to) < ($1.from, $1.to) }
            for (previous, next) in zip(sorted, sorted.dropFirst()) where next.from <= previous.to {
                result.append(
                    ProfileIssue(
                        kind: .rangeOverlap, modeID: mode.id,
                        message: LightingUIText.s(
                            "Kênh %@: khoảng \"%@\" (%@–%@) chồng ", "\(label)", "\(previous.name)", "\(previous.from)",
                            "\(previous.to)")
                            + "\"\(next.name)\" (\(next.from)–\(next.to))."))
            }
        }
        return result
    }

    private static func channelLabel(_ channel: ChannelDefinition) -> String {
        channel.head.map { LightingUIText.s("%@ (đầu %@)", "\(channel.attribute.rawValue)", "\($0 + 1)") }
            ?? channel.attribute.rawValue
    }
}
