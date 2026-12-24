import CoreModel
import Foundation

/// Công tắc song ngữ của bài hát (Phuoc 2026-12-20: "1 bài, có công tắc on off song ngữ"). Lưu trong tệp bài
/// (``Presentation/translationHidden``); tắt thì mọi đầu ra, bản xem trước, màn nhắc chỉ hiện lời chính, vì chuỗi trang
/// đã bỏ lời dịch (``SlideSequence/init(presentation:source:arrangementID:themeID:)``). Bật tắt được khi đang chiếu:
/// trang đang lên giữ nguyên vị trí, chỉ đổi chữ.
extension AppEnvironment {
    /// Bài hát có lời song ngữ (ít nhất một trang có dòng `//`): chỉ bài này mới hiện công tắc.
    func songHasTranslation(_ id: UUID) -> Bool {
        guard let presentation = library?.presentations[id], presentation.kind == .song else { return false }
        return BilingualLyrics.hasTranslation(presentation)
    }

    /// Song ngữ đang bật cho bài `id` (bài không có lời dịch coi như bật).
    func songShowsTranslation(_ id: UUID) -> Bool {
        !(library?.presentations[id]?.translationHidden ?? false)
    }

    func setSongShowsTranslation(_ id: UUID, _ shows: Bool) {
        editLibraryPresentation(
            id, actionName: shows ? String(localized: "Bật song ngữ") : String(localized: "Tắt song ngữ")
        ) { presentation in
            guard presentation.kind == .song else { return }
            presentation.translationHidden = !shows
        }
    }

    /// Bài hát đang lên màn (trực tiếp hay qua chương trình) và có lời song ngữ; `nil` khi không có.
    var liveBilingualSongID: UUID? {
        guard let live = show?.state.live else { return nil }
        var id: UUID?
        switch live.source {
        case .presentation(let presentationID, _):
            id = presentationID
        case .planItem(let planID, let itemID):
            if case .presentation(let entry)? = library?.plans[planID]?.items.first(where: { $0.id == itemID }) {
                id = entry.presentationID
            }
        default:
            break
        }
        guard let id, songHasTranslation(id) else { return nil }
        return id
    }

    /// `⌃⌘B`, Bảng lệnh: đảo công tắc song ngữ của bài đang chiếu. Không có bài song ngữ đang chiếu thì không làm gì.
    func toggleLiveSongTranslation() {
        guard let id = liveBilingualSongID else { return }
        setSongShowsTranslation(id, !songShowsTranslation(id))
    }
}
