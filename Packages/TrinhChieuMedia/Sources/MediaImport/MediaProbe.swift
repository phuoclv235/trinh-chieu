import AVFoundation
import CoreGraphics
import CoreMedia
import CoreModel
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Thông tin đọc được từ một tệp media.
public struct MediaProbeResult: Sendable, Hashable {
    /// Kích thước điểm ảnh đã tính hướng xoay (ảnh: EXIF; video: `preferredTransform`).
    public var pixelSize: PixelSize?
    /// Thời lượng (giây) của video, âm thanh.
    public var duration: Double?
    /// Mã nén: FourCC của video, âm thanh (`avc1`, `hvc1`, `ap4h`, `aac `) hoặc kiểu tệp ảnh (`public.png`).
    public var codec: String?
    /// Có kênh trong suốt (PNG, HEVC có alpha, ProRes 4444).
    public var hasAlpha: Bool
    /// Có rãnh âm thanh.
    public var hasAudio: Bool
    /// AVFoundation phát được (ảnh: đọc được). `false` thì vẫn nhập, giao diện hiện cảnh báo.
    public var playable: Bool

    public init(
        pixelSize: PixelSize? = nil, duration: Double? = nil, codec: String? = nil, hasAlpha: Bool = false,
        hasAudio: Bool = false, playable: Bool
    ) {
        self.pixelSize = pixelSize
        self.duration = duration
        self.codec = codec
        self.hasAlpha = hasAlpha
        self.hasAudio = hasAudio
        self.playable = playable
    }

    /// Không đọc được gì: tệp hỏng hoặc định dạng AVFoundation không hỗ trợ.
    public static let unreadable = MediaProbeResult(playable: false)
}

/// Đọc thông tin media và tạo ảnh thu nhỏ.
///
/// `MediaAssetInfo` (định dạng tệp `media/<id>.json`) ghi `pixelSize`, `duration` và (video đọc được, T1.19) `hasAudio`;
/// `codec`, `hasAlpha`, `playable` nằm trong ``MediaProbeResult`` để giao diện dùng ngay, chưa ghi xuống tệp.
public enum MediaProbe {
    /// Cạnh dài nhất của ảnh thu nhỏ.
    public static let thumbnailMaxPixelSize = 320

    /// Đọc thông tin. Không ném lỗi: tệp hỏng hoặc không phát được cho kết quả `playable == false`.
    public static func probe(url: URL, kind: MediaKind) async -> MediaProbeResult {
        switch kind {
        case .image:
            return probeImage(url)
        case .video, .audio:
            do {
                return try await probeAudiovisual(url)
            } catch {
                return .unreadable
            }
        }
    }

    /// Ghi kích thước, thời lượng vào thông tin media; với video đọc được, ghi cả có tiếng hay không (mặc định gợi ý
    /// của Khi phát hết dựa vào đây). Tệp không đọc được giữ `hasAudio` như cũ: không biết khác với không có tiếng.
    public static func apply(_ result: MediaProbeResult, to info: MediaAssetInfo) -> MediaAssetInfo {
        var updated = info
        if let pixelSize = result.pixelSize { updated.pixelSize = pixelSize }
        if let duration = result.duration { updated.duration = duration }
        if info.kind == .video, result.playable { updated.hasAudio = result.hasAudio }
        return updated
    }

    /// Ảnh đại diện mặc định của video lấy khung ở giây này (Phuoc 2026-12-11: "lấy frame lúc 3s"): giây đầu thường
    /// là màn đen hay chữ mờ dần.
    public static let defaultVideoThumbnailSeconds = 3.0

    /// `.cache/thumbs/<mã>.3s.jpg` trong thư mục thư viện: ảnh đệm tạo lại được. Tên có `.3s` để ảnh đệm cũ (khung
    /// giây thứ 1) tự bị bỏ qua, không cần xoá.
    public static func thumbnailURL(libraryRoot: URL, id: MediaID) -> URL {
        libraryRoot.appendingPathComponent(".cache/thumbs", isDirectory: true)
            .appendingPathComponent(id.rawValue + ".3s.jpg")
    }

    /// `media-thumbs/<mã>.jpg`: ảnh đại diện người dùng chọn. Nằm ngoài `.cache` vì không dựng lại được; có tệp này
    /// thì thẻ dùng nó thay ảnh tự tạo. Thư mục chỉ có ảnh, không đổi định dạng tệp nào có sẵn.
    public static func customThumbnailURL(libraryRoot: URL, id: MediaID) -> URL {
        libraryRoot.appendingPathComponent("media-thumbs", isDirectory: true)
            .appendingPathComponent(id.rawValue + ".jpg")
    }

    /// Thời điểm (giây) lấy khung làm ảnh đại diện mặc định: giây thứ 3; video ngắn hơn 3 giây lấy khung giữa;
    /// chưa biết thời lượng thì vẫn thử giây thứ 3 (bộ tạo ảnh tự lùi về khung cuối nếu video ngắn hơn).
    public static func videoThumbnailTime(duration: Double?) -> Double {
        guard let duration, duration.isFinite, duration > 0 else { return defaultVideoThumbnailSeconds }
        return duration >= defaultVideoThumbnailSeconds ? defaultVideoThumbnailSeconds : duration / 2
    }

    /// Đưa một thời điểm người dùng chọn về trong video: âm hay không hợp lệ thành 0, quá cuối thành khung giữa của
    /// đoạn cuối (lấy đúng khung cuối hay bị đen ở vài bộ mã hoá).
    public static func clampedThumbnailTime(_ seconds: Double, duration: Double?) -> Double {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        guard let duration, duration.isFinite, duration > 0 else { return seconds }
        return min(seconds, max(0, duration - 0.1))
    }

    /// Tạo ảnh thu nhỏ JPEG cạnh dài tối đa 320 px. Video lấy khung ở `seconds` (mặc định:
    /// ``videoThumbnailTime(duration:)``). Trả `false` khi không tạo được (âm thanh, tệp hỏng, video không giải mã
    /// được).
    @discardableResult
    public static func makeThumbnail(
        for url: URL, kind: MediaKind, to destination: URL, at seconds: Double? = nil
    ) async -> Bool {
        let image: CGImage?
        switch kind {
        case .image:
            image = imageThumbnail(url)
        case .video:
            image = await videoThumbnail(url, at: seconds)
        case .audio:
            image = nil
        }
        guard let image, !Task.isCancelled else { return false }
        return writeJPEG(image, to: destination)
    }

    // MARK: - Ảnh

    static func probeImage(_ url: URL) -> MediaProbeResult {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return .unreadable }
        var width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue
        var height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue
        // Hướng EXIF 5 đến 8: ảnh xoay 90 độ khi hiển thị.
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        if orientation >= 5 { swap(&width, &height) }
        var pixelSize: PixelSize?
        if let width, let height { pixelSize = PixelSize(width: width, height: height) }
        let hasAlpha = (properties[kCGImagePropertyHasAlpha] as? Bool) ?? false
        let codec = CGImageSourceGetType(source).map { $0 as String }
        return MediaProbeResult(pixelSize: pixelSize, codec: codec, hasAlpha: hasAlpha, playable: true)
    }

    /// Ảnh đại diện từ một tệp ảnh người dùng chọn: thu nhỏ rồi ghi JPEG. `false` khi ảnh không đọc được.
    @discardableResult
    public static func makeThumbnail(fromImage url: URL, to destination: URL) -> Bool {
        guard let image = imageThumbnail(url) else { return false }
        return writeJPEG(image, to: destination)
    }

    /// Ảnh thu nhỏ từ dữ liệu ảnh đã đọc sẵn (qua ``MediaFileAccess``): không chạm đĩa, ổ NAS treo không giữ luồng.
    /// `false` khi dữ liệu hỏng.
    @discardableResult
    public static func makeThumbnail(fromImageData data: Data, to destination: URL) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = imageThumbnail(source)
        else { return false }
        return writeJPEG(image, to: destination)
    }

    /// Ảnh có kênh trong suốt, đọc từ phần đầu tệp (thuộc tính, không giải mã ảnh). `false` khi không đọc được.
    public static func imageHasAlpha(headerData data: Data) -> Bool {
        // Tệp nhỏ hơn phần đầu đã đọc thì dữ liệu là cả tệp; tệp lớn hơn thì dữ liệu bị cắt: đọc theo kiểu nạp dần.
        var properties: [CFString: Any]?
        if let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 {
            properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        }
        if properties == nil {
            let source = CGImageSourceCreateIncremental(nil)
            CGImageSourceUpdateData(source, data as CFData, false)
            properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        }
        return (properties?[kCGImagePropertyHasAlpha] as? Bool) ?? false
    }

    static func imageThumbnail(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return imageThumbnail(source)
    }

    static func imageThumbnail(_ source: CGImageSource) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: thumbnailMaxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // MARK: - Video, âm thanh

    static func probeAudiovisual(_ url: URL) async throws -> MediaProbeResult {
        let asset = AVURLAsset(url: url)
        let (duration, assetPlayable) = try await asset.load(.duration, .isPlayable)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        var result = MediaProbeResult(hasAudio: !audioTracks.isEmpty, playable: assetPlayable)
        if duration.isNumeric, duration.seconds > 0 {
            result.duration = duration.seconds
        }
        if let track = videoTracks.first {
            let (naturalSize, transform, formats, trackPlayable) = try await track.load(
                .naturalSize, .preferredTransform, .formatDescriptions, .isPlayable)
            let shown = naturalSize.applying(transform)
            result.pixelSize = PixelSize(width: abs(shown.width), height: abs(shown.height))
            if let format = formats.first {
                result.codec = fourCharacterCode(CMFormatDescriptionGetMediaSubType(format))
                result.hasAlpha = containsAlpha(format)
            }
            result.playable = assetPlayable && trackPlayable
        } else if let track = audioTracks.first {
            let formats = try await track.load(.formatDescriptions)
            result.codec = formats.first.map { fourCharacterCode(CMFormatDescriptionGetMediaSubType($0)) }
        }
        return result
    }

    /// Một bộ tạo ảnh riêng trên một `AVURLAsset` riêng: không đụng bộ phát của clip đang chiếu.
    static func videoThumbnail(_ url: URL, at requested: Double? = nil) async -> CGImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let edge = CGFloat(thumbnailMaxPixelSize)
        generator.maximumSize = CGSize(width: edge, height: edge)
        // Lệch tối đa một phần tư giây: đủ gần khung muốn lấy mà không phải giải mã cả nhóm khung dài.
        let tolerance = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        var duration: Double?
        if let loaded = try? await asset.load(.duration), loaded.isNumeric, loaded.seconds > 0 {
            duration = loaded.seconds
        }
        let seconds =
            requested.map { clampedThumbnailTime($0, duration: duration) } ?? videoThumbnailTime(duration: duration)
        if let image = try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image {
            return image
        }
        // Thời lượng ghi sai trong tệp: thử khung đầu trước khi chịu không có ảnh.
        guard seconds > 0, !Task.isCancelled else { return nil }
        return try? await generator.image(at: .zero).image
    }

    /// Định dạng có kênh trong suốt: cờ `ContainsAlphaChannel` (HEVC có alpha) hoặc độ sâu 32 bit (ProRes 4444).
    static func containsAlpha(_ format: CMFormatDescription) -> Bool {
        let alphaKey = kCMFormatDescriptionExtension_ContainsAlphaChannel
        if let flag = CMFormatDescriptionGetExtension(format, extensionKey: alphaKey) as? Bool, flag {
            return true
        }
        let depthKey = kCMFormatDescriptionExtension_Depth
        if let depth = CMFormatDescriptionGetExtension(format, extensionKey: depthKey) as? Int, depth == 32 {
            return true
        }
        return false
    }

    /// FourCC dạng chữ: `0x61766331` → `avc1`.
    static func fourCharacterCode(_ code: FourCharCode) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }
        let characters = bytes.map { byte -> Character in
            (32...126).contains(byte) ? Character(UnicodeScalar(byte)) : "?"
        }
        return String(characters)
    }

    // MARK: - Ghi JPEG

    /// Ghi JPEG chất lượng 0,8. Ảnh có kênh trong suốt được lót nền xám tối để chữ trắng trên nền trong vẫn thấy.
    static func writeJPEG(_ image: CGImage, to url: URL) -> Bool {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        else { return false }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(red: 0.16, green: 0.16, blue: 0.17, alpha: 1))
        context.fill(rect)
        context.draw(image, in: rect)
        guard let flattened = context.makeImage() else { return false }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch {
            return false
        }
        let type = UTType.jpeg.identifier as CFString
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type, 1, nil) else { return false }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.8]
        CGImageDestinationAddImage(destination, flattened, options as CFDictionary)
        return CGImageDestinationFinalize(destination)
    }
}
