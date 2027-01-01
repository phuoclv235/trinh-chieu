import Foundation

/// Ai trong phòng Zoom được nghe ra hội trường, theo Sân khấu đang lên (TZ.10, lõi chọn tiếng cho TZ.13a).
///
/// Hàm thuần: bộ trộn của TZ.13a gọi mỗi khi Sân khấu hay danh sách người dự đổi, rồi mờ tiếng người được bật, tắt
/// (không cắt cụt). Người bị tắt tiếng tay (``muted``) không bao giờ được nghe, kể cả khi đang tiêu điểm.
public struct StageAudioPolicy: Sendable, Hashable, Codable {
    public enum Mode: String, Sendable, Hashable, Codable, CaseIterable {
        /// Mọi người dự (như ứng dụng Zoom). Mặc định.
        case everyone
        /// Chỉ người đang có khung trên Sân khấu (trang đang hiện, dải đang hiện).
        case onStage
        /// Chỉ người lớn: tiêu điểm, cạnh nhau, người nói của Chia sẻ kèm người nói. Lưới thì như ``onStage``.
        case featured
        /// Chỉ người đang nói (đã có quán tính).
        case speaker
    }

    public var mode: Mode
    /// Mã người dự bị tắt tiếng tay ở bảng Sân khấu.
    public var muted: Set<UInt32>

    public init(mode: Mode = .everyone, muted: Set<UInt32> = []) {
        self.mode = mode
        self.muted = muted
    }

    /// Người dự được nghe. Không bao giờ có chính Cầu nối, mã trong `excluded` (Cầu nối khác của Hệ thống) hay màn
    /// chia sẻ (tiếng chia sẻ đi theo người chia sẻ).
    public func audibleParticipants(
        roster: ZoomRoster, frame: StageFrame, speaker: UInt32?, excluded: Set<UInt32> = []
    ) -> Set<UInt32> {
        let present = Set(roster.participants.filter { !$0.isSelf && !excluded.contains($0.id) }.map(\.id))
        let chosen: Set<UInt32>
        switch mode {
        case .everyone:
            chosen = present
        case .onStage:
            chosen = Self.people(in: frame.targets, roster: roster)
        case .featured:
            let main = frame.targets.filter { $0.role == .main }
            chosen = Self.people(in: main.isEmpty ? frame.targets : main, roster: roster)
        case .speaker:
            chosen = speaker.map { Set([$0]) } ?? []
        }
        return chosen.intersection(present).subtracting(muted)
    }

    /// Người có khung; màn chia sẻ trên Sân khấu tính người chia sẻ (L22: tiếng chia sẻ đi theo người đó).
    private static func people(in targets: [StageTarget], roster: ZoomRoster) -> Set<UInt32> {
        var result: Set<UInt32> = []
        for target in targets {
            switch target.id {
            case .participant(let id):
                result.insert(id)
            case .share(let shareID):
                if let owner = roster.shares.first(where: { $0.id == shareID })?.ownerID {
                    result.insert(owner)
                }
            }
        }
        return result
    }
}

/// Hình của một khung người lúc luồng chưa tới (lướt trang, người mới đăng ký): khung hiện thẻ tên, khung hình đầu
/// tiên tới thì hình rõ dần đè lên thẻ tên; đổi sang luồng nét hơn (180p lên 720p khi tiêu điểm) thì hoà tan, không
/// nháy đen (`TZ.10-san-khau-zoom.md` mục 3.3, 8.3).
public enum StageVideoFade {
    /// Hình rõ dần khi khung hình đầu tiên tới.
    public static let firstFrameSeconds = 0.2
    /// Hoà tan khi đổi sang luồng nét hơn.
    public static let upgradeSeconds = 0.15
    /// Người dự tắt camera: hình mờ hẳn về thẻ tên trong chừng này, cùng lúc khung thu về thẻ (Phuoc 2026-12-31
    /// "tôi muốn chuyển liền"; ``StageVideoLevels``).
    public static let cameraOffSeconds = 0.12

    /// Độ rõ của hình (0: chỉ thẻ tên, 1: chỉ hình) lúc `now`, khi khung hình đầu tiên tới lúc `firstFrame` (`nil`:
    /// chưa tới). Đồng hồ lùi thì coi như chưa trôi.
    public static func videoOpacity(firstFrame: Duration?, now: Duration) -> Double {
        guard let firstFrame else {
            return 0
        }
        return progress(from: firstFrame, to: now, seconds: firstFrameSeconds)
    }

    /// Phần của luồng nét hơn khi hoà tan, bắt đầu lúc khung đầu của luồng mới tới (`nil`: chưa tới, vẫn vẽ luồng cũ
    /// phóng to).
    public static func upgradeMix(sharpFrame: Duration?, now: Duration) -> Double {
        guard let sharpFrame else {
            return 0
        }
        return progress(from: sharpFrame, to: now, seconds: upgradeSeconds)
    }

    private static func progress(from start: Duration, to now: Duration, seconds: Double) -> Double {
        let elapsed = (now - start).stageSeconds
        guard elapsed.isFinite, elapsed > 0 else {
            return 0
        }
        return min(1, elapsed / seconds)
    }
}
