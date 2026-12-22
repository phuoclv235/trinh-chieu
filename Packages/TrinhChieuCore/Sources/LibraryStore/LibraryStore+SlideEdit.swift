import CoreModel
import Foundation

/// Kết quả một lần sửa bài từ màn Trực tiếp (T1.29), giữ đủ để Hoàn tác.
public struct SlideEditOutcome: Sendable, Hashable {
    public enum Destination: Sendable, Hashable {
        /// Đã lưu thư viện.
        case library
        /// Đã ghi vào bản nháp; màn không đổi.
        case draft
    }

    public var presentationID: UUID
    public var destination: Destination
    /// Bản thư viện trước khi sửa (đường thư viện).
    public var previousPresentation: Presentation?
    /// Bản nháp trước khi sửa (đường nháp); `nil` là trước đó chưa có nháp.
    public var previousDraft: EditingDraft?
    /// Dấu vân tay của bản vừa ghi (thư viện hoặc nội dung nháp): Hoàn tác chỉ chạy khi bản hiện tại còn đúng dấu này.
    public var resultFingerprint: String

    public init(
        presentationID: UUID, destination: Destination, previousPresentation: Presentation?,
        previousDraft: EditingDraft?, resultFingerprint: String
    ) {
        self.presentationID = presentationID
        self.destination = destination
        self.previousPresentation = previousPresentation
        self.previousDraft = previousDraft
        self.resultFingerprint = resultFingerprint
    }
}

/// Lỗi khi sửa bài từ màn Trực tiếp.
public enum SlideEditError: Error, Sendable, Equatable {
    /// Bài không còn trong thư viện.
    case presentationMissing
    /// Hàm sửa không đổi gì (vd đã đủ hành động, media không còn).
    case unchanged
    /// Bài đã đổi từ chỗ khác sau lần sửa: không hoàn tác để khỏi ghi đè.
    case changedElsewhere
    /// Ghi bản nháp lỗi.
    case draftWriteFailed(String)
}

extension LibraryStore {
    /// Áp `edit` lên bài `presentationID` theo `route` (``DraftPolicy``): lưu thư viện (ghi đĩa sau 1 giây, nguyên tử,
    /// như ``save(_:)-(Presentation)``), hoặc ghi vào bản nháp (bản nháp đang có thì sửa tiếp trên nó; chưa có thì tạo
    /// với dấu vân tay của bản thư viện, `changeCount` cộng 1). `edit` trả `false` là không đổi gì.
    @discardableResult
    public func applySlideEdit(
        presentationID: UUID, route: DraftRoute, drafts: DraftStore, edit: (inout Presentation) -> Bool
    ) throws(SlideEditError) -> SlideEditOutcome {
        guard let library = presentations[presentationID] else {
            throw .presentationMissing
        }
        switch route {
        case .saveToLibrary:
            var changed = library
            guard edit(&changed), changed != library else {
                throw .unchanged
            }
            save(changed)
            let stored = presentations[presentationID] ?? changed
            return SlideEditOutcome(
                presentationID: presentationID, destination: .library, previousPresentation: library,
                previousDraft: nil, resultFingerprint: DraftStore.fingerprint(of: stored))
        case .holdAsDraft:
            let existing = drafts.load(presentationID)
            var changed = existing?.presentation ?? library
            let before = changed
            guard edit(&changed), changed != before else {
                throw .unchanged
            }
            let draft = EditingDraft(
                presentationID: presentationID,
                baseFingerprint: existing?.baseFingerprint ?? DraftStore.fingerprint(of: library),
                savedAt: configuration.now(), changeCount: (existing?.changeCount ?? 0) + 1, presentation: changed)
            do {
                try drafts.save(draft)
            } catch {
                throw .draftWriteFailed(error.localizedDescription)
            }
            return SlideEditOutcome(
                presentationID: presentationID, destination: .draft, previousPresentation: nil, previousDraft: existing,
                resultFingerprint: DraftStore.fingerprint(of: changed))
        }
    }

    /// Hoàn tác một lần ``applySlideEdit(presentationID:route:drafts:edit:)``. Bài (hay bản nháp) đã đổi từ chỗ khác
    /// thì từ chối (``SlideEditError/changedElsewhere``), không ghi đè.
    public func undoSlideEdit(_ outcome: SlideEditOutcome, drafts: DraftStore) throws(SlideEditError) {
        switch outcome.destination {
        case .library:
            guard let current = presentations[outcome.presentationID], let previous = outcome.previousPresentation
            else {
                throw .presentationMissing
            }
            guard DraftStore.fingerprint(of: current) == outcome.resultFingerprint else {
                throw .changedElsewhere
            }
            save(previous)
        case .draft:
            guard let current = drafts.load(outcome.presentationID),
                DraftStore.fingerprint(of: current.presentation) == outcome.resultFingerprint
            else {
                throw .changedElsewhere
            }
            guard let previous = outcome.previousDraft else {
                drafts.remove(outcome.presentationID)
                return
            }
            do {
                try drafts.save(previous)
            } catch {
                throw .draftWriteFailed(error.localizedDescription)
            }
        }
    }
}
