import CoreModel
import Foundation
import LibraryStore

/// Thứ mang được Cảnh đi kèm (T1.30): media ở ngăn Nền, Clip, Lớp phủ, hoặc cả bài hát, bộ trình chiếu.
enum AttachedLookSubject: Hashable, Sendable {
    case media(MediaID)
    case presentation(UUID)
}

/// Cảnh đi kèm cũ của lần gắn, đổi, gỡ gần nhất, để Hoàn tác.
struct AttachedLookUndo: Equatable {
    var media: [MediaID: UUID?] = [:]
    var presentations: [UUID: UUID?] = [:]

    var isEmpty: Bool { media.isEmpty && presentations.isEmpty }
}

/// Gắn Cảnh cho bài, bộ trình chiếu, clip, ảnh bằng kéo thả hai chiều hoặc chuột phải (T1.30 PR 2, mẫu
/// `design/look-attach.html`, Phuoc duyệt 2026-12-27 với dấu A). Thả là gắn sẵn: không bao giờ làm đổi đầu ra. Luật đổi
/// và trả Cảnh khi chiếu nằm ở lõi (`CoreModel/Show/AttachedLook.swift`).
extension AppEnvironment {
    // MARK: - Đọc

    /// Cảnh theo mã, kể cả bố cục dựng sẵn; `nil` là Cảnh đã xoá.
    func lookForDisplay(_ id: UUID) -> OutputLook? {
        OutputLook.builtIn(id: id, canvas: outputCanvas(for: .program) ?? .fullHD) ?? library?.looks[id]
    }

    /// Cảnh đi kèm đang gắn, kể cả Cảnh đã xoá. Bài đang mở ở Soạn thảo thì theo bản đang soạn.
    func attachedLookID(of subject: AttachedLookSubject) -> UUID? {
        switch subject {
        case .media(let id):
            return library?.media[id]?.lookID
        case .presentation(let id):
            if let editor = presentationEditing.editor, editor.document.id == id {
                return editor.document.lookID
            }
            return library?.presentations[id]?.lookID
        }
    }

    /// Thứ này nhận Cảnh đi kèm không (âm thanh, thứ không còn trong thư viện: không).
    func acceptsAttachedLook(_ subject: AttachedLookSubject) -> Bool {
        switch subject {
        case .media(let id): return library?.media[id].map { $0.kind != .audio } ?? false
        case .presentation(let id): return library?.presentations[id] != nil
        }
    }

    /// Cảnh sẽ được trả lại khi bài hay media đang mượn Màn LED rời màn; `nil` khi không ai mượn (hoặc người trực đã
    /// tự đổi Cảnh). Nút Cảnh này giữ viền đứt.
    var lookAwaitingReturn: UUID? {
        guard let state = show?.state else { return nil }
        return Self.lookAwaitingReturn(state)
    }

    static func lookAwaitingReturn(_ state: ShowState) -> UUID? {
        guard let current = state.looks[.program],
            let record = state.attachedLooks.last(where: { $0.lookID == current })
        else { return nil }
        let previous = record.previousLookID ?? OutputLook.fullScreenID
        return previous == current ? nil : previous
    }

    /// Đang có trên màn, ở trang chính hay bất kỳ lớp nào.
    private func isOnAir(_ subject: AttachedLookSubject) -> Bool {
        guard let state = show?.state, let content else { return false }
        switch subject {
        case .presentation(let id):
            return state.presentationsOnAir(provider: content).contains(id)
        case .media(let id):
            if state.clipMedia == id || state.overlayMedia == id || state.backgroundOverride == id { return true }
            switch state.live?.source {
            case .media(let live)?:
                return live == id
            case .planItem(let planID, let itemID)?:
                guard case .media(let entry)? = content.plan(planID)?.items.first(where: { $0.id == itemID }) else {
                    return false
                }
                return entry.mediaID == id
            default:
                return false
            }
        }
    }

    // MARK: - Gắn, gỡ

    /// Gắn Cảnh `lookID` (hoặc gỡ, `nil`) cho các thứ. Đang Khoá: bị chặn, nút khoá rung. Đầu ra không đổi.
    @discardableResult
    func attachLook(_ lookID: UUID?, to subjects: [AttachedLookSubject]) -> Bool {
        guard !isShowLocked else {
            lockFeedback.noteBlocked()
            return false
        }
        let changing = subjects.filter { acceptsAttachedLook($0) && attachedLookID(of: $0) != lookID }
        guard !changing.isEmpty else { return false }
        var notice = attachedLookNotice(lookID, for: changing)
        var undo = AttachedLookUndo()
        var media: [MediaID: UUID?] = [:]
        for subject in changing {
            switch subject {
            case .media(let id):
                media[id] = .some(lookID)
            case .presentation(let id):
                undo.presentations[id] = .some(attachedLookID(of: subject))
                setPresentationLook(id, lookID)
                if library?.presentations[id]?.lookID != lookID {
                    // Bài đang trên màn và Soạn thảo giữ bản nháp: có hiệu lực sau khi Áp dụng.
                    notice.text = String(localized: "Đã giữ Cảnh đi kèm ở bản nháp. Mở Soạn thảo để Áp dụng")
                    notice.applyLookID = nil
                }
            }
        }
        guard !media.isEmpty, let library else {
            finishAttach(undo, notice: notice)
            return true
        }
        let presentations = undo.presentations
        let ready = notice
        Task { [weak self] in
            let previous = await library.setMediaLooks(media)
            self?.finishAttach(AttachedLookUndo(media: previous, presentations: presentations), notice: ready)
        }
        return true
    }

    private func finishAttach(_ undo: AttachedLookUndo, notice: SlideAttachNotice) {
        guard !undo.isEmpty else {
            slideAttachNotice = SlideAttachNotice(
                text: String(localized: "Chưa ghi được Cảnh đi kèm, thư viện chưa đổi"), canUndo: false)
            return
        }
        attachedLookUndo = undo
        slideAttachNotice = notice
    }

    /// Bài đang mở ở Soạn thảo: một bước hoàn tác ở đó, theo luật bản nháp. Bài khác: lưu thẳng thư viện, bản nháp
    /// trên đĩa (nếu có) nhận theo.
    private func setPresentationLook(_ id: UUID, _ lookID: UUID?) {
        if presentationEditing.editor?.document.id == id {
            editPresentation(String(localized: "Cảnh đi kèm")) { $0.lookID = lookID }
            return
        }
        guard let library else { return }
        library.setPresentationLook(id, lookID, drafts: DraftStore(libraryURL: library.root, log: OSLogSink()))
    }

    /// `⌘Z` ngay sau khi gắn, đổi, gỡ: trả Cảnh đi kèm cũ. Đầu ra không đổi.
    func undoAttachedLook() -> Bool {
        guard let undo = attachedLookUndo, let library else { return false }
        guard !isShowLocked else {
            lockFeedback.noteBlocked()
            return true
        }
        attachedLookUndo = nil
        if slideAttachNotice?.undoesAttachedLook == true {
            slideAttachNotice = nil
        }
        for (id, previous) in undo.presentations where library.presentations[id] != nil {
            setPresentationLook(id, previous)
        }
        if !undo.media.isEmpty {
            Task { await library.setMediaLooks(undo.media) }
        }
        return true
    }

    /// "Chiếu lần này, giữ Cảnh đang có": mọi lệnh gửi trong `body` bỏ qua Cảnh đi kèm của thứ lên màn.
    func keepingCurrentLook(_ body: @MainActor () -> Void) {
        keepsLookWhileSending = true
        defer { keepsLookWhileSending = false }
        body()
    }

    /// Chiếu bài từ trang bật đầu tiên, giữ Cảnh đang có.
    func sendPresentationKeepingLook(_ id: UUID) {
        let source = LiveSource.presentation(id: id, arrangementID: nil)
        guard let sequence = sequence(for: source),
            let first = sequence.slides.firstIndex(where: { $0.slide.enabled })
        else { return }
        keepingCurrentLook { goLive(source, slideIndex: first) }
    }

    // MARK: - Kéo thả

    /// Thứ mang được Cảnh trong một mã kéo: thẻ media, dòng media hay bài ở Thư viện.
    func attachedLookSubject(fromDrag payload: String) -> AttachedLookSubject? {
        let subject: AttachedLookSubject?
        if payload.hasPrefix(LibraryDrag.presentationPrefix) {
            subject = UUID(uuidString: String(payload.dropFirst(LibraryDrag.presentationPrefix.count)))
                .map { .presentation($0) }
        } else {
            subject = LibraryDrag.mediaIDs(in: [payload]).first.map { .media($0) }
        }
        return subject.flatMap { acceptsAttachedLook($0) ? $0 : nil }
    }

    /// Cảnh trong một mã kéo.
    func draggedLook(_ payload: String) -> OutputLook? {
        guard payload.hasPrefix(Self.lookDragPrefix) else { return nil }
        return UUID(uuidString: String(payload.dropFirst(Self.lookDragPrefix.count))).flatMap(lookForDisplay)
    }

    /// Kéo nút Cảnh lên thẻ media hay dòng bài: nhãn việc sắp xảy ra; `nil` là không nhận (đang Khoá, không phải
    /// Cảnh, đã gắn đúng Cảnh này).
    func attachedLookHint(on subject: AttachedLookSubject, payloads: [String]) -> String? {
        guard !isShowLocked, acceptsAttachedLook(subject), let look = payloads.first.flatMap(draggedLook),
            attachedLookID(of: subject) != look.id
        else { return nil }
        return AttachedLookText.hint(look: look.name, kind: attachedLookKind(subject))
    }

    func dropLook(on subject: AttachedLookSubject, payloads: [String]) -> Bool {
        guard let look = payloads.first.flatMap(draggedLook) else { return false }
        return attachLook(look.id, to: [subject])
    }

    /// Kéo thẻ media, dòng bài, thẻ trang lên nút Cảnh.
    func lookTileHint(_ look: OutputLook, payloads: [String]) -> String? {
        guard !isShowLocked else { return nil }
        if payloads.contains(where: { draggedSlide($0) != nil }) {
            return String(localized: "Đổi Cảnh khi vào trang")
        }
        let subjects = payloads.compactMap(attachedLookSubject).filter { attachedLookID(of: $0) != look.id }
        guard !subjects.isEmpty else { return nil }
        return AttachedLookText.tileHint(count: subjects.count)
    }

    func dropOnLookTile(_ look: OutputLook, payloads: [String]) -> Bool {
        if let target = payloads.lazy.compactMap(draggedSlide).first {
            return attachToSlide(.action(.setLook(.program, lookID: look.id)), target: target)
        }
        return attachLook(look.id, to: payloads.compactMap(attachedLookSubject))
    }

    /// Mã kéo của thẻ trang thứ `index`; `nil` là trang không gắn được (Kinh Thánh, media) hoặc đang Khoá.
    func slideDragPayload(_ sequence: SlideSequence, index: Int) -> String? {
        guard !isShowLocked, let target = slideAttachTarget(sequence, index: index) else { return nil }
        return LibraryDrag.slidePayload(presentationID: target.presentationID, slideID: target.slideID)
    }

    private func draggedSlide(_ payload: String) -> SlideAttachTarget? {
        guard let (presentationID, slideID) = LibraryDrag.slide(from: payload) else { return nil }
        // Lưới đang xem trước (đúng số trang bạn thấy), không có thì cả bài.
        let sources: [LiveSource?] = [browsedSource, LiveSource.presentation(id: presentationID, arrangementID: nil)]
        for source in sources {
            guard let sequence = sequence(for: source) else { continue }
            if let index = sequence.slides.firstIndex(where: {
                $0.slide.id == slideID && $0.presentationID == presentationID
            }) {
                return slideAttachTarget(sequence, index: index)
            }
        }
        return nil
    }

    // MARK: - Câu chữ

    func attachedLookKind(_ subject: AttachedLookSubject) -> AttachedLookText.Kind {
        switch subject {
        case .presentation(let id):
            return library?.presentations[id]?.kind == .generic ? .deck : .song
        case .media(let id):
            guard let info = library?.media[id] else { return .photo }
            if info.kind == .image { return .photo }
            return mediaRole(of: info) == .clip ? .clip : .video
        }
    }

    private func attachedLookNotice(_ lookID: UUID?, for subjects: [AttachedLookSubject]) -> SlideAttachNotice {
        let name: String
        switch subjects[0] {
        case .media(let id): name = library?.media[id]?.originalName ?? ""
        case .presentation(let id): name = library?.presentations[id]?.title ?? ""
        }
        let lookName = lookID.map { lookForDisplay($0)?.name ?? "" }
        let waits = lookID != nil && currentLookID(for: .program) != lookID && subjects.contains(where: isOnAir)
        return SlideAttachNotice(
            text: AttachedLookText.notice(
                look: lookName, kind: attachedLookKind(subjects[0]), name: name, count: subjects.count, waits: waits),
            canUndo: true, undoesAttachedLook: true, applyLookID: waits ? lookID : nil)
    }

    /// Bấm "Đổi Cảnh ngay" ở dòng báo: đổi Cảnh Màn LED như bấm nút Cảnh.
    func applyNoticeLook(_ lookID: UUID) {
        setOutputLook(.program, lookID: lookID)
        slideAttachNotice = nil
    }
}

/// Câu chữ của Cảnh đi kèm, tách riêng để test.
enum AttachedLookText {
    enum Kind: Sendable {
        case song, deck, clip, video, photo
    }

    /// Nhãn trên thẻ media, dòng bài khi kéo nút Cảnh lên.
    static func hint(look: String, kind: Kind) -> String {
        switch kind {
        case .song: return UIText.s("Gắn Cảnh “%@” cho cả bài", "\(look)")
        case .deck: return UIText.s("Gắn Cảnh “%@” cho cả bộ", "\(look)")
        case .clip: return UIText.s("Gắn Cảnh “%@” cho clip này", "\(look)")
        case .video: return UIText.s("Gắn Cảnh “%@” cho video này", "\(look)")
        case .photo: return UIText.s("Gắn Cảnh “%@” cho ảnh này", "\(look)")
        }
    }

    /// Nhãn trên nút Cảnh khi kéo thẻ media, dòng bài lên.
    static func tileHint(count: Int) -> String {
        count > 1 ? UIText.s("Gắn %@ mục vào Cảnh này", "\(count)") : String(localized: "Gắn vào Cảnh này")
    }

    static func notice(look: String?, kind: Kind, name: String, count: Int, waits: Bool) -> String {
        guard let look else {
            return count > 1
                ? UIText.s("Đã gỡ Cảnh đi kèm của %@ mục", "\(count)")
                : UIText.s("Đã gỡ Cảnh đi kèm của %@", "\(titled(name, kind))")
        }
        if waits {
            return UIText.s("Đã gắn Cảnh “%@”. Áp dụng từ lần chiếu sau.", "\(look)")
        }
        return count > 1
            ? UIText.s("Đã gắn %@ mục vào Cảnh “%@”", "\(count)", "\(look)")
            : UIText.s("Đã gắn Cảnh “%@” cho %@", "\(look)", "\(titled(name, kind))")
    }

    private static func titled(_ name: String, _ kind: Kind) -> String {
        switch kind {
        case .song: return UIText.s("bài %@", "\(name)")
        case .deck: return UIText.s("bộ %@", "\(name)")
        case .clip: return UIText.s("clip %@", "\(name)")
        case .video: return UIText.s("video %@", "\(name)")
        case .photo: return UIText.s("ảnh %@", "\(name)")
        }
    }

    /// Đoạn thêm ở hộp xác nhận xoá Cảnh; `nil` khi không ai dùng. Nêu tối đa ba tên.
    static func deleteNote(_ users: AttachedLookUsers) -> String? {
        guard !users.isEmpty else { return nil }
        let names = users.presentations + users.media
        let shown = names.prefix(3).joined(separator: ", ")
        let list = names.count > 3 ? UIText.s("%@ và %@ mục khác", "\(shown)", "\(names.count - 3)") : shown
        return UIText.s("Đang là Cảnh đi kèm của: %@. Các mục này sẽ giữ Cảnh đang có khi lên màn.", "\(list)")
    }
}
