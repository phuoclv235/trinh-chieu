import Foundation
import Testing

@testable import CoreModel

/// Chương trình có mục vòng (3 ảnh, 8 giây mỗi ảnh, nhạc tự phát lặp) rồi bài hát; giờ bắt đầu 08:01 ngày 2027-01-15
/// (UTC). Đồng hồ giả bắt đầu lúc 08:00:00 cùng ngày.
@MainActor struct PlannedStartWorld {
    let library = SampleLibrary()
    let sink = RecordingSink()
    let log = InMemoryServiceLog()
    let clock = FakeClock()
    let controller: ShowController
    let audio: MediaID = "fedcba987654"
    let loop: Presentation
    let plan: ServicePlan
    let loopItem = fixedID(600)
    let songItem = fixedID(601)

    init(_ behavior: PlannedStartBehavior?, date: String = "2027-01-15", start: String? = "08:01") {
        library.provider.mediaURLs[audio] = URL(fileURLWithPath: "/tmp/fedcba987654.mp3")
        let entries = (1...3).map { PreServiceLoop.Entry(mediaID: MediaID("a0000000000\($0)"), kind: .image) }
        let built = PreServiceLoop.build(
            title: "Thông báo", entries: entries, canvas: PixelSize(width: 1_920, height: 1_080), id: fixedID(610),
            at: clock.now)
        loop = built.presentation
        library.provider.presentations[loop.id] = loop
        let music = PlanItemAudio(mediaID: audio, autoPlay: true, loop: true)
        let items: [ServicePlanItem] = [
            .presentation(
                PlanPresentationItem(id: loopItem, presentationID: loop.id, audio: music, atPlannedStart: behavior)),
            .presentation(PlanPresentationItem(id: songItem, presentationID: library.song.id)),
        ]
        plan = ServicePlan(id: fixedID(620), title: "Chúa Nhật", date: date, plannedStart: start, items: items)
        library.provider.plans[plan.id] = plan
        controller = ShowController(
            provider: library.provider, sink: sink, resolver: FakeResolver(), log: log, clock: clock)
        controller.calendar = Self.utc
    }

    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? calendar.timeZone
        return calendar
    }

    var state: ShowState { controller.state }

    var liveItem: UUID? {
        guard case .planItem(_, let itemID)? = state.live?.source else {
            return nil
        }
        return itemID
    }

    func showLoop() {
        controller.send(.goLive(.planItem(planID: plan.id, itemID: loopItem), slideIndex: 0))
    }

    /// Nhịp mỗi giây trong `seconds` giây.
    func run(_ seconds: Int) {
        for _ in 0..<seconds {
            clock.advance(by: 1)
            controller.tick()
        }
    }
}

@MainActor @Suite("TD.6: khi tới giờ bắt đầu")
struct PlannedStartTests {
    @Test("Chờ bấm: vòng chạy tiếp, có dấu đã tới giờ, đúng một lần")
    func wait() throws {
        let world = PlannedStartWorld(.wait)
        world.showLoop()
        world.controller.tick()
        world.run(59)
        #expect(world.state.plannedStartEvent == nil)
        world.run(1)
        let event = try #require(world.state.plannedStartEvent)
        #expect(event.outcome == .waiting)
        #expect(event.itemID == world.loopItem)
        #expect(world.liveItem == world.loopItem)
        #expect(world.state.autoAdvance != nil)
        world.run(30)
        #expect(world.state.plannedStartEvent == event)
        #expect(world.liveItem == world.loopItem)
    }

    @Test("Dừng ở trang đang chiếu: huỷ tự sang trang, nhạc mờ dần, hình giữ nguyên")
    func stop() {
        let world = PlannedStartWorld(.stop)
        world.showLoop()
        world.controller.tick()
        #expect(world.state.audio?.mediaID == world.audio)
        world.run(60)
        #expect(world.state.plannedStartEvent?.outcome == .stopped)
        #expect(world.state.autoAdvance == nil)
        #expect(world.state.audio?.fadeOutUntil != nil)
        let slide = world.state.live?.slideID
        world.run(30)
        #expect(world.state.live?.slideID == slide)
        #expect(world.state.audio == nil)
    }

    @Test("Sang mục kế: đúng một lệnh, nhạc của vòng mờ dần")
    func goNext() {
        let world = PlannedStartWorld(.goNext)
        world.showLoop()
        world.controller.tick()
        world.run(60)
        #expect(world.state.plannedStartEvent?.outcome == .wentNext)
        #expect(world.liveItem == world.songItem)
        #expect(world.state.live?.slideIndex == 0)
        #expect(world.state.audio?.fadeOutUntil != nil)
        world.run(30)
        #expect(world.liveItem == world.songItem)
        #expect(world.state.live?.slideIndex == 0)
    }

    @Test("Bấm tay sang mục khác trước giờ: tới giờ không làm gì")
    func leftBeforeStart() {
        let world = PlannedStartWorld(.goNext)
        world.showLoop()
        world.controller.tick()
        world.run(30)
        world.controller.send(.goLive(.planItem(planID: world.plan.id, itemID: world.songItem), slideIndex: 1))
        world.run(60)
        #expect(world.state.plannedStartEvent == nil)
        #expect(world.state.live?.slideIndex == 1)
    }

    @Test("Chương trình của ngày khác, hay không có giờ bắt đầu: không làm gì")
    func otherDay() {
        for world in [PlannedStartWorld(.goNext, date: "2027-01-14"), PlannedStartWorld(.goNext, start: nil)] {
            world.showLoop()
            world.controller.tick()
            world.run(120)
            #expect(world.state.plannedStartEvent == nil)
            #expect(world.liveItem == world.loopItem)
        }
    }

    @Test("Mục thường không có hành vi tới giờ: không làm gì")
    func plainItem() {
        let world = PlannedStartWorld(nil)
        world.showLoop()
        world.controller.tick()
        world.run(120)
        #expect(world.state.plannedStartEvent == nil)
    }

    @Test("Đồng hồ nhảy qua giờ bắt đầu (máy ngủ rồi thức): không tự sang mục, chỉ có dấu")
    func clockJump() {
        let world = PlannedStartWorld(.goNext)
        world.showLoop()
        world.controller.tick()
        world.clock.advance(by: 600)
        world.controller.tick()
        #expect(world.state.plannedStartEvent?.outcome == .missed)
        #expect(world.liveItem == world.loopItem)
    }

    @Test("Vừa mở lại sau giờ bắt đầu: nhịp đầu không làm gì")
    func firstTickAfterStart() {
        let world = PlannedStartWorld(.goNext)
        world.clock.advance(by: 30)
        world.showLoop()
        // Nhịp đầu của bộ điều khiển rơi sau giờ bắt đầu: không có nhịp trước để so.
        world.clock.advance(by: 31)
        world.controller.tick()
        world.run(5)
        #expect(world.state.plannedStartEvent == nil)
        #expect(world.liveItem == world.loopItem)
    }

    @Test("Đóng băng lúc tới giờ: hoãn, bỏ Đóng băng thì sang mục đúng một lần")
    func frozenThenReleased() {
        let world = PlannedStartWorld(.goNext)
        world.showLoop()
        world.controller.tick()
        world.run(50)
        world.controller.send(.setFreeze(true))
        world.run(20)
        #expect(world.state.plannedStartEvent?.outcome == .deferred)
        #expect(world.liveItem == world.loopItem)
        world.controller.send(.setFreeze(false))
        world.run(1)
        #expect(world.state.plannedStartEvent?.outcome == .wentNext)
        #expect(world.liveItem == world.songItem)
        world.run(10)
        #expect(world.state.live?.slideIndex == 0)
    }

    @Test("Đang hoãn mà người trực bấm sang mục khác: bỏ, bỏ Đóng băng không giành lại màn")
    func leftWhileDeferred() {
        let world = PlannedStartWorld(.goNext)
        world.showLoop()
        world.controller.tick()
        world.controller.send(.setFreeze(true))
        world.run(65)
        #expect(world.state.plannedStartEvent?.outcome == .deferred)
        world.controller.send(.goLive(.planItem(planID: world.plan.id, itemID: world.songItem), slideIndex: 1))
        world.run(1)
        #expect(world.state.plannedStartEvent?.outcome == .expired)
        world.controller.send(.setFreeze(false))
        world.run(5)
        #expect(world.liveItem == world.songItem)
        #expect(world.state.live?.slideIndex == 1)
    }

    @Test("Đóng băng quá 60 giây sau giờ bắt đầu: bỏ, không sang mục")
    func frozenTooLong() {
        let world = PlannedStartWorld(.goNext)
        world.showLoop()
        world.controller.tick()
        world.controller.send(.setFreeze(true))
        world.run(130)
        #expect(world.state.plannedStartEvent?.outcome == .expired)
        world.controller.send(.setFreeze(false))
        world.run(5)
        #expect(world.liveItem == world.loopItem)
    }

    @Test("Mục vòng là mục cuối: không có mục kế, có dấu, không sập")
    func noNextItem() {
        let world = PlannedStartWorld(.goNext)
        world.library.provider.presentations[world.library.song.id] = nil
        world.showLoop()
        world.controller.tick()
        world.run(60)
        #expect(world.state.plannedStartEvent?.outcome == .noNextItem)
        #expect(world.liveItem == world.loopItem)
    }

    @Test("Media của vòng thiếu trên đĩa: vòng vẫn sang trang đúng nhịp, không sập")
    func missingMediaStillLoops() {
        let world = PlannedStartWorld(.wait)
        // Ba ảnh của vòng chưa từng có trong thư viện mẫu: mọi media đều thiếu.
        world.showLoop()
        world.controller.tick()
        var seen: [Int?] = []
        for _ in 0..<4 {
            world.run(8)
            seen.append(world.state.live?.slideIndex)
        }
        let expected: [Int?] = [1, 2, 0, 1]
        #expect(seen == expected)
    }

    @Test("Ảnh chụp: dấu tới giờ được giữ; đang hoãn thì mở lại thành đã bỏ")
    func snapshot() throws {
        let world = PlannedStartWorld(.goNext)
        world.showLoop()
        world.controller.tick()
        world.controller.send(.setFreeze(true))
        world.run(61)
        #expect(world.state.plannedStartEvent?.outcome == .deferred)
        let snapshot = ShowSnapshot(state: world.state, savedAt: world.clock.now, appBuild: "test")
        let decoded = try #require(ShowSnapshot.decode(try snapshot.encoded()))
        #expect(decoded == snapshot)
        let restored = decoded.restoredState(provider: world.library.provider, now: world.clock.now).state
        #expect(restored.plannedStartEvent?.outcome == .expired)
        #expect(restored.plannedStartEvent?.startAt == world.state.plannedStartEvent?.startAt)
    }
}
