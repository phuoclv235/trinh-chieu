import Foundation

/// Hàng "Hay dùng" ở đầu khung Media (T1.17): bấm hoặc `⌃1` đến `⌃9` là lên lớp.
public enum QuickMedia {
    /// Số ô tối đa (`⌃1` đến `⌃9`).
    public static let maxItems = 9

    /// Media của các mục media trong chương trình đang chạy, theo thứ tự xuất hiện, tiếp theo là media gắn sao. Bỏ
    /// trùng, bỏ media không còn trong thư viện và tệp âm thanh (lớp Âm thanh có chỗ riêng), tối đa `limit` ô.
    /// - Parameter starred: media người dùng gắn sao, theo thứ tự gắn. Lưu ở thiết lập giao diện, không ở tài liệu.
    @MainActor public static func items(
        plan: ServicePlan?, provider: any ShowContentProvider, starred: [MediaID], limit: Int = maxItems
    ) -> [MediaID] {
        var candidates: [MediaID] = []
        for item in plan?.items ?? [] {
            if case .media(let media) = item {
                candidates.append(media.mediaID)
            }
        }
        candidates += starred
        var seen: Set<MediaID> = []
        var result: [MediaID] = []
        for id in candidates where result.count < max(0, limit) {
            guard seen.insert(id).inserted, let url = provider.mediaURL(id),
                let kind = MediaKind(fileExtension: url.pathExtension), kind != .audio
            else {
                continue
            }
            result.append(id)
        }
        return result
    }
}
