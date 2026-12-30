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
    /// Bản nháp trước khi sửa: đường nháp (`nil` là trước đó chưa có nháp), hoặc đường thư viện khi bài có bản nháp
    /// và bản nháp cũng nhận thay đổi (``draftResultFingerprint`` khác `nil`).
    public var previousDraft: EditingDraft?
    /// Dấu vân tay của bản vừa ghi (thư viện hoặc nội dung nháp): Hoàn tác chỉ chạy khi bản hiện tại còn đúng dấu này.
    public var resultFingerprint: String
    /// Đường thư viện, bài có bản nháp: dấu vân tay nội dung nháp sau khi nhận cùng thay đổi. `nil`: nháp không đổi.
    public var draftResultFingerprint: String?

    public init(
        presentationID: UUID, destination: Destination, previousPresentation: Presentation?,
        previousDraft: EditingDraft?, resultFingerprint: String, draftResultFingerprint: String? = nil
    ) {
        self.presentationID = presentationID
        self.destination = destination
        self.previousPresentation = previousPresentation
        self.previousDraft = previousDraft
        self.resultFingerprint = resultFingerprint
        self.draftResultFingerprint = draftResultFingerprint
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
    ///
    /// Lưu thư viện mà bài đang có bản nháp (lệnh chủ ý ở Trực tiếp, ``DraftPolicy`` `appliesNow`): bản nháp cũng nhận
    /// cùng thay đổi, để lần "Áp dụng" sau không trả lại nền cũ (như ``setPresentationLook(_:_:drafts:)``). Ghi nháp lỗi
    /// chỉ ghi nhật ký: thư viện và màn đã đổi.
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
            let patched = patchDraft(presentationID, library: library, stored: stored, drafts: drafts, edit: edit)
            return SlideEditOutcome(
                presentationID: presentationID, destination: .library, previousPresentation: library,
                previousDraft: patched?.previous, resultFingerprint: DraftStore.fingerprint(of: stored),
                draftResultFingerprint: patched?.fingerprint)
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
            // Bản nháp cũng nhận thay đổi lúc sửa: trả nháp cũ nếu nháp chưa đổi thêm từ chỗ khác.
            if let fingerprint = outcome.draftResultFingerprint, let previousDraft = outcome.previousDraft,
                let current = drafts.load(outcome.presentationID),
                DraftStore.fingerprint(of: current.presentation) == fingerprint
            {
                do {
                    try drafts.save(previousDraft)
                } catch {
                    configuration.log.log(
                        // giữ tiếng Việt: nhật ký, không lên giao diện
                        .error, "Không trả được bản nháp \(outcome.presentationID.uuidString): \(error)",
                        category: "drafts", module: .lib)
                }
            }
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

    /// Áp `edit` lên bản nháp đang có của bài. Bản nháp đang khớp bản thư viện cũ thì nay khớp bản mới (không thành
    /// "đã đổi ở chỗ khác"). `nil` khi không có nháp, nháp không đổi hay ghi nháp lỗi.
    private func patchDraft(
        _ presentationID: UUID, library: Presentation, stored: Presentation, drafts: DraftStore,
        edit: (inout Presentation) -> Bool
    ) -> (previous: EditingDraft, fingerprint: String)? {
        guard let existing = drafts.load(presentationID) else { return nil }
        var draft = existing
        guard edit(&draft.presentation), draft.presentation != existing.presentation else { return nil }
        if existing.baseFingerprint == DraftStore.fingerprint(of: library) {
            draft.baseFingerprint = DraftStore.fingerprint(of: stored)
        }
        do {
            try drafts.save(draft)
        } catch {
            configuration.log.log(
                // giữ tiếng Việt: nhật ký, không lên giao diện
                .error, "Không ghi được thay đổi vào bản nháp \(presentationID.uuidString): \(error)",
                category: "drafts", module: .lib)
            return nil
        }
        return (existing, DraftStore.fingerprint(of: draft.presentation))
    }
}
