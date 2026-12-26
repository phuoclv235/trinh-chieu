import Foundation
import Testing

@testable import CoreModel

// Người điều Sân khấu (TZ.8 + TZ.12 đợt 1b, L2): lệnh của người trực và danh sách người dự thành lần chuyển.

private let main = PixelRect(x: 0, y: 0, width: 1920, height: 900)

private func guests(_ count: Int) -> ZoomRoster {
    ZoomRoster(
        participants: (1...UInt32(count)).map { ZoomParticipant(id: $0, displayName: "Người \($0)", hasVideo: true) })
}

private func apart(_ lhs: PixelRect, _ rhs: PixelRect) -> Bool {
    let tolerance = 1e-6
    return lhs.x + lhs.width <= rhs.x + tolerance || rhs.x + rhs.width <= lhs.x + tolerance
        || lhs.y + lhs.height <= rhs.y + tolerance || rhs.y + rhs.height <= lhs.y + tolerance
}

private func at(_ seconds: Double) -> Duration {
    .milliseconds(Int64(seconds * 1000))
}

@Suite("Người điều Sân khấu (đợt 1b)")
struct StageDirectorTests {
    @Test("Danh sách gửi lại y hệt không tạo lần chuyển mới; người mới vào thì có")
    func rosterRepeats() {
        var director = StageDirector(area: main)
        let changed1 = director.update(roster: guests(4), speaker: nil, at: at(0))
        #expect(changed1)
        let first = director.transition
        let changed2 = director.update(roster: guests(4), speaker: nil, at: at(0.1))
        #expect(!changed2)
        #expect(director.transition == first)
        let changed3 = director.update(roster: guests(5), speaker: nil, at: at(0.2))
        #expect(changed3)
        #expect(director.frame.targets.count == 5)
    }

    @Test("Bấm người: lên Tiêu điểm kèm dải; bấm lại: về Lưới, đúng ô cũ")
    func tapToggles() {
        var director = StageDirector(area: main)
        director.update(roster: guests(6), speaker: nil, at: at(0))
        let grid = director.frame
        let three = StageTileID.participant(3)
        director.perform(.tap(three), at: at(1))
        #expect(director.state.layout == .spotlightStrip && director.state.spotlit == [three])
        #expect(director.frame.target(for: three)?.role == .main)
        director.perform(.tap(three), at: at(2))
        #expect(director.state.layout == .grid && director.state.spotlit.isEmpty)
        #expect(director.frame == grid)
    }

    @Test("Tiêu điểm kiểu Trượt: phóng từ đúng ô, nảy nhẹ khi tới nơi; bỏ tiêu điểm thu êm về đúng ô cũ")
    func spotlightBouncesAndReturns() throws {
        var director = StageDirector(area: main)
        director.setMotion(.standard, at: at(0))
        director.update(roster: guests(6), speaker: nil, at: at(0))
        let three = StageTileID.participant(3)
        let cell = try #require(director.frame.target(for: three)).rect
        director.perform(.tap(three), at: at(10))
        let goal = try #require(director.frame.target(for: three)).rect
        let start = try #require(director.transition.sample(at: at(10)).first { $0.id == three })
        #expect(start.rect.isClose(to: cell, tolerance: 1e-6))
        let widths = (0...100).map { step in
            director.transition.sample(at: at(10 + Double(step) / 100)).first { $0.id == three }?.rect.width ?? 0
        }
        let peak = widths.max() ?? 0
        #expect(peak > goal.width + 1 && peak < goal.width * 1.03)
        let settled = try #require(director.transition.sample(at: director.transition.end).first { $0.id == three })
        #expect(settled.rect.isClose(to: goal, tolerance: 1e-6))

        director.perform(.tap(three), at: at(20))
        let shrinking = (0...100).map { step in
            director.transition.sample(at: at(20 + Double(step) / 100)).first { $0.id == three }?.rect.width ?? 0
        }
        let smallest = shrinking.min() ?? 0
        #expect(smallest >= cell.width - 1e-6)
        let back = try #require(director.transition.sample(at: director.transition.end).first { $0.id == three })
        #expect(back.rect.isClose(to: cell, tolerance: 1e-6))
    }

    @Test("Thêm vào tiêu điểm từ Lưới: một người thành Tiêu điểm kèm dải, hai người thành Cạnh nhau; bỏ hết về Lưới")
    func toggleSpotlight() {
        var director = StageDirector(area: main)
        director.update(roster: guests(6), speaker: nil, at: at(0))
        director.perform(.toggleSpotlight(.participant(1)), at: at(1))
        #expect(director.state.layout == .spotlightStrip)
        director.perform(.setLayout(.grid), at: at(2))
        director.perform(.toggleSpotlight(.participant(1)), at: at(3))
        director.perform(.toggleSpotlight(.participant(2)), at: at(3.1))
        #expect(director.state.spotlit.count == 2)
        director.perform(.toggleSpotlight(.participant(1)), at: at(4))
        director.perform(.toggleSpotlight(.participant(2)), at: at(4.1))
        #expect(director.state.layout == .grid)
    }

    @Test("Lướt trang theo bố cục: Lưới 30 người có 2 trang, không lùi quá trang đầu")
    func paging() {
        var director = StageDirector(area: main)
        director.update(roster: guests(30), speaker: nil, at: at(0))
        #expect(director.frame.gridPage.count == 2)
        director.perform(.stepPage(1), at: at(1))
        #expect(director.frame.gridPage.index == 1 && director.frame.targets.count == 5)
        director.perform(.stepPage(-5), at: at(2))
        #expect(director.frame.gridPage.index == 0)
    }

    @Test("L11: bấm trang sau ở trang cuối không tăng số trang lưu; một lần trang trước là lùi")
    func pagingStopsAtLast() {
        var director = StageDirector(area: main)
        director.update(roster: guests(30), speaker: nil, at: at(0))
        for step in 1...4 { director.perform(.stepPage(1), at: at(Double(step))) }
        #expect(director.frame.gridPage.index == 1)
        #expect(director.state.gridPage == 1)
        director.perform(.stepPage(-1), at: at(6))
        #expect(director.frame.gridPage.index == 0)
    }

    @Test("Luồng cần nhận: tiêu điểm xin 720p ngay khi bắt đầu chuyển; khung đang ra vẫn giữ luồng tới khi xong")
    func demands() {
        var director = StageDirector(area: main)
        director.update(roster: guests(30), speaker: nil, at: at(0))
        director.perform(.tap(.participant(2)), at: at(10))
        let early = director.streamDemands(at: at(10.05))
        #expect(early.first?.target == .participant(2) && early.first?.resolution == .p720)
        let settledTargets = Set(director.streamDemands(at: at(20)).map(\.target))
        let earlyTargets = Set(early.map(\.target))
        #expect(settledTargets.isSubset(of: earlyTargets))
        #expect(earlyTargets.count > settledTargets.count)
    }

    @Test("Chuỗi 500 lệnh ngẫu nhiên có hạt giống: không ô đích nào ra ngoài vùng, không hai ô chồng nhau, không sập")
    func randomCommands() {
        var generator = SeededGenerator(seed: 20_261_210)
        var director = StageDirector(area: main)
        var count = 8
        director.update(roster: guests(count), speaker: nil, at: at(0))
        for step in 1...500 {
            let now = at(Double(step) * 0.13)
            let id = StageTileID.participant(UInt32.random(in: 1...UInt32(count + 2), using: &generator))
            switch Int.random(in: 0..<9, using: &generator) {
            case 0: director.perform(.tap(id), at: now)
            case 1: director.perform(.toggleSpotlight(id), at: now)
            case 2: director.perform(.setHidden(id, Bool.random(using: &generator)), at: now)
            case 3: director.perform(.move(id, to: Int.random(in: -2...40, using: &generator)), at: now)
            case 4:
                let layout = StageLayoutKind.allCases.randomElement(using: &generator) ?? .grid
                director.perform(.setLayout(layout), at: now)
            case 5: director.perform(.stepPage(Bool.random(using: &generator) ? 1 : -1), at: now)
            case 6: director.perform(Bool.random(using: &generator) ? .lock : .unlock, at: now)
            case 7:
                count = Int.random(in: 1...40, using: &generator)
                director.update(roster: guests(count), speaker: UInt32(count), at: now)
            default: director.perform(.setHidesNoVideo(Bool.random(using: &generator)), at: now)
            }
            // Một kết luận mỗi bước: #expect tốn ở bản debug, hàng chục nghìn lần làm chậm cả bộ test.
            let targets = director.frame.targets
            let outside = targets.filter { target in
                target.rect.x < main.x - 1e-6 || target.rect.y < main.y - 1e-6
                    || target.rect.x + target.rect.width > main.x + main.width + 1e-6
                    || target.rect.y + target.rect.height > main.y + main.height + 1e-6
            }
            #expect(outside.isEmpty, "bước \(step): ô ra ngoài vùng")
            var overlapping = 0
            for (index, lhs) in targets.enumerated() {
                for rhs in targets[(index + 1)...] where !apart(lhs.rect, rhs.rect) {
                    overlapping += 1
                }
            }
            #expect(overlapping == 0, "bước \(step): ô chồng nhau")
            _ = director.transition.sample(at: now + .milliseconds(200))
        }
    }
}

/// SplitMix64: cùng hạt giống thì cùng chuỗi trên mọi máy.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite("Bảng Sân khấu: đổi tên hiện, kéo đổi chỗ (đợt 2)")
struct StageBoardCommandTests {
    @Test("Đổi tên hiện theo tên Zoom: vào lại phòng (mã mới) vẫn giữ; tên rỗng hay trùng tên Zoom là bỏ")
    func renames() {
        var director = StageDirector(area: main)
        director.update(roster: guests(3), speaker: nil, at: at(0))
        let changed = director.perform(.rename(.participant(2), "Chị Lan"), at: at(0.1))
        #expect(!changed)
        #expect(director.state.displayName(of: .participant(2)) == "Chị Lan")
        #expect(director.state.displayName(of: .participant(1)) == "Người 1")
        let back = ZoomRoster(participants: [
            ZoomParticipant(id: 1, displayName: "Người 1"), ZoomParticipant(id: 9, displayName: "Người 2"),
        ])
        director.update(roster: back, speaker: nil, at: at(0.2))
        #expect(director.state.displayName(of: .participant(9)) == "Chị Lan")
        director.perform(.rename(.participant(9), "  Người 2 "), at: at(0.3))
        #expect(director.state.displayNames.isEmpty)
        director.perform(.rename(.participant(1), "x"), at: at(0.4))
        director.perform(.rename(.participant(1), nil), at: at(0.5))
        #expect(director.state.displayNames.isEmpty)
    }

    @Test("Màn chia sẻ không đổi tên được")
    func shareKeepsName() {
        var state = StageState()
        let roster = ZoomRoster(
            participants: [ZoomParticipant(id: 1, displayName: "Mục sư Đức")],
            shares: [ZoomShareSource(id: 50, ownerID: 1)])
        state.update(roster: roster, speaker: nil)
        state.rename(.share(50), to: "Bài giảng")
        #expect(state.displayName(of: .share(50)) == "Mục sư Đức")
        #expect(state.displayNames.isEmpty)
    }

    @Test("Kéo thả lên khung khác: nhận chỗ của khung đó, khung giữa dồn; thả lên chính nó không đổi")
    func movesOnto() {
        var director = StageDirector(area: main)
        director.update(roster: guests(4), speaker: nil, at: at(0))
        let changed = director.perform(.moveOnto(.participant(4), .participant(1)), at: at(0.1))
        #expect(changed)
        #expect(director.state.order == [4, 1, 2, 3].map { StageTileID.participant($0) })
        director.perform(.moveOnto(.participant(4), .participant(3)), at: at(0.2))
        #expect(director.state.order == [1, 2, 3, 4].map { StageTileID.participant($0) })
        let same = director.perform(.moveOnto(.participant(2), .participant(2)), at: at(0.3))
        #expect(!same)
    }

    @Test("Bố cục đã lưu mang tên hiện; tệp cũ không có trường vẫn đọc được")
    func presetCarriesNames() throws {
        var state = StageState()
        state.update(roster: guests(2), speaker: nil)
        state.rename(.participant(1), to: "Mục sư An")
        let preset = state.preset(name: "Có tên")
        #expect(preset.displayNames == ["Người 1": "Mục sư An"])
        let data = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(StagePreset.self, from: data)
        #expect(decoded.displayNames == preset.displayNames)

        var other = StageState()
        other.update(roster: guests(2), speaker: nil)
        other.apply(decoded)
        #expect(other.displayName(of: .participant(1)) == "Mục sư An")
        // L15: gọi bố cục không xoá tên vừa đặt cho người không có trong bố cục.
        other.rename(.participant(2), to: "Chị Lan")
        other.apply(decoded)
        #expect(other.displayName(of: .participant(2)) == "Chị Lan")

        let old = Data(#"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"Cũ","layout":"grid"}"#.utf8)
        let legacy = try JSONDecoder().decode(StagePreset.self, from: old)
        #expect(legacy.displayNames.isEmpty)
        let empty = try JSONEncoder().encode(legacy)
        #expect(!(String(data: empty, encoding: .utf8) ?? "").contains("displayNames"))
        let messy = StagePreset(name: "Bẩn", displayNames: ["": "x", "A": "", "B": "B", "C": "Cường"])
        #expect(messy.displayNames == ["C": "Cường"])
    }

    @Test("Chuyển động: khe rộng đổi ô ngay; Mờ chéo không ô nào trôi; Cắt xong tức thì")
    func motion() {
        var director = StageDirector(area: main)
        director.update(roster: guests(4), speaker: nil, at: at(0))
        let narrow = director.frame
        let changed = director.setMotion(StageMotion(gap: .wide), at: at(5))
        #expect(changed)
        #expect(director.frame != narrow)
        #expect(director.parameters.gapFraction == StageGap.wide.fraction)
        for (index, lhs) in director.frame.targets.enumerated() {
            for rhs in director.frame.targets[(index + 1)...] {
                #expect(apart(lhs.rect, rhs.rect))
            }
        }

        director.setMotion(StageMotion(style: .crossfade), at: at(10))
        director.perform(.tap(.participant(2)), at: at(15))
        let moving = director.transition.tracks.filter { !$0.from.isClose(to: $0.to) }
        #expect(moving.isEmpty)
        #expect(!director.transition.isSettled(at: at(15.01)))

        director.setMotion(StageMotion(style: .cut), at: at(20))
        director.perform(.tap(.participant(2)), at: at(25))
        #expect(director.transition.isSettled(at: at(25)))
    }

    @Test("Chuyển động lưu cùng bố cục; tệp cũ không có trường thì không đổi; giá trị lạ về mặc định")
    func motionInPreset() throws {
        var preset = StageState().preset(name: "Có chuyển động")
        #expect(preset.motion == nil)
        preset.motion = StageMotion(pace: .slow, style: .crossfade, gap: .medium, corner: .round)
        let data = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(StagePreset.self, from: data)
        #expect(decoded.motion == preset.motion)

        let plain = try JSONEncoder().encode(StageState().preset(name: "Không"))
        #expect(!(String(data: plain, encoding: .utf8) ?? "").contains("motion"))

        let odd = Data(#"{"pace":"turbo","style":"crossfade","gap":"huge"}"#.utf8)
        let motion = try JSONDecoder().decode(StageMotion.self, from: odd)
        #expect(motion == StageMotion(pace: .smooth, style: .crossfade, gap: .narrow, corner: .soft))
        #expect(StageMotion(pace: .cut).pace == .smooth)
        #expect(StageMotion(style: .cut).applied(to: .standard).pace == .cut)
    }

    @Test("Lên LED: các khung tụ lại và rõ dần, ô đích giữ nguyên; kiểu Cắt thì hiện ngay")
    func entrance() {
        var director = StageDirector(area: main)
        director.update(roster: guests(4), speaker: nil, at: at(0))
        let frame = director.frame
        director.replayEntrance(at: at(10))
        #expect(director.frame == frame)
        #expect(!director.transition.isSettled(at: at(10.1)))
        let early = director.transition.sample(at: at(10.05))
        #expect(early.allSatisfy { $0.opacity < 1 })
        #expect(director.transition.isSettled(at: at(12)))
        director.setMotion(StageMotion(style: .cut), at: at(20))
        director.replayEntrance(at: at(30))
        #expect(director.transition.isSettled(at: at(30)))
    }

    @Test("Kiểu Trượt nảy nhẹ khi hiện ra; rời LED thì tản ra, mờ hẳn rồi về đứng yên")
    func bounceAndExit() {
        var director = StageDirector(area: main)
        director.setMotion(.standard, at: at(0))
        director.update(roster: guests(4), speaker: nil, at: at(0))
        director.replayEntrance(at: at(10))
        let widths = (0...45).map { step in
            director.transition.sample(at: at(10 + Double(step) / 100)).map(\.rect.width).max() ?? 0
        }
        let peak = widths.max() ?? 0
        let goal = director.frame.targets.map(\.rect.width).max() ?? 0
        #expect(peak > goal && peak < goal * 1.03)

        let seconds = director.playExit(at: at(20))
        #expect(seconds > 0.3 && seconds < 1)
        #expect(director.transition.sample(at: at(21)).isEmpty)
        let frame = director.frame
        director.settle(at: at(22))
        #expect(director.frame == frame)
        #expect(director.transition.sample(at: at(22)).count == 4)

        director.setMotion(StageMotion(style: .cut), at: at(30))
        #expect(director.playExit(at: at(31)) == 0)
    }

    @Test("L7: Lưới có hàng thẻ tên người tắt camera nhiều trang: lật trang lật hàng thẻ")
    func stepPageTurnsNameRow() {
        var director = StageDirector(area: main)
        let people = (1...UInt32(40)).map { ZoomParticipant(id: $0, displayName: "Người \($0)", hasVideo: $0 <= 2) }
        _ = director.update(roster: ZoomRoster(participants: people), speaker: nil, at: at(0))
        let before = director.frame
        #expect(before.gridPage.count <= 1)
        #expect(before.stripPage.count > 1)
        _ = director.perform(.stepPage(1), at: at(1))
        #expect(director.frame.stripPage.index == 1)
        _ = director.perform(.stepPage(-1), at: at(2))
        #expect(director.frame.stripPage.index == 0)
    }
}
