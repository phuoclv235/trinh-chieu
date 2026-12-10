import Foundation

/// Thứ được đăng ký nhận hình: hình của một người dự, hoặc một màn chia sẻ.
public enum ZoomStreamTarget: Sendable, Hashable, Codable, Comparable {
    case participant(UInt32)
    case share(UInt32)
}

/// Một luồng mà Hệ thống đang cần, trước khi chia vào Cầu nối.
public struct ZoomStreamDemand: Sendable, Hashable {
    /// Cầu nối nào nên nhận trước.
    public enum Placement: Sendable, Hashable {
        /// Tiêu điểm, người nói, màn chia sẻ, khe: Cầu nối Chính trước, hết chỗ mới sang Cầu nối lưới.
        case prominent
        /// Ô lưới, dải nhỏ, ảnh nhỏ trong bảng chọn: Cầu nối lưới trước, hết chỗ mới sang Cầu nối Chính.
        case grid
    }

    public var target: ZoomStreamTarget
    /// Cỡ mong muốn; thiếu ngân sách thì tự hạ từng bậc tới 90p.
    public var resolution: ZoomResolution
    public var placement: Placement

    public init(target: ZoomStreamTarget, resolution: ZoomResolution, placement: Placement) {
        self.target = target
        self.resolution = resolution
        self.placement = placement
    }
}

/// Một luồng đã được giao cho một Cầu nối.
public struct ZoomSubscription: Sendable, Hashable {
    public var bridge: ZoomBridgeRole
    public var target: ZoomStreamTarget
    public var resolution: ZoomResolution

    public init(bridge: ZoomBridgeRole, target: ZoomStreamTarget, resolution: ZoomResolution) {
        self.bridge = bridge
        self.target = target
        self.resolution = resolution
    }

    public var key: ZoomStreamKey {
        ZoomStreamKey(bridge: bridge, target: target)
    }
}

/// Một luồng trên một Cầu nối, không kể cỡ.
public struct ZoomStreamKey: Sendable, Hashable {
    public var bridge: ZoomBridgeRole
    public var target: ZoomStreamTarget

    public init(bridge: ZoomBridgeRole, target: ZoomStreamTarget) {
        self.bridge = bridge
        self.target = target
    }
}

/// Kết quả lập kế hoạch: luồng nào ở Cầu nối nào, cỡ nào.
public struct ZoomSubscriptionPlan: Sendable, Equatable {
    /// Theo thứ tự ưu tiên của nhu cầu.
    public var subscriptions: [ZoomSubscription]
    /// Nhận được nhưng thấp hơn cỡ mong muốn (giao diện có thể báo "Đang hạ độ nét").
    public var degraded: [ZoomStreamTarget]
    /// Không còn chỗ ở Cầu nối nào: ô hiện thẻ tên, bảng điều khiển báo "Đang hiện N trên M người".
    public var denied: [ZoomStreamTarget]

    public init(
        subscriptions: [ZoomSubscription] = [], degraded: [ZoomStreamTarget] = [], denied: [ZoomStreamTarget] = []
    ) {
        self.subscriptions = subscriptions
        self.degraded = degraded
        self.denied = denied
    }

    public static let empty = ZoomSubscriptionPlan()

    public func subscription(for target: ZoomStreamTarget) -> ZoomSubscription? {
        subscriptions.first { $0.target == target }
    }

    /// Các luồng của một Cầu nối.
    public func subscriptions(on bridge: ZoomBridgeRole) -> [ZoomSubscription] {
        subscriptions.filter { $0.bridge == bridge }
    }

    /// Số luồng mỗi cỡ của một Cầu nối.
    public func counts(on bridge: ZoomBridgeRole) -> [ZoomStreamBudget.ResolutionCount] {
        var counts: [ZoomResolution: Int] = [:]
        for item in subscriptions where item.bridge == bridge {
            counts[item.resolution, default: 0] += 1
        }
        return counts.keys.sorted(by: >).map { ZoomStreamBudget.ResolutionCount($0, counts[$0] ?? 0) }
    }
}

/// Ngân sách của từng Cầu nối; Cầu nối chưa bị Zoom từ chối lần nào dùng số đo ``ZoomStreamBudget/measured``.
public struct ZoomBridgeBudgets: Sendable, Equatable {
    public var base: ZoomStreamBudget
    private var learned: [ZoomBridgeRole: ZoomStreamBudget] = [:]

    public init(base: ZoomStreamBudget = .measured) {
        self.base = base
    }

    public subscript(bridge: ZoomBridgeRole) -> ZoomStreamBudget {
        learned[bridge] ?? base
    }

    /// Zoom trả `WrongUsage` khi Cầu nối `bridge` xin một luồng cỡ `resolution` lúc áp kế hoạch `plan`: hạ trần của
    /// Cầu nối đó (trần riêng nếu cỡ đó có, không thì ngân sách chung) xuống dưới tải của kế hoạch, rồi lập lại kế
    /// hoạch là tự hạ bậc. Không biết cỡ thì coi là ngân sách chung.
    public mutating func recordRejection(
        on bridge: ZoomBridgeRole, applying plan: ZoomSubscriptionPlan, resolution: ZoomResolution = .p180
    ) {
        var budget = self[bridge]
        budget.recordRejection(resolution: resolution, attempted: plan.counts(on: bridge))
        learned[bridge] = budget
    }

    /// Quên mọi trần đã học (cuộc họp mới).
    public mutating func reset() {
        learned = [:]
    }
}

/// Những gì Cầu nối phải làm để đi từ kế hoạch cũ sang kế hoạch mới (buổi đo 2026-12-10, mục 5 của biên bản).
///
/// Thứ tự Cầu nối làm: `unsubscribe` trước (giải phóng ngân sách), rồi `replace`, `resize` hạ cỡ, `subscribe`, cuối
/// cùng `resize` nâng cỡ theo thứ tự ưu tiên và **dừng ở lần bị `WrongUsage` đầu tiên** (luồng đó giữ cỡ cũ, không
/// mất hình; báo ``ZoomBridgeBudgets/recordRejection(on:applying:resolution:)`` rồi lập lại kế hoạch).
public struct ZoomSubscriptionChanges: Sendable, Equatable {
    /// Đổi người trên cùng một bộ nhận (`unSubscribe` rồi `subscribe` người khác, dưới 1 ms, khung đầu sau
    /// 0,12 đến 0,27 giây): cùng Cầu nối, cùng cỡ. Nhanh hơn và an toàn hơn huỷ rồi tạo bộ nhận mới.
    public struct Replacement: Sendable, Hashable {
        public var old: ZoomSubscription
        public var new: ZoomSubscription

        public init(old: ZoomSubscription, new: ZoomSubscription) {
            self.old = old
            self.new = new
        }
    }

    /// Luồng mới cần bộ nhận mới.
    public var subscribe: [ZoomSubscription]
    /// Luồng đi tiếp trên bộ nhận đang có.
    public var replace: [Replacement]
    /// Cùng Cầu nối, cùng luồng, đổi cỡ bằng `setResolution` trên bộ nhận đang có (không huỷ).
    public var resize: [ZoomSubscription]
    /// Bộ nhận không còn dùng.
    public var unsubscribe: [ZoomSubscription]

    public var isEmpty: Bool {
        subscribe.isEmpty && replace.isEmpty && resize.isEmpty && unsubscribe.isEmpty
    }

    /// Các lần đổi cỡ xuống (làm trước, luôn được).
    public var downsizes: [ZoomSubscription] {
        resize.filter { item in oldResolution[item.key].map { item.resolution < $0 } ?? false }
    }

    /// Các lần đổi cỡ lên (làm sau cùng, theo thứ tự ưu tiên, có thể bị từ chối).
    public var upsizes: [ZoomSubscription] {
        resize.filter { item in oldResolution[item.key].map { item.resolution > $0 } ?? false }
    }

    private var oldResolution: [ZoomStreamKey: ZoomResolution]

    public init(from old: ZoomSubscriptionPlan, to new: ZoomSubscriptionPlan) {
        var oldByKey: [ZoomStreamKey: ZoomSubscription] = [:]
        for item in old.subscriptions where oldByKey[item.key] == nil {
            oldByKey[item.key] = item
        }
        let newKeys = Set(new.subscriptions.map(\.key))
        var added: [ZoomSubscription] = []
        var resize: [ZoomSubscription] = []
        for item in new.subscriptions {
            if let previous = oldByKey[item.key] {
                if previous.resolution != item.resolution {
                    resize.append(item)
                }
            } else {
                added.append(item)
            }
        }
        var removed = old.subscriptions.filter { !newKeys.contains($0.key) }
        var replace: [Replacement] = []
        var subscribe: [ZoomSubscription] = []
        for item in added {
            let match = removed.firstIndex { $0.bridge == item.bridge && $0.resolution == item.resolution }
            if let match {
                replace.append(Replacement(old: removed.remove(at: match), new: item))
            } else {
                subscribe.append(item)
            }
        }
        self.subscribe = subscribe
        self.replace = replace
        self.resize = resize
        self.unsubscribe = removed
        self.oldResolution = oldByKey.mapValues(\.resolution)
    }
}

/// Những gì đang cần nhận, gom từ các luồng Zoom đang có mặt trong cảnh, Sân khấu và bảng chọn người.
public struct ZoomDemandInputs: Sendable, Equatable {
    /// Luồng Zoom đang có mặt trong một cảnh (đầu ra chính, Cửa sổ phát, xem trước), theo thứ tự ưu tiên của
    /// ``InputDemand``.
    public var activeFeeds: [ZoomFeed]
    public var roster: ZoomRoster
    /// Kết quả của ``ActiveSpeakerTracker``.
    public var speaker: UInt32?
    /// Kết quả của ``ZoomSlotAssignments/resolve(with:)``.
    public var slots: [Int: UInt32]
    /// Màn chia sẻ người trực chọn; `nil` hay màn đã thôi chia sẻ thì lấy màn mới nhất.
    public var selectedShare: UInt32?
    /// Sân khấu cần gì (TZ.10 tính); chỉ dùng khi ``ZoomFeed/stage`` có trong `activeFeeds`.
    public var stage: ZoomStageDemand?
    /// Bảng chọn người đang mở: cần ảnh nhỏ của mọi người.
    public var pickerOpen: Bool
    /// Mã các Cầu nối của Hệ thống trong phòng (không bao giờ nhận hình của chính mình).
    public var ownIDs: Set<UInt32>

    public init(
        activeFeeds: [ZoomFeed] = [], roster: ZoomRoster = .empty, speaker: UInt32? = nil, slots: [Int: UInt32] = [:],
        selectedShare: UInt32? = nil, stage: ZoomStageDemand? = nil, pickerOpen: Bool = false,
        ownIDs: Set<UInt32> = []
    ) {
        self.activeFeeds = activeFeeds
        self.roster = roster
        self.speaker = speaker
        self.slots = slots
        self.selectedShare = selectedShare
        self.stage = stage
        self.pickerOpen = pickerOpen
        self.ownIDs = ownIDs
    }
}

/// Sân khấu đang hiện ai (do lõi Sân khấu TZ.10 tính).
public struct ZoomStageDemand: Sendable, Hashable {
    /// Người ở tiêu điểm (khung lớn).
    public var spotlight: [UInt32]
    /// Các ô còn lại đang hiện (ô lưới của trang đang xem, hoặc dải nhỏ khi có tiêu điểm), theo thứ tự hiện.
    public var tiles: [UInt32]
    /// Ô sắp lớn lên (đang chuyển sang tiêu điểm): đăng ký cỡ nét ngay khi bắt đầu chuyển.
    public var growing: [UInt32]

    public init(spotlight: [UInt32] = [], tiles: [UInt32] = [], growing: [UInt32] = []) {
        self.spotlight = spotlight
        self.tiles = tiles
        self.growing = growing
    }
}

/// Luồng nào cần đăng ký, ở Cầu nối nào, cỡ nào (TZ.6, `TZ.10-san-khau-zoom.md` mục 8.2, 8.3). Thuần, tất định.
public enum ZoomSubscriptionPlanner {
    /// Khe nhận 360p mặc định (bản thử TZ.5: 720p chỉ khoảng 3 luồng mỗi Cầu nối).
    public static let slotResolution: ZoomResolution = .p360
    /// Ảnh nhỏ của bảng chọn người.
    public static let thumbnailResolution: ZoomResolution = .p180
    public static let maxThumbnails = 8
    /// Sân khấu tới ngần này ô (không tiêu điểm) thì mỗi ô cỡ ``ZoomReceiveConfig/prominentResolution``.
    public static let largeTileLimit = 3
    /// Tới ngần này ô thì 360p; nhiều hơn thì cỡ lưới.
    public static let mediumTileLimit = 5

    /// Nhu cầu theo thứ tự ưu tiên: luồng trong cảnh theo thứ tự `activeFeeds` (Sân khấu gồm tiêu điểm, người nói giữ
    /// sẵn rồi các ô), cuối cùng là ảnh nhỏ của bảng chọn. Người tắt hình, người đã rời, chính Cầu nối: bỏ qua.
    public static func demands(for inputs: ZoomDemandInputs, config: ZoomReceiveConfig) -> [ZoomStreamDemand] {
        let roster = inputs.roster
        func person(_ id: UInt32?) -> UInt32? {
            guard let id, let found = roster[id], found.hasVideo, !found.isSelf, !inputs.ownIDs.contains(id) else {
                return nil
            }
            return found.id
        }
        func video(_ id: UInt32?, _ resolution: ZoomResolution, _ placement: ZoomStreamDemand.Placement)
            -> ZoomStreamDemand?
        {
            person(id).map { ZoomStreamDemand(target: .participant($0), resolution: resolution, placement: placement) }
        }

        var result: [ZoomStreamDemand] = []
        for feed in inputs.activeFeeds where feed.isValid {
            switch feed {
            case .speaker:
                result += [video(inputs.speaker, config.prominentResolution, .prominent)].compactMap { $0 }
            case .share:
                let selected = roster.shares.first { $0.id == inputs.selectedShare } ?? roster.latestShare
                if let share = selected {
                    result.append(
                        ZoomStreamDemand(
                            target: .share(share.id), resolution: config.prominentResolution, placement: .prominent))
                }
            case .slot(let number):
                result += [video(inputs.slots[number], slotResolution, .prominent)].compactMap { $0 }
            case .stage:
                result += stageDemands(inputs.stage, speaker: inputs.speaker, config: config, video: video)
            }
        }
        if inputs.pickerOpen {
            let people = roster.participants.compactMap { person($0.id) }.prefix(maxThumbnails)
            result += people.map {
                ZoomStreamDemand(target: .participant($0), resolution: thumbnailResolution, placement: .grid)
            }
        }
        return result
    }

    private static func stageDemands(
        _ stage: ZoomStageDemand?, speaker: UInt32?, config: ZoomReceiveConfig,
        video: (UInt32?, ZoomResolution, ZoomStreamDemand.Placement) -> ZoomStreamDemand?
    ) -> [ZoomStreamDemand] {
        guard let stage else {
            return []
        }
        var result: [ZoomStreamDemand] = []
        for id in stage.spotlight + stage.growing {
            result += [video(id, config.prominentResolution, .prominent)].compactMap { $0 }
        }
        // Người đang nói luôn được giữ sẵn một luồng nét, để đưa lên tiêu điểm là nét ngay.
        result += [video(speaker, config.prominentResolution, .prominent)].compactMap { $0 }
        let tileResolution: ZoomResolution
        let placement: ZoomStreamDemand.Placement
        if !stage.spotlight.isEmpty || stage.tiles.count > mediumTileLimit {
            tileResolution = config.gridResolution
            placement = .grid
        } else if stage.tiles.count > largeTileLimit {
            tileResolution = .p360
            placement = .prominent
        } else {
            tileResolution = config.prominentResolution
            placement = .prominent
        }
        for id in stage.tiles.prefix(config.maxGridTiles) {
            result += [video(id, tileResolution, placement)].compactMap { $0 }
        }
        return result
    }

    /// Chia `demands` vào các Cầu nối của `config`.
    ///
    /// - Nhu cầu trùng luồng gộp lại ở vị trí đầu, lấy cỡ lớn nhất; có một nhu cầu `prominent` thì cả luồng là
    ///   `prominent`.
    /// - Theo thứ tự ưu tiên, mỗi luồng thử cỡ mong muốn ở mọi Cầu nối theo thứ tự ưu tiên chỗ, rồi mới hạ một bậc và
    ///   thử lại, tới 90p. Không vừa ở đâu: từ chối.
    /// - Luồng đã có ở một Cầu nối trong `previous` thì thử Cầu nối đó trước (đổi Cầu nối là huỷ rồi đăng ký lại, chậm
    ///   vài giây). Giữa các Cầu nối lưới thì Cầu nối đang nhẹ hơn trước.
    /// - Cặp Cầu nối và luồng trong `cooling` (vừa huỷ, Zoom chưa cho đăng ký lại) thì không dùng.
    public static func plan(
        demands: [ZoomStreamDemand], config: ZoomReceiveConfig, budgets: ZoomBridgeBudgets = ZoomBridgeBudgets(),
        previous: ZoomSubscriptionPlan = .empty, cooling: Set<ZoomStreamKey> = []
    ) -> ZoomSubscriptionPlan {
        let bridges = config.bridges
        var previousBridge: [ZoomStreamTarget: ZoomBridgeRole] = [:]
        for item in previous.subscriptions where previousBridge[item.target] == nil {
            previousBridge[item.target] = item.bridge
        }
        var load: [ZoomBridgeRole: [ZoomResolution: Int]] = [:]
        var result = ZoomSubscriptionPlan()

        for demand in merge(demands) {
            let ceiling = bridges.compactMap { budgets[$0].supportedResolution(atMost: demand.resolution) }.max()
            guard let ceiling else {
                result.denied.append(demand.target)
                continue
            }
            let ladder = ZoomResolution.allCases.filter { $0 <= ceiling }.sorted(by: >)
            let order = bridgeOrder(
                for: demand, bridges: bridges, previous: previousBridge[demand.target], load: load, budgets: budgets)
            var placed: ZoomSubscription?
            search: for resolution in ladder {
                for bridge in order {
                    let key = ZoomStreamKey(bridge: bridge, target: demand.target)
                    let alreadyThere = previousBridge[demand.target] == bridge
                    guard alreadyThere || !cooling.contains(key) else {
                        continue
                    }
                    let budget = budgets[bridge]
                    guard budget.cost(resolution) != nil else {
                        continue
                    }
                    var counts = load[bridge, default: [:]]
                    counts[resolution, default: 0] += 1
                    let items = counts.map { ZoomStreamBudget.ResolutionCount($0.key, $0.value) }
                    if budget.fits(items) {
                        load[bridge] = counts
                        placed = ZoomSubscription(bridge: bridge, target: demand.target, resolution: resolution)
                        break search
                    }
                }
            }
            guard let placed else {
                result.denied.append(demand.target)
                continue
            }
            result.subscriptions.append(placed)
            if placed.resolution < ceiling {
                result.degraded.append(demand.target)
            }
        }
        return result
    }

    /// Gộp nhu cầu trùng luồng, giữ vị trí đầu.
    static func merge(_ demands: [ZoomStreamDemand]) -> [ZoomStreamDemand] {
        var result: [ZoomStreamDemand] = []
        var index: [ZoomStreamTarget: Int] = [:]
        for demand in demands {
            if let position = index[demand.target] {
                result[position].resolution = max(result[position].resolution, demand.resolution)
                if demand.placement == .prominent {
                    result[position].placement = .prominent
                }
            } else {
                index[demand.target] = result.count
                result.append(demand)
            }
        }
        return result
    }

    private static func bridgeOrder(
        for demand: ZoomStreamDemand, bridges: [ZoomBridgeRole], previous: ZoomBridgeRole?,
        load: [ZoomBridgeRole: [ZoomResolution: Int]], budgets: ZoomBridgeBudgets
    ) -> [ZoomBridgeRole] {
        func used(_ bridge: ZoomBridgeRole) -> Int {
            let counts = (load[bridge] ?? [:]).map { ZoomStreamBudget.ResolutionCount($0.key, $0.value) }
            return budgets[bridge].units(counts)
        }
        let grids = bridges.filter { $0 != .main }.sorted { lhs, rhs in
            let left = used(lhs)
            let right = used(rhs)
            return left != right ? left < right : lhs < rhs
        }
        let mains = bridges.filter { $0 == .main }
        var order = demand.placement == .prominent ? mains + grids : grids + mains
        if let previous, let position = order.firstIndex(of: previous) {
            order.remove(at: position)
            order.insert(previous, at: 0)
        }
        return order
    }
}
