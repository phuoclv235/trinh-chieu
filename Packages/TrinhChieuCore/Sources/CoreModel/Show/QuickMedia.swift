import Foundation

/// Hàng "Hay dùng" ở đầu khung Media (T1.17): bấm hoặc `⌃1` đến `⌃9` là lên lớp.
///
/// Từ TD.7 hàng này là Bảng bấm nhanh (``QuickBoard``, ``QuickBoardResolver``); hàm này là vỏ giữ cho chỗ đang dùng,
/// sẽ gỡ sau TD.7 PR 2.
public enum QuickMedia {
    /// Số ô tối đa (`⌃1` đến `⌃9`).
    public static let maxItems = QuickBoardResolver.rowSize

    /// Media của các mục media trong chương trình đang chạy, theo thứ tự xuất hiện, tiếp theo là media gắn sao. Bỏ
    /// trùng, bỏ media không còn trong thư viện và tệp âm thanh (lớp Âm thanh có chỗ riêng), tối đa `limit` ô.
    /// - Parameter starred: media người dùng gắn sao, theo thứ tự gắn. Lưu ở thiết lập giao diện, không ở tài liệu.
    @MainActor public static func items(
        plan: ServicePlan?, provider: any ShowContentProvider, starred: [MediaID], limit: Int = maxItems
    ) -> [MediaID] {
        var result = QuickBoardResolver.planMedia(plan: plan, provider: provider)
        var seen = Set(result)
        for id in starred where QuickBoardResolver.isVisualMedia(id, provider: provider) {
            if seen.insert(id).inserted {
                result.append(id)
            }
        }
        return Array(result.prefix(max(0, limit)))
    }
}
