import CoreModel
import Foundation
import LibraryStore
import os

private let mediaRoleLog = Logger(.media, "MediaRole")

/// Ngăn media của khung Media (T1.23): đọc ngăn đang có hiệu lực, chuyển ngăn có Hoàn tác, ghi ngăn Lớp phủ cho ảnh
/// trong suốt vừa đọc xong.
extension AppEnvironment {
    /// Ngăn của một ảnh, video: xếp tay, không thì gợi ý (ảnh trong suốt thì Lớp phủ khi đã đọc ảnh). Âm thanh: `nil`.
    func mediaRole(of info: MediaAssetInfo) -> MediaRole? {
        info.effectiveRole(hasAlpha: mediaThumbnails.hasAlpha(info.id))
    }

    /// Chuyển các media sang ngăn `role` (chuột phải › Chuyển sang, kéo thẻ lên tên ngăn). `⌘Z` ngay sau đó trả về
    /// ngăn cũ. Media nằm trong danh sách phát thì dời sang danh sách cùng tên ở ngăn mới (tạo nếu chưa có). Lỗi ghi tệp chỉ ghi nhật ký: thẻ giữ ngăn cũ, việc trình chiếu không bị ảnh hưởng.
    func setMediaRole(_ ids: [MediaID], _ role: MediaRole) {
        guard let library, !ids.isEmpty else { return }
        var change: [MediaID: MediaRole?] = [:]
        for id in ids {
            change[id] = .some(role)
        }
        Task { [weak self] in
            do {
                let previous = try await library.setMediaRoles(change)
                guard let self, !previous.isEmpty else { return }
                self.mediaRoleUndo = previous
                self.playlistUndo = nil
                // Media đổi ngăn thì theo sang danh sách cùng tên ở ngăn mới (mỗi ngăn danh sách riêng, 2026-12-29).
                await self.splitMediaPlaylists(containing: Array(previous.keys))
            } catch {
                mediaRoleLog.error(
                    "Không chuyển được ngăn media: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// `⌘Z` ngay sau khi chuyển ngăn: trả về ngăn cũ. Không có gì để hoàn tác thì `false`.
    func undoMediaRole() -> Bool {
        guard let library, let previous = mediaRoleUndo else { return false }
        mediaRoleUndo = nil
        Task { [weak self] in
            do {
                try await library.setMediaRoles(previous)
                await self?.splitMediaPlaylists(containing: Array(previous.keys))
            } catch {
                mediaRoleLog.error(
                    "Không hoàn tác được ngăn media: \(String(describing: error), privacy: .public)")
            }
        }
        return true
    }

    /// Ảnh chưa xếp tay mà vừa biết có kênh trong suốt: ghi ngăn Lớp phủ, để lần mở sau xếp đúng ngay mà không cần
    /// đọc lại ảnh. Ghi một lần cho mỗi ảnh (ảnh đã có ngăn thì bỏ qua).
    func saveDetectedOverlayRoles() {
        guard let library else { return }
        let thumbs = mediaThumbnails
        let ids = MediaPanelRules.detectedOverlays(Array(library.media.values)) { thumbs.hasAlpha($0) }
            .filter { !pendingOverlayRoles.contains($0) }
        guard !ids.isEmpty else { return }
        pendingOverlayRoles.formUnion(ids)
        var change: [MediaID: MediaRole?] = [:]
        for id in ids {
            change[id] = .some(.overlay)
        }
        Task { [weak self] in
            do {
                try await library.setMediaRoles(change)
                await self?.splitMediaPlaylists(containing: ids)
            } catch {
                mediaRoleLog.error(
                    "Không ghi được ngăn Lớp phủ: \(String(describing: error), privacy: .public)")
            }
            self?.pendingOverlayRoles.subtract(ids)
        }
    }
}
