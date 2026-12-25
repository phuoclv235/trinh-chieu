import Foundation

/// Một vấn đề của Cảnh đèn (TL.3 mục 4.3), theo mẫu ``RigIssue``.
public struct SceneIssue: Sendable, Hashable, Identifiable {
    /// Thứ tự khai báo là thứ tự hiện trong mỗi mức.
    public enum Kind: String, Sendable, Hashable, CaseIterable {
        /// Tên rỗng.
        case emptyName
        /// Hàng trỏ tới nhóm không còn trong giàn.
        case missingGroup
        /// Sửa riêng trỏ tới đèn không còn trong giàn.
        case missingFixture
        /// Cảnh không đặt gì.
        case emptyScene
        /// Trùng tên với cảnh khác (mẫu TL.4m: chặn lưu).
        case duplicateName
        /// Cảnh nền đặt độ sáng cho đèn màu mà không chọn màu.
        case intensityWithoutColor
        /// Cảnh nền bỏ trống một nhóm: nhóm giữ nguyên theo cảnh trước.
        case groupUntouched
        /// Cảnh nền đưa mọi đèn về 0.
        case darkStage
    }

    public enum Severity: String, Sendable, Hashable {
        /// Chặn: không lưu được.
        case blocking
        /// Nên sửa.
        case warning
        /// Gợi ý.
        case hint
    }

    public var kind: Kind
    public var severity: Severity
    /// Nhóm liên quan (để giao diện đánh dấu hàng).
    public var groupIDs: [UUID]
    /// Đèn liên quan.
    public var fixtureIDs: [UUID]
    public var message: String

    public init(kind: Kind, severity: Severity, groupIDs: [UUID], fixtureIDs: [UUID], message: String) {
        self.kind = kind
        self.severity = severity
        self.groupIDs = groupIDs
        self.fixtureIDs = fixtureIDs
        self.message = message
    }

    public var id: String {
        "\(kind.rawValue)-" + (groupIDs + fixtureIDs).map(\.uuidString).joined(separator: ",") + "-\(message)"
    }
}

/// Kiểm một Cảnh đèn. Hàm thuần.
public enum SceneValidator {
    public static func issues(
        scene: LightScene, rig: LightRig, profiles: RigValidator.ProfileLookup, allScenes: [LightScene] = []
    ) -> [SceneIssue] {
        var result: [SceneIssue] = []
        let name = scene.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            result.append(issue(.emptyName, .blocking, message: LightingUIText.t("Cảnh đèn chưa có tên.")))
        }
        let groupIDs = Set(rig.groups.map(\.id))
        for row in scene.groups where !groupIDs.contains(row.groupID) {
            result.append(
                issue(
                    .missingGroup, .warning, groups: [row.groupID],
                    message: LightingUIText.t("Cảnh trỏ tới một nhóm đèn không còn trong Giàn đèn; hàng này bị bỏ qua.")
                ))
        }
        for row in scene.fixtures where rig.fixture(row.target.fixtureID) == nil {
            result.append(
                issue(
                    .missingFixture, .warning, fixtures: [row.target.fixtureID],
                    message: LightingUIText.t("Cảnh sửa riêng một đèn không còn trong Giàn đèn; dòng này bị bỏ qua.")))
        }
        let setsAnything = scene.groups.contains { !$0.look.isEmpty } || scene.fixtures.contains { !$0.look.isEmpty }
        if !setsAnything {
            result.append(
                issue(.emptyScene, .warning, message: LightingUIText.t("Cảnh chưa đặt độ sáng hay màu cho nhóm nào.")))
        }
        if !name.isEmpty {
            let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            let clash = allScenes.contains { other in
                other.id != scene.id
                    && other.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) == folded
            }
            if clash {
                result.append(
                    issue(
                        .duplicateName, .blocking,
                        message: LightingUIText.s("Đã có cảnh tên “%@”. Đổi tên để lưu.", "\(name)")))
            }
        }
        if scene.stacking == .base {
            result += baseIssues(scene: scene, rig: rig, profiles: profiles)
        }
        let order = Dictionary(
            SceneIssue.Kind.allCases.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let rank: [SceneIssue.Severity: Int] = [.blocking: 0, .warning: 1, .hint: 2]
        return result.enumerated().sorted { lhs, rhs in
            let left = (rank[lhs.element.severity] ?? 3, order[lhs.element.kind] ?? 0, lhs.offset)
            let right = (rank[rhs.element.severity] ?? 3, order[rhs.element.kind] ?? 0, rhs.offset)
            return left < right
        }.map(\.element)
    }

    private static func baseIssues(
        scene: LightScene, rig: LightRig, profiles: RigValidator.ProfileLookup
    ) -> [SceneIssue] {
        var result: [SceneIssue] = []
        let touched = rig.groups.filter { group in scene.look(group: group.id).map { !$0.isEmpty } ?? false }
            .map(\.name)
        for group in rig.groups {
            guard let look = scene.look(group: group.id), !look.isEmpty else {
                guard !group.members.isEmpty else { continue }
                let rest =
                    touched.isEmpty
                    ? "" : LightingUIText.s(": cảnh này chỉ đổi đèn %@", touched.joined(separator: ", "))
                result.append(
                    issue(
                        .groupUntouched, .hint, groups: [group.id],
                        message: LightingUIText.s(
                            "Nhóm %@ giữ nguyên%@.", group.name,
                            rest.isEmpty ? LightingUIText.t(" theo cảnh trước") : rest)))
                continue
            }
            let colorMembers = group.members.contains { member in
                guard let fixture = rig.fixture(member.fixtureID),
                    let caps = FixtureCapabilities.of(fixture, profiles: profiles)
                else { return false }
                return caps.hasColorEmitter
            }
            if let intensity = look.intensity, intensity > 0, look.tone == nil, colorMembers {
                result.append(
                    issue(
                        .intensityWithoutColor, .warning, groups: [group.id],
                        message: LightingUIText.s(
                            "Nhóm %@ chưa chọn màu: đèn có thể không sáng nếu trước đó chưa có cảnh ", "\(group.name)")
                            + LightingUIText.t("nào đặt màu.")))
            }
        }
        // Tối sân khấu: mọi đèn có độ sáng sau cảnh này đều 0.
        let values = SceneResolver.values(scene: scene, rig: rig, profiles: profiles)
        let dimmers = values.filter { $0.key.attribute == .dimmer }.map(\.value)
        let coversAll = rig.fixtures.allSatisfy { fixture in
            FixtureCapabilities.of(fixture, profiles: profiles) == nil
                || values.keys.contains { $0.fixtureID == fixture.id && $0.attribute == .dimmer }
        }
        let allZero = dimmers.allSatisfy { value in
            if case .level(let level) = value { return level <= 0 }
            return false
        }
        if !rig.fixtures.isEmpty, !dimmers.isEmpty, coversAll, allZero {
            result.append(
                issue(
                    .darkStage, .warning,
                    message: LightingUIText.t(
                        "Mọi đèn sân khấu đều tắt. Muốn tắt hết thì dùng Tắt đèn; cảnh tối hẳn dễ bấm nhầm khi ")
                        + LightingUIText.t("đang giảng.")))
        }
        return result
    }

    private static func issue(
        _ kind: SceneIssue.Kind, _ severity: SceneIssue.Severity, groups: [UUID] = [], fixtures: [UUID] = [],
        message: String
    ) -> SceneIssue {
        SceneIssue(kind: kind, severity: severity, groupIDs: groups, fixtureIDs: fixtures, message: message)
    }
}
