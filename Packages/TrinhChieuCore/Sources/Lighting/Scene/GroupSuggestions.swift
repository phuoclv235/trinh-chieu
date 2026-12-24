import Foundation

/// Gom nhóm tự động theo khả năng của chế độ kênh (TL.3 mục 4.3). TL.5 gọi khi giàn chưa có nhóm nào.
public enum GroupSuggestions {
    /// Mã cố định theo loại nhóm: gọi lại không sinh trùng.
    public static let colorGroupID = uuid("6C1A0000-0000-4000-8002-000000000001")
    public static let whitePairGroupID = uuid("6C1A0000-0000-4000-8002-000000000002")
    public static let dimmerGroupID = uuid("6C1A0000-0000-4000-8002-000000000003")

    public static func groups(for rig: LightRig, profiles: RigValidator.ProfileLookup) -> [FixtureGroup] {
        var color: [Fixture] = []
        var whitePair: [Fixture] = []
        var dimmerOnly: [Fixture] = []
        for fixture in rig.fixtures {
            guard let caps = FixtureCapabilities.of(fixture, profiles: profiles) else { continue }
            if caps.hasRGB {
                color.append(fixture)
            } else if caps.hasWhitePair {
                whitePair.append(fixture)
            } else if !caps.hasColorEmitter {
                dimmerOnly.append(fixture)
            }
        }
        func group(_ id: UUID, _ name: String, _ members: [Fixture]) -> FixtureGroup? {
            guard !members.isEmpty else { return nil }
            let ordered = members.sorted { ($0.number, $0.id.uuidString) < ($1.number, $1.id.uuidString) }
            return FixtureGroup(id: id, name: name, members: ordered.map { HeadRef(fixtureID: $0.id) })
        }
        return [
            group(colorGroupID, "RGB", color),
            group(whitePairGroupID, LightingUIText.t("Hai màu"), whitePair),
            group(dimmerGroupID, LightingUIText.t("Đèn trắng"), dimmerOnly),
        ].compactMap { $0 }
    }

    static func uuid(_ text: String) -> UUID { UUID(uuidString: text) ?? UUID() }
}

/// Năm cảnh nền khởi đầu dựng từ các nhóm tự gom (TL.3 mục 4.3). Tên và số là điểm khởi đầu, sửa trong trình soạn.
public enum SceneTemplates {
    /// Mã cố định theo cảnh mẫu (chỉ dùng khi tạo lần đầu).
    static func templateID(_ index: Int) -> UUID {
        GroupSuggestions.uuid(String(format: "6C1A0000-0000-4000-8003-%012X", index))
    }

    public static func starter(rig: LightRig, profiles: RigValidator.ProfileLookup) -> [LightScene] {
        let groups = GroupSuggestions.groups(for: rig, profiles: profiles)
        let ids = Set(groups.map(\.id))
        let lavender = LightColor(red: 0.45, green: 0.30, blue: 1)
        let amber = LightColor(red: 1, green: 0.55, blue: 0.10)
        let warmColor = LightTone.color(LightTone.rgb(forWhiteBalance: 0.15))
        // (tên, đèn màu, đèn hai màu, đèn trắng)
        let table: [(String, LightLook, LightLook, LightLook)] = [
            (
                LightingUIText.t("Sáng đều"), LightLook(intensity: 1, tone: .white(balance: 0.5)),
                LightLook(intensity: 1, tone: .white(balance: 0.5)), LightLook(intensity: 1)
            ),
            (
                LightingUIText.t("Giảng luận"), LightLook(intensity: 0.3, tone: warmColor),
                LightLook(intensity: 0.9, tone: .white(balance: 0.4)), LightLook(intensity: 0.9)
            ),
            (
                LightingUIText.t("Thờ phượng"), LightLook(intensity: 0.8, tone: .color(lavender)),
                LightLook(intensity: 0.5, tone: .white(balance: 0.25)), LightLook(intensity: 0.5)
            ),
            (
                LightingUIText.t("Cầu nguyện"), LightLook(intensity: 0.2, tone: .color(amber)),
                LightLook(intensity: 0.25, tone: .white(balance: 0.15)), LightLook(intensity: 0.25)
            ),
            (
                LightingUIText.t("Nghỉ"), LightLook(intensity: 0.1, tone: warmColor),
                LightLook(intensity: 0.1, tone: .white(balance: 0)),
                LightLook(intensity: 0.1)
            ),
        ]
        return table.enumerated().map { index, row in
            var scene = LightScene(id: templateID(index + 1), name: row.0, rigID: rig.id, position: index)
            for (id, look) in [
                (GroupSuggestions.colorGroupID, row.1), (GroupSuggestions.whitePairGroupID, row.2),
                (GroupSuggestions.dimmerGroupID, row.3),
            ] where ids.contains(id) {
                scene.groups.append(GroupLook(groupID: id, look: look))
            }
            return scene
        }
    }
}
