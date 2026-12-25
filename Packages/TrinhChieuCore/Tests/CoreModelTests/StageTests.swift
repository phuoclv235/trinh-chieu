import Foundation
import Testing

@testable import CoreModel

// Sân khấu Zoom (TZ.10): bố cục, trạng thái, chuyển động. Bất biến chính: không hai khung nào chồng lấn (trừ khung tiêu
// điểm đi trên cùng), không ô đích nào ra ngoài vùng được giao (vùng xem chính, nên không vào phần khuất của LED).

private func person(_ id: UInt32, _ name: String? = nil, video: Bool = true, talking: Bool = false)
    -> ZoomParticipant
{
    ZoomParticipant(id: id, displayName: name ?? "Người \(id)", hasVideo: video, isTalking: talking)
}

private func tiles(_ ids: [UInt32]) -> [StageTileID] {
    ids.map { StageTileID.participant($0) }
}

private func roster(_ count: Int, from first: UInt32 = 1) -> ZoomRoster {
    ZoomRoster(participants: (0..<UInt32(count)).map { person(first + $0) })
}

private func state(_ count: Int, layout: StageLayoutKind = .grid, speaker: UInt32? = nil) -> StageState {
    var stage = StageState(layout: layout)
    stage.update(roster: roster(count), speaker: speaker)
    return stage
}

private func overlaps(_ lhs: PixelRect, _ rhs: PixelRect, tolerance: Double = 1e-6) -> Bool {
    lhs.x < rhs.maxX - tolerance && rhs.x < lhs.maxX - tolerance && lhs.y < rhs.maxY - tolerance
        && rhs.y < lhs.maxY - tolerance
}

private func contains(_ area: PixelRect, _ rect: PixelRect, tolerance: Double = 1e-6) -> Bool {
    rect.x >= area.x - tolerance && rect.y >= area.y - tolerance && rect.maxX <= area.maxX + tolerance
        && rect.maxY <= area.maxY + tolerance
}

/// Khoảng cách giữa hai ô không giao nhau (theo trục tách được); âm khi giao nhau.
private func separation(_ lhs: PixelRect, _ rhs: PixelRect) -> Double {
    let horizontal = max(rhs.x - lhs.maxX, lhs.x - rhs.maxX)
    let vertical = max(rhs.y - lhs.maxY, lhs.y - rhs.maxY)
    return max(horizontal, vertical)
}

private func seconds(_ value: Double) -> Duration {
    .seconds(value)
}

/// Vùng xem chính trên mặt dựng Sân khấu: 1920 × 900 là vùng 3840 × 1800 của LED 4K (đã bỏ 1/6 khuất) dựng ở nửa cỡ.
private let areas: [PixelRect] = [
    PixelRect(x: 0, y: 0, width: 1920, height: 900),
    PixelRect(x: 0, y: 0, width: 1920, height: 1080),
    PixelRect(x: 0, y: 0, width: 3840, height: 1800),
    PixelRect(x: 40, y: 20, width: 1280, height: 720),
    PixelRect(x: 0, y: 0, width: 900, height: 1000),
    PixelRect(x: 0, y: 0, width: 640, height: 160),
]

/// Kiểm một lần giải: trong vùng, không chồng (kể cả khi người nói phóng cỡ lớn nhất), Lưới không quá số ô một
/// trang.
private func frameProblem(_ frame: StageFrame, _ parameters: StageLayoutParameters) -> String? {
    let ids = frame.targets.map(\.id)
    if Set(ids).count != ids.count {
        return "trùng khung \(ids)"
    }
    if frame.layout == .grid, frame.targets.filter({ $0.role == .grid }).count > parameters.maxGridTiles {
        return "lưới \(frame.targets.count) ô"
    }
    for target in frame.targets {
        if !contains(frame.area, target.rect) {
            return "\(target.id) ra ngoài vùng \(target.rect)"
        }
        if !(target.rect.width > 0 && target.rect.height > 0) {
            return "\(target.id) rỗng"
        }
    }
    // Chỉ khung người nói phóng (một khung mỗi lúc), nên chỉ khung được nhấn mới tính cỡ phóng lớn nhất.
    let grown = frame.targets.map { $0.rect.scaled(by: $0.emphasis > 0 ? parameters.speakerScale : 1) }
    for left in grown.indices {
        for right in grown.indices where right > left && overlaps(grown[left], grown[right]) {
            return "\(frame.targets[left].id) chồng \(frame.targets[right].id) (\(frame.layout))"
        }
    }
    return nil
}

/// Kiểm một lát cắt của chuyển động: số hữu hạn, độ mờ trong 0...1, không hai khung thường nào chồng nhau.
private func visualsProblem(_ visuals: [StageVisual]) -> String? {
    for visual in visuals {
        let numbers = [
            visual.rect.x, visual.rect.y, visual.rect.width, visual.rect.height, visual.opacity, visual.brightness,
            visual.emphasis,
        ]
        if numbers.contains(where: { !$0.isFinite }) {
            return "\(visual.id) có số không hữu hạn"
        }
        if visual.opacity < 0 || visual.opacity > 1 + 1e-9 {
            return "\(visual.id) độ mờ \(visual.opacity)"
        }
    }
    let regular = visuals.filter { !$0.isFocus }
    for left in regular.indices {
        for right in regular.indices where right > left && overlaps(regular[left].rect, regular[right].rect) {
            return "\(regular[left].id) chồng \(regular[right].id): \(regular[left].rect) \(regular[right].rect)"
        }
    }
    return nil
}

/// Đứng yên ở cuối: đúng các ô đích, rõ hẳn, đúng độ nhấn.
private func settledProblem(_ transition: StageTransition, _ parameters: StageLayoutParameters) -> String? {
    let visuals = transition.sample(at: transition.end)
    let frame = transition.frame
    if visuals.count != frame.targets.count {
        return "cuối chuyển có \(visuals.count) khung, cần \(frame.targets.count)"
    }
    for target in frame.targets {
        guard let visual = visuals.first(where: { $0.id == target.id }) else {
            return "cuối chuyển thiếu \(target.id)"
        }
        let expected = target.rect.scaled(by: 1 + (parameters.speakerScale - 1) * target.emphasis)
        if !visual.rect.isClose(to: expected, tolerance: 1e-6) || abs(visual.opacity - 1) > 1e-9
            || abs(visual.brightness - target.brightness) > 1e-9
        {
            return "cuối chuyển \(target.id) lệch: \(visual.rect) cần \(expected), mờ \(visual.opacity)"
        }
    }
    return nil
}

@Suite("Sân khấu Zoom (TZ.10): bố cục")
struct StageLayoutTests {
    @Test("1 đến 49 người, mọi bố cục, mọi cạnh dải, mọi vùng: trong vùng, không chồng, lưới tối đa 25 ô")
    func everyLayoutStaysInsideWithoutOverlap() {
        let parameters = StageLayoutParameters(speakerScale: 1.08)
        for area in areas {
            for count in 1...49 {
                for layout in StageLayoutKind.allCases {
                    for edge in StageStripEdge.allCases {
                        var stage = state(count, layout: layout, speaker: UInt32(count))
                        stage.stripEdge = edge
                        stage.spotlight(.participant(1))
                        stage.layout = layout
                        let frame = StageLayoutSolver.solve(stage, in: area, parameters: parameters)
                        let problem = frameProblem(frame, parameters)
                        #expect(problem == nil, "\(count) người, \(layout), \(edge), \(area): \(problem ?? "")")
                        #expect(!frame.targets.isEmpty)
                    }
                }
            }
        }
    }

    @Test("Lưới 25 ô trong vùng xem chính 3840 × 1800: 5 × 5, ô 16:9 cao không quá 360, khe hở ≥ 5% bề rộng ô")
    func grid25InViewingArea() throws {
        let area = PixelRect(x: 0, y: 0, width: 3840, height: 1800)
        let frame = StageLayoutSolver.solve(state(25), in: area)
        #expect(frame.targets.count == 25)
        let rects = frame.targets.map(\.rect)
        #expect(Set(rects.map { ($0.y * 1000).rounded() }).count == 5)
        let first = try #require(rects.first)
        #expect(first.height <= 360 + 1e-9)
        #expect(abs(first.width / first.height - 16.0 / 9.0) < 1e-9)
        #expect(separation(rects[0], rects[1]) >= 0.05 * first.width - 1e-9)
        // Không ô nào xuống quá vùng: mép dưới của lưới còn cách đáy vùng ít nhất một khe hở.
        #expect(rects.map(\.maxY).max() ?? 0 <= area.maxY - 0.05 * first.width + 1e-6)
    }

    @Test("Hàng cuối thiếu thì canh giữa; cả khối canh giữa")
    func lastRowCentered() {
        let area = PixelRect(x: 0, y: 0, width: 1920, height: 1080)
        let frame = StageLayoutSolver.solve(state(5), in: area)
        let rows = Dictionary(grouping: frame.targets.map(\.rect)) { ($0.y * 1000).rounded() }
        #expect(rows.count == 2)
        for row in rows.values {
            let left = row.map(\.x).min() ?? 0
            let right = row.map(\.maxX).max() ?? 0
            #expect(abs((left + right) / 2 - area.width / 2) < 1e-6)
        }
    }

    @Test("Quá 25 người thì chia trang; người nói ở trang khác được kéo vào ô cuối của trang đang hiện")
    func gridPages() {
        var stage = state(30)
        stage.showGridPage(1)
        let area = areas[0]
        var frame = StageLayoutSolver.solve(stage, in: area)
        #expect(frame.gridPage == StagePageInfo(index: 1, count: 2))
        #expect(frame.targets.map(\.id) == tiles(Array(26...30)))

        stage.update(roster: roster(30), speaker: 3)
        frame = StageLayoutSolver.solve(stage, in: area)
        #expect(frame.targets.last?.id == .participant(3))
        #expect(frame.targets.count == 5)
        #expect(frame.target(for: .participant(3))?.emphasis == 1)

        stage.pullsSpeakerIntoView = false
        frame = StageLayoutSolver.solve(stage, in: area)
        #expect(frame.target(for: .participant(3)) == nil)

        stage.showGridPage(9)
        #expect(StageLayoutSolver.solve(stage, in: area).gridPage.index == 1)
    }

    @Test("Người nói trong Lưới được nhấn, khung khác tối còn 82%; một người thì không nhấn; tắt được")
    func speakerEmphasis() {
        let area = areas[1]
        var frame = StageLayoutSolver.solve(state(4, speaker: 2), in: area)
        #expect(frame.target(for: .participant(2))?.emphasis == 1)
        #expect(frame.target(for: .participant(1))?.brightness == 0.82)
        #expect(frame.target(for: .participant(2))?.brightness == 1)

        frame = StageLayoutSolver.solve(state(1, speaker: 1), in: area)
        #expect(frame.targets.first?.emphasis == 0)

        frame = StageLayoutSolver.solve(
            state(4, speaker: 2), in: area, parameters: StageLayoutParameters(emphasizesSpeaker: false))
        #expect(frame.targets.allSatisfy { $0.emphasis == 0 && $0.brightness == 1 })
    }

    @Test("Bấm tiêu điểm: sang Tiêu điểm kèm dải, người được chọn lớn, dải nằm ở cạnh dưới của vùng xem chính")
    func spotlightStripAtBottomOfViewingArea() throws {
        var stage = state(10)
        stage.spotlight(.participant(4))
        #expect(stage.layout == .spotlightStrip)
        let area = PixelRect(x: 0, y: 0, width: 1920, height: 900)
        let frame = StageLayoutSolver.solve(stage, in: area)
        let main = try #require(frame.target(for: .participant(4)))
        #expect(main.role == .main)
        // Dải 1920 × 180: khung 16:9 cao khoảng 153, vừa 6 khung; 3 người còn lại ở trang sau của dải.
        let strip = frame.targets.filter { $0.role == .strip }
        #expect(strip.count == 6)
        #expect(frame.stripPage == StagePageInfo(index: 0, count: 2))
        #expect(strip.allSatisfy { $0.rect.y > main.rect.maxY && $0.rect.maxY <= area.maxY })
        // Dải giữ thứ tự trái sang phải của lưới.
        let order = strip.sorted { $0.rect.x < $1.rect.x }.map(\.id)
        #expect(order == tiles([1, 2, 3, 5, 6, 7]))

        stage.clearSpotlight()
        #expect(stage.layout == .grid && stage.spotlit.isEmpty)
    }

    @Test("Dải dài hơn bề rộng thì chia trang; người nói tự vào tầm nhìn")
    func stripPages() {
        var stage = state(40)
        stage.spotlight(.participant(1))
        let area = areas[0]
        var frame = StageLayoutSolver.solve(stage, in: area)
        let capacity = frame.targets.filter { $0.role == .strip }.count
        #expect(capacity > 0 && capacity < 39)
        #expect(frame.stripPage.count == (39 + capacity - 1) / capacity)

        stage.update(roster: roster(40), speaker: 40)
        frame = StageLayoutSolver.solve(stage, in: area)
        #expect(frame.target(for: .participant(40))?.role == .strip)
        #expect(frame.stripPage.index == frame.stripPage.count - 1)
    }

    @Test("Bố cục thiếu người thì lùi: không màn chia sẻ thì về Lưới; Cạnh nhau tự lấp đủ hai người")
    func fallbacks() {
        let area = areas[1]
        var frame = StageLayoutSolver.solve(state(6, layout: .shareWithSpeaker), in: area)
        #expect(frame.layout == .grid && frame.targets.count == 6)

        frame = StageLayoutSolver.solve(state(6, layout: .sideBySide, speaker: 5), in: area)
        #expect(frame.targets.map(\.id) == [.participant(5), .participant(1)])

        var stage = StageState(layout: .shareWithSpeaker)
        stage.update(
            roster: ZoomRoster(
                participants: [person(1), person(2, talking: true)], shares: [ZoomShareSource(id: 9, ownerID: 1)]),
            speaker: 2)
        frame = StageLayoutSolver.solve(stage, in: area)
        #expect(Set(frame.targets.map(\.id)) == [.share(9), .participant(2)])
        #expect(frame.target(for: .share(9))?.rect.width ?? 0 > frame.target(for: .participant(2))?.rect.width ?? 0)
        #expect(stage.members[.share(9)]?.name == "Người 1")
    }

    @Test("Vùng sai (rỗng, âm, không hữu hạn) không sập, không có ô")
    func invalidArea() {
        for area in [
            PixelRect.zero, PixelRect(x: 0, y: 0, width: -5, height: 100),
            PixelRect(x: .nan, y: 0, width: 100, height: 100), PixelRect(x: 0, y: 0, width: .infinity, height: 9),
        ] {
            #expect(StageLayoutSolver.solve(state(5), in: area).targets.isEmpty)
        }
        #expect(StageLayoutSolver.solve(StageState(), in: areas[0]).targets.isEmpty)
    }

    @Test("Nhu cầu luồng: lưới 25 ô trên mặt dựng 1920 × 900 xin 180p ở Cầu nối lưới; tiêu điểm xin 720p ở Chính")
    func streamDemands() {
        let area = PixelRect(x: 0, y: 0, width: 1920, height: 900)
        let grid = StageLayoutSolver.solve(state(25), in: area).streamDemands()
        #expect(grid.count == 25)
        #expect(grid.allSatisfy { $0.resolution == .p180 && $0.placement == .grid })

        var stage = state(25)
        stage.spotlight(.participant(7))
        let demands = StageLayoutSolver.solve(stage, in: area).streamDemands()
        #expect(demands.first?.target == .participant(7))
        #expect(demands.first?.resolution == .p720 && demands.first?.placement == .prominent)
        #expect(demands.dropFirst().allSatisfy { $0.placement == .grid && $0.resolution <= .p180 })

        stage.showGridPage(0)
        #expect(StageLayoutSolver.solve(state(30), in: area).streamDemands().count == 25)
    }

    @Test("Hàng thẻ tên mặc định: lưới cho người bật camera, hàng thẻ tên ở mép dưới vùng, không xin luồng hình")
    func nameRow() {
        let parameters = StageLayoutParameters.standard
        for area in areas {
            for count in [3, 5, 13, 30] {
                var stage = StageState()
                let people = (1...UInt32(count)).map { person($0, video: $0 % 3 != 0) }
                stage.update(roster: ZoomRoster(participants: people), speaker: 3)
                let frame = StageLayoutSolver.solve(stage, in: area, parameters: parameters)
                #expect(frameProblem(frame, parameters) == nil, "\(count) người trong \(area)")
                let cards = frame.targets.filter { $0.role == .nameCard }
                #expect(!cards.isEmpty)
                #expect(cards.allSatisfy { stage.isCameraOff($0.id) })
                #expect(frame.targets.filter { $0.role == .grid }.allSatisfy { !stage.isCameraOff($0.id) })
                let bandTop = area.y + area.height * (1 - parameters.nameRowFraction)
                #expect(cards.allSatisfy { $0.rect.y >= bandTop - 1e-6 })
                #expect(frame.targets.filter { $0.role == .grid }.allSatisfy { $0.rect.maxY <= bandTop + 1e-6 })
                // Người nói tắt camera: thẻ của họ ở trang đang hiện và được nhấn viền.
                #expect(cards.contains { $0.id == .participant(3) && $0.emphasis == 1 })
                let demanded = Set(frame.streamDemands().map(\.target))
                #expect(cards.allSatisfy { !demanded.contains($0.id) })
            }
        }

        // Ai cũng tắt camera (hay không ai tắt) thì về Lưới thường.
        var allOff = StageState()
        let dark = ZoomRoster(participants: [person(1, video: false), person(2, video: false)])
        allOff.update(roster: dark, speaker: nil)
        let area = PixelRect(x: 0, y: 0, width: 1920, height: 900)
        #expect(StageLayoutSolver.solve(allOff, in: area).targets.allSatisfy { $0.role == .grid })
        var allOn = StageState()
        allOn.update(roster: roster(4), speaker: nil)
        #expect(StageLayoutSolver.solve(allOn, in: area).targets.allSatisfy { $0.role == .grid })
    }

    @Test("Ẩn người tắt camera thắng hàng thẻ tên: người tắt camera không còn trên Sân khấu")
    func hideBeatsNameRow() {
        var stage = StageState(hidesNoVideo: true)
        stage.update(roster: ZoomRoster(participants: [person(1), person(2, video: false)]), speaker: nil)
        let frame = StageLayoutSolver.solve(stage, in: PixelRect(x: 0, y: 0, width: 1920, height: 900))
        #expect(frame.targets.map(\.id) == [.participant(1)])
    }

    @Test("Trong lưới: Lưới đủ mọi người như cũ; lựa chọn lưu cùng Bố cục sân khấu, tệp cũ đọc thành Hàng dưới")
    func fullGridOptionAndPreset() throws {
        let area = PixelRect(x: 0, y: 0, width: 1920, height: 900)
        var director = StageDirector(area: area)
        #expect(director.state.rowsNoVideo)
        director.update(
            roster: ZoomRoster(participants: [person(1), person(2, video: false), person(3)]), speaker: nil, at: .zero)
        #expect(director.frame.targets.contains { $0.role == .nameCard })
        director.perform(.setRowsNoVideo(false), at: .zero)
        #expect(director.frame.targets.allSatisfy { $0.role == .grid } && director.frame.targets.count == 3)

        let preset = director.state.preset(name: "Đủ mọi người")
        #expect(!preset.rowsNoVideo)
        let decoded = try JSONDecoder().decode(StagePreset.self, from: try JSONEncoder().encode(preset))
        #expect(!decoded.rowsNoVideo)
        let fresh = try JSONEncoder().encode(StageState().preset(name: "Mặc định"))
        #expect(!String(decoding: fresh, as: UTF8.self).contains("rowsNoVideo"))
        #expect(try JSONDecoder().decode(StagePreset.self, from: fresh).rowsNoVideo)
    }

    @Test("Con số ngoài khoảng được kẹp lại")
    func parameterClamps() {
        let parameters = StageLayoutParameters(
            maxGridTiles: 99, gapFraction: 0.001, speakerScale: 3, othersBrightness: .nan)
        #expect(parameters.maxGridTiles == 25)
        #expect(parameters.gapFraction == 0.05)
        #expect(parameters.speakerScale == 1.08)
        #expect(parameters.othersBrightness == 0.82)
        let timing = StageTiming(leaveSeconds: -1, enterScale: 0.2, gatherDrift: .infinity)
        #expect(timing.leaveSeconds == 0 && timing.enterScale == 0.9 && timing.gatherDrift == 0.06)
    }
}

@Suite("Sân khấu Zoom (TZ.10): trạng thái")
struct StageStateTests {
    @Test("Người rời phòng rồi vào lại (mã mới, cùng tên) về đúng chỗ cũ, vẫn ẩn nếu đã ẩn")
    func rememberByName() {
        var stage = state(5)
        stage.setHidden(.participant(3), true)
        stage.update(roster: ZoomRoster(participants: [1, 2, 4, 5].map { person($0) }), speaker: nil)
        #expect(stage.order == tiles([1, 2, 4, 5]))
        let back = ZoomRoster(participants: [1, 2, 4, 5].map { person($0) } + [person(77, "Người 3")])
        stage.update(roster: back, speaker: nil)
        #expect(stage.order == tiles([1, 2, 77, 4, 5]))
        #expect(stage.hidden == [.participant(77)])
        #expect(!stage.visibleTiles.contains(.participant(77)))
    }

    @Test("L3: hai người rớt cùng lúc rồi vào lại (thứ tự Cầu nối báo bất kỳ) về đúng thứ tự đã sắp")
    func twoRejoinKeepOrder() {
        var stage = state(6)
        stage.move(.participant(6), to: 1)
        #expect(stage.order == tiles([1, 6, 2, 3, 4, 5]))
        stage.update(roster: ZoomRoster(participants: [1, 2, 4, 5].map { person($0) }), speaker: nil)
        #expect(stage.order == tiles([1, 2, 4, 5]))
        let back = ZoomRoster(
            participants: [1, 2, 4, 5].map { person($0) } + [person(83, "Người 3"), person(86, "Người 6")])
        stage.update(roster: back, speaker: nil)
        #expect(stage.order == tiles([1, 86, 2, 83, 4, 5]))
    }

    @Test("Khoá sân khấu: người mới không hiện, người rời giữ chỗ; mở khoá thì cập nhật")
    func lockFreezesLayout() {
        var stage = state(4)
        stage.lock()
        let newcomer = ZoomRoster(participants: [1, 2, 4].map { person($0) } + [person(9, "Khách")])
        stage.update(roster: newcomer, speaker: nil)
        #expect(stage.visibleTiles == tiles([1, 2, 3, 4]))
        #expect(stage.members[.participant(3)]?.hasLeft == true)

        stage.unlock()
        #expect(stage.visibleTiles == tiles([1, 2, 4, 9]))
        #expect(stage.members[.participant(3)] == nil)
    }

    @Test("Khoá: người vào lại cùng tên nhận lại chỗ đang giữ; thao tác của người trực vẫn có hiệu lực")
    func lockRejoinAndOperatorActions() {
        var stage = state(3)
        stage.lock()
        stage.update(roster: ZoomRoster(participants: [person(1), person(3)]), speaker: nil)
        stage.update(roster: ZoomRoster(participants: [person(1), person(3), person(50, "Người 2")]), speaker: nil)
        #expect(stage.visibleTiles == tiles([1, 50, 3]))
        #expect(stage.members[.participant(50)]?.hasLeft == false)

        stage.setHidden(.participant(1), true)
        #expect(stage.visibleTiles == tiles([50, 3]))
        stage.move(.participant(3), to: 0)
        #expect(stage.visibleTiles == tiles([3, 50]))
    }

    @Test("Ẩn người tắt camera: không áp cho màn chia sẻ và người được tiêu điểm")
    func hidesNoVideo() {
        var stage = StageState(hidesNoVideo: true)
        stage.update(
            roster: ZoomRoster(
                participants: [person(1), person(2, video: false), person(3, video: false)],
                shares: [ZoomShareSource(id: 8, ownerID: 2)]),
            speaker: nil)
        #expect(stage.visibleTiles == [.participant(1), .share(8)])
        stage.spotlight(.participant(3))
        #expect(stage.visibleTiles.contains(.participant(3)))
    }

    @Test("Tự theo người nói ở bố cục Tiêu điểm; không bao giờ đưa Cầu nối của Hệ thống lên Sân khấu")
    func followsSpeakerAndExcludesBridges() {
        var stage = StageState(layout: .spotlight, followsSpeaker: true)
        let people = [person(1), person(2), ZoomParticipant(id: 3, displayName: "Oneway Studio", isSelf: true)]
        let withBridge = ZoomRoster(participants: people + [person(4, "Oneway Studio 2")])
        stage.update(roster: withBridge, speaker: 2, excluded: [4])
        #expect(stage.order == [.participant(1), .participant(2)])
        #expect(stage.spotlit == [.participant(2)])
        stage.update(roster: ZoomRoster(participants: people), speaker: 3)
        #expect(stage.speaker == nil)
    }

    @Test("Tự theo người nói: người đã bị ẩn, người chờ khi Sân khấu khoá không tự lên (N7)")
    func followingRespectsHiddenAndLock() {
        var stage = StageState(layout: .spotlight, followsSpeaker: true)
        stage.update(roster: roster(3), speaker: 1)
        #expect(stage.spotlit == [.participant(1)])
        stage.setHidden(.participant(2), true)
        stage.update(roster: roster(3), speaker: 2)
        #expect(stage.hidden.contains(.participant(2)))
        #expect(stage.spotlit == [.participant(1)])

        stage.lock()
        stage.update(roster: roster(4), speaker: 4)
        #expect(stage.spotlit == [.participant(1)])
        stage.unlock()
        stage.update(roster: roster(4), speaker: 4)
        #expect(stage.spotlit == [.participant(4)])
    }

    @Test("Tiêu điểm nhiều người tối đa 4; ẩn người đang tiêu điểm thì bỏ khỏi tiêu điểm")
    func toggleSpotlight() {
        var stage = state(6)
        for id in 1...6 {
            stage.toggleSpotlight(.participant(UInt32(id)))
        }
        #expect(stage.spotlit == tiles([3, 4, 5, 6]))
        stage.setHidden(.participant(4), true)
        #expect(stage.spotlit == tiles([3, 5, 6]))
        stage.toggleSpotlight(.participant(5))
        #expect(stage.spotlit == tiles([3, 6]))
        stage.spotlight(.participant(99))
        #expect(stage.spotlit == tiles([3, 6]))
    }
}

@Suite("Sân khấu Zoom (TZ.10): chuyển động")
struct StageTransitionTests {
    private let area = PixelRect(x: 0, y: 0, width: 1920, height: 900)

    @Test("Tụ lại: trôi từ ngoài vào theo tia từ tâm, khe hở không bao giờ nhỏ hơn khe hở đích, mờ rõ dần")
    func gatherKeepsGaps() {
        for count in [1, 2, 5, 9, 16, 25] {
            let frame = StageLayoutSolver.solve(state(count, speaker: 1), in: area)
            let transition = StageTransition.make(from: nil, to: frame, at: seconds(10))
            #expect(transition.end == seconds(10) + seconds(0.45))
            let final = transition.sample(at: transition.end)
            for step in 0...60 {
                let visuals = transition.sample(at: seconds(10 + 0.45 * Double(step) / 60))
                for left in visuals.indices {
                    for right in visuals.indices where right > left {
                        let now = separation(visuals[left].rect, visuals[right].rect)
                        let target = separation(final[left].rect, final[right].rect)
                        #expect(now >= target - 1e-6, "\(count) người, bước \(step)")
                    }
                }
            }
            let start = transition.sample(at: seconds(10))
            #expect(start.isEmpty, "lúc bắt đầu mọi khung còn trong suốt")
            if count > 1 {
                let corner = transition.sample(at: seconds(10.05)).first
                let goal = frame.targets.first?.rect
                #expect((corner?.rect.x ?? 0) < (goal?.x ?? 0), "khung góc trái trên đến từ phía ngoài")
            }
        }
    }

    @Test("Nhịp Cắt ngay: đứng yên ở đích ngay lập tức")
    func cutIsInstant() {
        let first = StageTransition(resting: StageLayoutSolver.solve(state(4), in: area))
        var stage = state(4)
        stage.spotlight(.participant(2))
        let frame = StageLayoutSolver.solve(stage, in: area)
        let transition = StageTransition.make(
            from: first, to: frame, at: seconds(1), timing: StageTiming(pace: .cut))
        #expect(transition.end == seconds(1))
        #expect(transition.isSettled(at: seconds(1)))
        #expect(settledProblem(transition, .standard) == nil)
    }

    @Test("Tiêu điểm: khung được chọn lớn dần từ đúng ô của nó, đi trên cùng; bỏ tiêu điểm thì về đúng ô cũ")
    func spotlightGrowsFromItsCell() throws {
        var stage = state(9)
        let gridFrame = StageLayoutSolver.solve(stage, in: area)
        let resting = StageTransition(resting: gridFrame, at: seconds(0))
        stage.spotlight(.participant(5))
        let spotFrame = StageLayoutSolver.solve(stage, in: area)
        let toSpot = StageTransition.make(from: resting, to: spotFrame, at: seconds(1))
        let cell = try #require(gridFrame.target(for: .participant(5))).rect
        let atStart = try #require(toSpot.sample(at: seconds(1)).first { $0.id == .participant(5) })
        #expect(atStart.rect.isClose(to: cell, tolerance: 1e-6))
        let middle = toSpot.sample(at: seconds(1.2))
        #expect(middle.last?.id == .participant(5) && middle.last?.isFocus == true)
        #expect(visualsProblem(middle) == nil)

        stage.clearSpotlight()
        let back = StageTransition.make(from: toSpot, to: StageLayoutSolver.solve(stage, in: area), at: toSpot.end)
        let returned = try #require(back.sample(at: back.end).first { $0.id == .participant(5) })
        #expect(returned.rect.isClose(to: cell, tolerance: 1e-6))
    }

    @Test("Lướt trang: trang mới trôi vào từ bên phải, trang cũ trôi ra và mờ dần, không chồng nhau")
    func pageTurnSlides() {
        var stage = state(30)
        let resting = StageTransition(resting: StageLayoutSolver.solve(stage, in: area))
        stage.showGridPage(1)
        let frame = StageLayoutSolver.solve(stage, in: area)
        let turn = StageTransition.make(from: resting, to: frame, at: seconds(2))
        #expect(turn.end == seconds(2.5))
        let start = turn.sample(at: seconds(2))
        let incoming = start.filter { visual in frame.targets.contains { $0.id == visual.id } && visual.rect.x >= 1920 }
        #expect(incoming.count == frame.targets.count)
        for step in 0...60 {
            #expect(visualsProblem(turn.sample(at: seconds(2 + 0.5 * Double(step) / 60))) == nil)
        }
        #expect(settledProblem(turn, .standard) == nil)
    }

    @Test("Hai khung đổi chỗ cho nhau thì không trôi qua nhau mà mờ chéo tại chỗ")
    func swapCrossfades() {
        var stage = state(2)
        let resting = StageTransition(resting: StageLayoutSolver.solve(stage, in: area))
        stage.move(.participant(2), to: 0)
        let swap = StageTransition.make(from: resting, to: StageLayoutSolver.solve(stage, in: area), at: seconds(0))
        for step in 0...60 {
            let visuals = swap.sample(at: seconds(0.45 * Double(step) / 60))
            #expect(visualsProblem(visuals) == nil)
            #expect(visuals.count <= 2)
        }
        #expect(settledProblem(swap, .standard) == nil)
    }

    @Test("Đang chuyển mà có lệnh mới: chuyển hướng từ đúng chỗ đang hiện, không giật")
    func retargetIsContinuous() {
        var stage = state(12)
        let gather = StageTransition.make(from: nil, to: StageLayoutSolver.solve(stage, in: area), at: seconds(0))
        stage.spotlight(.participant(6))
        let midway = seconds(0.2)
        let before = gather.sample(at: midway)
        let next = StageTransition.make(from: gather, to: StageLayoutSolver.solve(stage, in: area), at: midway)
        #expect(continuityProblem(before, next.sample(at: midway)) == nil)
        #expect(settledProblem(next, .standard) == nil)
    }

    @Test("Người nói đổi: nhấn vào 0,3 giây, nhả 0,6 giây, không dời ô")
    func emphasisTiming() throws {
        let first = StageTransition(resting: StageLayoutSolver.solve(state(4, speaker: 1), in: area))
        let speakerChanged = StageLayoutSolver.solve(state(4, speaker: 2), in: area)
        let change = StageTransition.make(from: first, to: speakerChanged, at: .zero)
        #expect(change.end == seconds(0.6))
        let early = change.sample(at: seconds(0.3))
        let newSpeaker = try #require(early.first { $0.id == .participant(2) })
        let oldSpeaker = try #require(early.first { $0.id == .participant(1) })
        #expect(abs(newSpeaker.emphasis - 1) < 1e-9)
        #expect(oldSpeaker.emphasis > 0 && oldSpeaker.emphasis < 1)
        #expect(visualsProblem(early) == nil)
    }

    @Test("Bất biến: 1.000 lần chuyển ngẫu nhiên (hạt giống cố định), 60 lát mỗi lần, không cặp khung nào chồng nhau")
    func randomTransitionsNeverOverlap() {
        let limit = ProcessInfo.processInfo.environment["TRINHCHIEU_FUZZ_LIMIT"].flatMap { Int($0) }
        let transitions = limit.map { max(50, $0 * 50) } ?? 1_000
        for seed: UInt64 in [11, 2026] {
            if let problem = StageFuzz.run(seed: seed, transitions: transitions / 2, interrupt: false) {
                Issue.record("\(problem)")
            }
        }
    }

    @Test("Chuyển hướng ngẫu nhiên giữa chừng: liền mạch, số hữu hạn, luôn về đúng đích")
    func randomInterruptionsStayContinuous() {
        let limit = ProcessInfo.processInfo.environment["TRINHCHIEU_FUZZ_LIMIT"].flatMap { Int($0) }
        let transitions = limit.map { max(30, $0 * 30) } ?? 300
        if let problem = StageFuzz.run(seed: 7, transitions: transitions, interrupt: true) {
            Issue.record("\(problem)")
        }
    }
}

/// So dáng trước và sau khi chuyển hướng, chỉ với khung có đúng một bóng ở cả hai phía.
private func continuityProblem(_ before: [StageVisual], _ after: [StageVisual]) -> String? {
    for visual in before {
        guard before.filter({ $0.id == visual.id }).count == 1 else {
            continue
        }
        // Lướt trang: người nói có ở cả hai trang thì có thêm bóng ở trang mới; một bóng phải khớp dáng cũ.
        let matches = after.filter { $0.id == visual.id }
        let continuous = matches.contains { match in
            match.rect.isClose(to: visual.rect, tolerance: 1e-6) && abs(match.opacity - visual.opacity) <= 1e-9
                && abs(match.emphasis - visual.emphasis) <= 1e-9
        }
        if !continuous {
            return "\(visual.id) giật hoặc biến mất khi chuyển hướng: \(visual.rect) → \(matches.map(\.rect))"
        }
    }
    return nil
}

/// Chuỗi thao tác ngẫu nhiên có hạt giống trên Sân khấu, kiểm bất biến sau mỗi lần chuyển.
private enum StageFuzz {
    struct World {
        var people: [ZoomParticipant] = []
        var shares: [ZoomShareSource] = []
        var nextID: UInt32 = 1
        var speaker: UInt32?

        var roster: ZoomRoster {
            ZoomRoster(participants: people, shares: shares)
        }
    }

    static func run(seed: UInt64, transitions: Int, interrupt: Bool) -> String? {
        var rng = FuzzRandom(seed: seed)
        var world = World()
        var stage = StageState()
        var parameters = StageLayoutParameters.standard
        var timing = StageTiming.standard
        var area = areas[0]
        for _ in 0..<Int.random(in: 1...20, using: &rng) {
            world.people.append(person(world.nextID, video: rng.chance(85)))
            world.nextID += 1
        }
        stage.update(roster: world.roster, speaker: nil)
        var current = StageTransition.make(
            from: nil, to: StageLayoutSolver.solve(stage, in: area, parameters: parameters), at: .zero, timing: timing,
            parameters: parameters)
        var now = current.end

        for step in 0..<transitions {
            mutate(&stage, &world, &rng)
            // Đổi cỡ phóng của người nói hay nhịp Cắt ngay là nhảy có chủ ý: không kiểm liền mạch ở lần đó.
            var jumps = false
            if rng.chance(5) {
                area = rng.pick(areas)
            }
            if rng.chance(5) {
                jumps = true
                parameters = StageLayoutParameters(
                    gapFraction: Double.random(in: 0.05...0.12, using: &rng),
                    stripFraction: Double.random(in: 0.12...0.3, using: &rng),
                    speakerScale: Double.random(in: 1...1.08, using: &rng))
            }
            if rng.chance(5) {
                timing = StageTiming(pace: rng.pick(StagePace.allCases))
            }
            let context = "hạt giống \(seed), lần \(step)"
            let frame = StageLayoutSolver.solve(stage, in: area, parameters: parameters)
            if let problem = frameProblem(frame, parameters) {
                return "\(context): \(problem)"
            }
            if interrupt, current.end > current.start, rng.chance(70) {
                let span = (current.end - current.start).stageSeconds
                now = current.start + .seconds(Double.random(in: 0..<span, using: &rng))
            } else {
                now = max(now, current.end) + .milliseconds(Int.random(in: 0...300, using: &rng))
            }
            let before = current.sample(at: now)
            let next = StageTransition.make(from: current, to: frame, at: now, timing: timing, parameters: parameters)
            if !jumps, timing.pace != .cut, let problem = continuityProblem(before, next.sample(at: now)) {
                return "\(context): \(problem)"
            }
            let span = (next.end - next.start).stageSeconds
            let samples = span > 0 ? 60 : 1
            for index in 0..<samples {
                let time = next.start + .seconds(span * Double(index) / Double(max(1, samples - 1)))
                let visuals = next.sample(at: time)
                // Bất biến không chồng lấn chỉ hứa cho lần chuyển bắt đầu từ lúc đứng yên.
                if !interrupt, let problem = visualsProblem(visuals) {
                    return "\(context), lát \(index): \(problem)"
                }
                if interrupt, visuals.contains(where: { !$0.rect.x.isFinite || !$0.opacity.isFinite }) {
                    return "\(context), lát \(index): số không hữu hạn"
                }
            }
            if let problem = settledProblem(next, parameters) {
                return "\(context): \(problem)"
            }
            current = next
        }
        return nil
    }

    static func mutate(_ stage: inout StageState, _ world: inout World, _ rng: inout FuzzRandom) {
        func randomTile() -> StageTileID? {
            stage.order.isEmpty ? nil : rng.pick(stage.order)
        }
        switch Int.random(in: 0..<14, using: &rng) {
        case 0, 1:
            for _ in 0..<Int.random(in: 1...6, using: &rng) where world.people.count < 40 {
                world.people.insert(
                    person(world.nextID, video: rng.chance(85)),
                    at: Int.random(in: 0...world.people.count, using: &rng))
                world.nextID += 1
            }
        case 2:
            for _ in 0..<Int.random(in: 1...4, using: &rng) where !world.people.isEmpty {
                world.people.remove(at: Int.random(in: 0..<world.people.count, using: &rng))
            }
        case 3:
            world.speaker = world.people.isEmpty || rng.chance(20) ? nil : rng.pick(world.people).id
        case 4:
            if let owner = world.people.first, world.shares.isEmpty {
                world.shares = [ZoomShareSource(id: 900, ownerID: owner.id)]
            } else {
                world.shares = []
            }
        case 5:
            if let tile = randomTile() {
                stage.spotlight(tile)
            }
        case 6:
            if let tile = randomTile() {
                stage.toggleSpotlight(tile)
            }
        case 7:
            stage.clearSpotlight()
        case 8:
            stage.layout = rng.pick(StageLayoutKind.allCases)
            stage.stripEdge = rng.pick(StageStripEdge.allCases)
        case 9:
            if let tile = randomTile() {
                stage.move(tile, to: Int.random(in: 0...stage.order.count, using: &rng))
            }
        case 10:
            if let tile = randomTile() {
                stage.setHidden(tile, rng.chance(60))
            }
        case 11:
            if stage.isLocked {
                stage.unlock()
            } else {
                stage.lock()
            }
        case 12:
            stage.showGridPage(Int.random(in: 0...2, using: &rng))
            stage.showStripPage(Int.random(in: 0...3, using: &rng))
        default:
            stage.hidesNoVideo.toggle()
            stage.followsSpeaker = rng.chance(50)
        }
        if let index = world.people.indices.randomElement(using: &rng), rng.chance(30) {
            world.people[index].hasVideo.toggle()
        }
        stage.update(roster: world.roster, speaker: world.speaker)
    }
}
