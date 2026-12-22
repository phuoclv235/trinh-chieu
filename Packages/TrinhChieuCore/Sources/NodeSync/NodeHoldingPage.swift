import CoreModel
import Foundation

// Tệp nguy hiểm: tên trường JSON là hợp đồng giữa máy chủ và máy con (TM.18, khoá `holding` của `config`). Thêm vào kiểu
// tương thích ngược, không tăng `NodeProtocolVersion.current`. Đặc tả gọi là `NodeStandby`; tên `standby` đã dành cho Máy dự
// phòng nóng (TM.11) nên ở đây là "holding".

/// "Trang chờ khi mất liên lạc" của máy con đường xa (TM.18, mục 2.3): một ảnh, hay một video lặp không tiếng, máy chủ chọn.
/// Chưa đặt thì máy con giữ khung cuối. Đọc khoan dung: mã media hỏng là chưa đặt, số giây ngoài khoảng thì kẹp.
public struct NodeHoldingPage: Sendable, Hashable, Codable {
    public static let defaultAfterSeconds = 30
    public static let range = 10...120
    /// Chưa đặt Trang chờ.
    public static let none = NodeHoldingPage()

    public private(set) var mediaID: MediaID?
    /// Mất liên lạc chừng này giây thì hiện; 0 là không bao giờ.
    public private(set) var afterSeconds: Int

    public init(mediaID: MediaID? = nil, afterSeconds: Int = NodeHoldingPage.defaultAfterSeconds) {
        self.mediaID = mediaID.flatMap { MediaFileName.isValidID($0) ? $0 : nil }
        self.afterSeconds = afterSeconds <= 0 ? 0 : min(max(afterSeconds, Self.range.lowerBound), Self.range.upperBound)
    }

    /// Đã đặt tệp và có thời gian chờ.
    public var isActive: Bool { mediaID != nil && afterSeconds > 0 }

    private enum CodingKeys: String, CodingKey {
        case mediaID
        case afterSeconds
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            mediaID: (try? container.decodeIfPresent(MediaID.self, forKey: .mediaID)) ?? nil,
            afterSeconds: ((try? container.decodeIfPresent(Int.self, forKey: .afterSeconds)) ?? nil)
                ?? Self.defaultAfterSeconds)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(mediaID, forKey: .mediaID)
        try container.encode(afterSeconds, forKey: .afterSeconds)
    }

    /// Đuôi tệp coi là video (lặp, tắt tiếng); đuôi khác là ảnh.
    static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]

    /// Cảnh cục bộ của Trang chờ: chỉ một lớp nền, vẽ bằng đường dựng hình sẵn có của máy con.
    public static func scene(
        media: MediaID, fileExtension: String, canvas: PixelSize, playbackID: UUID, startedAt: Date
    ) -> RenderScene {
        let frame = PixelRect(size: canvas)
        let item: RenderItem
        if videoExtensions.contains(fileExtension.lowercased()) {
            let video = VideoRef(
                media: MediaRef(id: media), loop: true, muted: true, playbackID: playbackID, startedAt: startedAt)
            item = .video(video, frame: frame, fit: .fill)
        } else {
            item = .image(MediaRef(id: media), frame: frame, fit: .fill)
        }
        return RenderScene(
            canvasSize: canvas, layers: [RenderLayer(kind: .background, contentID: media.contentUUID, items: [item])])
    }
}

/// Bảng 2.3 của TM.18: mất máy chủ thì màn máy con hiện gì. Thuần; ``NodeClient`` hỏi mỗi lần hẹn giờ ``NodeTimer/holding``.
public enum NodeHoldingPagePolicy {
    public enum Decision: String, Sendable, Hashable {
        /// Giữ khung cuối (hay đang chạy nốt phần đã nhận).
        case keepLast
        /// Hiện Trang chờ.
        case holding
    }

    /// - `lostFor`: số giây kể từ lần cuối nghe được máy chủ.
    /// - `playoutDrained`: phần đã nhận theo độ trễ phát (TM.16) đã chạy hết.
    /// - `mediaAvailable`: tệp Trang chờ đã có đủ trên đĩa máy con.
    /// - `masterSaidBye`: máy chủ thoát có chủ ý, theo "Khi máy chủ thoát".
    public static func decide(
        lostFor: TimeInterval, playoutDrained: Bool, options: NodeHoldingPage, mediaAvailable: Bool,
        masterSaidBye: Bool
    ) -> Decision {
        guard options.isActive, mediaAvailable, playoutDrained, !masterSaidBye, lostFor.isFinite,
            lostFor >= TimeInterval(options.afterSeconds)
        else {
            return .keepLast
        }
        return .holding
    }
}
