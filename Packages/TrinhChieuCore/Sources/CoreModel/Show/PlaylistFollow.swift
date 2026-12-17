import Foundation

/// Phát tiếp video theo danh sách phát (T1.21, phần video của PR 3): bấm một video trong danh sách có Khi phát hết là
/// "Phát tiếp mục kế" hay "Lặp cả danh sách" thì lớp đó theo danh sách tới khi bạn đưa media khác lên.
///
/// Không thêm lệnh hay trạng thái mới cho lõi: mỗi bước chỉ đặt **đổi ý tại chỗ** của lớp (`setLayerEndAction`) là
/// "Phát tiếp…" tới mục kế. Lõi tự phát tiếp khi clip hết (T1.19), đổi ý tại chỗ mất khi media của lớp đổi, rồi bước
/// sau đặt lại cho mục mới. Nhờ vậy dải lớp hiện đúng "rồi → mục kế", tệp hỏng không kéo chuỗi (lõi giữ khung cuối),
/// và đổi ý tại chỗ ở dải lớp vẫn thắng cho lần phát đang chạy.
public struct PlaylistFollow: Sendable, Hashable {
    public let playlistID: UUID
    public let layer: LayerKind
    /// Media của danh sách đang ở trên lớp.
    public private(set) var current: MediaID
    /// Mục kế đã đặt làm "Phát tiếp…": lớp đổi sang media này là danh sách đã đi một bước.
    public private(set) var expected: MediaID?

    public init(playlistID: UUID, layer: LayerKind, current: MediaID) {
        self.playlistID = playlistID
        self.layer = layer
        self.current = current
    }

    /// Kết quả một bước.
    public enum Outcome: Sendable, Hashable {
        /// Lớp phải có đổi ý tại chỗ này (đã có thì không gửi lại).
        case override(EndAction)
        /// Thôi theo danh sách: lớp đã đổi sang media khác, danh sách đã xoá hay về "Theo từng media", hoặc hết danh
        /// sách. Lớp theo "Khi phát hết" của media.
        case stop
    }

    /// Xét lại sau mỗi thay đổi của lớp. `liveMedia`: media đang ghim ở lớp (`nil`: lớp trống). `isPlayable`: media
    /// phát tiếp được (còn trong thư viện, còn tệp, là ảnh hoặc video).
    public mutating func step(
        liveMedia: MediaID?, playlist: MediaPlaylist?, isPlayable: (MediaID) -> Bool
    ) -> Outcome {
        guard let playlist, playlist.id == playlistID, playlist.endBehavior != .perMedia, let liveMedia else {
            return .stop
        }
        if liveMedia != current {
            guard liveMedia == expected else {
                return .stop
            }
            current = liveMedia
        }
        guard let next = playlist.nextItem(after: current, isPlayable: isPlayable) else {
            expected = nil
            return .stop
        }
        expected = next
        // Chỉ còn mục này phát được trong danh sách lặp: lặp chính nó.
        return .override(next == current ? .loop : .cue(next))
    }
}
