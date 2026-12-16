import Foundation

/// Dựng ảnh chụp cho máy đèn từ trạng thái phát (TL.3 mục 5.6). Hàm thuần.
///
/// Dải ưu tiên: cảnh nền cũ đang bị thay `0..<n`, cảnh nền hiện tại `n` (luôn cao hơn mọi cảnh nền cũ, để độ sáng mờ
/// chéo thẳng), Cảnh đèn chồng 1000, Xem thử trên đèn 9000, Tắt đèn 10000.
public enum LightingSnapshotBuilder {
    public static let overlayPriority = 1_000
    public static let previewPriority = 9_000
    public static let blackoutPriority = 10_000
    public static let blackoutSourceID = UUID(uuidString: "6C1A0000-0000-4000-8004-000000000001") ?? UUID()

    public static func snapshot(
        playback: LightingPlayback, rig: LightRig, profiles: RigValidator.ProfileLookup, revision: UInt64
    ) -> LightingSnapshot {
        LightingSnapshot(
            revision: revision, rig: rig, profiles: profiles, sources: sources(playback: playback, rig: rig),
            grandMaster: unitClamp(playback.grandMaster), blackout: false)
    }

    public static func sources(playback: LightingPlayback, rig: LightRig) -> [ActiveSource] {
        var result: [ActiveSource] = []
        for (index, run) in playback.outgoing.enumerated() { result.append(run.source(priority: index)) }
        if let base = playback.base { result.append(base.source(priority: playback.outgoing.count)) }
        for run in playback.overlays { result.append(run.source(priority: overlayPriority)) }
        for run in playback.releasingPreviews { result.append(run.source(priority: previewPriority)) }
        if let preview = playback.preview { result.append(preview.source(priority: previewPriority)) }
        if let blackout = playback.blackout { result.append(blackout.source(values: blackoutValues(rig))) }
        return result
    }

    /// Độ sáng 0 cho mọi đèn không có cờ `keepsOnBlackout`.
    static func blackoutValues(_ rig: LightRig) -> [AttributeKey: LightValue] {
        var values: [AttributeKey: LightValue] = [:]
        for fixture in rig.fixtures where !fixture.keepsOnBlackout {
            values[AttributeKey(fixtureID: fixture.id, attribute: .dimmer)] = .level(0)
        }
        return values
    }
}
