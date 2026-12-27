import CoreModel
import Foundation

/// Nơi đang dùng một Cảnh làm Cảnh đi kèm (T1.30): tên bài, bộ trình chiếu và media, xếp theo tên.
public struct AttachedLookUsers: Sendable, Hashable {
    public var presentations: [String]
    public var media: [String]

    public init(presentations: [String] = [], media: [String] = []) {
        self.presentations = presentations
        self.media = media
    }

    public var isEmpty: Bool { presentations.isEmpty && media.isEmpty }
}

extension LibraryStore {
    /// Đặt Cảnh đi kèm cho media (`nil` là gỡ). Âm thanh, mã không có trong thư viện và mục không đổi được bỏ qua. Trả
    /// Cảnh cũ của các media đã đổi, để Hoàn tác gọi lại hàm này.
    ///
    /// Ghi từng tệp: một tệp ghi hỏng thì ghi nhật ký rồi làm tiếp tệp sau, nên phần đã đổi luôn hoàn tác được.
    @discardableResult
    public func setMediaLooks(_ looks: [MediaID: UUID?]) async -> [MediaID: UUID?] {
        var previous: [MediaID: UUID?] = [:]
        for id in looks.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let existing = media[id], existing.kind != .audio, let lookID = looks[id],
                existing.lookID != lookID
            else { continue }
            var updated = existing
            updated.lookID = lookID
            do {
                try await addMediaInfo(updated)
                previous[id] = .some(existing.lookID)
            } catch {
                configuration.log.log(
                    .error, "Không ghi được Cảnh đi kèm của media \(id.rawValue): \(error)", category: "media",
                    module: .media)
            }
        }
        return previous
    }

    /// Đặt Cảnh đi kèm cho bài hát, bộ trình chiếu (`nil` là gỡ). `false` khi không còn bài hoặc không đổi gì.
    ///
    /// Bài có bản nháp trên đĩa thì bản nháp cũng nhận Cảnh mới, để lần "Áp dụng" sau không trả lại Cảnh cũ; bản nháp
    /// đang khớp thư viện thì vẫn khớp sau khi đổi.
    @discardableResult
    public func setPresentationLook(_ id: UUID, _ lookID: UUID?, drafts: DraftStore) -> Bool {
        guard let existing = presentations[id], existing.lookID != lookID else { return false }
        let draft = drafts.load(id)
        let isCurrent = draft?.baseFingerprint == DraftStore.fingerprint(of: existing)
        var updated = existing
        updated.lookID = lookID
        save(updated)
        guard var draft else { return true }
        draft.presentation.lookID = lookID
        if isCurrent {
            draft.baseFingerprint = DraftStore.fingerprint(of: presentations[id] ?? updated)
        }
        do {
            try drafts.save(draft)
        } catch {
            configuration.log.log(
                .error, "Không ghi được Cảnh đi kèm vào bản nháp \(id.uuidString): \(error)", category: "drafts",
                module: .lib)
        }
        return true
    }

    /// Bài, bộ trình chiếu và media đang mang Cảnh `lookID`, cho hộp xác nhận xoá Cảnh.
    public func attachedLookUsers(of lookID: UUID) -> AttachedLookUsers {
        AttachedLookUsers(
            presentations: presentations.values.filter { $0.lookID == lookID }.map(\.title).sorted(),
            media: media.values.filter { $0.lookID == lookID }.map(\.originalName).sorted())
    }
}
