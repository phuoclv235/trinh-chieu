import Foundation

/// Danh tính của một khung người trên Sân khấu (TZ.10): hình một người dự hoặc một màn chia sẻ. Dùng chung kiểu với
/// luồng đăng ký của TZ.6 để Sân khấu đưa thẳng nhu cầu luồng cho bộ lập kế hoạch đăng ký. Khung giữ danh tính này qua
/// mọi lần đổi bố cục, nên chuyển động đi từ đúng chỗ khung đang đứng.
public typealias StageTileID = ZoomStreamTarget

/// Cách Sân khấu xếp các khung người (`plans/giai-doan-1b/TZ.10-san-khau-zoom.md` mục 3.2).
public enum StageLayoutKind: String, Sendable, Hashable, Codable, CaseIterable {
    /// Lưới: mọi người đang hiện, ô đều nhau, tối đa 25 ô một trang.
    case grid
    /// Tiêu điểm: một người kín vùng.
    case spotlight
    /// Tiêu điểm kèm dải: một đến ba người lớn, người còn lại thành một hàng nhỏ. Bố cục mặc định khi bấm tiêu điểm.
    case spotlightStrip
    /// Cạnh nhau: hai đến bốn người chia đều.
    case sideBySide
    /// Chia sẻ kèm người nói: màn chia sẻ lớn, người nói ở cột bên phải.
    case shareWithSpeaker
}

/// Cạnh đặt dải nhỏ của bố cục Tiêu điểm kèm dải. Cạnh dưới là cạnh dưới của vùng được giao (vùng xem chính), không
/// phải đáy màn LED.
public enum StageStripEdge: String, Sendable, Hashable, Codable, CaseIterable {
    case bottom
    case right
    case top
}

/// Thông tin một khung người mà bộ dựng cần để vẽ (tên, có hình hay thẻ tên).
public struct StageMember: Sendable, Hashable {
    public var id: StageTileID
    public var name: String
    public var hasVideo: Bool
    /// Người đã rời phòng nhưng còn giữ chỗ vì Sân khấu đang khoá: bộ dựng hiện thẻ tên hoặc khung cuối.
    public var hasLeft: Bool

    public init(id: StageTileID, name: String, hasVideo: Bool, hasLeft: Bool = false) {
        self.id = id
        self.name = name
        self.hasVideo = hasVideo
        self.hasLeft = hasLeft
    }
}

/// Trạng thái Sân khấu: ai có mặt, thứ tự, ai ẩn, ai được tiêu điểm, bố cục, trang, khoá (TZ.10).
///
/// Kiểu giá trị thuần, không đọc đồng hồ, không biết gì về Metal hay SDK:
/// ``StageLayoutSolver/solve(_:in:parameters:)`` biến trạng thái thành ô đích, ``StageTransition`` biến hai lần giải
/// thành chuyển động.
///
/// - Thứ tự và việc ẩn được nhớ theo **tên hiện** khi người dự rời phòng, vì vào lại phòng là mã mới: người vào lại
///   cùng tên về đúng chỗ cũ, vẫn ẩn nếu trước đó đã ẩn.
/// - Khoá sân khấu: người vào phòng không hiện, người rời phòng vẫn giữ chỗ (``StageMember/hasLeft``), bật tắt camera
///   không làm xô lệch, cho tới khi mở khoá. Thao tác của người trực (ẩn, hiện, đổi chỗ, tiêu điểm) vẫn có hiệu lực.
public struct StageState: Sendable, Equatable {
    /// Số người lớn nhất của bố cục Tiêu điểm kèm dải.
    public static let maxSpotlit = 3
    /// Số người lớn nhất của bố cục Cạnh nhau.
    public static let maxSideBySide = 4
    /// Số tên nhớ tối đa của người đã rời phòng; quá thì quên tên rời sớm nhất.
    public static let maxRemembered = 200

    public var layout: StageLayoutKind
    public var stripEdge: StageStripEdge
    /// "Ẩn người tắt camera". Không áp cho màn chia sẻ và người đang được tiêu điểm.
    public var hidesNoVideo: Bool
    /// Hàng thẻ tên người tắt camera (Phuoc 2026-12-11, mặc định): ở Lưới, người bật camera chiếm lưới, người tắt camera
    /// thành một hàng thẻ tên mỏng ở mép dưới vùng xem chính (không lấy luồng hình). Tắt đi ("Trong lưới") thì Lưới đủ
    /// mọi người như cũ. "Ẩn người tắt camera" bật thì họ bị ẩn hẳn.
    public var rowsNoVideo: Bool
    /// "Tự theo người nói": ở bố cục Tiêu điểm và Tiêu điểm kèm dải, người nói (đã có quán tính của
    /// ``ActiveSpeakerTracker``) tự thành người được tiêu điểm. Người trực đã ẩn, hay người chưa được lên khi Sân khấu
    /// đang khoá, thì không tự hiện: tiêu điểm giữ người trước.
    public var followsSpeaker: Bool
    /// Người nói đang ở trang khác của lưới (hay của dải) thì được kéo vào trang đang hiện.
    public var pullsSpeakerIntoView: Bool

    /// Mọi khung đang theo dõi, theo thứ tự người trực sắp (gồm cả người đang ẩn và người mới vào khi khoá).
    public private(set) var order: [StageTileID]
    public private(set) var members: [StageTileID: StageMember]
    public private(set) var hidden: Set<StageTileID>
    /// Người được tiêu điểm, theo thứ tự chọn; tối đa ``maxSideBySide``.
    public private(set) var spotlit: [StageTileID]
    public private(set) var speaker: StageTileID?
    /// Trang lưới người trực chọn; ``StageLayoutSolver`` kẹp vào số trang thật.
    public private(set) var gridPage: Int
    /// Trang của dải nhỏ.
    public private(set) var stripPage: Int
    /// Tên hiện người trực đặt (TZ.12 đợt 2), theo tên Zoom của người dự: tên Zoom kiểu "iPhone của Lan" hiện thành
    /// "Chị Lan". Nhớ theo tên nên vào lại phòng vẫn giữ, và lưu cùng Bố cục sân khấu.
    public private(set) var displayNames: [String: String]

    private var frozen: Set<StageTileID>?
    private var remembered: [String: Remembered]
    private var rememberCounter: Int

    private struct Remembered: Sendable, Equatable {
        var index: Int
        var hidden: Bool
        var stamp: Int
    }

    public init(
        layout: StageLayoutKind = .grid, stripEdge: StageStripEdge = .bottom, hidesNoVideo: Bool = false,
        followsSpeaker: Bool = false, pullsSpeakerIntoView: Bool = true, rowsNoVideo: Bool = true
    ) {
        self.layout = layout
        self.stripEdge = stripEdge
        self.hidesNoVideo = hidesNoVideo
        self.rowsNoVideo = rowsNoVideo
        self.followsSpeaker = followsSpeaker
        self.pullsSpeakerIntoView = pullsSpeakerIntoView
        order = []
        members = [:]
        hidden = []
        spotlit = []
        speaker = nil
        gridPage = 0
        stripPage = 0
        displayNames = [:]
        frozen = nil
        remembered = [:]
        rememberCounter = 0
    }

    // MARK: Trạng thái suy ra

    public var isLocked: Bool {
        frozen != nil
    }

    /// Các khung được phép lên Sân khấu, theo thứ tự: bỏ người ẩn, người tắt camera (khi bật tuỳ chọn), người mới vào
    /// lúc khoá. Người được tiêu điểm luôn được phép.
    public var visibleTiles: [StageTileID] {
        order.filter(isVisible)
    }

    public func isVisible(_ id: StageTileID) -> Bool {
        guard let member = members[id], !hidden.contains(id) else {
            return false
        }
        if let frozen {
            return frozen.contains(id)
        }
        if hidesNoVideo, !member.hasVideo, !isShare(id), !spotlit.contains(id) {
            return false
        }
        return true
    }

    // MARK: Danh sách người dự

    /// Cập nhật theo danh sách mới của Cầu nối và người nói (đã có quán tính). `excluded`: mã các Cầu nối của Hệ thống
    /// (không bao giờ lên Sân khấu); người dự `isSelf` cũng bị bỏ.
    public mutating func update(roster: ZoomRoster, speaker speakerID: UInt32?, excluded: Set<UInt32> = []) {
        var incoming: [StageMember] = []
        var names: [UInt32: String] = [:]
        for person in roster.participants where !person.isSelf && !excluded.contains(person.id) {
            names[person.id] = person.displayName
            let member = StageMember(id: .participant(person.id), name: person.displayName, hasVideo: person.hasVideo)
            incoming.append(member)
        }
        for share in roster.shares {
            let owner = roster[share.ownerID]?.displayName ?? ""
            incoming.append(StageMember(id: .share(share.id), name: owner, hasVideo: true))
        }
        let present = Set(incoming.map(\.id))

        // Rời từ chỗ cuối lên (L3): chỗ ghi nhớ của người rời trước không bị lệch vì người sau đã bị gỡ khỏi `order`.
        for id in order.reversed() where !present.contains(id) {
            depart(id)
        }
        // Người mới và người đang có trước, rồi người vào lại theo chỗ cũ tăng dần: hai người rớt cùng lúc rồi vào lại
        // thì về đúng thứ tự đã sắp, không phụ thuộc thứ tự Cầu nối báo.
        let returning = incoming.filter { members[$0.id] == nil && remembered[$0.name] != nil && !$0.name.isEmpty }
        let returningIDs = Set(returning.map(\.id))
        for member in incoming where !returningIDs.contains(member.id) {
            arrive(member)
        }
        for member in returning.sorted(by: { (remembered[$0.name]?.index ?? 0) < (remembered[$1.name]?.index ?? 0) }) {
            arrive(member)
        }

        if let speakerID, names[speakerID] != nil {
            speaker = .participant(speakerID)
        } else {
            speaker = nil
        }
        if followsSpeaker, let speaker, layout == .spotlight || layout == .spotlightStrip,
            !hidden.contains(speaker), frozen?.contains(speaker) != false
        {
            spotlit = [speaker]
        }
    }

    private mutating func depart(_ id: StageTileID) {
        guard var member = members[id] else {
            return
        }
        if frozen?.contains(id) == true {
            member.hasLeft = true
            members[id] = member
            return
        }
        if let index = order.firstIndex(of: id), !member.name.isEmpty {
            rememberCounter += 1
            remembered[member.name] = Remembered(index: index, hidden: hidden.contains(id), stamp: rememberCounter)
            if remembered.count > Self.maxRemembered,
                let oldest = remembered.min(by: { $0.value.stamp < $1.value.stamp })?.key
            {
                remembered[oldest] = nil
            }
        }
        remove(id)
    }

    private mutating func remove(_ id: StageTileID) {
        order.removeAll { $0 == id }
        members[id] = nil
        hidden.remove(id)
        spotlit.removeAll { $0 == id }
        frozen?.remove(id)
        if speaker == id {
            speaker = nil
        }
    }

    private mutating func arrive(_ member: StageMember) {
        if var known = members[member.id] {
            known.name = member.name
            known.hasVideo = member.hasVideo
            known.hasLeft = false
            members[member.id] = known
            return
        }
        // Người vào lại phòng (mã mới) cùng tên với một chỗ đang giữ khi khoá: nhận lại đúng chỗ đó.
        if frozen != nil, !member.name.isEmpty,
            let placeholder = order.first(where: { members[$0]?.hasLeft == true && members[$0]?.name == member.name })
        {
            replace(placeholder, with: member)
            return
        }
        members[member.id] = member
        if !member.name.isEmpty, let memory = remembered.removeValue(forKey: member.name) {
            order.insert(member.id, at: min(max(memory.index, 0), order.count))
            if memory.hidden {
                hidden.insert(member.id)
            }
        } else {
            order.append(member.id)
        }
    }

    private mutating func replace(_ old: StageTileID, with member: StageMember) {
        members[old] = nil
        members[member.id] = member
        if let index = order.firstIndex(of: old) {
            order[index] = member.id
        }
        if hidden.remove(old) != nil {
            hidden.insert(member.id)
        }
        spotlit = spotlit.map { $0 == old ? member.id : $0 }
        if frozen?.remove(old) != nil {
            frozen?.insert(member.id)
        }
    }

    // MARK: Thao tác của người trực

    /// Một chạm lên khung người: người đó thành tiêu điểm duy nhất. Đang ở Lưới hay Cạnh nhau thì sang Tiêu điểm kèm
    /// dải (mặc định khi bấm tiêu điểm); đang ở Tiêu điểm thì giữ.
    public mutating func spotlight(_ id: StageTileID) {
        guard members[id] != nil else {
            return
        }
        reveal(id)
        spotlit = [id]
        if layout != .spotlight {
            layout = .spotlightStrip
        }
    }

    /// Thêm một người vào nhóm tiêu điểm (tối đa ``maxSideBySide``); đã có thì bỏ ra.
    public mutating func toggleSpotlight(_ id: StageTileID) {
        guard members[id] != nil else {
            return
        }
        if let index = spotlit.firstIndex(of: id) {
            spotlit.remove(at: index)
            return
        }
        reveal(id)
        spotlit.append(id)
        if spotlit.count > Self.maxSideBySide {
            spotlit.removeFirst(spotlit.count - Self.maxSideBySide)
        }
    }

    /// "Về lưới": bỏ mọi tiêu điểm, khung đi ngược về đúng ô cũ.
    public mutating func clearSpotlight() {
        spotlit = []
        layout = .grid
    }

    /// Đổi chỗ: đưa `id` tới vị trí `index` trong thứ tự (kẹp vào khoảng hợp lệ).
    /// Tên hiện của một khung: tên người trực đặt, không thì tên Zoom. Màn chia sẻ giữ tên người chia sẻ.
    public func displayName(of id: StageTileID) -> String {
        guard let member = members[id] else {
            return ""
        }
        if isShare(id) {
            return member.name
        }
        return displayNames[member.name] ?? member.name
    }

    /// Đổi tên hiện; `nil`, rỗng hoặc trùng tên Zoom là bỏ tên đã đặt. Màn chia sẻ và người không có tên Zoom thì
    /// không đổi được.
    public mutating func rename(_ id: StageTileID, to name: String?) {
        guard let member = members[id], !isShare(id), !member.name.isEmpty else {
            return
        }
        let cleaned = name.map { String(InputSource.cleanName($0).prefix(ZoomParticipant.maxNameLength)) } ?? ""
        if cleaned.isEmpty || cleaned == member.name {
            displayNames[member.name] = nil
        } else if displayNames[member.name] != nil || displayNames.count < Self.maxRemembered {
            displayNames[member.name] = cleaned
        }
    }

    /// Kéo khung `id` thả lên khung `target`: `id` nhận chỗ của `target`, các khung giữa dồn một bước.
    public mutating func move(_ id: StageTileID, onto target: StageTileID) {
        guard id != target, let index = order.firstIndex(of: target), order.contains(id) else {
            return
        }
        move(id, to: index)
    }

    public mutating func move(_ id: StageTileID, to index: Int) {
        guard let from = order.firstIndex(of: id) else {
            return
        }
        order.remove(at: from)
        order.insert(id, at: min(max(index, 0), order.count))
    }

    public mutating func setHidden(_ id: StageTileID, _ isHidden: Bool) {
        guard members[id] != nil else {
            return
        }
        if isHidden {
            hidden.insert(id)
            spotlit.removeAll { $0 == id }
        } else {
            reveal(id)
        }
    }

    private mutating func reveal(_ id: StageTileID) {
        hidden.remove(id)
        frozen?.insert(id)
    }

    /// Khoá sân khấu: giữ đúng tập khung đang hiện.
    public mutating func lock() {
        guard frozen == nil else {
            return
        }
        frozen = Set(visibleTiles)
    }

    /// Mở khoá: người rời phòng lúc khoá được bỏ hẳn, người mới vào được hiện.
    public mutating func unlock() {
        guard frozen != nil else {
            return
        }
        frozen = nil
        for id in order where members[id]?.hasLeft == true {
            depart(id)
        }
    }

    /// Gọi lại một Bố cục sân khấu: bố cục, cạnh dải, tuỳ chọn; người có tên trong bố cục được xếp lên trước theo
    /// đúng thứ tự đã lưu (người khác giữ thứ tự cũ, đứng sau), ẩn hiện và tiêu điểm theo bố cục. Người chưa vào phòng
    /// được giữ chỗ: vào sau thì về đúng chỗ, đúng ẩn hiện. Đang khoá thì vẫn áp (thao tác của người trực).
    public mutating func apply(_ preset: StagePreset) {
        layout = preset.layout
        stripEdge = preset.stripEdge
        hidesNoVideo = preset.hidesNoVideo
        rowsNoVideo = preset.rowsNoVideo
        followsSpeaker = preset.followsSpeaker
        // L15: tên hiện trong bố cục thắng; tên vừa đặt cho người khác giữ lại (vẫn trong trần nhớ).
        for (zoomName, shown) in preset.displayNames {
            if displayNames[zoomName] != nil || displayNames.count < Self.maxRemembered {
                displayNames[zoomName] = shown
            }
        }
        gridPage = 0
        stripPage = 0

        var byName: [String: StageTileID] = [:]
        for id in order {
            if let name = members[id]?.name, !name.isEmpty, byName[name] == nil {
                byName[name] = id
            }
        }
        let placed = preset.order.compactMap { byName[$0] }
        let placedSet = Set(placed)
        order = placed + order.filter { !placedSet.contains($0) }

        let hiddenNames = Set(preset.hidden)
        hidden = Set(order.filter { id in members[id].map { hiddenNames.contains($0.name) } ?? false })
        spotlit = preset.spotlit.compactMap { byName[$0] }.filter { !hidden.contains($0) }
        // Đang khoá: tập khung được hiện giữ nguyên (người mới vào vẫn chờ mở khoá), chỉ thêm người được tiêu điểm.
        frozen?.formUnion(spotlit)

        for (index, name) in preset.order.enumerated() where byName[name] == nil {
            rememberCounter += 1
            remembered[name] = Remembered(index: index, hidden: hiddenNames.contains(name), stamp: rememberCounter)
        }
        while remembered.count > Self.maxRemembered,
            let oldest = remembered.min(by: { $0.value.stamp < $1.value.stamp })?.key
        {
            remembered[oldest] = nil
        }
    }

    public mutating func showGridPage(_ page: Int) {
        gridPage = max(0, page)
    }

    public mutating func showStripPage(_ page: Int) {
        stripPage = max(0, page)
    }

    /// Người dự đang tắt camera (màn chia sẻ không tính).
    public func isCameraOff(_ id: StageTileID) -> Bool {
        guard let member = members[id] else {
            return false
        }
        return !member.hasVideo && !isShare(id)
    }

    private func isShare(_ id: StageTileID) -> Bool {
        if case .share = id {
            return true
        }
        return false
    }
}
