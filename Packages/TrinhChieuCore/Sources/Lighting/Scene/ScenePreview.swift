import Foundation

/// Ô màu của một nhóm trên nút cảnh và trình soạn.
public struct GroupSwatch: Sendable, Hashable, Identifiable {
    public var groupID: UUID
    public var name: String
    /// Màu hiển thị RGB; `nil` khi cảnh không đặt màu cho nhóm.
    public var color: LightColor?
    /// `nil` khi cảnh không đặt độ sáng cho nhóm (giữ nguyên theo cảnh trước).
    public var intensity: Double?
    /// Có đèn trong nhóm được sửa riêng.
    public var hasOverride: Bool

    public var id: UUID { groupID }
}

/// Xem trước cảnh khi chưa cắm dây (TL.3 mục 4.3): vẽ đúng thứ sẽ ra đèn.
public enum ScenePreview {
    public static func swatches(
        scene: LightScene, rig: LightRig, profiles: RigValidator.ProfileLookup
    ) -> [GroupSwatch] {
        let overridden = Set(scene.fixtures.filter { !$0.look.isEmpty }.map(\.target.fixtureID))
        return rig.groups.map { group in
            let look = scene.look(group: group.id)
            return GroupSwatch(
                groupID: group.id, name: group.name, color: look?.tone?.displayColor,
                intensity: look?.intensity.map(unitClamp),
                hasOverride: group.members.contains { overridden.contains($0.fixtureID) })
        }
    }
}
