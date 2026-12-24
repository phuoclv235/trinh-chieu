import CoreGraphics
import CoreModel
import Metal
import QuartzCore

/// Một khung mới nhất của nguồn vào (cửa sổ chụp, sau này camera, NDI). `retain` phải sống tới khi command buffer dựng
/// xong (ví dụ `CVMetalTexture` bọc đệm IOSurface).
public struct InputFrame: @unchecked Sendable {
    public let texture: any MTLTexture
    /// Mốc giờ của khung (`CACurrentMediaTime`).
    public let timestamp: CFTimeInterval
    public let retain: AnyObject?
    /// Chỉnh hình nguồn (N3a.2): ``InputFrameHub`` gắn vào khi trả khung. `nil`: vẽ nguyên khung như trước.
    public var adjust: SourceAdjust?
    /// Khoá màu (TV.7): ``InputFrameHub`` gắn vào khi nguồn bật Khoá màu. `nil`: không khoá.
    public var chroma: ChromaKey.Parameters?

    public init(
        texture: any MTLTexture, timestamp: CFTimeInterval, retain: AnyObject?, adjust: SourceAdjust? = nil,
        chroma: ChromaKey.Parameters? = nil
    ) {
        self.texture = texture
        self.timestamp = timestamp
        self.retain = retain
        self.adjust = adjust
        self.chroma = chroma
    }
}

/// Nơi lõi dựng hình lấy khung của nguồn vào (TZ.3). Gọi từ luồng vẽ của từng đầu ra, mỗi khung một lần.
///
/// Nguồn mất hình thì trả khung cuối đã có (đầu ra giữ hình cuối); chưa từng có khung thì trả `nil` (mục bị bỏ qua,
/// lớp dưới lộ ra, không tô đen).
public protocol InputFrameProvider: Sendable {
    func latestTexture(for id: InputSourceID, consumer: OutputRole) -> InputFrame?
    /// Mặt nạ người mới nhất của camera `id` (TV.5) ở thời điểm `time` (`CACurrentMediaTime`). `nil`: vẽ nguyên khung.
    /// Gọi từ luồng vẽ: không chặn, không chờ mặt nạ.
    func latestMatte(for id: InputSourceID, at time: CFTimeInterval) -> InputMatte?
}

extension InputFrameProvider {
    public func latestMatte(for id: InputSourceID, at time: CFTimeInterval) -> InputMatte? {
        nil
    }
}

/// Mặt nạ người của một camera (TV.5): texture một kênh phủ đúng cả khung camera, mức trộn và ngưỡng viền.
public struct InputMatte: @unchecked Sendable {
    public let texture: any MTLTexture
    /// 0: nguyên khung, 1: tách hẳn. Đổi dần trong ``CutoutTuning/crossfade`` khi bật, tắt hay về nguyên khung.
    public let strength: Float
    /// Ngưỡng viền trên giá trị mặt nạ (0...1).
    public let edge: (lo: Float, hi: Float)

    public init(texture: any MTLTexture, strength: Float, edge: (lo: Float, hi: Float)) {
        self.texture = texture
        self.strength = strength
        self.edge = edge
    }
}

/// Một nguồn khung cho ``InputFrameHub``: chụp màn hình (TZ.4), luồng Zoom qua Cầu nối (TZ.7), sau này camera. Trả
/// khung mới nhất; gọi từ luồng vẽ nên phải nhanh, không chặn (chỉ đọc dưới khoá).
public protocol InputFrameSource: AnyObject, Sendable {
    var id: InputSourceID { get }
    func latestFrame() -> InputFrame?
}

/// Không có nguồn vào nào.
public struct NoInputFrames: InputFrameProvider {
    public init() {}

    public func latestTexture(for id: InputSourceID, consumer: OutputRole) -> InputFrame? { nil }
}

/// Cách đặt khung nguồn có vùng cắt vào một ô: khung đầy đủ của texture (để vẽ kéo giãn) và vùng cắt hiện ra (để
/// giới hạn vùng vẽ). Toạ độ điểm ảnh của đích.
struct CroppedPlacement: Equatable {
    /// Nơi vẽ cả texture (lớn hơn ô khi có cắt).
    let textureRect: CGRect
    /// Phần thấy được: vùng cắt sau khi đặt theo `fit`, giao với ô.
    let visibleRect: CGRect

    /// - Parameters:
    ///   - textureSize: cỡ khung nguồn (điểm ảnh).
    ///   - crop: vùng cắt chuẩn hoá 0...1.
    ///   - rect: ô đích.
    static func make(textureSize: CGSize, crop: UnitRect, rect: CGRect, fit: ContentFit) -> CroppedPlacement? {
        let cropWidth = textureSize.width * crop.width
        let cropHeight = textureSize.height * crop.height
        guard cropWidth > 0, cropHeight > 0, rect.width > 0, rect.height > 0 else { return nil }
        let scaleX = rect.width / cropWidth
        let scaleY = rect.height / cropHeight
        let shown: CGSize
        let scale: CGSize
        switch fit {
        case .fill:
            let factor = max(scaleX, scaleY)
            scale = CGSize(width: factor, height: factor)
            shown = CGSize(width: cropWidth * factor, height: cropHeight * factor)
        case .fit:
            let factor = min(scaleX, scaleY)
            scale = CGSize(width: factor, height: factor)
            shown = CGSize(width: cropWidth * factor, height: cropHeight * factor)
        case .stretch:
            scale = CGSize(width: scaleX, height: scaleY)
            shown = rect.size
        }
        let cropOrigin = CGPoint(x: rect.midX - shown.width / 2, y: rect.midY - shown.height / 2)
        let textureRect = CGRect(
            x: cropOrigin.x - textureSize.width * crop.x * scale.width,
            y: cropOrigin.y - textureSize.height * crop.y * scale.height,
            width: textureSize.width * scale.width,
            height: textureSize.height * scale.height)
        let visible = CGRect(origin: cropOrigin, size: shown).intersection(rect)
        guard !visible.isNull, visible.width > 0, visible.height > 0 else { return nil }
        return CroppedPlacement(textureRect: textureRect, visibleRect: visible)
    }
}
