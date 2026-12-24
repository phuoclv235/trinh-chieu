import Foundation

/// Phép sửa Cảnh đèn (TL.3 mục 4.3): hàm thuần trả cảnh mới.
public enum SceneEditing {
    /// Đặt hàng của một nhóm (thay dòng cũ, bỏ dòng trùng). Hàng rỗng là xoá dòng (nhóm giữ nguyên theo cảnh trước).
    public static func setLook(_ look: LightLook, group: UUID, in scene: LightScene) -> LightScene {
        var copy = scene
        let index = copy.groups.firstIndex { $0.groupID == group }
        copy.groups.removeAll { $0.groupID == group }
        guard !look.isEmpty else { return copy }
        copy.groups.insert(
            GroupLook(groupID: group, look: look), at: min(index ?? copy.groups.count, copy.groups.count))
        return copy
    }

    /// Sửa riêng một đèn (hoặc một đầu). Hàng rỗng là bỏ sửa riêng.
    public static func setLook(_ look: LightLook, fixture target: HeadRef, in scene: LightScene) -> LightScene {
        var copy = scene
        let index = copy.fixtures.firstIndex { $0.target == target }
        copy.fixtures.removeAll { $0.target == target }
        guard !look.isEmpty else { return copy }
        copy.fixtures.insert(
            FixtureLook(target: target, look: look), at: min(index ?? copy.fixtures.count, copy.fixtures.count))
        return copy
    }

    /// Bỏ mọi sửa riêng của một đèn (cả đèn và từng đầu).
    public static func clearOverride(fixture id: UUID, in scene: LightScene) -> LightScene {
        var copy = scene
        copy.fixtures.removeAll { $0.target.fixtureID == id }
        return copy
    }

    /// Bản sao: mã mới, tên thêm "(bản sao)", đứng ngay sau cảnh gốc.
    public static func duplicate(_ scene: LightScene, id: UUID = UUID()) -> LightScene {
        var copy = scene
        copy.id = id
        copy.name = scene.name + LightingUIText.t(" (bản sao)")
        copy.position = scene.position + 1
        return copy
    }

    /// Xếp lại theo danh sách mã: `position` liền nhau từ 0 theo `order`; cảnh không có trong `order` đứng sau theo
    /// thứ tự cũ. Mã lạ trong `order` bị bỏ qua.
    public static func reorder(_ order: [UUID], in scenes: [LightScene]) -> [LightScene] {
        let sorted = sortedForDisplay(scenes)
        var placed: [LightScene] = []
        var seen = Set<UUID>()
        for id in order where !seen.contains(id) {
            if let scene = sorted.first(where: { $0.id == id }) {
                placed.append(scene)
                seen.insert(id)
            }
        }
        placed += sorted.filter { !seen.contains($0.id) }
        return placed.enumerated().map { index, scene in
            var copy = scene
            copy.position = index
            return copy
        }
    }

    /// Thứ tự hiển thị: `position`, rồi tên, rồi mã.
    public static func sortedForDisplay(_ scenes: [LightScene]) -> [LightScene] {
        scenes.sorted { lhs, rhs in
            if lhs.position != rhs.position { return lhs.position < rhs.position }
            if lhs.name != rhs.name { return lhs.name < rhs.name }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}

extension LightLook {
    /// Giá trị khởi đầu cho hàng mới trong trình soạn: độ sáng 0,8; nhóm toàn đèn hai màu thì sắc trắng trung tính,
    /// nhóm có đèn màu thì màu trắng. Nhờ vậy cảnh soạn từ giao diện luôn có màu.
    public static func suggested(
        for group: FixtureGroup, rig: LightRig, profiles: RigValidator.ProfileLookup
    ) -> LightLook {
        let caps = group.members.compactMap { member in
            rig.fixture(member.fixtureID).flatMap { FixtureCapabilities.of($0, profiles: profiles) }
        }
        if !caps.isEmpty, caps.allSatisfy({ $0.hasWhitePair && !$0.hasRGB }) {
            return LightLook(intensity: 0.8, tone: .white(balance: 0.5))
        }
        if caps.contains(where: \.hasColorEmitter) { return LightLook(intensity: 0.8, tone: .color(.white)) }
        return LightLook(intensity: 0.8)
    }
}
