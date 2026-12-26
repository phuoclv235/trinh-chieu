import CoreModel
import Foundation
import Lighting
import SwiftUI

/// Bản nháp của cửa sổ Cảnh đèn (TL.5 mục 4.7): cảnh đang soạn, chưa ghi. "Lưu" gửi `saveScene`; đổi cảnh khác khi còn
/// thay đổi thì hỏi trước. `original == nil` là cảnh mới chưa lưu lần nào.
struct LightSceneDraft: Equatable {
    var original: LightScene?
    var scene: LightScene

    init(_ scene: LightScene, isNew: Bool = false) {
        original = isNew ? nil : scene
        self.scene = scene
    }

    var isNew: Bool { original == nil }
    var isDirty: Bool { scene != original }
}

/// Phép và chữ thuần của cửa sổ Cảnh đèn, để test.
enum LightSceneEditing {
    /// Kiểu điều khiển của một Nhóm đèn theo khả năng của đèn trong nhóm.
    enum GroupKind: Equatable {
        /// Có đèn đổi màu: độ sáng và bảng màu.
        case color
        /// Toàn đèn trắng ấm, trắng lạnh: độ sáng và Sắc trắng.
        case white
        /// Chỉ độ sáng.
        case dimmer
    }

    /// Tám màu của bảng màu (mẫu `design/lighting.html?view=scenes`).
    static let palette: [LightColor] = [
        0xFFF1DC, 0xFFB36B, 0xFF5A3C, 0xFF3D8B, 0x8A5CFF, 0x5B6CFF, 0x2FB8FF, 0x3FE0A0,
    ].map(color(hex:))

    static func color(hex: Int) -> LightColor {
        LightColor(
            red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }

    static func kind(of group: FixtureGroup, rig: LightRig, profiles: RigValidator.ProfileLookup) -> GroupKind {
        let caps = group.members.compactMap { member in
            rig.fixture(member.fixtureID).flatMap { FixtureCapabilities.of($0, profiles: profiles) }
        }
        return kind(of: caps)
    }

    static func kind(of fixture: Fixture, profiles: RigValidator.ProfileLookup) -> GroupKind {
        kind(of: FixtureCapabilities.of(fixture, profiles: profiles).map { [$0] } ?? [])
    }

    private static func kind(of caps: [FixtureCapabilities]) -> GroupKind {
        if caps.contains(where: \.hasRGB) { return .color }
        if !caps.isEmpty, caps.allSatisfy(\.hasWhitePair) { return .white }
        if caps.contains(where: \.hasColorEmitter) { return .color }
        return .dimmer
    }

    /// "6 đèn · đổi màu".
    static func groupSubtitle(count: Int, kind: GroupKind) -> String {
        switch kind {
        case .color: return UIText.s("%@ đèn · đổi màu", "\(count)")
        case .white: return UIText.s("%@ đèn · trắng ấm, trắng lạnh", "\(count)")
        case .dimmer: return UIText.s("%@ đèn · chỉ độ sáng", "\(count)")
        }
    }

    /// "Ấm", "Trung tính", "Lạnh".
    static func whiteLabel(_ balance: Double) -> String {
        balance < 0.4
            ? String(localized: "Ấm") : (balance > 0.6 ? String(localized: "Lạnh") : String(localized: "Trung tính"))
    }

    /// Mô tả gọn của một dòng sửa riêng: "Tắt", "100%, Sắc trắng trung tính", "60%, màu".
    static func overrideSummary(_ look: LightLook) -> String {
        if let intensity = look.intensity, intensity <= 0 { return String(localized: "Tắt") }
        var parts: [String] = []
        if let intensity = look.intensity { parts.append(percent(intensity)) }
        switch look.tone {
        case .white(let balance): parts.append(UIText.s("Sắc trắng %@", "\(whiteLabel(balance).lowercased())"))
        case .color: parts.append(String(localized: "màu riêng"))
        case nil: break
        }
        return parts.isEmpty ? String(localized: "Không đổi") : parts.joined(separator: ", ")
    }

    static func percent(_ value: Double) -> String { "\(Int((min(max(value, 0), 1) * 100).rounded()))%" }

    /// Tên cảnh mới không trùng: "Cảnh mới", "Cảnh mới 2"…
    static func newName(existing: [String]) -> String {
        let names = Set(existing)
        if !names.contains("Cảnh mới") { return "Cảnh mới" }
        var index = 2
        while names.contains("Cảnh mới \(index)") { index += 1 }
        return "Cảnh mới \(index)"
    }

    /// Cảnh mới: mọi nhóm có hàng khởi đầu (``LightLook/suggested(for:rig:profiles:)``), đứng cuối danh sách.
    static func newScene(rig: LightRig, profiles: RigValidator.ProfileLookup, scenes: [LightScene]) -> LightScene {
        var scene = LightScene(
            name: newName(existing: scenes.map(\.name)), rigID: rig.id,
            position: (scenes.map(\.position).max() ?? -1) + 1)
        for group in rig.groups where !group.members.isEmpty {
            scene = SceneEditing.setLook(
                LightLook.suggested(for: group, rig: rig, profiles: profiles), group: group.id, in: scene)
        }
        return scene
    }

    /// Hàng đang áp cho một đèn trong cảnh: sửa riêng thắng nhóm (nhóm đầu tiên chứa đèn có hàng).
    static func resolvedLook(fixture id: UUID, scene: LightScene, rig: LightRig) -> LightLook? {
        if let own = scene.fixtures.last(where: { $0.target.fixtureID == id && !$0.look.isEmpty })?.look {
            return own
        }
        for group in rig.groups where group.members.contains(where: { $0.fixtureID == id }) {
            if let look = scene.look(group: group.id), !look.isEmpty { return look }
        }
        return nil
    }

    /// Màu chấm trên sơ đồ (ánh sáng thật nhân độ sáng); `nil` là giữ nguyên theo cảnh trước.
    static func dotColor(_ look: LightLook?) -> LightColor? {
        guard let look else { return nil }
        let tone = (look.tone ?? .white(balance: 0.5)).displayColor
        let level = look.intensity ?? 1
        return LightColor(red: tone.red * level, green: tone.green * level, blue: tone.blue * level)
    }

    /// Hàng chấm của sơ đồ: theo nhóm rồi theo số đèn, mỗi hàng tối đa `perRow` đèn; đèn chưa vào nhóm nào ở cuối.
    static func plotRows(rig: LightRig, perRow: Int = 6) -> [[UUID]] {
        var seen = Set<UUID>()
        var rows: [[UUID]] = []
        let numbers = Dictionary(rig.fixtures.map { ($0.id, $0.number) }, uniquingKeysWith: { first, _ in first })
        func add(_ ids: [UUID]) {
            let fresh = ids.filter { numbers[$0] != nil && seen.insert($0).inserted }
                .sorted { (numbers[$0] ?? 0) < (numbers[$1] ?? 0) }
            let step = max(perRow, 1)
            for start in stride(from: 0, to: fresh.count, by: step) {
                rows.append(Array(fresh[start..<min(start + step, fresh.count)]))
            }
        }
        for group in rig.groups { add(group.members.map(\.fixtureID)) }
        add(rig.fixtures.map(\.id))
        return rows
    }

    /// Vấn đề hiện dưới trình soạn: của ``SceneValidator`` (so tên với mọi cảnh đã lưu), cộng gợi ý của Cảnh đèn chồng.
    static func issues(
        draft: LightScene, rig: LightRig, profiles: RigValidator.ProfileLookup, saved: [LightScene]
    ) -> [SceneIssue] {
        var result = SceneValidator.issues(scene: draft, rig: rig, profiles: profiles, allScenes: saved + [draft])
        if draft.stacking == .overlay {
            let untouched = rig.groups.filter { group in
                !group.members.isEmpty && (draft.look(group: group.id).map(\.isEmpty) ?? true)
            }
            let tail =
                untouched.isEmpty
                ? ""
                : " "
                    + UIText.s(
                        "Nhóm %@ không nhắc tới nên giữ theo cảnh nền.", untouched.map(\.name).joined(separator: ", "))
            result.append(
                SceneIssue(
                    kind: .groupUntouched, severity: .hint, groupIDs: untouched.map(\.id), fixtureIDs: [],
                    message: UIText.s("Cảnh đèn chồng: bật lên trên cảnh nền, nhả ra là về như cũ.%@", "\(tail)")))
        }
        return result
    }

    /// Có vấn đề mức Chặn: khoá nút Lưu.
    static func blocksSave(_ issues: [SceneIssue]) -> Bool { issues.contains { $0.severity == .blocking } }

    /// Đọc số giây gõ tay ("2", "1,5"); sai hay rỗng là `nil`. Kẹp 0...300.
    static func parseSeconds(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(trimmed), value.isFinite else { return nil }
        return LightScene.clampFade(value)
    }

    /// Số giây kiểu Việt cho ô gõ: "2", "1,5".
    static func secondsText(_ value: Double) -> String { LightingLiveText.seconds(value) }

    /// Thứ tự mới sau khi kéo trong một phần (nền hoặc chồng) của danh sách; phần kia giữ nguyên.
    static func reordered(
        _ summaries: [SceneSummary], stacking: LightScene.Stacking, from source: IndexSet, to destination: Int
    ) -> [UUID] {
        var section = summaries.filter { $0.stacking == stacking }.map(\.id)
        section.move(fromOffsets: source, toOffset: destination)
        let other = summaries.filter { $0.stacking != stacking }.map(\.id)
        return stacking == .base ? section + other : other + section
    }

    /// Hàng khởi đầu khi bấm một chấm để sửa riêng: giữ đúng thứ đèn đang ra (nếu cảnh có đặt), không thì sáng hết cỡ
    /// với màu ấm hoặc Sắc trắng trung tính.
    static func startingOverride(current: LightLook?, kind: GroupKind) -> LightLook {
        if let current, !current.isEmpty { return current }
        switch kind {
        case .color: return LightLook(intensity: 1, tone: .color(palette[1]))
        case .white: return LightLook(intensity: 1, tone: .white(balance: 0.5))
        case .dimmer: return LightLook(intensity: 1)
        }
    }

    /// Màu của bảng màu trùng với màu đang chọn (sai lệch dưới nửa bậc 8 bit).
    static func isSame(_ lhs: LightColor, _ rhs: LightColor) -> Bool {
        let step = 0.5 / 255
        return abs(lhs.red - rhs.red) < step && abs(lhs.green - rhs.green) < step && abs(lhs.blue - rhs.blue) < step
    }

    /// Chữ hỏi khi rời cảnh còn thay đổi chưa lưu.
    static func leaveQuestion(name: String) -> String { UIText.s("Cảnh “%@” còn thay đổi chưa lưu.", "\(name)") }

    /// Dòng giữ nguyên của một nhóm đang tắt "Đổi nhóm này".
    static func keepLine(group: String, stacking: LightScene.Stacking) -> String {
        stacking == .overlay
            ? UIText.s("Giữ nguyên: đèn %@ giữ theo cảnh nền.", "\(group)")
            : UIText.s("Giữ nguyên: đèn %@ giữ như cảnh đang chạy trước đó.", "\(group)")
    }

    // MARK: - Chữ của cửa sổ

    static let moduleOffText = String(
        localized: "Mảng Đèn đang tắt. Bật “Dùng điều khiển đèn” ở Cài đặt › Đèn để soạn Cảnh đèn.")
    static let noSceneText = String(localized: "Chưa có Cảnh đèn nào. Bấm “Cảnh mới” để soạn cảnh đầu tiên.")
    static let noGroupsText = String(localized: "Giàn đèn chưa có nhóm. Vào Cài đặt › Đèn, bấm “Gom nhóm tự động”.")
    static let noOverrideText = String(
        localized: "Chưa sửa riêng đèn nào. Bấm một chấm trên sơ đồ bên phải để sửa riêng đèn đó.")
    static let previewOnText =
        String(localized: "Đèn thật đang theo cảnh đang soạn (chưa lưu). Tắt là đèn về cảnh đang chạy trong 0,3 giây.")
    static let previewOffText = String(
        localized: "Bật để đèn thật đổi theo từng lần kéo. Không bật khi đang nhóm, trừ khi cần.")

    static func runHelp(isDirty: Bool, isNew: Bool) -> String {
        if isNew { return String(localized: "Lưu cảnh trước khi chạy") }
        return isDirty
            ? String(localized: "Chạy bản đã lưu; bấm Lưu để chạy bản đang soạn")
            : String(localized: "Chạy cảnh này ra đèn")
    }

    /// Biểu tượng và nhãn trợ năng của từng mức vấn đề.
    static func issueStyle(_ severity: SceneIssue.Severity) -> (systemImage: String, label: String) {
        switch severity {
        case .blocking: return ("nosign", String(localized: "Chặn lưu"))
        case .warning: return ("exclamationmark.triangle", String(localized: "Nên sửa"))
        case .hint: return ("info.circle", String(localized: "Gợi ý"))
        }
    }

    /// Tên bản sao không trùng: "Giảng luận (bản sao)", "Giảng luận (bản sao 2)"…
    static func copyName(of name: String, existing: [String]) -> String {
        let names = Set(existing)
        let first = "\(name) (bản sao)"
        if !names.contains(first) { return first }
        var index = 2
        while names.contains("\(name) (bản sao \(index))") { index += 1 }
        return "\(name) (bản sao \(index))"
    }
}
