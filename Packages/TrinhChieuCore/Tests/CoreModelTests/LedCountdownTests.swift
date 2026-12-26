import Foundation
import Testing

@testable import CoreModel

// TB.5 Đếm ngược trên LED: kiểu, bố trí, lệnh, khi hết giờ, khôi phục (đặc tả mục 4).

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func countdown(_ seconds: Double, running: Bool = true) -> TimerState {
    TimerState(setup: .countdown(duration: seconds), startedAt: running ? now : nil)
}

private func digits(_ layers: [RenderLayer]) -> [String] {
    layers.filter { layer in
        LedCountdownLayout.keys.cells.contains(layer.key ?? UUID())
            || LedCountdownLayout.keys.big.contains(layer.key ?? UUID())
    }
    .compactMap { layer in
        if case .text(let block, _)? = layer.items.first { return block.string }
        return nil
    }
}

private func union(_ layers: [RenderLayer]) -> PixelRect? {
    SceneResolver.bounds(of: layers.flatMap(\.items))
}

@Suite("Đếm ngược trên LED (TB.5): bố trí và nội dung")
struct LedCountdownLayoutTests {
    @Test("Định dạng: phút giây, giờ, số âm")
    func format() {
        #expect(LedCountdownLayout.format(300) == "05:00")
        #expect(LedCountdownLayout.format(59) == "00:59")
        #expect(LedCountdownLayout.format(3600) == "1:00:00")
        #expect(LedCountdownLayout.format(-75) == "-01:15")
        #expect(LedCountdownLayout.format(-360_000) == "-99:59:59")
    }

    @Test(
        "Chín neo trên 1080p và 4K, có và không có phần khuất: khối nằm trong khung, hàng dưới không chạm phần khuất",
        arguments: [PixelSize.fullHD, PixelSize(width: 3840, height: 2160)], [ViewingArea.full, .hallLED])
    func anchors(canvas: PixelSize, area: ViewingArea) throws {
        let view = area.rect(in: canvas)
        for anchor in CountdownAnchor.allCases {
            for size in [5.0, 34, 60] {
                var style = CountdownStyle.center
                style.anchor = anchor
                style.size = size
                style.box = .solid
                let layers = LedCountdownLayout.layers(
                    style: style, timer: countdown(3 * 3600), finishedText: false, canvas: canvas, area: area,
                    now: now)
                let frame = try #require(union(layers))
                #expect(frame.x >= 0 && frame.x + frame.width <= canvas.width + 0.001)
                #expect(frame.y >= view.y && frame.y + frame.height <= view.y + view.height + 0.001)
                switch anchor.column {
                case 0: #expect(abs(frame.x - 0.032 * canvas.width) < 0.5)
                case 2: #expect(abs(canvas.width - frame.x - frame.width - 0.032 * canvas.width) < 0.5)
                default: #expect(abs(frame.x + frame.width / 2 - canvas.width / 2) < 0.5)
                }
                if anchor.row == 2 && size <= 34 {
                    #expect(abs(view.y + view.height - frame.y - frame.height - 0.025 * canvas.height) < 0.5)
                }
            }
        }
    }

    @Test("Chỉ ô đổi số mới đổi contentID: 59 → 58 đổi 1 ô, 10:00 → 09:59 đổi 4 ô")
    func onlyChangedCellsChange() {
        func ids(_ value: Double) -> [UUID: UUID] {
            var style = CountdownStyle.center
            style.lastSeconds = .none
            let layers = LedCountdownLayout.layers(
                style: style, timer: countdown(value), finishedText: false, canvas: .fullHD, area: .full, now: now)
            return Dictionary(
                uniqueKeysWithValues: layers.compactMap { layer in layer.key.map { ($0, layer.contentID) } })
        }
        func changed(_ a: Double, _ b: Double) -> Int {
            let first = ids(a)
            let second = ids(b)
            return first.keys.filter { first[$0] != second[$0] }.count
        }
        #expect(changed(59, 58) == 1)
        #expect(changed(600, 599) == 4)
        #expect(changed(3600, 3599) >= 4)
    }

    @Test("Qua mốc một giờ và sang số âm: đổi số ô không sập, mã khe giây giữ nguyên")
    func lengthChanges() {
        var style = CountdownStyle.center
        style.end = .overrun
        for value in [3601.0, 3600, 3599, 1, 0, -1, -3600, -400_000] {
            let layers = LedCountdownLayout.layers(
                style: style, timer: countdown(value), finishedText: false, canvas: .fullHD, area: .full, now: now)
            let cells = layers.filter { LedCountdownLayout.keys.cells.contains($0.key ?? UUID()) }
            #expect(cells.count >= 1 && cells.count <= LedCountdownLayout.maxCells)
            #expect(cells.last?.key == LedCountdownLayout.keys.cells[0])
        }
        let negative = LedCountdownLayout.layers(
            style: style, timer: countdown(-75), finishedText: false, canvas: .fullHD, area: .full, now: now)
        #expect(digits(negative).joined() == "-01:15")
    }

    @Test("Màu: thường theo kiểu, phút cuối vàng, quá giờ đỏ; đồng hồ ngắn vàng ở 10 giây cuối")
    func colors() {
        let style = CountdownStyle.center
        #expect(LedCountdownLayout.color(style: style, timer: countdown(300), second: 61) == .white)
        #expect(LedCountdownLayout.color(style: style, timer: countdown(300), second: 60) == LedCountdownLayout.yellow)
        #expect(LedCountdownLayout.color(style: style, timer: countdown(300), second: -1) == LedCountdownLayout.red)
        #expect(LedCountdownLayout.color(style: style, timer: countdown(30), second: 20) == .white)
        #expect(LedCountdownLayout.color(style: style, timer: countdown(30), second: 10) == LedCountdownLayout.yellow)
        var plain = style
        plain.warnColor = false
        #expect(LedCountdownLayout.color(style: plain, timer: countdown(300), second: 30) == .white)
    }

    @Test("Số lớn ở giây 10 đến 1: chỉ số giây, giữa màn, không dòng chữ, không nền, nảy")
    func bigLastSeconds() throws {
        var style = CountdownStyle.band
        style.lastSeconds = .big
        for second in 1...10 {
            let layers = LedCountdownLayout.layers(
                style: style, timer: countdown(Double(second)), finishedText: false, canvas: .fullHD, area: .full,
                now: now)
            #expect(digits(layers).joined() == String(second))
            #expect(layers.allSatisfy { LedCountdownLayout.keys.big.contains($0.key ?? UUID()) })
            #expect(layers.allSatisfy { $0.motion?.kind == .pop })
            let frame = try #require(union(layers))
            #expect(abs(frame.y + frame.height / 2 - 540) < 1)
        }
        let eleven = LedCountdownLayout.layers(
            style: style, timer: countdown(11), finishedText: false, canvas: .fullHD, area: .full, now: now)
        #expect(digits(eleven).joined() == "00:11")
        // Đồng hồ đang dừng ở 5 giây: không có chế độ 10 giây cuối.
        let paused = LedCountdownLayout.layers(
            style: style, timer: countdown(5, running: false), finishedText: false, canvas: .fullHD, area: .full,
            now: now)
        #expect(digits(paused).joined() == "00:05")
    }

    @Test("Nhịp đập 10 giây cuối: mọi ô đổi contentID mỗi giây")
    func beat() {
        let style = CountdownStyle.center
        func ids(_ value: Double) -> Set<UUID> {
            Set(
                LedCountdownLayout.layers(
                    style: style, timer: countdown(value), finishedText: false, canvas: .fullHD, area: .full,
                    now: now
                ).filter { LedCountdownLayout.keys.cells.contains($0.key ?? UUID()) }.map(\.contentID))
        }
        #expect(ids(9).isDisjoint(with: ids(8)))
    }

    @Test("Dòng chữ khi hết giờ: một khối chữ, nằm trong 84% bề rộng")
    func finishedText() throws {
        var style = CountdownStyle.center
        style.end = .text(String(repeating: "Chào mừng quý con cái Chúa ", count: 20))
        let layers = LedCountdownLayout.layers(
            style: style, timer: countdown(0, running: false), finishedText: true, canvas: .fullHD, area: .hallLED,
            now: now)
        #expect(layers.count == 1)
        let frame = try #require(union(layers))
        #expect(frame.width <= 0.84 * 1920 + 0.001)
        #expect(frame.y + frame.height <= ViewingArea.hallLED.rect(in: .fullHD).height + 0.001)
    }

    @Test("Đếm lên: không màu cảnh báo, không giới hạn ở 0")
    func countUp() {
        let timer = TimerState(setup: .countUp, startedAt: now.addingTimeInterval(-75))
        let layers = LedCountdownLayout.layers(
            style: .center, timer: timer, finishedText: false, canvas: .fullHD, area: .full, now: now)
        #expect(digits(layers).joined() == "01:15")
    }

    @Test("Ba kiểu dựng sẵn: nền, dòng chữ, chuyển động")
    func builtIns() {
        let center = LedCountdownLayout.layers(
            style: .center, timer: countdown(300), finishedText: false, canvas: .fullHD, area: .full, now: now)
        #expect(center.first?.key == LedCountdownLayout.keys.label)
        #expect(center.first?.motion?.kind == .zoom)
        #expect(digits(center).joined() == "05:00")
        #expect(center.allSatisfy { $0.kind == .overlay })
        let corner = LedCountdownLayout.layers(
            style: .corner, timer: countdown(300), finishedText: false, canvas: .fullHD, area: .full, now: now)
        #expect(corner.first?.key == LedCountdownLayout.keys.box)
        #expect(corner.first?.effects?.border != nil)
        #expect(!corner.contains { $0.key == LedCountdownLayout.keys.label })
        let band = LedCountdownLayout.layers(
            style: .band, timer: countdown(300), finishedText: false, canvas: .fullHD, area: .hallLED, now: now)
        #expect(band.contains { $0.key == LedCountdownLayout.keys.label })
        #expect(band.last?.motion?.kind == .roll)
    }

    @Test("Giây hiện khớp màn hình nhắc: đếm ngược làm tròn lên như DynamicText (ô Màn nhắc lệch 1 giây, 26/12)")
    func shownSecondsMatchesStageDisplay() {
        for elapsed in [0.0, 0.4, 2.4, 22.6, 299.5, 300.6, 301.2] {
            let timer = TimerState(setup: .countdown(duration: 300), startedAt: now.addingTimeInterval(-elapsed))
            let value = timer.value(at: now)
            let shown = LedCountdownLayout.shownSeconds(timer, now: now)
            #expect(
                DynamicText.duration(Double(shown), roundingUp: true)
                    == DynamicText.duration(value, roundingUp: true), "đã chạy \(elapsed) giây")
        }
        // Còn 297,6 giây: màn nhắc hiện 04:58, không phải 04:57.
        let timer = TimerState(setup: .countdown(duration: 300), startedAt: now.addingTimeInterval(-2.4))
        #expect(LedCountdownLayout.shownSeconds(timer, now: now) == 298)
    }
}

@Suite("Đếm ngược trên LED (TB.5): mã hoá")
struct LedCountdownCodingTests {
    @Test("Kiểu thiếu trường lấy mặc định, cỡ ngoài khoảng kẹp, dòng chữ dài cắt 60")
    func lenientStyle() throws {
        let long = String(repeating: "a", count: 10_000)
        let json = #"{"name":"Thử","size":900,"label":"\#(long)","box":"neon","end":{"type":"text","text":"Xin chào"}}"#
        let style = try JSONDecoder().decode(CountdownStyle.self, from: Data(json.utf8))
        #expect(style.size == 60)
        #expect(style.label.count == 60)
        #expect(style.box == .none)
        #expect(style.anchor == .center)
        #expect(style.end == .text("Xin chào"))
        #expect(style.id == UUID(hashing: "countdown-style:Thử"))
        let small = try JSONDecoder().decode(CountdownStyle.self, from: Data(#"{"size":-3}"#.utf8))
        #expect(small.size == 5)
        let back = try JSONDecoder().decode(CountdownStyle.self, from: JSONEncoder().encode(CountdownStyle.band))
        #expect(back == CountdownStyle.band)
    }

    @Test("Thiết lập: thiếu kiểu hay rỗng thì ba kiểu dựng sẵn; khe lạ bỏ qua; mã hoá đi về")
    func settings() throws {
        let empty = try JSONDecoder().decode(ShowSettings.self, from: Data(#"{"countdownStyles":[]}"#.utf8))
        #expect(empty.countdownStyles == CountdownStyle.builtIns)
        let old = try JSONDecoder().decode(ShowSettings.self, from: Data("{}".utf8))
        #expect(old.countdownStyles == CountdownStyle.builtIns)
        var settings = ShowSettings()
        settings.countdownSlotStyles = [2: CountdownStyle.corner.id]
        settings.countdownStyles = []
        #expect(settings.countdownStyles == CountdownStyle.builtIns)
        let back = try JSONDecoder().decode(ShowSettings.self, from: JSONEncoder().encode(settings))
        #expect(back == settings)
        let json = #"{"countdownSlotStyles":{"9":"\#(CountdownStyle.band.id.uuidString)"}}"#
        #expect(try JSONDecoder().decode(ShowSettings.self, from: Data(json.utf8)).countdownSlotStyles.isEmpty)
    }

    @Test("Cảnh có motion giải mã được bằng cấu trúc cũ không có trường này; nil không ghi ra JSON")
    func motionCompatibility() throws {
        struct OldLayer: Decodable {
            var kind: LayerKind
            var contentID: UUID
            var items: [RenderItem]
            var key: UUID?
        }
        let layer = RenderLayer(
            kind: .overlay, contentID: fixedID(1), items: [], key: fixedID(2),
            motion: LayerMotion(kind: .roll, duration: 0.46))
        let data = try JSONEncoder().encode(layer)
        let old = try JSONDecoder().decode(OldLayer.self, from: data)
        #expect(old.key == fixedID(2))
        #expect(try JSONDecoder().decode(RenderLayer.self, from: data) == layer)
        let plain = RenderLayer(kind: .overlay, contentID: fixedID(1), items: [])
        #expect(!String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("motion"))
        #expect(LayerMotion(kind: .pop, duration: 9).duration == 1)
        #expect(LayerMotion(kind: .pop, duration: .nan).duration == 0)
    }
}

@MainActor @Suite("Đếm ngược trên LED (TB.5): lệnh và nhịp")
struct LedCountdownControllerTests {
    let utc = TimeZone(identifier: "UTC")!

    private func make(style: CountdownStyle? = nil) -> (ShowController, RecordingSink, FakeClock) {
        let library = SampleLibrary()
        let sink = RecordingSink()
        let clock = FakeClock()
        let controller = ShowController(
            provider: library.provider, sink: sink, resolver: SceneResolver(timeZone: utc), log: InMemoryServiceLog(),
            clock: clock)
        if let style {
            var settings = controller.state.settings
            settings.countdownStyles = [style]
            controller.updateSettings(settings)
        }
        return (controller, sink, clock)
    }

    private func shown(_ sink: RecordingSink) -> String {
        digits(sink.outputs.last?.program.layers ?? []).joined()
    }

    @Test("Lệnh sai: khe ngoài khoảng, khe chưa đặt, kiểu không có, gỡ khi không có khối")
    func invalid() {
        let (controller, _, _) = make()
        #expect(controller.send(.setLedCountdown(slot: 1, style: nil)) == .ignored(.notFound))
        controller.send(.setTimer(1, .countdown(duration: 300)))
        #expect(controller.send(.setLedCountdown(slot: 0, style: nil)) == .ignored(.notFound))
        #expect(controller.send(.setLedCountdown(slot: 5, style: nil)) == .ignored(.notFound))
        #expect(controller.send(.setLedCountdown(slot: 1, style: fixedID(77))) == .ignored(.notFound))
        #expect(controller.send(.setLedCountdown(slot: nil, style: nil)) == .ignored(.nothingLive))
        #expect(controller.state.ledCountdown == nil)
    }

    @Test("Lên LED: khối trên đầu ra chính và cửa sổ phát, không lên màn hình nhắc; kiểu theo khe")
    func goesLive() {
        let (controller, sink, _) = make()
        var settings = controller.state.settings
        settings.countdownSlotStyles = [2: CountdownStyle.corner.id]
        controller.updateSettings(settings)
        controller.send(.setTimer(2, .countdown(duration: 300)))
        #expect(controller.send(.setLedCountdown(slot: 2, style: nil)) == .applied)
        #expect(controller.state.ledCountdown == LedCountdown(slot: 2, styleID: CountdownStyle.corner.id))
        let last = sink.outputs.last
        #expect(shown(sink) == "05:00")
        #expect(digits(last?.broadcast.layers ?? []).joined() == "05:00")
        let stageDigits = digits(last?.stage.layers ?? [])
        #expect(stageDigits.isEmpty)
        #expect(digits(sink.previews.last?.program.layers ?? []).joined() == "05:00")
        // Bật khe khác thì khe cũ xuống.
        controller.send(.setTimer(3, .countUp))
        controller.send(.setLedCountdown(slot: 3, style: CountdownStyle.band.id))
        #expect(controller.state.ledCountdown?.slot == 3)
        #expect(shown(sink) == "00:00")
    }

    @Test("F1 gỡ khối mà Đồng hồ vẫn chạy; xoá một lớp không đụng khối")
    func clearAll() {
        let (controller, sink, clock) = make()
        controller.send(.setTimer(1, .countdown(duration: 300)))
        controller.send(.startTimer(1))
        controller.send(.setLedCountdown(slot: 1, style: nil))
        controller.send(.clearLayer(.slide, fade: 0))
        #expect(controller.state.ledCountdown != nil)
        #expect(controller.send(.clearAll) == .applied)
        #expect(controller.state.ledCountdown == nil)
        #expect(controller.state.timers[1]?.isRunning == true)
        #expect(shown(sink) == "")
        clock.advance(by: 5)
        #expect(controller.state.timers[1]?.value(at: clock.now) == 295)
    }

    @Test("Nhịp: chỉ xuất khi chuỗi số đổi; 60 nhịp với đồng hồ đang dừng không gọi thêm")
    func tickPublishes() {
        let (controller, sink, clock) = make()
        controller.send(.setTimer(1, .countdown(duration: 300)))
        controller.send(.setLedCountdown(slot: 1, style: nil))
        // Màn hình nhắc có đồng hồ treo tường nên vẫn xuất mỗi giây; đầu ra chính phải giữ nguyên.
        let before = sink.outputs.last?.program.layers
        for _ in 0..<60 {
            clock.advance(by: 1)
            controller.tick()
        }
        let programs = sink.outputs.suffix(60).map(\.program.layers)
        #expect(programs.allSatisfy { $0 == before })
        controller.send(.startTimer(1))
        let started = sink.outputs.count
        clock.advance(by: 1)
        controller.tick()
        #expect(sink.outputs.count == started + 1)
        #expect(shown(sink) == "04:59")
        let transition = sink.outputs.last?.program.transition
        #expect(transition == .cut)
    }

    @Test("Đếm ngược tới giờ, không bấm Chạy: tới 0 vẫn làm việc Khi hết giờ (N6)", arguments: [false, true])
    func endBehaviorsForTimeOfDay(started: Bool) {
        for end in [CountdownEnd.hide, .text("Xin mời đứng dậy")] {
            var style = CountdownStyle.center
            style.end = end
            let (controller, _, clock) = make(style: style)
            // Đồng hồ giả đứng đúng phút chẵn: đích là phút kế tiếp theo giờ của máy chạy test.
            let target = Calendar.current.dateComponents([.hour, .minute], from: clock.now.addingTimeInterval(60))
            controller.send(.setTimer(1, .countdownTo(hour: target.hour ?? 0, minute: target.minute ?? 0)))
            if started {
                controller.send(.startTimer(1))
            }
            controller.send(.setLedCountdown(slot: 1, style: nil))
            clock.advance(by: 59)
            controller.tick()
            #expect(controller.state.ledCountdown?.finishedText == false)
            for _ in 0..<3 {
                clock.advance(by: 1)
                controller.tick()
            }
            if end == .hide {
                #expect(controller.state.ledCountdown == nil)
            } else {
                #expect(controller.state.ledCountdown?.finishedText == true)
            }
        }
    }

    @Test("Mười giây cuối của đếm ngược tới giờ cũng hiện số lớn (N6)")
    func bigLastSecondsForTimeOfDay() {
        var style = CountdownStyle.center
        style.lastSeconds = .big
        let target = Calendar.current.dateComponents([.hour, .minute], from: now.addingTimeInterval(60))
        let timer = TimerState(setup: .countdownTo(hour: target.hour ?? 0, minute: target.minute ?? 0))
        let content = LedCountdownLayout.content(
            style: style, timer: timer, finishedText: false, now: now.addingTimeInterval(55))
        #expect(content == .digits("5", big: true, beat: false, second: 5))
    }

    @Test("Khi hết giờ: ẩn, giữ 00:00, hiện dòng chữ, đếm âm")
    func endBehaviors() {
        for end in [CountdownEnd.hide, .hold, .text("Xin mời đứng dậy"), .overrun] {
            var style = CountdownStyle.center
            style.end = end
            style.lastSeconds = .none
            let (controller, sink, clock) = make(style: style)
            controller.send(.setTimer(1, .countdown(duration: 3)))
            controller.send(.startTimer(1))
            controller.send(.setLedCountdown(slot: 1, style: nil))
            for _ in 0..<5 {
                clock.advance(by: 1)
                controller.tick()
            }
            let state = controller.state
            switch end {
            case .hide:
                #expect(state.ledCountdown == nil)
                #expect(state.timers[1]?.isRunning == true)
                #expect(shown(sink) == "")
            case .hold:
                #expect(state.ledCountdown != nil)
                #expect(state.timers[1]?.isRunning == false)
                #expect(shown(sink) == "00:00")
            case .text:
                #expect(state.ledCountdown?.finishedText == true)
                #expect(state.timers[1]?.isRunning == false)
                let strings = (sink.outputs.last?.program.layers ?? []).compactMap { layer -> String? in
                    guard layer.key == LedCountdownLayout.keys.text, case .text(let block, _)? = layer.items.first
                    else { return nil }
                    return block.string
                }
                #expect(strings == ["Xin mời đứng dậy"])
                // Đặt lại: khối về hiện số.
                controller.send(.resetTimer(1))
                #expect(controller.state.ledCountdown?.finishedText == false)
                #expect(shown(sink) == "00:03")
            case .overrun:
                #expect(state.timers[1]?.isRunning == true)
                #expect(shown(sink) == "-00:02")
            }
        }
    }

    @Test("Mở lại app khi đồng hồ đã quá giờ: hành động khi hết giờ vẫn chạy (L8)")
    func restoredPastDueRunsEnd() {
        var style = CountdownStyle.center
        style.end = .hide
        style.lastSeconds = .none
        var state = ShowState()
        state.settings.countdownStyles = [style]
        state.timers[1] = TimerState(setup: .countdown(duration: 3), startedAt: now.addingTimeInterval(-10))
        state.ledCountdown = LedCountdown(slot: 1, styleID: style.id)
        let clock = FakeClock()
        let library = SampleLibrary()
        let controller = ShowController(
            provider: library.provider, sink: RecordingSink(), resolver: SceneResolver(timeZone: utc),
            log: InMemoryServiceLog(), clock: clock, state: state)
        controller.tick()
        #expect(controller.state.ledCountdown == nil)
    }

    @Test("Khôi phục từ ảnh chụp: khối trở lại đúng khe, đúng kiểu; khe mất thì bỏ")
    func restore() throws {
        var state = ShowState()
        state.timers[1] = countdown(300)
        state.ledCountdown = LedCountdown(slot: 1, styleID: CountdownStyle.band.id, finishedText: true)
        let snapshot = ShowSnapshot(state: state, savedAt: now, appBuild: "test")
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(ShowSnapshot.self, from: data)
        let library = SampleLibrary()
        #expect(decoded.restoredState(provider: library.provider, now: now).state.ledCountdown == state.ledCountdown)
        var orphan = decoded
        orphan.timers = [:]
        #expect(orphan.restoredState(provider: library.provider, now: now).state.ledCountdown == nil)
    }
}
