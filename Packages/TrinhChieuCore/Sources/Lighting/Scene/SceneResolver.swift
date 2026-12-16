import Foundation

/// Đèn làm được gì theo chế độ kênh, cho Cảnh đèn (TL.3 mục 4.2).
public struct FixtureCapabilities: Sendable, Hashable {
    /// Có cả kênh trắng ấm và trắng lạnh.
    public var hasWhitePair: Bool
    /// Có kênh màu bất kỳ (đỏ, lục, lam, trắng, hổ phách, CMY…), kể cả trắng ấm lạnh.
    public var hasColorEmitter: Bool
    /// Có đỏ, lục, lam (đèn màu).
    public var hasRGB: Bool

    /// `nil` khi không tra được loại hay chế độ.
    public static func of(_ fixture: Fixture, profiles: RigValidator.ProfileLookup) -> FixtureCapabilities? {
        guard let mode = profiles[fixture.profileID]?.mode(fixture.modeID) else { return nil }
        return of(mode)
    }

    public static func of(_ mode: FixtureMode) -> FixtureCapabilities {
        let attributes = Set(mode.channels.map(\.attribute))
        return FixtureCapabilities(
            hasWhitePair: attributes.contains(.warmWhite) && attributes.contains(.coolWhite),
            hasColorEmitter: attributes.contains { $0.family == .color && $0 != .colorWheel && $0 != .colorMacro },
            hasRGB: attributes.isSuperset(of: [.red, .green, .blue]))
    }
}

/// Đổi Cảnh đèn thành giá trị cho máy đèn (TL.3 mục 4.2). Hàm thuần; kết quả không phụ thuộc thứ tự nhóm trong tệp.
///
/// Giới hạn đã biết: đặt độ sáng cho MỘT đầu của đèn nhiều đầu có kênh độ sáng chung thì máy đèn bỏ qua (không có
/// khoá cho đầu đó). Giàn hiện tại không có đèn nhiều đầu.
public enum SceneResolver {
    /// Các thuộc tính màu mà một tông đặt; đặt tông mới thì xoá các khoá này của cùng đầu trước.
    static let toneAttributes: [LightAttribute] = [.color, .warmWhite, .coolWhite]

    public static func values(
        scene: LightScene, rig: LightRig, profiles: RigValidator.ProfileLookup
    ) -> [AttributeKey: LightValue] {
        var result: [AttributeKey: LightValue] = [:]
        var capabilities: [UUID: FixtureCapabilities] = [:]
        for fixture in rig.fixtures {
            if let caps = FixtureCapabilities.of(fixture, profiles: profiles) { capabilities[fixture.id] = caps }
        }
        // 1. Nhóm theo thứ tự trong Giàn đèn: nhóm đứng sau thắng.
        for group in rig.groups {
            guard let look = scene.look(group: group.id), !look.isEmpty else { continue }
            for member in group.members {
                apply(look, to: member, capabilities: capabilities, into: &result, overridesHeads: false)
            }
        }
        // 2. Sửa riêng: cả đèn trước, từng đầu sau (đầu thắng cả đèn); cùng đích thì dòng sau thắng.
        let overrides = scene.fixtures.enumerated().sorted { lhs, rhs in
            let left = (lhs.element.target.head == nil ? 0 : 1, lhs.offset)
            let right = (rhs.element.target.head == nil ? 0 : 1, rhs.offset)
            return left < right
        }.map(\.element)
        for item in overrides where !item.look.isEmpty {
            apply(item.look, to: item.target, capabilities: capabilities, into: &result, overridesHeads: true)
        }
        return result
    }

    /// Áp một hàng cho một thành viên. `overridesHeads`: sửa riêng cả đèn thì xoá cả giá trị từng đầu do nhóm đặt.
    private static func apply(
        _ look: LightLook, to target: HeadRef, capabilities: [UUID: FixtureCapabilities],
        into result: inout [AttributeKey: LightValue], overridesHeads: Bool
    ) {
        guard let caps = capabilities[target.fixtureID] else { return }
        if let intensity = look.intensity {
            if overridesHeads && target.head == nil { removeHeadKeys(target.fixtureID, [.dimmer], &result) }
            result[AttributeKey(fixtureID: target.fixtureID, head: target.head, attribute: .dimmer)] = .level(
                unitClamp(intensity))
        }
        guard let tone = look.tone, caps.hasColorEmitter else { return }
        for attribute in toneAttributes {
            result[AttributeKey(fixtureID: target.fixtureID, head: target.head, attribute: attribute)] = nil
        }
        if overridesHeads && target.head == nil { removeHeadKeys(target.fixtureID, toneAttributes, &result) }
        func key(_ attribute: LightAttribute) -> AttributeKey {
            AttributeKey(fixtureID: target.fixtureID, head: target.head, attribute: attribute)
        }
        switch tone {
        case .color(let color):
            result[key(.color)] = .color(color.sanitized)
        case .white(let balance):
            let t = unitClamp(balance)
            if caps.hasWhitePair {
                result[key(.warmWhite)] = .level(min(1, 2 * (1 - t)))
                result[key(.coolWhite)] = .level(min(1, 2 * t))
            } else {
                result[key(.color)] = .color(LightTone.rgb(forWhiteBalance: t))
            }
        }
    }

    private static func removeHeadKeys(
        _ fixtureID: UUID, _ attributes: [LightAttribute], _ result: inout [AttributeKey: LightValue]
    ) {
        for key in result.keys where key.fixtureID == fixtureID && key.head != nil && attributes.contains(key.attribute)
        {
            result[key] = nil
        }
    }
}
