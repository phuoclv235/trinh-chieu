import Foundation
import Lighting

/// Gom nhóm và năm cảnh khởi đầu lần đầu (TL.5 mục 4.3), hàm thuần.
public enum LightingBootstrap {
    public struct Plan: Sendable, Hashable {
        /// Giàn kèm các nhóm vừa gom.
        public var rig: LightRig
        /// Cảnh khởi đầu (rỗng nếu thư viện đã có cảnh).
        public var scenes: [LightScene]
        /// "Đã gom 2 nhóm: RGB (6 đèn), Hai màu (12 đèn)."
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
        return Plan(rig: next, scenes: scenes, message: message(groups: groups))
    }

    /// "Đã gom 2 nhóm: RGB (6 đèn), Hai màu (12 đèn)." (lời báo kèm Hoàn tác).
    public static func message(groups: [FixtureGroup]) -> String {
        let list = groups.map { LightingUIText.s("%@ (%@ đèn)", "\($0.name)", "\($0.members.count)") }.joined(
            separator: ", ")
        return LightingUIText.s("Đã gom %@ nhóm: %@.", "\(groups.count)", "\(list)")
    }
}
