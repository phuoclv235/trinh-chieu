import Foundation
import Testing

@testable import CoreModel

private func people(_ ids: ClosedRange<UInt32>) -> [ZoomParticipant] {
    ids.map { ZoomParticipant(id: $0, displayName: "Người \($0)") }
}

private func secs(_ value: Double) -> Duration {
    .milliseconds(Int(value * 1_000))
}

/// Mọi bất biến của một kế hoạch đúng.
private func checkInvariants(
    _ plan: ZoomSubscriptionPlan, demands: [ZoomStreamDemand], config: ZoomReceiveConfig,
    budgets: ZoomBridgeBudgets = ZoomBridgeBudgets(), previous: ZoomSubscriptionPlan = .empty,
    cooling: Set<ZoomStreamKey> = [], seed: UInt64 = 0
) {
    for bridge in Set(plan.subscriptions.map(\.bridge)) {
        #expect(config.bridges.contains(bridge), "hạt giống \(seed)")
        #expect(budgets[bridge].fits(plan.counts(on: bridge)), "hạt giống \(seed): \(bridge) vượt ngân sách")
    }
    let subscribed = plan.subscriptions.map(\.target)
    #expect(Set(subscribed).count == subscribed.count, "hạt giống \(seed): một luồng đăng ký hai lần")
    let wanted = ZoomSubscriptionPlanner.merge(demands).map(\.target)
    #expect(Set(subscribed).isDisjoint(with: plan.denied), "hạt giống \(seed)")
    #expect(Set(subscribed).union(plan.denied) == Set(wanted), "hạt giống \(seed): nhu cầu bị mất")
    #expect(subscribed.count + plan.denied.count == wanted.count, "hạt giống \(seed)")
    let previousKeys = Set(previous.subscriptions.map(\.key))
    for item in plan.subscriptions where cooling.contains(item.key) {
        #expect(previousKeys.contains(item.key), "hạt giống \(seed): đăng ký lại khi chưa hết thời gian chờ")
    }
}

@Suite("Luồng Zoom (TZ.6): lập kế hoạch đăng ký theo ngân sách từng Cầu nối")
struct ZoomSubscriptionPlannerTests {
    let config = ZoomReceiveConfig.standard

    @Test("Không cảnh nào dùng luồng Zoom và bảng chọn đóng: không đăng ký gì")
    func nothingUsed() {
        let inputs = ZoomDemandInputs(roster: ZoomRoster(participants: people(1...5)), speaker: 1)
        let demands = ZoomSubscriptionPlanner.demands(for: inputs, config: config)
        #expect(demands.isEmpty)
        #expect(ZoomSubscriptionPlanner.plan(demands: demands, config: config) == .empty)
    }

    @Test("Lưới 25 ô ở 180p chia đều hai Cầu nối lưới (13 + 12), người nói giữ sẵn 720p ở Cầu nối Chính")
    func grid25() {
        let tiles = Array(UInt32(1)...25)
        let inputs = ZoomDemandInputs(
            activeFeeds: [.stage], roster: ZoomRoster(participants: people(1...30)), speaker: 26,
            stage: ZoomStageDemand(tiles: tiles))
        let demands = ZoomSubscriptionPlanner.demands(for: inputs, config: config)
        let plan = ZoomSubscriptionPlanner.plan(demands: demands, config: config)
        checkInvariants(plan, demands: demands, config: config)
        #expect(plan.denied.isEmpty && plan.degraded.isEmpty)
        let speaker = ZoomSubscription(bridge: .main, target: .participant(26), resolution: .p720)
        #expect(plan.subscription(for: .participant(26)) == speaker)
        #expect(plan.subscriptions(on: .grid(1)).count == 13)
        #expect(plan.subscriptions(on: .grid(2)).count == 12)
        #expect(plan.subscriptions.filter { $0.bridge != .main }.allSatisfy { $0.resolution == .p180 })
    }

    @Test("Quá 25 ô thì chỉ đăng ký 25 ô đầu (trang đang xem), phần còn lại không chiếm ngân sách")
    func pagesBeyond25() {
        let inputs = ZoomDemandInputs(
            activeFeeds: [.stage], roster: ZoomRoster(participants: people(1...40)),
            stage: ZoomStageDemand(tiles: Array(UInt32(1)...40)))
        let demands = ZoomSubscriptionPlanner.demands(for: inputs, config: config)
        #expect(demands.count == 25)
    }

    @Test("Tiêu điểm: người được chọn 720p ở Cầu nối Chính, dải nhỏ ở cỡ lưới trên Cầu nối lưới")
    func spotlight() {
        let inputs = ZoomDemandInputs(
            activeFeeds: [.stage], roster: ZoomRoster(participants: people(1...10)), speaker: 5,
            stage: ZoomStageDemand(spotlight: [3], tiles: [1, 2, 4, 5, 6, 7, 8, 9, 10]))
        let demands = ZoomSubscriptionPlanner.demands(for: inputs, config: config)
        let plan = ZoomSubscriptionPlanner.plan(demands: demands, config: config)
        checkInvariants(plan, demands: demands, config: config)
        #expect(plan.subscription(for: .participant(3))?.bridge == .main)
        #expect(plan.subscription(for: .participant(3))?.resolution == .p720)
        #expect(plan.subscription(for: .participant(5))?.resolution == .p720)
        #expect(plan.subscription(for: .participant(1))?.resolution == .p180)
        #expect(plan.denied.isEmpty)
    }

    @Test("Ít ô thì nét hơn: tới 3 ô 720p, tới 5 ô 360p, không hạ bậc, không từ chối")
    func fewTiles() {
        let roster = ZoomRoster(participants: people(1...5))
        for count in 1...5 {
            let tiles = Array(UInt32(1)...UInt32(count))
            let inputs = ZoomDemandInputs(activeFeeds: [.stage], roster: roster, stage: ZoomStageDemand(tiles: tiles))
            let demands = ZoomSubscriptionPlanner.demands(for: inputs, config: config)
            let plan = ZoomSubscriptionPlanner.plan(demands: demands, config: config)
            checkInvariants(plan, demands: demands, config: config)
            let expected: ZoomResolution = count <= 3 ? .p720 : .p360
            #expect(plan.subscriptions.allSatisfy { $0.resolution == expected }, "\(count) ô")
            #expect(plan.denied.isEmpty && plan.degraded.isEmpty, "\(count) ô")
        }
    }

    @Test("Hết trần 720p thì hạ xuống 360p; hết ngân sách chung thì mọi người cùng hạ về 180p, không ai bị từ chối")
    func degradeThenDeny() {
        let big = (UInt32(1)...3).map {
            ZoomStreamDemand(target: .participant($0), resolution: .p720, placement: .prominent)
        }
        let small = (UInt32(4)...9).map {
            ZoomStreamDemand(target: .participant($0), resolution: .p360, placement: .prominent)
        }
        let config = ZoomReceiveConfig.mainOnly
        let plan = ZoomSubscriptionPlanner.plan(demands: big + small, config: config)
        checkInvariants(plan, demands: big + small, config: config)
        #expect(plan.subscription(for: .participant(1))?.resolution == .p720)
        #expect(plan.subscription(for: .participant(2))?.resolution == .p720)
        #expect(plan.subscription(for: .participant(3))?.resolution == .p360)
        #expect(plan.subscription(for: .participant(6))?.resolution == .p360)
        #expect(plan.subscription(for: .participant(7))?.resolution == .p180)
        #expect(plan.degraded == [3, 7, 8, 9].map { ZoomStreamTarget.participant($0) })
        #expect(plan.denied.isEmpty)
    }

    @Test("Màn chia sẻ: màn người trực chọn, màn đó thôi chia sẻ thì lấy màn mới nhất")
    func share() {
        let roster = ZoomRoster(
            participants: people(1...3),
            shares: [ZoomShareSource(id: 70, ownerID: 1), ZoomShareSource(id: 71, ownerID: 2)])
        var inputs = ZoomDemandInputs(activeFeeds: [.share], roster: roster, selectedShare: 70)
        #expect(ZoomSubscriptionPlanner.demands(for: inputs, config: config).map(\.target) == [.share(70)])
        inputs.selectedShare = 99
        #expect(ZoomSubscriptionPlanner.demands(for: inputs, config: config).map(\.target) == [.share(71)])
    }

    @Test("Bảng chọn đóng thì không có ảnh nhỏ; mở thì tối đa 8, bỏ chính Cầu nối và người tắt hình")
    func picker() {
        var list = people(1...12)
        list[0].isSelf = true
        list[1].hasVideo = false
        var inputs = ZoomDemandInputs(roster: ZoomRoster(participants: list), ownIDs: [3])
        #expect(ZoomSubscriptionPlanner.demands(for: inputs, config: config).isEmpty)
        inputs.pickerOpen = true
        let demands = ZoomSubscriptionPlanner.demands(for: inputs, config: config)
        #expect(demands.map(\.target) == (4...11).map { ZoomStreamTarget.participant($0) })
        #expect(demands.allSatisfy { $0.resolution == .p180 && $0.placement == .grid })
    }

    @Test("Luồng đã có ở một Cầu nối thì giữ Cầu nối đó; cặp vừa huỷ chưa hết thời gian chờ thì tránh")
    func stickyAndCooling() {
        let demand = [ZoomStreamDemand(target: .participant(1), resolution: .p180, placement: .grid)]
        let previous = ZoomSubscriptionPlan(
            subscriptions: [ZoomSubscription(bridge: .grid(2), target: .participant(1), resolution: .p180)])
        let kept = ZoomSubscriptionPlanner.plan(demands: demand, config: config, previous: previous)
        #expect(kept.subscriptions.first?.bridge == .grid(2))
        #expect(ZoomSubscriptionChanges(from: previous, to: kept).isEmpty)

        let cooling: Set = [ZoomStreamKey(bridge: .grid(1), target: .participant(1))]
        let moved = ZoomSubscriptionPlanner.plan(demands: demand, config: config, cooling: cooling)
        #expect(moved.subscriptions.first?.bridge == .grid(2))
    }

    @Test("Zoom từ chối một Cầu nối: lập lại kế hoạch thì Cầu nối đó nhận ít hơn, không ai bị bỏ khi còn chỗ khác")
    func learnsFromRejection() {
        let inputs = ZoomDemandInputs(
            activeFeeds: [.stage], roster: ZoomRoster(participants: people(1...25)),
            stage: ZoomStageDemand(tiles: Array(UInt32(1)...25)))
        let demands = ZoomSubscriptionPlanner.demands(for: inputs, config: config)
        let first = ZoomSubscriptionPlanner.plan(demands: demands, config: config)
        var budgets = ZoomBridgeBudgets()
        budgets.recordRejection(on: .grid(1), applying: first)
        let second = ZoomSubscriptionPlanner.plan(demands: demands, config: config, budgets: budgets, previous: first)
        checkInvariants(second, demands: demands, config: config, budgets: budgets, previous: first)
        #expect(second.subscriptions(on: .grid(1)).count < first.subscriptions(on: .grid(1)).count)
        #expect(second.denied.isEmpty)
    }

    @Test("Đổi kế hoạch: đổi người trên cùng bộ nhận, đổi cỡ lên xuống, đăng ký mới, huỷ được tách riêng")
    func changes() {
        let old = ZoomSubscriptionPlan(subscriptions: [
            ZoomSubscription(bridge: .main, target: .participant(1), resolution: .p720),
            ZoomSubscription(bridge: .grid(1), target: .participant(2), resolution: .p180),
            ZoomSubscription(bridge: .grid(1), target: .participant(3), resolution: .p180),
        ])
        let new = ZoomSubscriptionPlan(subscriptions: [
            ZoomSubscription(bridge: .main, target: .participant(1), resolution: .p360),
            ZoomSubscription(bridge: .grid(2), target: .participant(2), resolution: .p180),
            ZoomSubscription(bridge: .grid(1), target: .participant(4), resolution: .p180),
        ])
        let diff = ZoomSubscriptionChanges(from: old, to: new)
        #expect(diff.resize.map(\.target) == [.participant(1)])
        #expect(diff.downsizes.map(\.target) == [.participant(1)] && diff.upsizes.isEmpty)
        #expect(diff.subscribe.map(\.target) == [.participant(2)])
        #expect(diff.replace.map(\.old.target) == [.participant(2)])
        #expect(diff.replace.map(\.new.target) == [.participant(4)])
        #expect(diff.unsubscribe.map(\.target) == [.participant(3)])
        let back = ZoomSubscriptionChanges(from: new, to: old)
        #expect(back.upsizes.map(\.target) == [.participant(1)] && back.downsizes.isEmpty)
    }

    @Test("1.000 tình huống ngẫu nhiên có hạt giống: mọi bất biến đúng, cùng đầu vào cùng kết quả")
    func fuzz() {
        let configs: [ZoomReceiveConfig] = [.standard, .twoBridges90p, .sixteenTiles180p, .mainOnly]
        let allFeeds = ZoomFeed.all + [.slot(9)]
        var previous = ZoomSubscriptionPlan.empty
        for seed in UInt64(1)...1_000 {
            var random = FuzzRandom(seed: seed)
            let count = UInt32.random(in: 0...40, using: &random)
            var list: [ZoomParticipant] = (0..<count).map {
                ZoomParticipant(id: $0 + 1, displayName: "N\($0)", hasVideo: random.chance(85))
            }
            if !list.isEmpty, random.chance(50) {
                list[0].isSelf = true
            }
            let ids = list.map(\.id) + [999]
            let shares = random.chance(30) ? [ZoomShareSource(id: 500, ownerID: 1)] : []
            let roster = ZoomRoster(participants: list, shares: shares)
            let feeds = allFeeds.filter { _ in random.chance(35) }
            let tiles = ids.filter { _ in random.chance(70) }
            let spotlight = random.chance(30) ? [random.pick(ids)] : []
            let config = random.pick(configs)
            var slots: [Int: UInt32] = [:]
            for slot in ZoomFeed.slots where random.chance(50) {
                slots[slot] = random.pick(ids)
            }
            let inputs = ZoomDemandInputs(
                activeFeeds: feeds, roster: roster, speaker: random.chance(70) ? random.pick(ids) : nil,
                slots: slots, stage: ZoomStageDemand(spotlight: spotlight, tiles: tiles),
                pickerOpen: random.chance(20), ownIDs: random.chance(30) ? [2] : [])
            let demands = ZoomSubscriptionPlanner.demands(for: inputs, config: config)
            for demand in demands {
                guard case .participant(let id) = demand.target else {
                    continue
                }
                #expect(roster[id]?.hasVideo == true && roster[id]?.isSelf == false, "hạt giống \(seed)")
                #expect(!inputs.ownIDs.contains(id), "hạt giống \(seed)")
            }
            var budgets = ZoomBridgeBudgets()
            if random.chance(20), let bridge = config.bridges.last {
                budgets.recordRejection(on: bridge, applying: previous)
            }
            let cooling = Set(previous.subscriptions.filter { _ in random.chance(20) }.map(\.key))
            let plan = ZoomSubscriptionPlanner.plan(
                demands: demands, config: config, budgets: budgets, previous: previous, cooling: cooling)
            checkInvariants(
                plan, demands: demands, config: config, budgets: budgets, previous: previous, cooling: cooling,
                seed: seed)
            let again = ZoomSubscriptionPlanner.plan(
                demands: demands, config: config, budgets: budgets, previous: previous, cooling: cooling)
            #expect(again == plan, "hạt giống \(seed): không tất định")
            previous = plan
        }
    }
}

@Suite("Luồng Zoom (TZ.6): theo dõi luồng, nối lại Cầu nối, trạng thái phiên")
struct ZoomStreamWatchTests {
    let key = ZoomStreamKey(bridge: .grid(1), target: .participant(4))

    @Test("Luồng im quá 6 giây kể từ khung cuối hoặc lần đăng ký thì phải đăng ký lại")
    func stale() {
        var watch = ZoomStreamWatch()
        watch.subscribed(key, at: secs(0))
        #expect(watch.stale(at: secs(6)).isEmpty)
        #expect(watch.stale(at: secs(6.1)) == [key])
        watch.frameArrived(key, at: secs(3))
        #expect(watch.stale(at: secs(9)).isEmpty)
        #expect(watch.stale(at: secs(9.1)) == [key])
        watch.subscribed(key, at: secs(10))
        #expect(watch.stale(at: secs(15)).isEmpty)
    }

    @Test("Vừa huỷ thì chưa đăng ký lại được trong 5 giây; khung tới muộn sau khi huỷ bị bỏ qua")
    func cooling() {
        var watch = ZoomStreamWatch()
        watch.subscribed(key, at: secs(0))
        watch.unsubscribed(key, at: secs(10))
        watch.frameArrived(key, at: secs(10.5))
        #expect(watch.cooling(at: secs(14.9)) == [key])
        #expect(watch.cooling(at: secs(15)).isEmpty)
        #expect(watch.stale(at: secs(30)).isEmpty)
        watch.prune(at: secs(20))
        #expect(watch == ZoomStreamWatch())
    }

    @Test("Ô mất hình giữ khung cuối 5 giây rồi thành thẻ tên; chưa có khung nào thì thẻ tên")
    func display() {
        var watch = ZoomStreamWatch()
        watch.subscribed(key, at: secs(0))
        #expect(watch.display(for: key, at: secs(0.5)) == .nameCard)
        watch.frameArrived(key, at: secs(1))
        #expect(watch.display(for: key, at: secs(1.5)) == .live)
        #expect(watch.display(for: key, at: secs(3)) == .holdingLastFrame)
        #expect(watch.display(for: key, at: secs(7)) == .nameCard)
    }

    @Test("Cầu nối chết thì mọi luồng của nó coi như huỷ, không chờ; Cầu nối khác không bị ảnh hưởng")
    func bridgeRestart() {
        var watch = ZoomStreamWatch()
        let other = ZoomStreamKey(bridge: .main, target: .participant(1))
        watch.subscribed(key, at: secs(0))
        watch.subscribed(other, at: secs(0))
        watch.unsubscribed(key, at: secs(1))
        watch.bridgeRestarted(.grid(1))
        #expect(watch.cooling(at: secs(2)).isEmpty)
        #expect(watch.stale(at: secs(7)) == [other])
    }

    @Test("Nhịp nối lại 1, 2, 5 giây; quá 3 lần chết trong 60 giây thì dừng")
    func restartPolicy() {
        var policy = ZoomBridgeRestartPolicy()
        #expect(policy.crashed(at: secs(0)) == .restart(after: .seconds(1)))
        #expect(policy.crashed(at: secs(10)) == .restart(after: .seconds(2)))
        #expect(policy.crashed(at: secs(20)) == .restart(after: .seconds(5)))
        #expect(policy.crashed(at: secs(30)) == .giveUp)
        policy.reset()
        #expect(policy.crashed(at: secs(100)) == .restart(after: .seconds(1)))
        policy.recovered()
        #expect(policy.crashed(at: secs(200)) == .restart(after: .seconds(1)))
        #expect(policy.crashed(at: secs(300)) == .restart(after: .seconds(2)))
        #expect(policy.crashed(at: secs(400)) == .restart(after: .seconds(5)))
        #expect(policy.crashed(at: secs(500)) == .restart(after: .seconds(5)))
    }

    @Test("Trạng thái chung: Cầu nối nặng nhất thắng; mọi trạng thái cần chú ý đều có lời báo")
    func combinedStatus() {
        #expect(ZoomSessionStatus.combined([]) == .idle)
        let mixed: [(ZoomBridgeRole, ZoomSessionStatus)] = [
            (.main, .receiving), (.grid(1), .needsRecordingPermission), (.grid(2), .joining),
        ]
        #expect(ZoomSessionStatus.combined(mixed) == .needsRecordingPermission)
        #expect(ZoomSessionStatus.combined(mixed + [(.grid(2), .failed(.timedOut))]) == .failed(.timedOut))
        let attention: [ZoomSessionStatus] = [
            .notConfigured, .joining, .waitingRoom, .needsRecordingPermission, .permissionRevoked,
            .reconnecting(attempt: 0), .meetingEnded, .sdkOutdated, .failed(.sdk(code: 7)),
            .failed(.silentOutputMissing),
        ]
        #expect(attention.allSatisfy { $0.message?.isEmpty == false })
        #expect(ZoomSessionStatus.receiving.message == nil && ZoomSessionStatus.receiving.isReceiving)
        #expect(ZoomSessionStatus.reconnecting(attempt: 0).message?.contains("lần 1") == true)
    }
}
