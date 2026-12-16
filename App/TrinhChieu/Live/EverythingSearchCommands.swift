import CoreModel
import Foundation
import LibraryStore
import Scripture

/// Bấm một dòng của Tìm mọi thứ thì ra sao.
enum EverythingOutcome: Equatable {
    /// Đã làm (xem trước, lên lớp, lên màn).
    case done
    /// Điền chữ vào ô tìm (gợi ý tên sách) và chờ gõ tiếp.
    case fill(String)
    /// Dòng này không làm được gì lúc này (mẫu trình bày, media mất tệp, chưa mở buổi nhóm).
    case unavailable
}

/// Tìm mọi thứ (`⌘F`, T1.25 PR 5): truy vấn gộp của lõi và cách bấm dòng kết quả "như ở chỗ gốc".
extension AppEnvironment {
    /// Bản dịch cho nhóm Kinh Thánh: bản mặc định trong cài đặt, không thì bản đầu tiên đã mở (như Bảng lệnh).
    var everythingTranslation: BibleTranslation? {
        bibleTranslation(paletteTranslation?.code)
    }

    /// Gửi lập chỉ mục lời câu của bản dịch đang chọn khi bản dịch đổi (hoặc `force` sau khi đọc lại danh sách bản
    /// dịch). Lõi tự bỏ qua khi chỉ mục đã đúng bản và đúng lần nhập, nên gọi thừa chỉ tốn một lần đọc ở nền.
    func syncScriptureIndex(force: Bool = false) {
        guard let library else { return }
        let translation = everythingTranslation
        let key = translation.map { "\($0.info.code)|\($0.info.importedAt?.timeIntervalSince1970 ?? 0)" }
        if !force, let indexed = indexedScriptureKey, indexed == key { return }
        indexedScriptureKey = .some(key)
        library.indexScripture(translation)
    }

    /// Một lần tìm. Truy vấn chỉ mục chạy ngoài luồng chính; thư viện chưa mở thì rỗng.
    func searchEverything(_ query: String) async -> EverythingResult {
        guard let library else { return .empty }
        syncScriptureIndex()
        let thumbs = mediaThumbnails
        return await library.searchEverything(
            query, translation: everythingTranslation, hasAlpha: { thumbs.hasAlpha($0) })
    }

    /// Bấm (`Enter`) hoặc `⌘Enter` trên một dòng.
    ///
    /// - Media: như bấm thẻ ở khung Media (lên lớp của ngăn; đang chiếu thì phát lại hoặc phát tiếp); âm thanh thì phát.
    /// - Bài hát, bộ trình chiếu, câu Kinh Thánh: xem lưới trang ở giữa (như bấm ở Thư viện); `⌘Enter` lên màn trang
    ///   đầu ngay (như `⌘Enter` ở tab Kinh Thánh).
    /// - Gợi ý tên sách: điền vào ô. Mẫu trình bày: không có hành động (như ở tab Mẫu).
    func performEverything(_ row: EverythingRow, secondary: Bool) -> EverythingOutcome {
        switch row.target {
        case .bookCompletion(let text):
            return .fill(text)
        case .theme:
            return .unavailable
        case .media(let id):
            guard let info = library?.media[id] else { return .unavailable }
            if info.kind == .audio {
                guard content?.mediaURL(id) != nil else { return .unavailable }
                return playAudio(id, inPlaylist: nil, enqueue: false) ? .done : .unavailable
            }
            return sendMediaCard(info) ? .done : .unavailable
        case .presentation(let id):
            guard library?.presentations[id] != nil, show != nil else { return .unavailable }
            return showSource(.presentation(id: id, arrangementID: nil), live: secondary)
        case .scripture(let translation, let reference):
            guard show != nil else { return .unavailable }
            return showSource(.scripture(translation: translation, reference: reference), live: secondary)
        }
    }

    private func showSource(_ source: LiveSource, live: Bool) -> EverythingOutcome {
        send(.selectItem(source))
        if live {
            goToFirst()
        }
        return .done
    }

    /// Bấm thẻ media (khung Media, Tìm mọi thứ): lên lớp của ngăn media đó. Media đang chiếu (ở bất kỳ lớp nào): phát
    /// lại từ đầu ở lớp đó; đang tạm dừng thì phát tiếp (T1.22). Tệp không còn thì không làm gì.
    @discardableResult func sendMediaCard(_ info: MediaAssetInfo) -> Bool {
        guard content?.mediaURL(info.id) != nil else { return false }
        if let state = show?.state {
            var live: MediaTarget?
            if state.clipMedia == info.id {
                live = .clip
            } else if state.overlayMedia == info.id {
                live = .overlay
            } else if state.backgroundOverride == info.id {
                live = .background
            }
            if let live {
                return resumeOrRestartMedia(on: live)
            }
        }
        guard let role = mediaRole(of: info) else { return false }
        return putMedia(info.id, on: MediaTarget(role: role))
    }
}
