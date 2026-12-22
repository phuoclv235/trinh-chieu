import CoreModel
import Foundation

// Tệp nguy hiểm: tên trường JSON là hợp đồng giữa máy chủ và máy con (TM.18, khoá `holding` của `config`). Thêm vào kiểu
// tương thích ngược, không tăng `NodeProtocolVersion.current`. Đặc tả gọi là `NodeStandby`; tên `standby` đã dành cho Máy dự
// phòng nóng (TM.11) nên ở đây là "holding".

/// "Trang chờ khi mất liên lạc" của máy con đường xa (TM.18, mục 2.3): ảnh Hệ thống cấp sẵn (`mediaID` trống, máy con tự
/// vẽ, không cần chép tệp), hay một ảnh, một video lặp không tiếng máy chủ chọn. Đọc khoan dung: mã media hỏng là dùng
/// ảnh cấp sẵn, số giây ngoài khoảng thì kẹp.
public struct NodeHoldingPage: Sendable, Hashable, Codable {
    public static let defaultAfterSeconds = 30
    public static let range = 10...120
    /// Không bao giờ hiện: giữ khung cuối.
    public static let none = NodeHoldingPage(afterSeconds: 0)
    /// Mặc định của máy con đường xa (Phuoc duyệt 2026-12-22): ảnh cấp sẵn, sau 30 giây.
    public static let builtIn = NodeHoldingPage()

    public private(set) var mediaID: MediaID?
    /// Mất liên lạc chừng này giây thì hiện; 0 là không bao giờ.
    public private(set) var afterSeconds: Int

    public init(mediaID: MediaID? = nil, afterSeconds: Int = NodeHoldingPage.defaultAfterSeconds) {
        self.mediaID = mediaID.flatMap { MediaFileName.isValidID($0) ? $0 : nil }
        self.afterSeconds = afterSeconds <= 0 ? 0 : min(max(afterSeconds, Self.range.lowerBound), Self.range.upperBound)
    }

    /// Có lúc nào đó sẽ hiện (tệp riêng hay ảnh cấp sẵn).
    public var isActive: Bool { afterSeconds > 0 }

    /// Bản có hiệu lực của một máy con: máy chủ không gửi gì thì đường xa dùng ``builtIn``, mạng nội bộ không bao giờ hiện.
    public static func effective(_ value: NodeHoldingPage?, link: NodeLink) -> NodeHoldingPage {
        value ?? (link == .far ? .builtIn : .none)
    }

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

    /// Dòng chữ trên Trang chờ cấp sẵn.
    public static let builtInText = "Đang nối lại với hội trường chính"
    /// Nền tối của Trang chờ cấp sẵn: màu giữa của ảnh thu nhỏ trong mẫu TM.18m (cảnh không có kiểu nền chuyển màu).
    public static let builtInColor = RGBA(red: 0x16, green: 0x1E, blue: 0x28)
    private static let builtInID = UUID(uuid: (0x54, 0x4D, 0x31, 0x38, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 1))

    /// Cảnh cục bộ của Trang chờ cấp sẵn: nền tối và một dòng chữ, máy con tự vẽ nên không cần tệp nào.
    public static func builtInScene(canvas: PixelSize) -> RenderScene {
        let style = TextStyle(
            fontWeight: 600, fontSize: canvas.height * 0.055, color: RGBA(red: 0xA7, green: 0xA6, blue: 0xAA),
            alignment: .center, verticalAlignment: .middle)
        let text = TextBlock(
            string: builtInText.precomposedStringWithCanonicalMapping, style: ResolvedTextStyle(style),
            autoFit: AutoFit(mode: .shrink, minScale: 0.4), maxLines: 2)
        let frame = PixelRect(size: canvas)
        let inset = PixelRect(
            x: canvas.width * 0.08, y: canvas.height * 0.3, width: canvas.width * 0.84, height: canvas.height * 0.4)
        return RenderScene(
            canvasSize: canvas,
            layers: [
                RenderLayer(
                    kind: .background, contentID: builtInID,
                    items: [.color(builtInColor, frame: frame), .text(text, frame: inset)])
            ])
    }
}

/// Bảng 2.3 của TM.18: mất máy chủ thì màn máy con hiện gì. Thuần; ``NodeClient`` hỏi mỗi lần hẹn giờ ``NodeTimer/holding``.
public enum NodeHoldingPagePolicy {
    public enum Decision: String, Sendable, Hashable {
        /// Giữ khung cuối (hay đang chạy nốt phần đã nhận).
        case keepLast
        /// Hiện tệp Trang chờ máy chủ chọn.
        case holding
        /// Hiện Trang chờ cấp sẵn: chưa chọn tệp, hay tệp đã chọn chưa có trên đĩa.
        case builtIn
    }

    /// - `lostFor`: số giây kể từ lần cuối nghe được máy chủ.
    /// - `playoutDrained`: phần đã nhận theo độ trễ phát (TM.16) đã chạy hết.
    /// - `mediaAvailable`: tệp Trang chờ đã có đủ trên đĩa máy con.
    /// - `masterSaidBye`: máy chủ thoát có chủ ý, theo "Khi máy chủ thoát".
    public static func decide(
        lostFor: TimeInterval, playoutDrained: Bool, options: NodeHoldingPage, mediaAvailable: Bool,
        masterSaidBye: Bool
    ) -> Decision {
        guard options.isActive, playoutDrained, !masterSaidBye, lostFor.isFinite,
            lostFor >= TimeInterval(options.afterSeconds)
        else {
            return .keepLast
        }
        return options.mediaID != nil && mediaAvailable ? .holding : .builtIn
    }
}
