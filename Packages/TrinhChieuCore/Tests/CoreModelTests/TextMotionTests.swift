import Foundation
import Testing

@testable import CoreModel

// TE.1 PR 1: hiệu ứng chữ khi đổi trang (`plans/giai-doan-2/TE.1-TV.6-hieu-ung-chu-va-mo-phong.md` mục 3.1).

private func sortedJSON<T: Encodable>(_ value: T) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return String(decoding: try encoder.encode(value), as: UTF8.self)
}

@Suite("Hiệu ứng chữ: định dạng")
struct TextMotionCodingTests {
    @Test("Mẫu không có hiệu ứng: JSON không có khoá textMotion, đọc ghi lại giống từng byte")
    func themeWithoutMotion() throws {
        let theme = Theme.fallback(id: UUID(hashing: "theme:a"))
        let encoded = try sortedJSON(theme)
        #expect(!encoded.contains("textMotion"))
        let decoded = try JSONDecoder().decode(Theme.self, from: Data(encoded.utf8))
        #expect(decoded == theme)
        #expect(try sortedJSON(decoded) == encoded)
    }

    @Test("Mẫu có hiệu ứng: khứ hồi; lớp cảnh có và không có hiệu ứng")
    func roundTrip() throws {
        var theme = Theme.fallback(id: UUID(hashing: "theme:b"))
        theme.textMotion = TextMotion(kind: .sweep, pace: .slow)
        let decoded = try JSONDecoder().decode(Theme.self, from: Data(try sortedJSON(theme).utf8))
        #expect(decoded.textMotion == TextMotion(kind: .sweep, pace: .slow))

        let plain = RenderLayer(kind: .slide, contentID: UUID(hashing: "c"), items: [])
        #expect(!(try sortedJSON(plain)).contains("textMotion"))
        let moving = RenderLayer(
            kind: .slide, contentID: UUID(hashing: "c"), items: [], textMotion: TextMotion(kind: .focus))
        let back = try JSONDecoder().decode(RenderLayer.self, from: Data(try sortedJSON(moving).utf8))
        #expect(back == moving)
    }

    @Test("Kiểu, nhịp lạ của bản sau: đọc thành Nổi từng dòng, Vừa; mẫu vẫn mở được")
    func lenient() throws {
        let motion = try JSONDecoder().decode(
            TextMotion.self, from: Data(#"{"kind":"typewriter","pace":"warp"}"#.utf8))
        #expect(motion == TextMotion(kind: .rise, pace: .normal))
        let empty = try JSONDecoder().decode(TextMotion.self, from: Data("{}".utf8))
        #expect(empty == TextMotion(kind: .rise))

        var theme = Theme.fallback(id: UUID(hashing: "theme:c"))
        theme.textMotion = TextMotion(kind: .rise)
        let text = try sortedJSON(theme).replacingOccurrences(of: #""kind":"rise""#, with: #""kind":"words""#)
        let decoded = try JSONDecoder().decode(Theme.self, from: Data(text.utf8))
        #expect(decoded.textMotion?.kind == .rise)
    }

    @Test("Ghi đè cả buổi: Theo mẫu, Tắt, một kiểu cố định")
    func choice() {
        var theme = Theme.fallback(id: UUID(hashing: "theme:d"))
        theme.textMotion = TextMotion(kind: .focus)
        #expect(theme.applying(.theme).textMotion == TextMotion(kind: .focus))
        #expect(theme.applying(.off).textMotion == nil)
        #expect(theme.applying(.fixed(TextMotion(kind: .sweep))).textMotion == TextMotion(kind: .sweep))
        theme.textMotion = nil
        #expect(theme.applying(.theme).textMotion == nil)
        #expect(theme.applying(.fixed(TextMotion(kind: .rise))).textMotion?.kind == .rise)
    }
}

@Suite("Hiệu ứng chữ: nhịp")
struct TextMotionPoseTests {
    @Test("Thời lượng theo mẫu: kiểu, số dòng, nhịp")
    func durations() {
        // Nổi từng dòng, 4 dòng, Vừa: 0,5 + 3 x 0,08.
        #expect(abs(TextMotionPose.duration(TextMotion(kind: .rise), lines: 4) - 0.74) < 1e-9)
        #expect(abs(TextMotionPose.duration(TextMotion(kind: .focus), lines: 1) - 0.6) < 1e-9)
        #expect(abs(TextMotionPose.duration(TextMotion(kind: .sweep), lines: 2) - 0.82) < 1e-9)
        #expect(abs(TextMotionPose.duration(TextMotion(kind: .rise, pace: .quick), lines: 1) - 0.375) < 1e-9)
        #expect(abs(TextMotionPose.duration(TextMotion(kind: .rise, pace: .slow), lines: 1) - 0.675) < 1e-9)
        #expect(TextMotionPose.duration(TextMotion(kind: .rise), lines: 0) == 0.5)
    }

    @Test("Đầu và cuối: dòng chưa tới lượt ẩn, xong thì nghỉ; NaN coi như xong")
    func endpoints() {
        for kind in TextMotion.Kind.allCases {
            let motion = TextMotion(kind: kind)
            #expect(TextMotionPose.pose(motion, line: 0, elapsed: 0) == .hidden)
            #expect(TextMotionPose.pose(motion, line: 0, elapsed: -1) == .hidden)
            #expect(TextMotionPose.pose(motion, line: 0, elapsed: 5).isSettled)
            #expect(TextMotionPose.pose(motion, line: 3, elapsed: .nan).isSettled)
            // Dòng 2 còn ẩn khi dòng 0 đã bắt đầu.
            let (_, stagger) = TextMotionPose.timing(kind)
            #expect(TextMotionPose.pose(motion, line: 2, elapsed: stagger * 1.5) == .hidden)
            #expect(TextMotionPose.pose(motion, line: 0, elapsed: stagger * 1.5) != .hidden)
        }
    }

    @Test("Giữa chừng đúng công thức của mẫu HTML")
    func midway() {
        let rise = TextMotionPose.pose(TextMotion(kind: .rise), line: 0, elapsed: 0.25)
        let e = LayerMotionPose.ease(0.5)
        #expect(abs(rise.opacity - e) < 1e-9)
        #expect(abs(rise.offsetY - (1 - e) * 0.45) < 1e-9)
        #expect(rise.blur == 0 && rise.sweepEdge == nil)

        let focus = TextMotionPose.pose(TextMotion(kind: .focus), line: 0, elapsed: 0.3)
        #expect(abs(focus.opacity - min(1, 0.5 * 1.7)) < 1e-9)
        #expect(abs(focus.blur - (1 - e) * 0.5) < 1e-9)

        let sweep = TextMotionPose.pose(TextMotion(kind: .sweep), line: 0, elapsed: 0.35)
        #expect(abs((sweep.sweepEdge ?? .nan) - (-0.25 + 1.25 * e)) < 1e-9)
        #expect(sweep.opacity == 1)
    }

    @Test("Nhịp Chậm kéo dài, dòng sau trễ hơn dòng trước")
    func paceAndOrder() {
        let normal = TextMotionPose.pose(TextMotion(kind: .rise), line: 0, elapsed: 0.2)
        let slow = TextMotionPose.pose(TextMotion(kind: .rise, pace: .slow), line: 0, elapsed: 0.2)
        #expect(slow.opacity < normal.opacity)
        let first = TextMotionPose.pose(TextMotion(kind: .rise), line: 0, elapsed: 0.3)
        let second = TextMotionPose.pose(TextMotion(kind: .rise), line: 1, elapsed: 0.3)
        #expect(second.opacity < first.opacity)
    }

    @Test("Lượt ra: đầu hiện đủ, cuối ẩn, dòng trên đi trước dòng dưới, tổng thời gian đúng mẫu")
    func outgoing() {
        for kind in TextMotion.Kind.allCases {
            let motion = TextMotion(kind: kind)
            let total = TextMotionPose.outDuration(motion, lines: 4)
            #expect(abs(total - (TextMotionPose.outTiming(kind) + 0.15)) < 1e-9)
            for line in 0..<4 {
                #expect(TextMotionPose.outPose(motion, line: line, lines: 4, elapsed: 0).isSettled)
                #expect(TextMotionPose.outPose(motion, line: line, lines: 4, elapsed: total + 1e-6) == .hidden)
            }
            let first = TextMotionPose.outPose(motion, line: 0, lines: 4, elapsed: 0.2).blockOpacity
            let last = TextMotionPose.outPose(motion, line: 3, lines: 4, elapsed: 0.2).blockOpacity
            #expect(first < last && first > 0 && last < 1)
            #expect(TextMotionPose.outPose(motion, line: 0, lines: 4, elapsed: .nan) == .hidden)
        }
        // Trang nhiều dòng không kéo dài lượt ra; nhịp nhân mọi thời lượng.
        let rise = TextMotion(kind: .rise)
        #expect(abs(TextMotionPose.outDuration(rise, lines: 12) - 0.47) < 1e-9)
        #expect(abs(TextMotionPose.outDuration(rise, lines: 1) - 0.32) < 1e-9)
        #expect(abs(TextMotionPose.outDuration(TextMotion(kind: .rise, pace: .quick), lines: 1) - 0.24) < 1e-9)
    }

    @Test("Lượt ra giữa chừng đúng công thức mẫu: đi lên, nhoè ra, cuốn từ trái")
    func outgoingShapes() {
        let e = LayerMotionPose.ease(0.5)
        let rise = TextMotionPose.outPose(TextMotion(kind: .rise), line: 0, lines: 1, elapsed: 0.16)
        #expect(abs(rise.offsetY + 0.55 * e) < 1e-9 && abs(rise.opacity - 0.5) < 1e-9)
        let focus = TextMotionPose.outPose(TextMotion(kind: .focus), line: 0, lines: 1, elapsed: 0.18)
        #expect(abs(focus.blur - 0.55 * e) < 1e-9 && abs(focus.opacity - 0.5) < 1e-9)
        let sweep = TextMotionPose.outPose(TextMotion(kind: .sweep), line: 0, lines: 1, elapsed: 0.2)
        #expect(abs((sweep.wipeEdge ?? .nan) - 0.375) < 1e-9)
        #expect(sweep.opacity == 1 && abs(sweep.blockOpacity - 0.5) < 1e-9)
    }

    @Test("Xoá chữ: lượt ra vừa khít thời lượng xoá, kể cả rất ngắn hay rất nhiều dòng", arguments: [0.1, 0.8, 3])
    func clearFits(clear: Double) {
        for kind in TextMotion.Kind.allCases {
            for lines in [1, 2, 12] {
                let motion = TextMotion(kind: kind, pace: .slow)
                #expect(abs(TextMotionPose.outDuration(motion, lines: lines, clear: clear) - clear) < 1e-9)
                let late = TextMotionPose.outPose(
                    motion, line: lines - 1, lines: lines, elapsed: clear * 0.9, clear: clear)
                #expect(late.blockOpacity > 0)
                let done = TextMotionPose.outPose(
                    motion, line: lines - 1, lines: lines, elapsed: clear + 1e-6, clear: clear)
                #expect(done == .hidden)
            }
        }
    }

    @Test("Một lần đổi trang: trang mới chờ trang cũ gần đi hết; không có trang cũ thì vào ngay")
    func run() {
        let rise = TextMotion(kind: .rise)
        let change = TextMotionRun(motion: rise, hasOutgoing: true)
        #expect(abs(change.inDelay - 0.256) < 1e-9)
        #expect(change.incoming(line: 0, elapsed: 0.25) == .hidden)
        #expect(change.incoming(line: 0, elapsed: 0.3).opacity > 0)
        #expect(abs(change.duration(oldLines: 4, newLines: 4) - (0.256 + 0.74)) < 1e-9)
        let first = TextMotionRun(motion: rise, hasOutgoing: false)
        #expect(first.inDelay == 0 && first.incoming(line: 0, elapsed: 0.05).opacity > 0)
        #expect(TextMotionRun(motion: rise, hasOutgoing: true, clear: 0.8).duration(oldLines: 9, newLines: 1) == 0.8)
    }

    @Test("Ngắt giữa lượt vào: dòng chưa vào không bật sáng, dòng đã vào ra như thường")
    func interrupted() {
        let rise = TextMotion(kind: .rise)
        let run = TextMotionRun(
            motion: rise, hasOutgoing: true, interrupted: TextMotionRun.Entry(motion: rise, elapsed: 0.1))
        #expect(run.outgoing(line: 3, lines: 4, elapsed: 0).opacity == 0)
        let lead = run.outgoing(line: 0, lines: 4, elapsed: 0).opacity
        #expect(abs(lead - TextMotionPose.pose(rise, line: 0, elapsed: 0.1).opacity) < 1e-9)
        let settled = TextMotionRun(
            motion: rise, hasOutgoing: true, interrupted: TextMotionRun.Entry(motion: rise, elapsed: 9))
        #expect(settled.outgoing(line: 3, lines: 4, elapsed: 0).isSettled)
    }

    @Test("Bấm nhanh dưới 0,25 giây thì nhảy cuối")
    func burst() {
        #expect(!TextMotionBurst.shouldSnap(previous: nil, now: 10))
        #expect(TextMotionBurst.shouldSnap(previous: 10, now: 10.2))
        #expect(!TextMotionBurst.shouldSnap(previous: 10, now: 10.25))
        #expect(!TextMotionBurst.shouldSnap(previous: 10, now: 9))
        #expect(!TextMotionBurst.shouldSnap(previous: .nan, now: 10))
    }
}

@Suite("Hiệu ứng chữ: tách dòng từ ảnh chữ")
struct TextLineBandsTests {
    /// Dựng mảng mực theo các đoạn `[start, end]` (gồm cả hai đầu) trên `height` hàng.
    static func ink(_ runs: [(Int, Int)], height: Int, value: UInt8 = 255) -> [UInt8] {
        var rows = [UInt8](repeating: 0, count: height)
        for (start, end) in runs {
            for y in start...end { rows[y] = value }
        }
        return rows
    }

    @Test("Không mực: không dòng; một dòng: một dải")
    func emptyAndSingle() {
        #expect(TextLineBands.detect(rowInk: [], lineHeight: 80).isEmpty)
        #expect(TextLineBands.detect(rowInk: [UInt8](repeating: 5, count: 200), lineHeight: 80).isEmpty)
        #expect(TextLineBands.detect(rowInk: Self.ink([(20, 90)], height: 200), lineHeight: 80) == [20...90])
    }

    @Test("Bốn dòng cách nhau rõ thành bốn dải")
    func fourLines() {
        let rows = Self.ink([(10, 70), (100, 160), (190, 250), (280, 340)], height: 400)
        #expect(TextLineBands.detect(rowInk: rows, lineHeight: 90) == [10...70, 100...160, 190...250, 280...340])
    }

    @Test("Dấu tiếng Việt tách khỏi thân chữ không thành dòng riêng")
    func diacritics() {
        // Khe 3 hàng (< 6% của 90) bị bỏ qua; dấu mũ mảnh cách 8 hàng thì gộp vì quá mảnh.
        let rows = Self.ink([(10, 14), (18, 70), (78, 82), (91, 150)], height: 200)
        let bands = TextLineBands.detect(rowInk: rows, lineHeight: 90)
        #expect(bands == [10...70, 78...150] || bands == [10...82, 91...150])
        #expect(bands.count == 2)
    }

    @Test("Song ngữ: khe giữa lời chính và lời dịch tách thành hai nhóm dòng")
    func bilingual() {
        let rows = Self.ink([(0, 50), (70, 120), (200, 240), (255, 295)], height: 320)
        #expect(TextLineBands.detect(rowInk: rows, lineHeight: 70).count == 4)
    }

    @Test("Quá 12 dòng thì gộp còn 12, giữ thứ tự và phủ đủ mực")
    func cap() {
        let runs = (0..<20).map { ($0 * 30, $0 * 30 + 20) }
        let bands = TextLineBands.detect(rowInk: Self.ink(runs, height: 620), lineHeight: 30)
        #expect(bands.count == TextLineBands.maxBands)
        #expect(bands.first?.lowerBound == 0 && bands.last?.upperBound == 590)
        for index in 1..<bands.count {
            #expect(bands[index].lowerBound > bands[index - 1].upperBound)
        }
    }

    @Test("Mực mờ dưới ngưỡng không tính; chiều cao dòng hỏng vẫn chạy")
    func thresholdAndBadHeight() {
        let rows = Self.ink([(10, 40)], height: 60, value: 8)
        #expect(TextLineBands.detect(rowInk: rows, lineHeight: 30).isEmpty)
        let lines = Self.ink([(0, 10), (20, 30)], height: 40)
        #expect(TextLineBands.detect(rowInk: lines, lineHeight: .nan).count == 2)
        #expect(TextLineBands.detect(rowInk: lines, lineHeight: -5).count == 2)
    }
}

@MainActor @Suite("Hiệu ứng chữ: cảnh")
struct TextMotionSceneTests {
    @Test("Lớp Trang chiếu mang hiệu ứng của mẫu; mẫu không có thì không")
    func slideLayerCarriesMotion() throws {
        let harness = ResolverHarness()
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.layer(.slide)?.textMotion == nil)

        var theme = harness.library.theme
        theme.textMotion = TextMotion(kind: .focus, pace: .quick)
        harness.library.provider.themes[theme.id] = theme
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 1))
        #expect(harness.layer(.slide)?.textMotion == TextMotion(kind: .focus, pace: .quick))
        // Lớp khác không mang.
        for layer in harness.program.layers where layer.kind != .slide {
            #expect(layer.textMotion == nil)
        }
        // Màn hình nhắc không chạy hiệu ứng.
        for layer in harness.stage.layers {
            #expect(layer.textMotion == nil)
        }
    }

    @Test("Ghi đè cả buổi: Tắt bỏ hiệu ứng của mẫu, một kiểu cố định áp cả khi mẫu không có")
    func override() {
        let harness = ResolverHarness()
        var theme = harness.library.theme
        theme.textMotion = TextMotion(kind: .focus)
        harness.library.provider.themes[theme.id] = theme
        harness.library.provider.textMotionChoice = .off
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        #expect(harness.layer(.slide)?.textMotion == nil)

        theme.textMotion = nil
        harness.library.provider.themes[theme.id] = theme
        harness.library.provider.textMotionChoice = .fixed(TextMotion(kind: .sweep))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 1))
        #expect(harness.layer(.slide)?.textMotion == TextMotion(kind: .sweep))
    }

    @Test("Bố cục nhiều vùng: vùng trang chiếu cũng mang hiệu ứng")
    func lookRegion() throws {
        let harness = ResolverHarness()
        var theme = harness.library.theme
        theme.textMotion = TextMotion(kind: .rise)
        harness.library.provider.themes[theme.id] = theme
        harness.controller.send(.setLook(.program, lookID: OutputLook.BuiltIn.personOverSlide.id))
        harness.controller.send(.goLive(harness.library.songSource, slideIndex: 0))
        let slide = try #require(harness.layer(.slide))
        #expect(slide.textMotion == TextMotion(kind: .rise))
    }
}
