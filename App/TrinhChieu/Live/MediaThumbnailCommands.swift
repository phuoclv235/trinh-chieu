import AppKit
import CoreModel
import Foundation
import UniformTypeIdentifiers

/// Ảnh đại diện riêng của video (Phuoc 2026-12-11: "Thumbnail video custom và lấy frame lúc 3s").
///
/// Mặc định thẻ video lấy khung ở giây thứ 3 (video ngắn hơn lấy khung giữa). Chuột phải thẻ, mục "Ảnh đại diện":
/// lấy khung đang chiếu, lấy khung ở một mốc của video, chọn ảnh từ tệp, hoặc dùng lại ảnh mặc định. Mọi việc tạo
/// ảnh chạy ở nền trong ``MediaThumbnails``; vị trí khung đang chiếu đọc từ trạng thái trình chiếu (mốc bắt đầu,
/// tạm dừng), không hỏi bộ phát.
extension AppEnvironment {
    /// Vị trí (giây) của video `id` đang chiếu ở lớp Nền, Clip hoặc Lớp phủ; `nil` khi nó không lên màn.
    func liveMediaPosition(of id: MediaID) -> Double? {
        guard let state = show?.state else { return nil }
        let onBackground: Bool
        if case .media(let liveID, _)? = state.layers[.background], liveID == id {
            onBackground = true
        } else {
            onBackground = false
        }
        // Thẻ không lên màn (gần như mọi thẻ) trả ngay, không dựng bản tóm tắt lớp.
        guard state.clipMedia == id || state.overlayMedia == id || onBackground else { return nil }
        let summary = LayerBarSummary(environment: self)
        let item =
            state.clipMedia == id ? summary.clip : (state.overlayMedia == id ? summary.overlay : summary.background)
        guard let playback = item?.playback else { return nil }
        let remaining = playback.progress(at: .now).remaining
        return max(0, playback.duration - remaining)
    }

    /// Lấy khung của video ở `seconds` làm ảnh đại diện.
    func setMediaThumbnail(_ info: MediaAssetInfo, frameAt seconds: Double) {
        guard info.kind == .video, let file = content?.mediaURL(info.id) else { return }
        mediaThumbnails.setCustom(info.id, from: .frame(video: file, seconds: seconds), libraryRoot: library?.root)
    }

    /// Hộp chọn ảnh (không chặn cửa sổ): chọn xong thì thu nhỏ ở nền và dùng làm ảnh đại diện.
    func chooseMediaThumbnailImage(_ info: MediaAssetInfo) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        panel.message = UIText.s("Chọn ảnh làm ảnh đại diện cho %@", "\(info.originalName)")
        panel.prompt = String(localized: "Dùng ảnh này")
        Task { [weak self] in
            let chosen: URL? = await withCheckedContinuation { continuation in
                panel.begin { response in
                    continuation.resume(returning: response == .OK ? panel.url : nil)
                }
            }
            guard let self, let chosen else { return }
            mediaThumbnails.setCustom(info.id, from: .image(chosen), libraryRoot: library?.root)
        }
    }

    /// Bỏ ảnh đại diện riêng, dùng lại khung giây thứ 3.
    func resetMediaThumbnail(_ info: MediaAssetInfo) {
        mediaThumbnails.resetToDefault(info, file: content?.mediaURL(info.id), libraryRoot: library?.root)
    }
}

/// Các mốc gợi ý trong menu "Ảnh đại diện": phần tư, giữa, ba phần tư video.
enum MediaThumbnailMarks {
    static let fractions: [Double] = [0.25, 0.5, 0.75]

    /// Mốc (giây) cho một video dài `duration`; video quá ngắn hay chưa biết thời lượng thì không có mốc.
    static func marks(duration: Double?) -> [Double] {
        guard let duration, duration.isFinite, duration >= 2 else { return [] }
        return fractions.map { ($0 * duration * 10).rounded() / 10 }
    }

    /// `m:ss`, hoặc `h:mm:ss` với video từ một giờ.
    static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }
}
