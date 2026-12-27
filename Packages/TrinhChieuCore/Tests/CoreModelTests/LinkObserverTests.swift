import Foundation
import Testing

@testable import CoreModel

/// TR.9 PR 5 bước 1: bộ nghe chập chờn cho màn và loa mà mã cũ vẫn tự gắn lại.
@Suite("Chẩn đoán: bộ nghe chập chờn (TR.9)")
struct LinkObserverTests {
    static let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func date(_ now: Double) -> Date { Self.base.addingTimeInterval(now) }

    private func cycle(_ observer: inout LinkObserver, role: DeviceRole, device: String, at now: Double)
        -> [LinkObserver.Output]
    {
        observer.lost(role, device: device, now: now, date: date(now))
            + observer.back(role, device: device, now: now + 2, date: date(now + 2))
    }

    @Test("Rớt một hai lần: không cảnh báo, không ghi gì thêm (mã cũ đã ghi rớt, có lại)")
    func singleDrops() {
        var observer = LinkObserver()
        #expect(cycle(&observer, role: .audioOutput, device: "wing", at: 0).isEmpty)
        #expect(cycle(&observer, role: .audioOutput, device: "wing", at: 20).isEmpty)
        #expect(!observer.isFlapping(.audioOutput))
        #expect(observer.nextDeadline == nil)
    }

    @Test("Lần rớt thứ ba trong 60 giây: một cảnh báo gộp và một sự kiện chập chờn; rớt thêm chỉ cập nhật câu")
    func flappingOnce() {
        var observer = LinkObserver()
        _ = cycle(&observer, role: .audioOutput, device: "wing", at: 0)
        _ = cycle(&observer, role: .audioOutput, device: "wing", at: 10)
        let third = observer.lost(.audioOutput, device: "wing", now: 20, date: date(20))
        let records = third.compactMap { output -> DiagnosticEvent? in
            if case .record(let event) = output { return event }
            return nil
        }
        #expect(records.map(\.code) == [DeviceRole.audioOutput.flappingCode])
        #expect(records.first?.count == 3)
        #expect(
            third.contains {
                if case .warn(.audioOutput, let text) = $0 { return text.contains("3") } else { return false }
            })
        #expect(observer.isFlapping(.audioOutput))
        _ = observer.back(.audioOutput, device: "wing", now: 22, date: date(22))
        let fourth = observer.lost(.audioOutput, device: "wing", now: 30, date: date(30))
        #expect(fourth.allSatisfy { if case .warn = $0 { return true } else { return false } })
        #expect(fourth.count == 1)
    }

    @Test("Gắn yên 2 phút sau lần có lại cuối thì đợt hết: một bản ghi gộp có số lần rớt, tính từ lần rớt đầu")
    func flappingEnds() {
        var observer = LinkObserver()
        for start in [0.0, 10, 20, 30] { _ = cycle(&observer, role: .display, device: "led", at: start) }
        let deadline = try? #require(observer.nextDeadline)
        // Có lại lần cuối lúc 32: yên 120 giây tính từ đó, không từ lần rớt cuối (giả lập màn ảo 26/12: đóng sớm 34 giây).
        #expect(deadline == 152)
        #expect(observer.tick(now: 150, date: date(150)).isEmpty)
        let ended = observer.tick(now: 152, date: date(152))
        #expect(ended == [.ended(role: .display, drops: 4, duration: 30, startedAgo: 152)])
        #expect(!observer.isFlapping(.display))
        #expect(observer.nextDeadline == nil)
    }

    @Test("Mỗi thiết bị một bộ luật: hai màn rớt xen kẽ không cộng dồn")
    func separateDevices() {
        var observer = LinkObserver()
        _ = cycle(&observer, role: .display, device: "led", at: 0)
        _ = cycle(&observer, role: .display, device: "nhac", at: 5)
        _ = cycle(&observer, role: .display, device: "led", at: 10)
        #expect(!observer.isFlapping(.display))
    }

    @Test("Có lại mà chưa từng vắng thì bỏ qua")
    func backWithoutLoss() {
        var observer = LinkObserver()
        #expect(observer.back(.display, device: "led", now: 0, date: date(0)).isEmpty)
    }
}
