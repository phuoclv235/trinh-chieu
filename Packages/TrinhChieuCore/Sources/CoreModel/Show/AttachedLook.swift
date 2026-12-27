import Foundation

/// Thứ đang mượn Màn LED bằng Cảnh đi kèm (T1.31).
public enum AttachedLookOwner: Sendable, Hashable, Codable {
    /// Bài, bộ trình chiếu hay media chiếu thẳng đang chiếu.
    case source(LiveSource)
    /// Media ghim ở lớp Nền, Clip hoặc Lớp phủ.
    case layer(LayerKind)
}

/// Bản ghi trả Cảnh Màn LED khi thứ mang Cảnh đi kèm rời màn (T1.31). Như ``ItemRestore``: chỉ trả khi chưa ai đổi
/// Cảnh. Bản ghi riêng vì bài mở từ Thư viện và media không thuộc mục chương trình nào.
public struct AttachedLookRestore: Sendable, Equatable, Codable {
    public var owner: AttachedLookOwner
    /// Cảnh trước đó; `nil` là bố cục mặc định của Màn LED.
    public var previousLookID: UUID?
    /// Cảnh đi kèm đã đặt.
    public var lookID: UUID

    public init(owner: AttachedLookOwner, previousLookID: UUID?, lookID: UUID) {
        self.owner = owner
        self.previousLookID = previousLookID
        self.lookID = lookID
    }
}

/// Thứ đang giữ một bản ghi trả Cảnh Màn LED.
enum ProgramLookBorrower: Equatable {
    case attached(AttachedLookOwner)
    /// Cảnh khi bật Zoom (``ShowState/zoomLookRestore``).
    case zoom
    /// Mục chương trình (``ShowState/itemRestore``).
    case item
}

/// Kết quả gỡ một thứ khỏi chuỗi mượn Cảnh.
enum ProgramLookUnlink: Equatable {
    /// Cảnh của nó đang trên Màn LED: trả về Cảnh này.
    case top(previous: UUID?)
    /// Thứ khác lên sau còn đang mượn: Cảnh trước đã giao cho thứ đó, Màn LED không đổi.
    case covered
    /// Người trực hay trang đã đổi Cảnh giữa chừng: không trả gì.
    case broken
}

extension ShowState {
    /// Chuỗi mượn Cảnh Màn LED từ trên xuống: lần theo Cảnh đang chiếu, tới Cảnh trước của nó, và cứ thế. Người trực
    /// tự đổi Cảnh thì chuỗi đứt ngay từ đầu.
    func programLookChain() -> [ProgramLookBorrower] {
        var candidates: [ProgramLookBorrower] = []
        var zoomPending = zoomLookRestore != nil
        for record in attachedLooks.reversed() {
            // Hai Cảnh trùng nhau thì thứ lên sau ở trên; Zoom luôn trên bài.
            if zoomPending, case .source = record.owner {
                candidates.append(.zoom)
                zoomPending = false
            }
            candidates.append(.attached(record.owner))
        }
        if zoomPending {
            candidates.append(.zoom)
        }
        candidates.append(.item)
        var chain: [ProgramLookBorrower] = []
        var current = looks[.program]
        while let index = candidates.firstIndex(where: { programLookLink($0).map { $0.set == current } ?? false }),
            let link = programLookLink(candidates[index])
        {
            chain.append(candidates.remove(at: index))
            current = link.before
        }
        return chain
    }

    private func programLookLink(_ borrower: ProgramLookBorrower) -> (before: UUID?, set: UUID?)? {
        switch borrower {
        case .attached(let owner):
            return attachedLooks.first { $0.owner == owner }.map { ($0.previousLookID, $0.lookID) }
        case .zoom:
            return zoomLookRestore.map { ($0.previousLookID, $0.lookID) }
        case .item:
            guard let change = itemRestore?.changes.first(where: { $0.key == .look(.program) }),
                case .look(let before) = change.before, case .look(let after) = change.after
            else {
                return nil
            }
            return (before, after)
        }
    }

    private mutating func setPreviousLook(_ lookID: UUID?, of borrower: ProgramLookBorrower) {
        switch borrower {
        case .attached(let owner):
            if let index = attachedLooks.firstIndex(where: { $0.owner == owner }) {
                attachedLooks[index].previousLookID = lookID
            }
        case .zoom:
            zoomLookRestore?.previousLookID = lookID
        case .item:
            guard var restore = itemRestore,
                let index = restore.changes.firstIndex(where: { $0.key == .look(.program) })
            else {
                return
            }
            // Cảnh trước mục nay bằng Cảnh mục đặt: mục không còn gì để trả về Cảnh.
            if restore.changes[index].after == .look(lookID) {
                restore.changes.remove(at: index)
            } else {
                restore.changes[index].before = .look(lookID)
            }
            itemRestore = restore.changes.isEmpty && restore.light == nil ? nil : restore
        }
    }

    /// Gỡ `borrower` khỏi chuỗi; bên gọi xoá bản ghi của nó và đổi Cảnh khi kết quả là ``ProgramLookUnlink/top(previous:)``.
    mutating func unlinkProgramLook(_ borrower: ProgramLookBorrower) -> ProgramLookUnlink {
        let chain = programLookChain()
        guard let index = chain.firstIndex(of: borrower), let link = programLookLink(borrower) else {
            return .broken
        }
        guard index > 0 else {
            return .top(previous: link.before)
        }
        setPreviousLook(link.before, of: chain[index - 1])
        return .covered
    }

    /// Thứ mang Cảnh đi kèm rời màn. Cảnh trước đã bị xoá thì về bố cục mặc định: Cảnh của clip thường không có vùng
    /// chữ, giữ lại sẽ mất lời bài hát.
    mutating func releaseAttachedLook(_ owner: AttachedLookOwner, isKnown: (UUID) -> Bool) {
        guard attachedLooks.contains(where: { $0.owner == owner }) else {
            return
        }
        if case .top(let previous) = unlinkProgramLook(.attached(owner)) {
            looks[.program] = previous.flatMap { isKnown($0) ? $0 : nil }
        }
        attachedLooks.removeAll { $0.owner == owner }
    }

    /// Thứ mang Cảnh đi kèm lên màn. Bài lên khi Cảnh Zoom đang bật thì xếp dưới Cảnh Zoom: Màn LED chưa đổi, tắt Zoom
    /// mới về Cảnh của bài. Bên gọi đã gỡ bản ghi cũ của `owner`.
    mutating func applyAttachedLook(_ lookID: UUID, owner: AttachedLookOwner) {
        if case .source = owner, let zoom = zoomLookRestore, programLookChain().contains(.zoom) {
            attachedLooks.append(
                AttachedLookRestore(owner: owner, previousLookID: zoom.previousLookID, lookID: lookID))
            zoomLookRestore?.previousLookID = lookID
            return
        }
        attachedLooks.append(
            AttachedLookRestore(owner: owner, previousLookID: looks[.program], lookID: lookID))
        looks[.program] = lookID
    }
}

extension ShowContentProvider {
    /// Cảnh còn dùng được: bố cục dựng sẵn hoặc có trong thư viện.
    public func hasLook(_ id: UUID) -> Bool {
        OutputLook.builtIn(id: id, canvas: .fullHD) != nil || look(id) != nil
    }

    /// Cảnh đi kèm của media, kể cả Cảnh đã xoá.
    public func attachedLook(of media: MediaID) -> UUID? {
        mediaInfo(media)?.lookID
    }

    /// Cảnh đi kèm của nguồn chiếu (bài, bộ trình chiếu, media chiếu thẳng), kể cả Cảnh đã xoá. Mục chương trình lấy
    /// theo nội dung của mục; Kinh Thánh không có.
    public func attachedLook(of source: LiveSource) -> UUID? {
        switch source {
        case .presentation(let id, _):
            return presentation(id)?.lookID
        case .media(let id):
            return attachedLook(of: id)
        case .scripture:
            return nil
        case .planItem(let planID, let itemID):
            guard let item = plan(planID)?.items.first(where: { $0.id == itemID }) else {
                return nil
            }
            return attachedLook(of: item)
        }
    }

    /// Cảnh đi kèm của nội dung trong một mục chương trình, chưa xét Cảnh riêng của mục.
    func attachedLook(of item: ServicePlanItem) -> UUID? {
        switch item {
        case .presentation(let entry):
            return presentation(entry.presentationID)?.lookID
        case .media(let entry):
            return attachedLook(of: entry.mediaID)
        case .scripture, .header, .note:
            return nil
        }
    }
}
