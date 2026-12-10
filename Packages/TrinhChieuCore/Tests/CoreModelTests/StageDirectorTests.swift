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
