import Foundation

/// Thứ được đăng ký nhận hình: hình của một người dự, hoặc một màn chia sẻ.
public enum ZoomStreamTarget: Sendable, Hashable, Codable, Comparable {
    case participant(UInt32)
    case share(UInt32)

    /// Màn chia sẻ (không phải hình một người).
    public var isShare: Bool {
        if case .share = self {
            return true
        }
        return false
    }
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
    /// Người trong Dải Zoom (TB.6), theo thứ tự hiện; chỉ dùng khi ``ZoomFeed/ribbon`` có trong `activeFeeds`.
    public var ribbon: [UInt32]
    /// Bảng chọn người đang mở: cần ảnh nhỏ của mọi người.
    public var pickerOpen: Bool
    /// Mã các Cầu nối của Hệ thống trong phòng (không bao giờ nhận hình của chính mình).
    public var ownIDs: Set<UInt32>

    public init(
        activeFeeds: [ZoomFeed] = [], roster: ZoomRoster = .empty, speaker: UInt32? = nil, slots: [Int: UInt32] = [:],
        selectedShare: UInt32? = nil, stage: ZoomStageDemand? = nil, ribbon: [UInt32] = [], pickerOpen: Bool = false,
        ownIDs: Set<UInt32> = []
    ) {
        self.ribbon = ribbon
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
    /// Dải Zoom (TB.6) nhận tối đa ngần này người; tới ``ribbonLargeLimit`` người thì mỗi người 360p.
    public static let maxRibbonTiles = 16
    public static let ribbonLargeLimit = 8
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
            case .ribbon:
                // Khung dải nhỏ (khoảng 290 điểm ảnh cao trên LED 4K): 360p khi ít người, đông thì cỡ ảnh nhỏ.
                let size = inputs.ribbon.count <= ribbonLargeLimit ? slotResolution : thumbnailResolution
                result += inputs.ribbon.prefix(maxRibbonTiles).compactMap { video($0, size, .grid) }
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

    /// Chia `demands` vào các Cầu nối của `config` (TZ.15 mục 4.1): **ai có nhu cầu cũng có hình trước**, phần ngân
    /// sách còn dư mới dùng để nâng nét theo thứ tự ưu tiên.
    ///
    /// - Nhu cầu trùng luồng gộp lại ở vị trí đầu, lấy cỡ lớn nhất; có một nhu cầu `prominent` thì cả luồng là
    ///   `prominent`.
    /// - **Lượt trần riêng.** Cỡ có trần riêng (720p) gần như không ăn ngân sách chung, nên giao trước theo thứ tự ưu
    ///   tiên: màn chia sẻ trước (chữ trên màn chia sẻ luôn nét), rồi nhu cầu `prominent` khác, rồi ô lưới. Hệ quả: có
    ///   màn chia sẻ và một người nói thì hết trần 720p của Cầu nối Chính, tiêu điểm thứ hai dừng ở 360p.
    /// - **Lượt sàn.** Mọi nhu cầu còn lại cùng nhận cỡ sàn: 180p nếu tất cả vừa (17 luồng trở xuống mỗi Cầu nối),
    ///   không thì 90p (tới 38). Không vừa cả ở 90p mới bị từ chối (theo thứ tự ưu tiên, người cuối bị từ chối trước).
    /// - **Lượt nâng.** Lặp theo bậc từ thấp lên cao: ở mỗi bậc, duyệt nhu cầu `prominent` rồi tới ô lưới, theo thứ tự
    ///   ưu tiên; nhu cầu mong muốn từ bậc đó trở lên và Cầu nối của nó còn chỗ thì nâng lên bậc đó. Hết một vòng các
    ///   bậc mà còn đổi thì lặp lại, tới khi không ai nâng được nữa. Nhờ đi từng bậc cho mọi người, không ai lên bậc
    ///   cao khi người khác còn chưa có bậc thấp hơn mà ngân sách còn cho phép.
    /// - Luồng đã có ở một Cầu nối trong `previous` thì thử Cầu nối đó trước (đổi Cầu nối là huỷ rồi đăng ký lại, chậm
    ///   vài giây). Giữa các Cầu nối lưới thì Cầu nối đang nhẹ hơn trước. Cùng đầu vào thì cùng kết quả.
    /// - Cặp Cầu nối và luồng trong `cooling` (vừa huỷ, Zoom chưa cho đăng ký lại) thì không dùng.
    public static func plan(
        demands: [ZoomStreamDemand], config: ZoomReceiveConfig, budgets: ZoomBridgeBudgets = ZoomBridgeBudgets(),
        previous: ZoomSubscriptionPlan = .empty, cooling: Set<ZoomStreamKey> = []
    ) -> ZoomSubscriptionPlan {
        var allocator = Allocator(bridges: config.bridges, budgets: budgets, previous: previous, cooling: cooling)
        let merged = merge(demands)
        let ceilings: [ZoomResolution?] = merged.map { demand in
            config.bridges.compactMap { budgets[$0].supportedResolution(atMost: demand.resolution) }.max()
        }
        let candidates = merged.indices.filter { ceilings[$0] != nil }
        let prominent = candidates.filter { merged[$0].placement == .prominent }
        let grid = candidates.filter { merged[$0].placement == .grid }
        let shares = prominent.filter { merged[$0].target.isShare }
        let upgradeOrder = prominent + grid

        // Lượt trần riêng.
        for index in shares + prominent.filter({ !shares.contains($0) }) + grid {
            allocator.placeSeparate(merged[index])
        }
        // Lượt sàn.
        let rest = candidates.filter { allocator.placed[merged[$0].target] == nil }
        let start = allocator
        for level in floorLevels {
            allocator = start
            var allFit = true
            for index in rest {
                if !allocator.placeShared(merged[index], atMost: level) {
                    allFit = false
                }
            }
            if allFit {
                break
            }
        }
        // Lượt nâng: mỗi lần nâng là một luồng lên cao hơn, nên vòng lặp luôn dừng.
        var changed = true
        while changed {
            changed = false
            for tier in ZoomResolution.allCases {
                for index in upgradeOrder {
                    if allocator.upgrade(merged[index], to: tier) {
                        changed = true
                    }
                }
            }
        }

        var result = ZoomSubscriptionPlan()
        for (index, demand) in merged.enumerated() {
            guard let ceiling = ceilings[index], let placed = allocator.placed[demand.target] else {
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

    /// Cỡ sàn thử lần lượt: mọi người cùng 180p, không vừa thì cùng 90p.
    static let floorLevels: [ZoomResolution] = [.p180, .p90]

    /// Bỏ nhu cầu hình của người không bật camera (hoặc không còn trong phòng): ô của họ vẫn ở Sân khấu, hiện tên,
    /// nhưng không chiếm chỗ trong ngân sách (TZ.15 mục 4.2). Màn chia sẻ giữ nguyên.
    public static func droppingVideoOff(_ demands: [ZoomStreamDemand], roster: ZoomRoster) -> [ZoomStreamDemand] {
        demands.filter { demand in
            guard case .participant(let id) = demand.target else {
                return true
            }
            return roster[id]?.hasVideo == true
        }
    }

    /// Số luồng mỗi Cầu nối đang giữ trong lúc lập kế hoạch.
    private struct Allocator {
        let bridges: [ZoomBridgeRole]
        let budgets: ZoomBridgeBudgets
        let previousBridge: [ZoomStreamTarget: ZoomBridgeRole]
        let cooling: Set<ZoomStreamKey>
        var load: [ZoomBridgeRole: [ZoomResolution: Int]] = [:]
        var placed: [ZoomStreamTarget: ZoomSubscription] = [:]

        init(
            bridges: [ZoomBridgeRole], budgets: ZoomBridgeBudgets, previous: ZoomSubscriptionPlan,
            cooling: Set<ZoomStreamKey>
        ) {
            // Cầu nối gửi (TZ.18) có ngân sách nhận bằng 0: không bao giờ được giao luồng.
            self.bridges = bridges.filter { !$0.isSend }
            self.budgets = budgets
            self.cooling = cooling
            var previousBridge: [ZoomStreamTarget: ZoomBridgeRole] = [:]
            for item in previous.subscriptions where previousBridge[item.target] == nil {
                previousBridge[item.target] = item.bridge
            }
            self.previousBridge = previousBridge
        }

        /// Giao ở cỡ có trần riêng cao nhất không vượt cỡ mong muốn, nếu Cầu nối nào còn chỗ.
        mutating func placeSeparate(_ demand: ZoomStreamDemand) {
            for bridge in usableBridges(for: demand) {
                let budget = budgets[bridge]
                guard let resolution = budget.supportedResolution(atMost: demand.resolution),
                    budget.cap(resolution) != nil
                else {
                    continue
                }
                if add(demand.target, resolution, on: bridge) {
                    return
                }
            }
        }

        /// Giao ở ngân sách chung, cỡ không quá `level` (và không quá cỡ mong muốn). `false` khi không Cầu nối nào vừa.
        mutating func placeShared(_ demand: ZoomStreamDemand, atMost level: ZoomResolution) -> Bool {
            let wanted = min(demand.resolution, level)
            for bridge in usableBridges(for: demand) {
                let budget = budgets[bridge]
                guard let resolution = budget.supportedResolution(atMost: wanted), budget.cost(resolution) != nil
                else {
                    continue
                }
                if add(demand.target, resolution, on: bridge) {
                    return true
                }
            }
            return false
        }

        /// Nâng luồng đã giao lên đúng cỡ `tier` trên Cầu nối của nó, nếu nhu cầu muốn và Cầu nối còn chỗ.
        mutating func upgrade(_ demand: ZoomStreamDemand, to tier: ZoomResolution) -> Bool {
            guard let current = placed[demand.target], current.resolution < tier, tier <= demand.resolution else {
                return false
            }
            let budget = budgets[current.bridge]
            guard budget.supported.contains(tier) else {
                return false
            }
            var counts = load[current.bridge, default: [:]]
            counts[current.resolution, default: 0] -= 1
            counts[tier, default: 0] += 1
            guard budget.fits(Self.items(counts)) else {
                return false
            }
            load[current.bridge] = counts
            placed[demand.target] = ZoomSubscription(bridge: current.bridge, target: demand.target, resolution: tier)
            return true
        }

        private mutating func add(_ target: ZoomStreamTarget, _ resolution: ZoomResolution, on bridge: ZoomBridgeRole)
            -> Bool
        {
            var counts = load[bridge, default: [:]]
            counts[resolution, default: 0] += 1
            guard budgets[bridge].fits(Self.items(counts)) else {
                return false
            }
            load[bridge] = counts
            placed[target] = ZoomSubscription(bridge: bridge, target: target, resolution: resolution)
            return true
        }

        /// Cầu nối theo thứ tự thử, đã bỏ cặp đang chờ sau khi huỷ.
        private func usableBridges(for demand: ZoomStreamDemand) -> [ZoomBridgeRole] {
            let previous = previousBridge[demand.target]
            return order(for: demand, previous: previous).filter { bridge in
                previous == bridge || !cooling.contains(ZoomStreamKey(bridge: bridge, target: demand.target))
            }
        }

        private func order(for demand: ZoomStreamDemand, previous: ZoomBridgeRole?) -> [ZoomBridgeRole] {
            func used(_ bridge: ZoomBridgeRole) -> Int {
                budgets[bridge].units(Self.items(load[bridge] ?? [:]))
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

        private static func items(_ counts: [ZoomResolution: Int]) -> [ZoomStreamBudget.ResolutionCount] {
            counts.filter { $0.value > 0 }.map { ZoomStreamBudget.ResolutionCount($0.key, $0.value) }
        }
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
}
