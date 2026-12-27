import AVFoundation
import CoreModel
import Foundation
import ImageIO
import UniformTypeIdentifiers
import VideoToolbox

/// Giải mã thử media của chương trình (TD.8 PR 2, bảng mục 2 nhóm Máy): mở từng tệp ở nền, mức ưu tiên thấp, tuần tự,
/// mỗi tệp có thời hạn 5 giây. Video: giải khung đầu và một khung giữa, xem có giải bằng phần cứng không. Ảnh: đọc cỡ
/// và giải một ảnh thu nhỏ. Nhạc: đọc được rãnh tiếng. Không giải mã cả tệp, không chạm vòng dựng hình.
/// Tệp thiếu hoặc 0 byte đã có ``MediaFileCheck`` báo, ở đây bỏ qua.
struct MediaDecodeCheck: PreflightCheck {
    let name = "media-decode"
    var perFileTimeout: Duration = .seconds(5)
    /// Báo tiến độ: đã xong bao nhiêu tệp, tổng số, tên tệp đang giải. Gọi từ nền.
    var progress: @Sendable (Int, Int, String) -> Void = { _, _, _ in }
    /// Hỏi trước mỗi tệp còn được giải thử không (dò lỗi 25/12, R14): màn vừa có thứ lên thì dừng, không tranh bộ giải
    /// mã với video đang chiếu.
    var mayContinue: @Sendable () async -> Bool = { true }

    /// Dừng giữa chừng vì màn vừa có thứ lên; mang theo phát hiện của các tệp đã giải xong.
    struct Interrupted: Error {
        let found: [PreflightFinding]
    }

    /// Ảnh lớn hơn cỡ này một chiều thì báo Nên sửa (giới hạn kết cấu Metal và bộ nhớ).
    static let maxImageSide = 8192

    enum Outcome: Sendable, Equatable {
        case fine
        case failed
        case softwareOnly
        case oversized
    }

    func run(_ content: PreflightContent) async throws -> [PreflightFinding] {
        var uses: [(url: URL, itemID: UUID)] = []
        var seen: Set<URL> = []
        for item in content.items {
            for use in item.media {
                guard let url = use.url, seen.insert(url).inserted else { continue }
                uses.append((url, item.id))
            }
        }
        var found: [PreflightFinding] = []
        for (index, use) in uses.enumerated() {
            try Task.checkCancellation()
            guard await mayContinue() else { throw Interrupted(found: found) }
            progress(index, uses.count, use.url.lastPathComponent)
            // Hỏi ổ có thời hạn trước: ổ NAS treo không giữ luồng của bước kiểm này mãi.
            // Tệp thiếu đã có `MediaFileCheck` báo; ổ không trả lời thì báo không giải được.
            switch await MediaFileAccess.existence.read(use.url) {
            case .success:
                break
            case .failure(.timedOut), .failure(.volumeUnresponsive):
                found.append(
                    PreflightFinding(
                        kind: .undecodableMedia, severity: .blocking, planItemID: use.itemID, subject: use.url.path))
                continue
            case .failure:
                continue
            }
            guard Self.isPresent(use.url) else { continue }
            let url = use.url
            let outcome = await Preflight.withDeadline(perFileTimeout, priority: .utility) {
                await Self.probe(url)
            }
            let subject = url.path
            switch outcome ?? .failed {
            case .fine:
                break
            case .failed:
                found.append(
                    PreflightFinding(
                        kind: .undecodableMedia, severity: .blocking, planItemID: use.itemID, subject: subject))
            case .softwareOnly:
                found.append(
                    PreflightFinding(
                        kind: .softwareDecode, severity: .shouldFix, planItemID: use.itemID, subject: subject))
            case .oversized:
                found.append(
                    PreflightFinding(
                        kind: .oversizedImage, severity: .shouldFix, planItemID: use.itemID, subject: subject))
            }
        }
        progress(uses.count, uses.count, "")
        return found
    }

    /// Tệp có trên đĩa và không rỗng.
    static func isPresent(_ url: URL) -> Bool {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return size > 0
    }

    /// Mở và giải thử một tệp theo loại (đuôi tệp).
    static func probe(_ url: URL) async -> Outcome {
        if GeneratedBackground.isGeneratedBackground(fileExtension: url.pathExtension) {
            // Nền chuyển động (N7): tệp mô tả JSON, vẽ bằng shader nên không có gì để giải mã.
            guard case .success(let data) = await MediaFileAccess.images.read(url),
                (try? GeneratedBackground.decode(data)) != nil
            else { return .failed }
            return .fine
        }
        let type = UTType(filenameExtension: url.pathExtension.lowercased())
        if type?.conforms(to: .image) == true {
            guard case .success(let data) = await MediaFileAccess.images.read(url) else { return .failed }
            return probeImage(data: data)
        }
        if type?.conforms(to: .audio) == true {
            return await probeAudio(url)
        }
        return await probeVideo(url)
    }

    static func probeImage(_ url: URL) -> Outcome {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return .failed }
        return probeImage(source: source)
    }

    /// Như ``probeImage(_:)`` nhưng từ dữ liệu đã đọc sẵn (qua bộ đọc có thời hạn).
    static func probeImage(data: Data) -> Outcome {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return .failed }
        return probeImage(source: source)
    }

    private static func probeImage(source: CGImageSource) -> Outcome {
        guard CGImageSourceGetCount(source) > 0,
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { return .failed }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 256,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) != nil else { return .failed }
        return max(width, height) > maxImageSide ? .oversized : .fine
    }

    static func probeAudio(_ url: URL) async -> Outcome {
        let asset = AVURLAsset(url: url)
        guard let playable = try? await asset.load(.isPlayable), playable,
            let tracks = try? await asset.loadTracks(withMediaType: .audio), !tracks.isEmpty
        else { return .failed }
        return .fine
    }

    static func probeVideo(_ url: URL) async -> Outcome {
        let asset = AVURLAsset(url: url)
        guard let tracks = try? await asset.loadTracks(withMediaType: .video), let track = tracks.first,
            let duration = try? await asset.load(.duration)
        else { return .failed }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.maximumSize = CGSize(width: 320, height: 320)
        generator.appliesPreferredTrackTransform = true
        let seconds = duration.seconds.isFinite ? duration.seconds : 0
        let middle = CMTime(seconds: max(0, seconds / 2), preferredTimescale: 600)
        for time in [CMTime.zero, middle] {
            guard !Task.isCancelled else { return .failed }
            guard (try? await generator.image(at: time)) != nil else { return .failed }
        }
        let formats = (try? await track.load(.formatDescriptions)) ?? []
        let hardware = formats.allSatisfy { VTIsHardwareDecodeSupported(CMFormatDescriptionGetMediaSubType($0)) }
        return hardware ? .fine : .softwareOnly
    }
}
