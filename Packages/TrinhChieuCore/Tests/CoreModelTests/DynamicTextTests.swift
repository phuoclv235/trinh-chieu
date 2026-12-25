import Foundation
import Testing

@testable import CoreModel

/// Lịch giờ quốc tế để test không phụ thuộc múi giờ của máy chạy test.
private func utcCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}

/// 2027-01-15 08:00:00 UTC, Thứ Sáu.
private let baseNow = Date(timeIntervalSince1970: 1_800_000_000)

@Suite("Chữ động (TD.5): thẻ, định dạng, tách chuỗi")
struct DynamicTextTests {
    func context(_ now: Date = baseNow) -> DynamicContext {
        DynamicContext(now: now, calendar: utcCalendar())
    }

    // MARK: - Bảng thẻ

    @Test("Giờ hiện tại: mặc định HH:mm, có giây khi chọn")
    func clock() {
        let later = baseNow.addingTimeInterval(65)
        #expect(DynamicText.resolve("{{clock}}", context: context()) == "08:00")
        #expect(DynamicText.resolve("{{clock:HH:mm}}", context: context(later)) == "08:01")
        #expect(DynamicText.resolve("{{clock:HH:mm:ss}}", context: context(later)) == "08:01:05")
    }

    @Test("Ngày: thứ theo cách Hội Thánh gọi, dd/MM/yyyy")
    func date() {
        #expect(DynamicText.resolve("{{date}}", context: context()) == "Thứ Sáu, 15/01/2027")
        let sunday = baseNow.addingTimeInterval(2 * 86_400)
        #expect(DynamicText.resolve("{{date}}", context: context(sunday)) == "Chúa Nhật, 17/01/2027")
        let names = (1...7).map(DynamicText.weekdayName)
        #expect(names == ["Chúa Nhật", "Thứ Hai", "Thứ Ba", "Thứ Tư", "Thứ Năm", "Thứ Sáu", "Thứ Bảy"])
        #expect(DynamicText.weekdayName(0) == "Chúa Nhật")
        #expect(DynamicText.weekdayName(99) == "Thứ Bảy")
    }

    @Test("Đếm ngược tới giờ nhóm: có, không có, qua mốc 1 giờ, đã qua giờ thì dừng ở 00:00")
    func countdown() {
        var value = context()
        #expect(DynamicText.resolve("Bắt đầu sau {{countdown}}", context: value) == "Bắt đầu sau ")
        value.plannedStart = baseNow.addingTimeInterval(252)
        #expect(DynamicText.resolve("Bắt đầu sau {{countdown}}", context: value) == "Bắt đầu sau 04:12")
        value.plannedStart = baseNow.addingTimeInterval(0.4)
        #expect(DynamicText.resolve("{{countdown}}", context: value) == "00:01")
        value.plannedStart = baseNow.addingTimeInterval(3_725)
        #expect(DynamicText.resolve("{{countdown}}", context: value) == "1:02:05")
        value.plannedStart = baseNow.addingTimeInterval(-30)
        #expect(DynamicText.resolve("{{countdown}}", context: value) == "00:00")
    }

    @Test("Đồng hồ 1 đến 4: chưa đặt thì rỗng, đếm ngược quá giờ có dấu trừ, đếm lên qua mốc 1 giờ")
    func timers() {
        var value = context()
        #expect(DynamicText.resolve("{{timer:1}}", context: value) == "")
        value.timers[1] = TimerState(setup: .countdown(duration: 60), startedAt: baseNow.addingTimeInterval(-75))
        value.timers[2] = TimerState(setup: .countUp, accumulated: 3_605)
        value.timers[3] = TimerState(setup: .countdown(duration: 1_500))
        value.timers[4] = TimerState(setup: .countdown(duration: 60), startedAt: baseNow.addingTimeInterval(-59.6))
        #expect(DynamicText.resolve("{{timer:1}}", context: value) == "-00:15")
        #expect(DynamicText.resolve("{{timer:2}}", context: value) == "1:00:05")
        #expect(DynamicText.resolve("{{timer:3}}", context: value) == "25:00")
        #expect(DynamicText.resolve("{{timer:4}}", context: value) == "00:01")
    }

    @Test("Video, nhạc còn lại: chưa biết thì rỗng")
    func mediaRemaining() {
        var value = context()
        #expect(DynamicText.resolve("[{{video}}|{{audio}}]", context: value) == "[|]")
        value.videoRemaining = 66.2
        value.audioRemaining = 160
        #expect(DynamicText.resolve("[{{video}}|{{audio}}]", context: value) == "[01:07|02:40]")
        value.videoRemaining = -3
        #expect(DynamicText.resolve("{{video}}", context: value) == "00:00")
    }

    @Test("Mục đang chiếu, mục kế tiếp, địa chỉ câu, trang trên tổng số")
    func stateTags() {
        var value = context()
        let text = "{{item}}|{{next}}|{{ref}}|{{slide}}"
        #expect(DynamicText.resolve(text, context: value) == "|||")
        value.itemTitle = "Thánh ca 12"
        value.nextTitle = "Đọc Kinh Thánh"
        value.reference = "Giăng 3:16"
        value.slidePosition = (2, 7)
        #expect(DynamicText.resolve(text, context: value) == "Thánh ca 12|Đọc Kinh Thánh|Giăng 3:16|3/7")
    }

    @Test("Định dạng thời lượng: mốc 1 giờ, làm tròn, số âm, không hữu hạn")
    func duration() {
        let cases: [(seconds: Double, roundingUp: Bool, expected: String)] = [
            (0, true, "00:00"), (59.2, false, "00:59"), (59.2, true, "01:00"), (3_599.5, true, "1:00:00"),
            (3_600, false, "1:00:00"), (36_000, false, "10:00:00"), (-0.5, true, "00:00"), (-80, true, "-01:20"),
            (-80.7, true, "-01:20"), (-3_725, false, "-1:02:05"), (.nan, true, ""), (.infinity, false, ""),
            (-.infinity, true, ""), (1e300, false, "99999:59:59"),
        ]
        for item in cases {
            let text = DynamicText.duration(item.seconds, roundingUp: item.roundingUp)
            #expect(text == item.expected, "\(item.seconds) \(item.roundingUp)")
        }
    }

    // MARK: - Tách chuỗi

    @Test("Thẻ lạ, thẻ hở ngoặc, tên quá dài: giữ nguyên văn")
    func unknownTagsStayVerbatim() {
        let value = context()
        for text in [
            "{{khong-co}}", "{{clock", "clock}}", "{{}}", "{{ clock }}", "{{timer:0}}", "{{timer:5}}", "{{timer:x}}",
            "{{timer:-1}}", "{{CLOCK}}", "{{" + String(repeating: "a", count: 40) + "}}", "{", "}}{{",
        ] {
            #expect(DynamicText.resolve(text, context: value) == text, "\(text)")
        }
        #expect(DynamicText.parse("") == [])
        #expect(DynamicText.parse("chữ thường") == [.text("chữ thường")])
    }

    @Test("\\{{ là hai dấu ngoặc thật; ngoặc thừa quanh thẻ giữ nguyên")
    func escapes() {
        let value = context()
        #expect(DynamicText.resolve(#"\{{clock}}"#, context: value) == "{{clock}}")
        #expect(DynamicText.resolve(#"a\{{b"#, context: value) == "a{{b")
        #expect(DynamicText.resolve("{{{clock}}}", context: value) == "{08:00}")
        #expect(DynamicText.parse("Giờ: {{clock}}.") == [.text("Giờ: "), .tag(.clock(seconds: false)), .text(".")])
        #expect(DynamicText.parse("{{item}}{{next}}") == [.tag(.item), .tag(.next)])
        #expect(DynamicText.parse("{{khong}}{{slide}}") == [.text("{{khong}}"), .tag(.slide)])
    }

    @Test("Chuỗi bệnh: không sập, tuyến tính theo độ dài")
    func pathologicalInputs() {
        let value = context()
        let inputs = [
            String(repeating: "{", count: 100_000),
            String(repeating: "{{", count: 50_000) + "}}",
            String(repeating: "{{" + String(repeating: "a", count: 40) + "}}", count: 2_000),
            String(repeating: "{{x}}", count: 20_000),
            String(repeating: "{{clock}}", count: 10_000),
            String(repeating: #"\{{"#, count: 30_000),
        ]
        let clock = ContinuousClock()
        for text in inputs {
            let elapsed = clock.measure {
                _ = DynamicText.resolve(text, context: value)
            }
            #expect(elapsed < .seconds(2), "\(text.prefix(20))…: \(elapsed)")
        }
        #expect(DynamicText.resolve(inputs[0], context: value) == inputs[0])
        #expect(DynamicText.resolve(inputs[4], context: value) == String(repeating: "08:00", count: 10_000))
    }

    @Test("Nhịp dựng lại: giây, phút hay không có")
    func refreshInterval() {
        #expect(DynamicText.refreshInterval("không thẻ") == nil)
        #expect(DynamicText.refreshInterval("{{item}} {{slide}}") == nil)
        #expect(DynamicText.refreshInterval("{{clock}}") == .minute)
        #expect(DynamicText.refreshInterval("{{date}}") == .minute)
        #expect(DynamicText.refreshInterval("{{clock}} {{timer:2}}") == .second)
        #expect(DynamicText.refreshInterval("{{clock:HH:mm:ss}}") == .second)
        #expect(DynamicText.refreshInterval(#"\{{clock}}"#) == nil)
        #expect(DynamicText.hasTimeTags("{{video}}"))
        #expect(!DynamicText.hasTimeTags("{{ref}}"))
    }
}

@Suite("Đồng hồ (TD.5): giá trị theo mốc")
struct TimerStateTests {
    @Test("Thiết lập: kẹp thời lượng, giờ phút sai, không hữu hạn")
    func validation() {
        #expect(TimerSetup.countdown(duration: 0).validated == .countdown(duration: 1))
        #expect(TimerSetup.countdown(duration: 1e9).validated == .countdown(duration: 86_400))
        #expect(TimerSetup.countdown(duration: .nan).validated == nil)
        #expect(TimerSetup.countdown(duration: -.infinity).validated == nil)
        #expect(TimerSetup.countdownTo(hour: 24, minute: 0).validated == nil)
        #expect(TimerSetup.countdownTo(hour: 9, minute: 60).validated == nil)
        #expect(TimerSetup.countdownTo(hour: -1, minute: 0).validated == nil)
        #expect(TimerSetup.countdownTo(hour: 9, minute: 30).validated == .countdownTo(hour: 9, minute: 30))
        #expect(TimerSetup.countUp.validated == .countUp)
    }

    @Test("Chạy, dừng, chạy tiếp")
    func runPauseResume() {
        var timer = TimerState(setup: .countdown(duration: 600))
        #expect(timer.value(at: baseNow) == 600)
        timer.startedAt = baseNow
        #expect(timer.value(at: baseNow.addingTimeInterval(100)) == 500)
        timer.accumulated = timer.elapsed(at: baseNow.addingTimeInterval(100))
        timer.startedAt = nil
        #expect(timer.value(at: baseNow.addingTimeInterval(1_000)) == 500)
        timer.startedAt = baseNow.addingTimeInterval(1_000)
        #expect(timer.value(at: baseNow.addingTimeInterval(1_050)) == 450)
        #expect(timer.countsDown)
        #expect(!TimerState(setup: .countUp).countsDown)
    }

    @Test("Đồng hồ hệ thống lùi: phần đang chạy tính 0, không âm")
    func systemClockBackwards() {
        let timer = TimerState(setup: .countUp, startedAt: baseNow, accumulated: 30)
        #expect(timer.elapsed(at: baseNow.addingTimeInterval(-3_600)) == 30)
        #expect(timer.value(at: baseNow.addingTimeInterval(-3_600)) == 30)
    }

    @Test("Đếm ngược tới giờ: giờ đã qua trong ngày là số âm; theo múi giờ; dừng không làm nó đứng")
    func countdownToTime() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let saigon = try #require(TimeZone(identifier: "Asia/Ho_Chi_Minh"))
        let timer = TimerState(setup: .countdownTo(hour: 9, minute: 30))
        // 08:00 UTC: còn 1 giờ 30 phút.
        #expect(timer.value(at: baseNow, timeZone: utc) == 5_400)
        // 08:00 UTC là 15:00 ở Sài Gòn: 9:30 đã qua 5 giờ 30 phút.
        #expect(timer.value(at: baseNow, timeZone: saigon) == -19_800)
        var running = timer
        running.startedAt = baseNow
        #expect(running.value(at: baseNow.addingTimeInterval(60), timeZone: utc) == 5_340)
        #expect(timer.value(at: baseNow.addingTimeInterval(60), timeZone: utc) == 5_340)
        let past = DynamicContext(now: baseNow.addingTimeInterval(5_480), calendar: utcCalendar(), timers: [1: timer])
        #expect(DynamicText.resolve("{{timer:1}}", context: past) == "-01:20")
    }

    @Test("Đếm ngược tới giờ qua nửa đêm: đích 00:00 lúc 23:50 là còn 10 phút; quá giờ sang ngày mới vẫn là số âm (N6)")
    func countdownAcrossMidnight() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        // `baseNow` là 08:00 UTC.
        let evening = baseNow.addingTimeInterval(15 * 3_600 + 50 * 60)
        let midnight = TimerState(setup: .countdownTo(hour: 0, minute: 0))
        #expect(midnight.value(at: evening, timeZone: utc) == 600)
        #expect(midnight.value(at: evening.addingTimeInterval(600), timeZone: utc) == 0)
        #expect(midnight.value(at: evening.addingTimeInterval(660), timeZone: utc) == -60)
        let late = TimerState(setup: .countdownTo(hour: 23, minute: 50))
        #expect(late.value(at: evening.addingTimeInterval(900), timeZone: utc) == -900)
        // Đặt từ sáng sớm cho buổi tối: 06:00 tới 19:00 vẫn là còn 13 giờ.
        let tonight = TimerState(setup: .countdownTo(hour: 19, minute: 0))
        #expect(tonight.value(at: baseNow.addingTimeInterval(-2 * 3_600), timeZone: utc) == 13 * 3_600)
    }

    @Test("Mã hoá thiết lập khứ hồi; loại lạ báo lỗi")
    func setupCoding() throws {
        for setup in [TimerSetup.countdown(duration: 90), .countdownTo(hour: 7, minute: 5), .countUp] {
            let data = try JSONEncoder().encode(setup)
            #expect(try JSONDecoder().decode(TimerSetup.self, from: data) == setup)
        }
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(TimerSetup.self, from: Data(#"{"type":"sundial"}"#.utf8))
        }
    }
}

@MainActor @Suite("Đồng hồ (TD.5): lệnh trong bộ điều khiển")
struct TimerCommandTests {
    @Test("Đặt, chạy, dừng, chạy tiếp, đặt lại")
    func lifecycle() {
        let harness = ControllerHarness()
        let controller = harness.controller
        #expect(controller.send(.startTimer(1)) == .ignored(.notFound))
        #expect(controller.send(.setTimer(1, .countdown(duration: 300))) == .applied)
        #expect(harness.state.timers[1] == TimerState(setup: .countdown(duration: 300)))
        #expect(controller.send(.pauseTimer(1)) == .ignored(.nothingLive))
        #expect(controller.send(.startTimer(1)) == .applied)
        #expect(controller.send(.startTimer(1)) == .ignored(.nothingLive))
        harness.clock.advance(by: 40)
        #expect(controller.send(.pauseTimer(1)) == .applied)
        #expect(harness.state.timers[1]?.accumulated == 40)
        harness.clock.advance(by: 100)
        #expect(harness.state.timers[1]?.value(at: harness.clock.now) == 260)
        #expect(controller.send(.startTimer(1)) == .applied)
        harness.clock.advance(by: 10)
        #expect(harness.state.timers[1]?.value(at: harness.clock.now) == 250)
        #expect(controller.send(.resetTimer(1)) == .applied)
        #expect(harness.state.timers[1] == TimerState(setup: .countdown(duration: 300)))
        // Đặt lại kiểu khi đang chạy: về dừng ở đầu.
        controller.send(.startTimer(1))
        #expect(controller.send(.setTimer(1, .countUp)) == .applied)
        #expect(harness.state.timers[1] == TimerState(setup: .countUp))
    }

    @Test("Khe ngoài 1 đến 4, tham số không hữu hạn: bỏ qua", arguments: [0, 5, -1, Int.max, Int.min])
    func invalidSlots(slot: Int) {
        let harness = ControllerHarness()
        for command in [
            ShowCommand.setTimer(slot, .countUp), .startTimer(slot), .pauseTimer(slot), .resetTimer(slot),
        ] {
            #expect(harness.controller.send(command) == .ignored(.notFound))
        }
        #expect(harness.controller.send(.setTimer(2, .countdown(duration: .nan))) == .ignored(.notFound))
        #expect(harness.controller.send(.setTimer(2, .countdownTo(hour: 25, minute: 0))) == .ignored(.notFound))
        #expect(harness.state.timers.isEmpty)
    }

    @Test("Xoá lớp, Đóng băng, Tập dượt không đụng đồng hồ; lệnh đồng hồ vẫn nhận")
    func unaffectedByClearFreezeRehearsal() {
        let harness = ControllerHarness()
        let controller = harness.controller
        controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        controller.send(.setTimer(2, .countUp))
        controller.send(.startTimer(2))
        controller.send(.clearAll)
        controller.send(.clearLayer(.slide))
        #expect(harness.state.timers[2]?.isRunning == true)
        controller.send(.setFreeze(true))
        controller.send(.setRehearsal(true))
        #expect(controller.send(.pauseTimer(2)) == .applied)
        #expect(controller.send(.setTimer(3, .countdown(duration: 60))) == .applied)
        #expect(harness.state.timers.count == 2)
    }

    @Test("Lệnh đồng hồ mã hoá khứ hồi qua JSON")
    func commandCoding() throws {
        let commands: [ShowCommand] = [
            .setTimer(1, .countdown(duration: 900)), .setTimer(4, .countdownTo(hour: 9, minute: 0)),
            .setTimer(2, .countUp), .startTimer(1), .pauseTimer(2), .resetTimer(3),
        ]
        for command in commands {
            let data = try JSONEncoder().encode(command)
            #expect(try JSONDecoder().decode(ShowCommand.self, from: data) == command)
        }
    }
}

/// Thư viện có trang chữ động cho test bộ dựng thật.
@MainActor private struct DynamicLibrary {
    let base = SampleLibrary()
    let presentation: Presentation
    let plan: ServicePlan

    init(clockText: String = "Giờ: {{clock}}", plannedStart: String? = "09:30") {
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let slides = [
            Slide(id: fixedID(60), elements: [.text(TextElement(slot: .body, text: clockText))]),
            Slide(
                id: fixedID(61), notes: "Còn {{timer:1}}",
                elements: [.text(TextElement(slot: .body, text: "{{item}} {{slide}} kế: {{next}}"))]),
            Slide(id: fixedID(62), elements: [.text(TextElement(slot: .body, text: "Chữ tĩnh"))]),
        ]
        let group = SlideGroup(id: fixedID(63), label: GroupLabel(kind: .verse, number: 1), slides: slides)
        presentation = Presentation(
            id: fixedID(64), kind: .generic, title: "Thông báo", createdAt: created, modifiedAt: created,
            themeID: base.theme.id, groups: [group])
        let items: [ServicePlanItem] = [
            .presentation(PlanPresentationItem(id: fixedID(65), presentationID: presentation.id)),
            .header(PlanHeaderItem(id: fixedID(66), title: "Thờ phượng")),
            .presentation(PlanPresentationItem(id: fixedID(67), presentationID: base.song.id)),
        ]
        plan = ServicePlan(
            id: fixedID(68), title: "Chúa Nhật", date: "2027-01-15", plannedStart: plannedStart, items: items)
        base.provider.presentations[presentation.id] = presentation
        base.provider.plans[plan.id] = plan
    }

    var source: LiveSource { .planItem(planID: plan.id, itemID: fixedID(65)) }
}

@MainActor private func strings(_ scene: RenderScene) -> [String] {
    var result: [String] = []
    for layer in scene.layers {
        for case .text(let block, _) in layer.items {
            result.append(block.string)
        }
    }
    return result
}

@MainActor private func blocks(_ scene: RenderScene) -> [TextBlock] {
    var result: [TextBlock] = []
    for layer in scene.layers {
        for case .text(let block, _) in layer.items {
            result.append(block)
        }
    }
    return result
}

@MainActor @Suite("Chữ động (TD.5): bộ dựng cảnh và nhịp")
struct DynamicSceneTests {
    let utc = TimeZone(identifier: "UTC")!

    typealias Harness = (ShowController, RecordingSink, FakeClock)

    /// Bộ điều khiển với bộ dựng cảnh thật theo giờ quốc tế, lúc 08:00:30.
    private func makeHarness(_ library: DynamicLibrary) -> Harness {
        let now = baseNow.addingTimeInterval(30)
        let sink = RecordingSink()
        let clock = FakeClock(now: now)
        let controller = ShowController(
            provider: library.base.provider, sink: sink, resolver: SceneResolver(timeZone: utc),
            log: InMemoryServiceLog(), clock: clock)
        controller.send(.selectItem(library.source))
        return (controller, sink, clock)
    }

    @Test("Ô chữ có thẻ: thay giá trị, chữ số đều; ô không thẻ giữ nguyên, không chữ số đều")
    func resolvesTags() throws {
        let library = DynamicLibrary()
        let (controller, sink, _) = makeHarness(library)
        controller.send(.loadPlan(planID: library.plan.id))
        controller.send(.goLive(library.source, slideIndex: 0))
        let first = try #require(sink.outputs.last)
        let block = try #require(blocks(first.program).first)
        #expect(block.string == "Giờ: 08:00")
        #expect(block.style.tabularDigits)

        controller.send(.setTimer(1, .countdown(duration: 600)))
        controller.send(.next)
        let second = try #require(sink.outputs.last)
        let text = try #require(blocks(second.program).first)
        #expect(text.string == "Thông báo 2/3 kế: Bài hát")
        #expect(!text.style.tabularDigits)
        #expect(strings(second.stage).contains("Còn 10:00"))

        controller.send(.next)
        let third = try #require(sink.outputs.last)
        #expect(blocks(third.program).first?.style.tabularDigits == false)
    }

    @Test("Đếm ngược tới giờ nhóm theo ngày và giờ của chương trình đang chạy")
    func countdownUsesActivePlan() throws {
        let library = DynamicLibrary(clockText: "Bắt đầu sau {{countdown}}")
        let (controller, sink, _) = makeHarness(library)
        controller.send(.goLive(library.source, slideIndex: 0))
        #expect(blocks(try #require(sink.outputs.last).program).first?.string == "Bắt đầu sau ")
        controller.send(.loadPlan(planID: library.plan.id))
        controller.send(.goLive(library.source, slideIndex: 0))
        // 08:00:30 tới 09:30.
        #expect(blocks(try #require(sink.outputs.last).program).first?.string == "Bắt đầu sau 1:29:30")
    }

    @Test("Giờ bắt đầu sai dạng: không có đếm ngược", arguments: ["9h30", "24:00", "09:60", "", "09"])
    func malformedPlannedStart(start: String) {
        let plan = ServicePlan(title: "x", date: "2027-01-15", plannedStart: start)
        #expect(SceneResolver.plannedStart(of: plan, calendar: utcCalendar()) == nil)
        let badDate = ServicePlan(title: "x", date: "15/01/2027", plannedStart: "09:30")
        #expect(SceneResolver.plannedStart(of: badDate, calendar: utcCalendar()) == nil)
    }

    @Test("60 nhịp với {{clock}} dạng phút: cảnh chính dựng lại đúng 1 lần, luôn cắt")
    func minuteClockRedeliversOncePerMinute() throws {
        let library = DynamicLibrary()
        let (controller, sink, clock) = makeHarness(library)
        controller.send(.goLive(library.source, slideIndex: 0))
        var lastProgram = try #require(sink.outputs.last).program.layers
        var programChanges = 0
        var transitions: [TransitionSpec] = []
        for _ in 0..<60 {
            clock.advance(by: 1)
            clock.fire()
            let program = try #require(sink.outputs.last).program
            if program.layers != lastProgram {
                programChanges += 1
                transitions.append(program.transition)
                lastProgram = program.layers
            }
        }
        #expect(programChanges == 1)
        #expect(transitions == [.cut])
        #expect(blocks(try #require(sink.outputs.last).program).first?.string == "Giờ: 08:01")
    }

    @Test("Cảnh không có thẻ: cảnh chính không đổi qua các nhịp")
    func staticSceneNeverRedelivers() throws {
        let library = DynamicLibrary()
        let (controller, sink, clock) = makeHarness(library)
        controller.send(.goLive(library.source, slideIndex: 2))
        let held = try #require(sink.outputs.last).program.layers
        for _ in 0..<120 {
            clock.advance(by: 1)
            clock.fire()
        }
        #expect(sink.outputs.allSatisfy { $0.program.layers == held })
    }

    @Test("Đồng hồ giây trên trang: mỗi nhịp một lần xuất; nhịp không đổi giây thì không xuất")
    func secondTimerRedeliversEverySecond() throws {
        let library = DynamicLibrary(clockText: "{{timer:1}}")
        let (controller, sink, clock) = makeHarness(library)
        controller.send(.setTimer(1, .countdown(duration: 5)))
        controller.send(.startTimer(1))
        controller.send(.goLive(library.source, slideIndex: 0))
        var seen: [String] = []
        for _ in 0..<8 {
            clock.advance(by: 1)
            clock.fire()
            let count = sink.outputs.count
            clock.fire()
            #expect(sink.outputs.count == count)
            seen.append(blocks(try #require(sink.outputs.last).program).first?.string ?? "")
        }
        #expect(seen == ["00:04", "00:03", "00:02", "00:01", "00:00", "-00:01", "-00:02", "-00:03"])
    }

    @Test("Đóng băng: đầu ra đứng, màn hình nhắc và đồng hồ vẫn chạy")
    func freezeHoldsProgram() throws {
        let library = DynamicLibrary(clockText: "{{timer:1}}")
        let (controller, sink, clock) = makeHarness(library)
        controller.send(.setTimer(1, .countUp))
        controller.send(.startTimer(1))
        controller.send(.goLive(library.source, slideIndex: 0))
        controller.send(.setFreeze(true))
        let held = try #require(sink.outputs.last).program
        clock.advance(by: 3)
        clock.fire()
        #expect(try #require(sink.outputs.last).program == held)
        #expect(blocks(try #require(sink.previews.last).program).first?.string == "00:03")
    }

    @Test("Đồng hồ màn hình nhắc đi qua chữ động, giờ:phút:giây")
    func stageClock() throws {
        let library = DynamicLibrary()
        let (controller, sink, _) = makeHarness(library)
        controller.send(.goLive(library.source, slideIndex: 2))
        #expect(strings(try #require(sink.outputs.last).stage).contains("08:00:30"))
    }

    @Test("Đếm ngược khe 1 hiện lớn trên màn hình nhắc: ẩn khi chưa chạy, vàng dưới 2 phút, đỏ và âm khi hết giờ")
    func stageCountdown() throws {
        let library = DynamicLibrary()
        let (controller, sink, clock) = makeHarness(library)
        controller.send(.goLive(library.source, slideIndex: 2))
        controller.send(.setTimer(1, .countdown(duration: 125)))
        func countdown() throws -> TextBlock? {
            blocks(try #require(sink.outputs.last).stage).first { $0.style.fontSize == 160 }
        }
        #expect(try countdown() == nil)
        controller.send(.startTimer(1))
        #expect(try countdown()?.string == "02:05")
        #expect(try countdown()?.style.color == .white)
        clock.advance(by: 6)
        clock.fire()
        #expect(try countdown()?.string == "01:59")
        #expect(try countdown()?.style.color == StageLayout.countdownColor(119))
        #expect(StageLayout.countdownColor(119) != .white)
        clock.advance(by: 129)
        clock.fire()
        #expect(try countdown()?.string == "-00:10")
        #expect(try countdown()?.style.color == StageLayout.countdownColor(-10))
        #expect(StageLayout.countdownColor(0) == StageLayout.countdownColor(-10))
        #expect(StageLayout.countdownColor(0) != StageLayout.countdownColor(119))
        controller.send(.resetTimer(1))
        #expect(try countdown() == nil)
        // Không bao giờ lên LED hay phát sóng.
        controller.send(.startTimer(1))
        let last = try #require(sink.outputs.last)
        #expect(!strings(last.program).contains("02:05"))
        #expect(!strings(last.broadcast).contains("02:05"))
    }

    @Test("Cỡ chữ màn hình nhắc nhân theo thiết lập, kẹp trong khoảng; hình Zoom: góc, toàn màn, tắt")
    func stageScaleAndZoom() throws {
        let library = DynamicLibrary()
        library.base.provider.inputs[.zoomWindow] = InputRef(id: .zoomWindow)
        let (controller, sink, _) = makeHarness(library)
        controller.send(.goLive(library.source, slideIndex: 2))
        func current() throws -> TextBlock? {
            blocks(try #require(sink.outputs.last).stage).first { $0.string == "Chữ tĩnh" }
        }
        let first = try current()
        let base = try #require(first).style.fontSize
        controller.updateSettings(ShowSettings(stageTextScale: 1.5))
        controller.tick()
        #expect(try current()?.style.fontSize == base * 1.5)
        #expect(ShowSettings(stageTextScale: 9).effectiveStageTextScale == ShowSettings.stageTextScaleRange.upperBound)
        #expect(ShowSettings(stageTextScale: .nan).effectiveStageTextScale == 1)
        func inputs() throws -> [PixelRect] {
            try #require(sink.outputs.last).stage.layers.flatMap(\.items).compactMap { item in
                if case .input(_, let frame, _) = item { return frame }
                return nil
            }
        }
        #expect(try inputs().isEmpty)
        controller.send(.setStageInput(.corner))
        #expect(try inputs() == [StageLayout.inputCornerFrame])
        #expect(try current() != nil)
        controller.send(.setStageInput(.full))
        #expect(try inputs() == [PixelRect(size: StageLayout.canvas)])
        #expect(try current() == nil)
        let program = try #require(sink.outputs.last).program
        #expect(!program.layers.flatMap(\.items).contains { if case .input = $0 { true } else { false } })
        controller.send(.setStageInput(.off))
        #expect(try inputs().isEmpty)
        #expect(StageInputMode.off.next == .corner && StageInputMode.full.next == .off)
        #expect(StageInputMode.corner.next == .side && StageInputMode.side.next == .full)
        controller.send(.setStageInput(.side))
        #expect(try inputs() == [StageLayout.inputSideFrame])
        let items = try #require(sink.outputs.last).stage.layers.flatMap(\.items)
        let current = items.first { item in
            if case .text(let block, _) = item { return block.string == "Chữ tĩnh" }
            return false
        }
        let frame = try #require(current).frame
        #expect(frame.x + frame.width <= StageLayout.inputSideFrame.x)
    }

    @Test("Màn hình nhắc: đã vào phòng thì hiện Sân khấu Zoom thay hình chụp cửa sổ; nguồn Zoom trên LED đi trước")
    func stageZoomPrefersStage() throws {
        let library = DynamicLibrary()
        library.base.provider.inputs[.zoomWindow] = InputRef(id: .zoomWindow)
        let (controller, sink, _) = makeHarness(library)
        controller.send(.goLive(library.source, slideIndex: 2))
        func stageInputs() throws -> [InputSourceID] {
            try #require(sink.outputs.last).stage.layers.flatMap(\.items).compactMap { item in
                if case .input(let ref, _, _) = item { return ref.id }
                return nil
            }
        }
        controller.send(.setStageInput(.corner))
        #expect(try stageInputs() == [.zoomWindow])
        library.base.provider.inputs[.zoomFeed(.stage)] = InputRef(id: .zoomFeed(.stage))
        controller.tick()
        #expect(try stageInputs() == [.zoomFeed(.stage)])
        library.base.provider.inputs[.zoomFeed(.speaker)] = InputRef(id: .zoomFeed(.speaker))
        controller.send(.setInputLive(.zoomFeed(.speaker), true))
        #expect(try stageInputs() == [.zoomFeed(.speaker)])
    }

    @Test("Màn nhắc theo Cảnh đầu ra: có nền, chữ trang; Zoom ghim lên LED không tự lên màn nhắc; giữ đồng hồ")
    func stageLook() throws {
        let library = DynamicLibrary()
        library.base.provider.inputs[.zoomFeed(.stage)] = InputRef(id: .zoomFeed(.stage))
        let (controller, sink, _) = makeHarness(library)
        controller.send(.goLive(library.source, slideIndex: 2))
        controller.send(.setInputLive(.zoomFeed(.stage), true))
        let before = try #require(sink.outputs.last).stage
        #expect(!before.layers.flatMap(\.items).contains { if case .input = $0 { true } else { false } })
        #expect(controller.send(.setLook(.stage, lookID: OutputLook.fullScreenID)) == .applied)
        let stage = try #require(sink.outputs.last).stage
        // Phuoc 2026-12-17: bấm Zoom lên LED không được tự lên màn nhắc; bố cục không có vùng Zoom thì không vẽ.
        #expect(!stage.layers.flatMap(\.items).contains { if case .input = $0 { true } else { false } })
        #expect(strings(stage).contains("Chữ tĩnh"))
        // Muốn xem Zoom trên màn nhắc thì ⌃⌘Z: khung góc trong lớp đè.
        controller.send(.setStageInput(.corner))
        let corner = try #require(sink.outputs.last).stage
        #expect(corner.layers.last?.items.contains { if case .input = $0 { true } else { false } } == true)
        controller.send(.setStageInput(.off))
        #expect(stage.layers.last?.contentID == StageLayout.clockContentID)
        controller.send(.setLook(.stage, lookID: StageLayout.promptLookID))
        #expect(try #require(sink.outputs.last).stage.layers.count == before.layers.count)
    }

    @Test("Màn nhắc theo Cảnh đầu ra có lớp phủ đang ghim: lớp đè đồng hồ có khe riêng, không trùng khe lớp phủ")
    func stageLookKeepsPinnedOverlay() throws {
        let library = DynamicLibrary()
        let image: MediaID = "0123456789ab"
        library.base.provider.mediaURLs[image] = URL(fileURLWithPath: "/tmp/0123456789ab.png")
        let (controller, sink, _) = makeHarness(library)
        controller.send(.goLive(library.source, slideIndex: 2))
        controller.send(.setLayerMedia(.overlay, image))
        #expect(controller.send(.setLook(.stage, lookID: OutputLook.fullScreenID)) == .applied)
        let stage = try #require(sink.outputs.last).stage
        let overlays = stage.layers.filter { $0.kind == .overlay }
        #expect(overlays.count == 2)
        // Mỗi lớp một khe của bộ trộn: theo `key` khi có, không thì theo loại lớp.
        let slots = stage.layers.map { $0.key.map(\.uuidString) ?? $0.kind.rawValue }
        #expect(Set(slots).count == slots.count)
        #expect(stage.layers.last?.contentID == StageLayout.clockContentID)
        #expect(stage.layers.last?.key == StageLayout.clockContentID)
    }

    @Test("Bố cục Chỉ nền: hình gửi lên Zoom chỉ có nền, không chữ bài, không hình Zoom")
    func backgroundOnlyBroadcast() throws {
        let library = DynamicLibrary()
        library.base.provider.inputs[.zoomFeed(.stage)] = InputRef(id: .zoomFeed(.stage))
        let (controller, sink, _) = makeHarness(library)
        controller.send(.goLive(library.source, slideIndex: 2))
        controller.send(.setInputLive(.zoomFeed(.stage), true))
        controller.send(.setLook(.broadcast, lookID: OutputLook.BuiltIn.backgroundOnly.id))
        let last = try #require(sink.outputs.last)
        let items = last.broadcast.layers.flatMap(\.items)
        #expect(!items.contains { if case .input = $0 { true } else { false } })
        #expect(!strings(last.broadcast).contains("Chữ tĩnh"))
        #expect(strings(last.program).contains("Chữ tĩnh"))
        #expect(last.program.layers.flatMap(\.items).contains { if case .input = $0 { true } else { false } })
    }

    @Test("Clip ghim đang phát: tên và giây còn lại lớn trên màn hình nhắc, vàng dưới 10 giây, hết thì ẩn")
    func stageClip() throws {
        let library = DynamicLibrary()
        let id: MediaID = "abcdef012345"
        library.base.provider.mediaURLs[id] = URL(fileURLWithPath: "/tmp/abcdef012345.mp4")
        library.base.provider.mediaInfos[id] = MediaAssetInfo(
            id: id, kind: .video, originalName: "Sóng biển.mp4", fileExtension: "mp4", duration: 30,
            importedAt: Date(timeIntervalSince1970: 0), endAction: .hold)
        let (controller, sink, clock) = makeHarness(library)
        func texts() throws -> [String] {
            blocks(try #require(sink.outputs.last).stage).map(\.string)
        }
        // Video ở lớp Nền hay lớp phủ không đếm ngược (Phuoc 2026-12-17: chỉ của lớp Clip).
        #expect(controller.send(.setLayerMedia(.background, id)) == .applied)
        #expect(try !texts().contains("Clip: Sóng biển"))
        #expect(controller.send(.setLayerMedia(.background, nil)) == .applied)
        #expect(controller.send(.setLayerMedia(.clip, id)) == .applied)
        #expect(try texts().contains("Clip: Sóng biển"))
        #expect(try texts().contains("00:30"))
        clock.advance(by: 21.5)
        clock.fire()
        let stage = try #require(sink.outputs.last).stage
        let value = try #require(blocks(stage).first { $0.string == "00:09" })
        #expect(value.style.color != .white)
        clock.advance(by: 10)
        clock.fire()
        #expect(try !texts().contains("Clip: Sóng biển"))
        #expect(!strings(try #require(sink.outputs.last).program).contains("Clip: Sóng biển"))
    }

    @Test("Màn nhắc theo bố cục khung LED 3840x2160: đếm ngược clip, giờ, thông báo vẫn hiện, nhân đôi theo khung")
    func stageLookOtherCanvas() throws {
        let library = DynamicLibrary()
        let id: MediaID = "abcdef012345"
        library.base.provider.mediaURLs[id] = URL(fileURLWithPath: "/tmp/abcdef012345.mp4")
        library.base.provider.mediaInfos[id] = MediaAssetInfo(
            id: id, kind: .video, originalName: "Sóng biển.mp4", fileExtension: "mp4", duration: 30,
            importedAt: Date(timeIntervalSince1970: 0), endAction: .hold)
        let led = PixelSize(width: 3840, height: 2160)
        let look = OutputLook(
            id: fixedID(960), name: "LED", canvasSize: led,
            regions: [
                LookRegion(id: fixedID(961), component: .background),
                LookRegion(id: fixedID(962), component: .slide),
            ])
        library.base.provider.looks = [look.id: look]
        let (controller, sink, _) = makeHarness(library)
        controller.send(.goLive(library.source, slideIndex: 2))
        #expect(controller.send(.setLayerMedia(.clip, id)) == .applied)
        let prompt = try #require(sink.outputs.last).stage
        let promptValue = try #require(
            prompt.layers.flatMap(\.items).first { item in
                if case .text(let block, _) = item { return block.string == "00:30" }
                return false
            })
        #expect(controller.send(.setLook(.stage, lookID: look.id)) == .applied)
        controller.send(.setStageMessage("Còn 5 phút"))
        let stage = try #require(sink.outputs.last).stage
        #expect(stage.canvasSize == led)
        #expect(stage.layers.last?.contentID == StageLayout.clockContentID)
        let texts = blocks(stage).map(\.string)
        #expect(texts.contains("Clip: Sóng biển"))
        #expect(texts.contains("Còn 5 phút"))
        #expect(texts.contains("Chữ tĩnh"))
        let value = try #require(
            stage.layers.last?.items.first { item in
                if case .text(let block, _) = item { return block.string == "00:30" }
                return false
            })
        guard case .text(let before, let beforeFrame) = promptValue, case .text(let after, let afterFrame) = value
        else {
            Issue.record("Thiếu khối chữ đếm ngược clip")
            return
        }
        #expect(after.style.fontSize == before.style.fontSize * 2)
        #expect(afterFrame == beforeFrame.transformed(scale: 2, offset: .zero))
    }

    @Test("Tuỳ chỉnh màn nhắc: ẩn ô clip, cỡ ô clip, hàng ô ở đáy, giây cảnh báo clip, ẩn giờ")
    func stageOptions() throws {
        let library = DynamicLibrary()
        let id: MediaID = "abcdef012345"
        library.base.provider.mediaURLs[id] = URL(fileURLWithPath: "/tmp/abcdef012345.mp4")
        library.base.provider.mediaInfos[id] = MediaAssetInfo(
            id: id, kind: .video, originalName: "Sóng biển.mp4", fileExtension: "mp4", duration: 30,
            importedAt: Date(timeIntervalSince1970: 0), endAction: .hold)
        let (controller, sink, clock) = makeHarness(library)
        controller.send(.goLive(library.source, slideIndex: 2))
        #expect(controller.send(.setLayerMedia(.clip, id)) == .applied)
        func item(_ string: String) throws -> (TextBlock, PixelRect)? {
            for case .text(let block, let frame) in try #require(sink.outputs.last).stage.layers.flatMap(\.items)
            where block.string == string {
                return (block, frame)
            }
            return nil
        }
        let base = try #require(try item("00:30"))
        let row = StageLayout.Layout(widgets: 1).widgetFrame(0)
        #expect(base.1 == PixelRect(x: row.x, y: row.y + 52, width: row.width, height: row.height - 52))

        controller.updateSettings(ShowSettings(stage: StageDisplayOptions(hidden: [.clip])))
        controller.tick()
        #expect(try item("00:30") == nil)
        #expect(try item("Clip: Sóng biển") == nil)

        controller.updateSettings(ShowSettings(stage: StageDisplayOptions(scales: [.clip: 1.5])))
        controller.tick()
        let big = try #require(try item("00:30"))
        #expect(big.0.style.fontSize == base.0.style.fontSize * 1.5)
        #expect(big.1.height == base.1.height * 1.5)
        #expect(big.1.x + big.1.width == 1872)

        controller.updateSettings(
            ShowSettings(stage: StageDisplayOptions(hidden: [.clock], widgetsAtBottom: true, clipWarning: 60)))
        controller.tick()
        let bottom = try #require(try item("00:30"))
        #expect(bottom.1.y + bottom.1.height == 1072)
        #expect(bottom.0.style.color != .white)
        // Ô ở đáy, giờ ẩn: chữ trang lên sát dưới tiêu đề (88 + 16).
        #expect(try item("Chữ tĩnh")?.1.y == 104)
        let texts = blocks(try #require(sink.outputs.last).stage).map(\.string)
        #expect(!texts.contains { $0.count == 8 && $0.filter { $0 == ":" }.count == 2 })
        _ = clock
    }

    @Test("Bố cục màn nhắc: mặc định giữ khung cũ; ẩn trang kế và ghi chú thì chữ trang dài xuống đáy; cỡ tiêu đề")
    func stageLayoutOptions() {
        let plain = StageLayout.Layout()
        for region in StageLayout.Region.allCases {
            #expect(plain.frame(region) == region.frame)
        }
        let widgets = StageLayout.Layout(widgets: 2)
        #expect(widgets.frame(.current).y == 228)
        #expect(widgets.frame(.clock) == PixelRect(x: 48, y: 104, width: widgets.leftWidth, height: 88))
        let hidden = StageLayout.Layout(
            widgetScales: [], scale: 1, options: StageDisplayOptions(hidden: [.next, .notes]))
        #expect(hidden.frame(.current).y + hidden.frame(.current).height == 1068)
        let bigTitle = StageLayout.Layout(
            widgetScales: [], scale: 1, options: StageDisplayOptions(scales: [.title: 2, .notes: 9]))
        #expect(bigTitle.frame(.title).height == 128)
        #expect(bigTitle.frame(.current).y == 24 + 128 + 16)
        #expect(bigTitle.style(.title).fontSize == StageLayout.Region.title.style.fontSize * 2)
        #expect(bigTitle.frame(.notes).height == 72 * StageDisplayOptions.scaleRange.upperBound)
    }

    @Test("Tuỳ chỉnh màn nhắc lưu JSON khứ hồi; khối lạ và trường thiếu đọc khoan dung")
    func stageOptionsCoding() throws {
        let options = StageDisplayOptions(
            hidden: [.notes, .title], scales: [.clip: 1.4], widgetsAtBottom: true, clipWarning: 20)
        let settings = ShowSettings(stageTextScale: 1.2, stage: options)
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(ShowSettings.self, from: data) == settings)
        let odd = Data(#"{"hidden":["notes","lich"],"scales":{"clip":1.5,"lich":2},"clipWarning":"x"}"#.utf8)
        let decoded = try JSONDecoder().decode(StageDisplayOptions.self, from: odd)
        #expect(decoded.hidden == [.notes])
        #expect(decoded.scales == [.clip: 1.5])
        #expect(decoded.clipWarning == 10)
        #expect(!decoded.widgetsAtBottom)
        let old = Data(#"{"advanceToNextItem":false}"#.utf8)
        #expect(try JSONDecoder().decode(ShowSettings.self, from: old).stage == StageDisplayOptions())
        #expect(StageDisplayOptions(scales: [.current: 2]).scale(.current) == 1)
        #expect(StageDisplayOptions(clipWarning: .infinity).effectiveClipWarning == 10)
    }

    @Test("Thông báo chỉ hiện trên màn hình nhắc; xoá bằng nil hoặc khoảng trắng; cắt khi quá dài")
    func stageMessage() throws {
        let library = DynamicLibrary()
        let (controller, sink, _) = makeHarness(library)
        controller.send(.goLive(library.source, slideIndex: 2))
        #expect(controller.send(.setStageMessage("  Còn 5 phút\n ")) == .applied)
        #expect(controller.state.stageMessage == "Còn 5 phút")
        let output = try #require(sink.outputs.last)
        #expect(strings(output.stage).contains("Còn 5 phút"))
        #expect(!strings(output.program).contains("Còn 5 phút"))
        #expect(!strings(output.broadcast).contains("Còn 5 phút"))
        controller.send(.setStageMessage(String(repeating: "a", count: 500)))
        #expect(controller.state.stageMessage?.count == ShowState.maxStageMessage)
        controller.send(.setStageMessage("   "))
        #expect(controller.state.stageMessage == nil)
        controller.send(.setStageMessage("x"))
        controller.send(.setStageMessage(nil))
        #expect(controller.state.stageMessage == nil)
        #expect(!strings(try #require(sink.outputs.last).stage).contains("x"))
        for command in [ShowCommand.setStageMessage("Chào"), .setStageMessage(nil)] {
            let data = try JSONEncoder().encode(command)
            #expect(try JSONDecoder().decode(ShowCommand.self, from: data) == command)
        }
    }
}
