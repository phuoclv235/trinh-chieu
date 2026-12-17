import Foundation

extension MediaKind {
    /// Loại media theo phần mở rộng (không phân biệt hoa thường). `nil` là loại Hệ thống chưa nhận. Nền chuyển động
    /// (`tcbg`, N7) là video: phát ra như video nền, lõi dựng hình nhìn đuôi để vẽ bằng shader.
    public init?(fileExtension: String) {
        switch fileExtension.lowercased() {
        case "jpg", "jpeg", "png", "gif", "heic", "heif", "tif", "tiff", "bmp", "webp":
            self = .image
        case "mp4", "mov", "m4v", GeneratedBackground.fileExtension:
            self = .video
        case "mp3", "m4a", "aac", "wav", "aif", "aiff":
            self = .audio
        default:
            return nil
        }
    }
}
