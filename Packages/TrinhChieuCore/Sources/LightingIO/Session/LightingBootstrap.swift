import Foundation
import Lighting

/// Gom nhóm và năm cảnh khởi đầu lần đầu (TL.5 mục 4.3), hàm thuần.
public enum LightingBootstrap {
    public struct Plan: Sendable, Hashable {
        /// Giàn kèm các nhóm vừa gom.
        public var rig: LightRig
        /// Cảnh khởi đầu (rỗng nếu thư viện đã có cảnh).
        public var scenes: [LightScene]
        /// "Đã gom 2 nhóm: Đèn màu (6 đèn), Đèn hai màu (12 đèn)."
        public var message: String
    }

    /// Giàn có đèn mà chưa có nhóm: trả nhóm của ``GroupSuggestions``; đúng lúc đó mà chưa có cảnh nào thì kèm năm
    /// cảnh của ``SceneTemplates``. Còn lại `nil` (xoá hết cảnh về sau không tự sinh lại).
    public static func plan(rig: LightRig, profiles: RigValidator.ProfileLookup, sceneCount: Int) -> Plan? {
        guard !rig.fixtures.isEmpty, rig.groups.isEmpty else { return nil }
        let groups = GroupSuggestions.groups(for: rig, profiles: profiles)
        guard !groups.isEmpty else { return nil }
        var next = rig
        next.groups = groups
        let scenes = sceneCount == 0 ? SceneTemplates.starter(rig: next, profiles: profiles) : []
        let list = groups.map { "\($0.name) (\($0.members.count) đèn)" }.joined(separator: ", ")
        return Plan(rig: next, scenes: scenes, message: "Đã gom \(groups.count) nhóm: \(list).")
    }
}
