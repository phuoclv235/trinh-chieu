import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Khung Chương trình to: tổng quan, dòng thời gian, giờ dồn (T1.25 PR 6)")
@MainActor struct PlanOverviewTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3600) ?? .current
        return calendar
    }()

    private func plan() -> (ServicePlan, [ServicePlanItem]) {
        let header = ServicePlanItem.header(PlanHeaderItem(title: "Ca ngợi"))
        let first = ServicePlanItem.presentation(PlanPresentationItem(presentationID: UUID(), plannedDuration: 300))
        let note = ServicePlanItem.note(PlanNoteItem(text: "Mục sư lên bục"))
        let second = ServicePlanItem.presentation(PlanPresentationItem(presentationID: UUID(), plannedDuration: 600))
        let third = ServicePlanItem.presentation(PlanPresentationItem(presentationID: UUID()))
        let plan = ServicePlan(
            title: "A", date: "2026-12-20", plannedStart: "09:00", items: [header, first, note, second, third])
        return (plan, [header, first, note, second, third])
    }

    @Test("Chưa chiếu: còn lại là tổng thời lượng, giờ xong theo kế hoạch, đếm mục chưa đặt giờ")
    func idle() throws {
        let (plan, _) = plan()
        let schedule = PlanSchedule(plan: plan, calendar: calendar)
        let start = try #require(schedule.start)
        let overview = PlanOverview(
            plan: plan, schedule: schedule, liveItemID: nil, liveStartedAt: nil, firstStartedAt: nil, now: start)
        #expect(overview.position == nil)
        #expect(overview.count == 4)
        #expect(overview.elapsed == nil)
        #expect(overview.remaining == 900)
        #expect(overview.finish == start.addingTimeInterval(900))
        #expect(overview.unsetCount == 1)
        #expect(overview.driftText == nil)
    }

    @Test("Đang chiếu trễ 4 phút: so kế hoạch ghi Trễ 4′ màu cảnh báo, giờ các mục sau dồn theo")
    func late() throws {
        let (plan, items) = plan()
        let schedule = PlanSchedule(plan: plan, calendar: calendar)
        let start = try #require(schedule.start)
        // Mục 2 dự kiến 9:05, lên màn thật 9:09.
        let liveStart = start.addingTimeInterval(540)
        let overview = PlanOverview(
            plan: plan, schedule: schedule, liveItemID: items[3].id, liveStartedAt: liveStart, firstStartedAt: start,
            now: liveStart.addingTimeInterval(60))
        #expect(overview.position == 3)
        #expect(overview.elapsed == 600)
        #expect(overview.driftText == "Trễ 4′")
        #expect(overview.isLate)
        #expect(overview.remaining == 540)
        let starts = schedule.projected(plan: plan, liveItemID: items[3].id, liveStartedAt: liveStart)
        #expect(starts[items[1].id] == start)
        #expect(starts[items[3].id] == liveStart)
        #expect(starts[items[4].id] == liveStart.addingTimeInterval(600))
    }

    @Test("Sớm và đúng giờ; số phút viết gọn")
    func driftAndMinutes() throws {
        let (plan, items) = plan()
        let schedule = PlanSchedule(plan: plan, calendar: calendar)
        let start = try #require(schedule.start)
        let early = PlanOverview(
            plan: plan, schedule: schedule, liveItemID: items[3].id, liveStartedAt: start.addingTimeInterval(180),
            firstStartedAt: start, now: start.addingTimeInterval(200))
        #expect(early.driftText == "Sớm 2′")
        #expect(!early.isLate)
        let onTime = PlanOverview(
            plan: plan, schedule: schedule, liveItemID: items[1].id, liveStartedAt: start.addingTimeInterval(10),
            firstStartedAt: start, now: start.addingTimeInterval(20))
        #expect(onTime.driftText == "Đúng giờ")
        #expect(PlanOverview.minutesText(nil) == "–")
        #expect(PlanOverview.minutesText(1920) == "32′")
        #expect(PlanOverview.minutesText(3900) == "1:05′")
    }

    @Test("Dải dòng thời gian: đoạn theo thời lượng, mục chưa đặt giờ bề rộng tối thiểu, không có thì chia đều")
    func timelineWidths() {
        let widths = PlanTimeline.widths(
            [300, nil, 600], width: 100 + PlanTimeline.minimumWidth + 2 * PlanTimeline.gap)
        #expect(widths.count == 3)
        #expect(abs(widths[1] - PlanTimeline.minimumWidth) < 0.001)
        #expect(abs(widths[0] * 2 - widths[2]) < 0.001)
        #expect(abs(widths.reduce(0, +) - 100 - PlanTimeline.minimumWidth) < 0.001)
        let even = PlanTimeline.widths([nil, nil], width: 100 + PlanTimeline.gap)
        #expect(even == [50, 50])
        #expect(PlanTimeline.widths([], width: 100).isEmpty)
    }

    @Test("Đồng hồ mục đang chiếu: còn, quá, đã")
    func liveClock() {
        #expect(LiveItemClock.text(duration: 300, elapsed: 165).text == "còn 2:15")
        let over = LiveItemClock.text(duration: 300, elapsed: 340)
        #expect(over.text == "quá 0:40")
        #expect(over.isOver)
        #expect(LiveItemClock.text(duration: nil, elapsed: 185).text == "đã 3:05")
    }

    @Test("Cột trái mặc định theo cỡ cửa sổ; khung Chương trình 60%, kéo trong 25% đến 85%")
    func railDefaults() {
        #expect(LivePaneSizes.railLeftDefault(bucket: "l") == 348)
        #expect(LivePaneSizes.railLeftDefault(bucket: "m") == 312)
        #expect(LivePaneSizes.railLeftDefault(bucket: "s") == 280)
        #expect(LiveWorkspace.PaneSizes(bucket: "s").left == 280)
        #expect(LivePaneSizes.planSplitDefault == 0.6)
        #expect(LivePaneSizes.clampPlanSplit(0.95) == 0.85)
        #expect(LivePaneSizes.clampPlanSplit(0.1) == 0.25)
    }
}
