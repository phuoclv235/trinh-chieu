import Foundation
import Testing

@testable import CoreModel

// Tắt camera thì khung thu nhanh về thẻ tên, hình về thẻ ngay (Phuoc 2026-12-31: "mặt của người đó ở trên thẻ tên
// 1-2s rồi mới chuyển thành tên, tôi muốn chuyển liền, animation thu nhỏ nhanh màn thành thẻ").

private let area = PixelRect(x: 0, y: 0, width: 1920, height: 900)

private func roster(off: Set<UInt32> = [], count: UInt32 = 6) -> ZoomRoster {
    ZoomRoster(
        participants: (1...count).map {
            ZoomParticipant(id: $0, displayName: "Người \($0)", hasVideo: !off.contains($0))
        })
}

private func at(_ seconds: Double) -> Duration {
    .milliseconds(Int64(seconds * 1000))
}

@Suite("Tắt camera trên Sân khấu Zoom")
struct StageCameraOffTests {
    @Test("Khung thu về thẻ tên ngay, xong trong 0,25 giây, đi trên cùng")
    func shrinksFastIntoCard() throws {
        var director = StageDirector(area: area)
        director.update(roster: roster(), speaker: nil, at: at(0))
        director.settle(at: at(5))
        let three = StageTileID.participant(3)
        let before = try #require(director.frame.target(for: three))
        #expect(before.role == .grid)

        director.update(roster: roster(off: [3]), speaker: nil, at: at(10))
        let card = try #require(director.frame.target(for: three))
        #expect(card.role == .nameCard)
        #expect(card.rect.height < before.rect.height)

        // Đã bắt đầu thu ngay ở khung kế tiếp, không chờ pha ra hay nhịp chung.
        let early = try #require(director.transition.sample(at: at(10.05)).first { $0.id == three })
        #expect(early.rect.height < before.rect.height)
        #expect(early.isFocus)
        // Xong trước nhịp Mượt 0,45 giây.
        let done = try #require(director.transition.sample(at: at(10.25)).first { $0.id == three })
        #expect(abs(done.rect.height - card.rect.height) < 0.5)
        #expect(abs(done.rect.y - card.rect.y) < 0.5)
        #expect(done.opacity > 0.99)
    }

    @Test("Bật camera lại: thẻ phóng ra thành khung cùng nhịp nhanh")
    func growsBackFast() throws {
        var director = StageDirector(area: area)
        director.update(roster: roster(off: [3]), speaker: nil, at: at(0))
        director.settle(at: at(5))
        let three = StageTileID.participant(3)
        #expect(director.frame.target(for: three)?.role == .nameCard)
        director.update(roster: roster(), speaker: nil, at: at(10))
        let tile = try #require(director.frame.target(for: three))
        #expect(tile.role == .grid)
        let done = try #require(director.transition.sample(at: at(10.25)).first { $0.id == three })
        #expect(abs(done.rect.width - tile.rect.width) < 0.5)
    }

    @Test("Kiểu Cắt: về thẻ ngay; kiểu Mờ chéo vẫn mờ chéo")
    func respectsMotionStyle() throws {
        let three = StageTileID.participant(3)
        var cut = StageDirector(area: area)
        cut.setMotion(StageMotion(style: .cut), at: at(0))
        cut.update(roster: roster(), speaker: nil, at: at(0))
        cut.settle(at: at(5))
        cut.update(roster: roster(off: [3]), speaker: nil, at: at(10))
        let card = try #require(cut.frame.target(for: three))
        let now = try #require(cut.transition.sample(at: at(10)).first { $0.id == three })
        #expect(abs(now.rect.height - card.rect.height) < 0.5)

        var fade = StageDirector(area: area)
        fade.setMotion(StageMotion(style: .crossfade), at: at(0))
        fade.update(roster: roster(), speaker: nil, at: at(0))
        fade.settle(at: at(5))
        fade.update(roster: roster(off: [3]), speaker: nil, at: at(10))
        let tracks = fade.transition.sample(at: at(10.01)).filter { $0.id == three }
        #expect(tracks.allSatisfy { !$0.isFocus })
    }

    @Test("Độ rõ hình: tắt camera mờ hẳn trong 0,12 giây dù còn khung cuối")
    func levelDropsOnCameraOff() {
        var levels = StageVideoLevels()
        let id = StageTileID.participant(1)
        #expect(levels.advance([(id, true, true)], now: 0)[id] == 1)
        let half = levels.advance([(id, false, true)], now: 0.06)[id] ?? -1
        #expect(abs(half - 0.5) < 1e-9)
        #expect(levels.isFading)
        #expect(levels.advance([(id, false, true)], now: 0.12)[id] == 0)
        #expect(!levels.isFading)
    }

    @Test("Mạng chập chờn (còn báo bật camera, còn khung cuối): giữ hình, không nháy")
    func holdsOnNetworkDrop() {
        var levels = StageVideoLevels()
        let id = StageTileID.participant(1)
        _ = levels.advance([(id, true, true)], now: 0)
        for step in 1...30 {
            #expect(levels.advance([(id, true, true)], now: Double(step) / 30)[id] == 1)
        }
    }

    @Test("Bật camera: thẻ chờ tới khung đầu tiên, rồi hình rõ dần trong 0,2 giây")
    func levelRisesOnFirstFrame() {
        var levels = StageVideoLevels()
        let id = StageTileID.participant(1)
        #expect(levels.advance([(id, false, false)], now: 0)[id] == 0)
        #expect(levels.advance([(id, true, false)], now: 0.5)[id] == 0)
        let rising = levels.advance([(id, true, true)], now: 0.6)[id] ?? -1
        #expect(rising > 0 && rising < 1)
        #expect(levels.advance([(id, true, true)], now: 0.9)[id] == 1)
    }

    @Test("Khung mới có hình thì hiện ngay; hết khung để vẽ thì về thẻ; khung rời thì quên")
    func newTilesAndForgetting() {
        var levels = StageVideoLevels()
        let one = StageTileID.participant(1)
        let two = StageTileID.participant(2)
        let first = levels.advance([(one, true, true), (two, true, false)], now: 0)
        #expect(first[one] == 1 && first[two] == 0)
        #expect(levels.advance([(one, true, false)], now: 0.01)[one] == 0)
        #expect(levels.count == 1)
        // Đồng hồ lùi hay lạ không làm nhảy.
        #expect(levels.advance([(one, true, true)], now: -5)[one] == 0)
    }
}
