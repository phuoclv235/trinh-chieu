import Foundation
import Testing

@testable import CoreModel

// TZ.15 phương án A (`plans/giai-doan-1b/TZ.15-du-luong-hinh-zoom.md` mục 4): ai bật camera cũng có hình trước, phần
// ngân sách còn dư mới dùng để nâng nét; lưới 16 ô mỗi trang khi chỉ có Cầu nối Chính.

private let config = ZoomReceiveConfig.mainBridge16Tiles
private let stageArea = PixelRect(x: 0, y: 0, width: 1920, height: 900)

private func tile(_ id: UInt32, _ resolution: ZoomResolution = .p360) -> ZoomStreamDemand {
    ZoomStreamDemand(target: .participant(id), resolution: resolution, placement: .grid)
}

private func featured(_ id: UInt32, _ resolution: ZoomResolution = .p720) -> ZoomStreamDemand {
    ZoomStreamDemand(target: .participant(id), resolution: resolution, placement: .prominent)
}

private func count(_ plan: ZoomSubscriptionPlan, _ resolution: ZoomResolution) -> Int {
    plan.subscriptions.filter { $0.resolution == resolution }.count
}

/// Kiểm một kế hoạch vừa ngân sách và không mất nhu cầu nào; trả mô tả lỗi để gom lại (không `#expect` trong vòng lặp).
private func problems(
    _ plan: ZoomSubscriptionPlan, demands: [ZoomStreamDemand], budgets: ZoomBridgeBudgets
) -> String? {
    for bridge in Set(plan.subscriptions.map(\.bridge)) where !budgets[bridge].fits(plan.counts(on: bridge)) {
        return "\(bridge) vượt ngân sách"
    }
    let wanted = Set(ZoomSubscriptionPlanner.merge(demands).map(\.target))
    let subscribed = plan.subscriptions.map(\.target)
    guard Set(subscribed).count == subscribed.count, Set(subscribed).union(plan.denied) == wanted else {
        return "mất hay trùng nhu cầu"
    }
    return nil
}

@Suite("Luồng Zoom (TZ.15): chia đều ngân sách, ai bật camera cũng có hình")
struct ZoomFairShareTests {
    @Test("11 ô muốn 360p cùng người nói 720p: không ai bị từ chối, người nói 720p, số ô 360p đúng mức ngân sách cho")
    func elevenTilesAndSpeaker() {
        let demands = [featured(100)] + (UInt32(1)...11).map { tile($0) }
        let plan = ZoomSubscriptionPlanner.plan(demands: demands, config: config)
        #expect(plan.denied.isEmpty)
        #expect(plan.subscription(for: .participant(100))?.resolution == .p720)
        let budget = ZoomStreamBudget.measured
        func fits(_ sharp: Int) -> Bool {
            budget.fits([.init(.p720, 1), .init(.p360, sharp), .init(.p180, 11 - sharp)])
        }
        let most = (0...11).last(where: fits) ?? 0
        #expect(count(plan, .p360) == most)
        #expect(count(plan, .p180) == 11 - most)
        #expect(most == 2)
    }

    @Test("7 người: hai người nổi bật thì 2 × 720p + 5 × 360p; chỉ người nói thì 1 × 720p, 360p tới mức vừa")
    func sevenPeople() {
        let two = [featured(1), featured(2)] + (UInt32(3)...7).map { tile($0) }
        let first = ZoomSubscriptionPlanner.plan(demands: two, config: config)
        #expect(first.denied.isEmpty && first.degraded.isEmpty)
        #expect(count(first, .p720) == 2 && count(first, .p360) == 5)

        // Đặc tả ghi 1 × 720p + 5 × 360p + 1 × 180p, nhưng 5 × 360p đã dùng hết ngân sách chung theo số đo 2026-12-10,
        // nên thêm một luồng 180p không vừa: mức đúng là 4 × 360p + 2 × 180p.
        let one = [featured(1)] + (UInt32(2)...7).map { tile($0) }
        let second = ZoomSubscriptionPlanner.plan(demands: one, config: config)
        #expect(second.denied.isEmpty)
        #expect(count(second, .p720) == 1 && count(second, .p360) == 4 && count(second, .p180) == 2)
        #expect(!ZoomStreamBudget.measured.fits([.init(.p720, 1), .init(.p360, 5), .init(.p180, 1)]))
    }

    @Test("Buổi 11/12: 12 người, 7 bật camera, lưới xin 360p mỗi ô: đủ 7 hình")
    func meeting1211() {
        var list = (UInt32(1)...12).map { ZoomParticipant(id: $0, displayName: "Người \($0)", hasVideo: true) }
        for index in [1, 3, 5, 8, 10] {
            list[index].hasVideo = false
        }
        let roster = ZoomRoster(participants: list)
        let stage = [featured(1)] + (UInt32(1)...12).map { tile($0) }
        let demands = ZoomSubscriptionPlanner.droppingVideoOff(stage, roster: roster)
        let plan = ZoomSubscriptionPlanner.plan(demands: demands, config: config)
        #expect(plan.denied.isEmpty)
        #expect(plan.subscriptions.count == 7)
    }

    @Test("Người tắt camera, người không còn trong phòng: bỏ nhu cầu hình; màn chia sẻ giữ nguyên")
    func dropsVideoOff() {
        let roster = ZoomRoster(participants: [
            ZoomParticipant(id: 1, displayName: "A", hasVideo: true),
            ZoomParticipant(id: 2, displayName: "B", hasVideo: false),
        ])
        let share = ZoomStreamDemand(target: .share(70), resolution: .p1080, placement: .prominent)
        let kept = ZoomSubscriptionPlanner.droppingVideoOff([tile(1), tile(2), tile(3), share], roster: roster)
        #expect(kept.map(\.target) == [.participant(1), .share(70)])
    }

    @Test("Ngẫu nhiên có hạt giống: tới 38 nhu cầu một Cầu nối thì không ai bị từ chối; tới 17 thì ai cũng từ 180p")
    func neverDeniesWithinCapacity() {
        let levels = ZoomResolution.allCases
        var failures: [String] = []
        for seed in UInt64(1)...400 {
            var random = FuzzRandom(seed: seed)
            let total = Int.random(in: 0...38, using: &random)
            let demands = (0..<total).map { index in
                ZoomStreamDemand(
                    target: index == 0 && random.chance(30) ? .share(900) : .participant(UInt32(index + 1)),
                    resolution: random.pick(levels), placement: random.chance(20) ? .prominent : .grid)
            }
            let budgets = ZoomBridgeBudgets()
            let plan = ZoomSubscriptionPlanner.plan(demands: demands, config: config, budgets: budgets)
            if let problem = problems(plan, demands: demands, budgets: budgets) {
                failures.append("hạt giống \(seed): \(problem)")
            }
            if !plan.denied.isEmpty {
                failures.append("hạt giống \(seed): \(total) nhu cầu mà từ chối \(plan.denied.count)")
            }
            if total <= 17 {
                let low = demands.filter { demand in
                    let got = plan.subscription(for: demand.target)?.resolution ?? .p90
                    return got < min(demand.resolution, .p180)
                }
                if !low.isEmpty {
                    failures.append("hạt giống \(seed): \(low.count) luồng dưới 180p khi chỉ \(total) nhu cầu")
                }
            }
        }
        #expect(failures.isEmpty, "\(failures.prefix(5))")
    }

    @Test("Đổi thứ tự ưu tiên chỉ đổi ai được nâng nét, không đổi ai có hình")
    func priorityOnlyChangesSharpness() {
        let demands = [featured(1)] + (UInt32(2)...20).map { tile($0) }
        let forward = ZoomSubscriptionPlanner.plan(demands: demands, config: config)
        let backward = ZoomSubscriptionPlanner.plan(demands: demands.reversed(), config: config)
        #expect(forward.denied.isEmpty && backward.denied.isEmpty)
        #expect(Set(forward.subscriptions.map(\.target)) == Set(backward.subscriptions.map(\.target)))
    }

    @Test("Bộ nhu cầu không đổi thì kế hoạch đứng yên qua các lần gọi liên tiếp (không nhấp nháy cỡ)")
    func stable() {
        let sets: [[ZoomStreamDemand]] = [
            [featured(1)] + (UInt32(2)...12).map { tile($0) },
            (UInt32(1)...16).map { tile($0) },
            [featured(1), ZoomStreamDemand(target: .share(5), resolution: .p1080, placement: .prominent)]
                + (UInt32(2)...30).map { tile($0, .p180) },
        ]
        for demands in sets {
            var plan = ZoomSubscriptionPlanner.plan(demands: demands, config: config)
            let first = plan
            for _ in 0..<5 {
                plan = ZoomSubscriptionPlanner.plan(demands: demands, config: config, previous: plan)
            }
            #expect(plan == first)
            #expect(ZoomSubscriptionChanges(from: first, to: plan).isEmpty)
        }
    }

    @Test("Zoom từ chối nhiều lần: kế hoạch mới tự hạ, vẫn không từ chối ai khi còn vừa ở 90p")
    func afterRejections() {
        let demands = [featured(1)] + (UInt32(2)...16).map { tile($0) }
        var budgets = ZoomBridgeBudgets()
        var plan = ZoomSubscriptionPlanner.plan(demands: demands, config: config, budgets: budgets)
        var denied: [Int] = []
        for _ in 0..<4 {
            budgets.recordRejection(on: .main, applying: plan)
            plan = ZoomSubscriptionPlanner.plan(demands: demands, config: config, budgets: budgets, previous: plan)
            denied.append(plan.denied.count)
        }
        #expect(denied == [0, 0, 0, 0])
        #expect(budgets[.main].fits(plan.counts(on: .main)))
        #expect(!plan.degraded.isEmpty)
    }

    @Test("Màn chia sẻ lấy 720p trước người nói; tiêu điểm thứ hai dừng ở 360p")
    func shareFirst() {
        let share = ZoomStreamDemand(target: .share(70), resolution: .p1080, placement: .prominent)
        let demands = [featured(1), share, featured(2)] + (UInt32(3)...8).map { tile($0, .p180) }
        let plan = ZoomSubscriptionPlanner.plan(demands: demands, config: config)
        #expect(plan.denied.isEmpty)
        #expect(plan.subscription(for: .share(70))?.resolution == .p720)
        #expect(plan.subscription(for: .participant(1))?.resolution == .p720)
        #expect(plan.subscription(for: .participant(2))?.resolution == .p360)
    }

    @Test("Lưới 16 ô mỗi trang: 40 người bật camera thì 3 trang, trang đầu 16 ô; mỗi trang đủ hình, không dưới 180p")
    func sixteenPerPage() {
        let roster = ZoomRoster(
            participants: (UInt32(1)...40).map { ZoomParticipant(id: $0, displayName: "Người \($0)", hasVideo: true) })
        let parameters = StageLayoutParameters(maxGridTiles: config.maxGridTiles)
        var director = StageDirector(area: stageArea, parameters: parameters)
        director.update(roster: roster, speaker: nil, at: .zero)
        #expect(director.frame.targets.count == 16)
        #expect(director.frame.gridPage.count == 3)

        let share = ZoomStreamDemand(target: .share(900), resolution: .p1080, placement: .prominent)
        var failures: [String] = []
        for page in 0..<3 {
            director.perform(.showGridPage(page), at: .seconds(10 * (page + 1)))
            let demands = [featured(40), share] + director.frame.streamDemands()
            let plan = ZoomSubscriptionPlanner.plan(demands: demands, config: config)
            let low = plan.subscriptions.filter { $0.resolution < .p180 }
            if !plan.denied.isEmpty || !low.isEmpty {
                failures.append("trang \(page + 1): từ chối \(plan.denied.count), dưới 180p \(low.count)")
            }
        }
        #expect(failures.isEmpty, "\(failures)")
        #expect(director.frame.targets.count == 8)
    }
}
