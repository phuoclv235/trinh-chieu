import CoreModel
import Foundation
import Testing

/// Nhịp vẽ Nền chuyển động (Phuoc báo 23/12 "Nền chuyển động bị giựt").
struct GeneratedBackgroundCadenceTests {
    /// Mô phỏng vòng vẽ một màn `hz` với giờ gọi xê dịch tới ±`jitter` giây quanh nhịp, khung lên màn đúng nhịp.
    /// Trả các bước thời gian shader giữa hai khung liền nhau trên màn (0 = khung lặp lại).
    private static func simulate(hz: Double, jitter: Double, frames: Int) -> [Double] {
        let period = 1 / hz
        let start = Date(timeIntervalSince1970: 1_000)
        var rng = SystemRandomNumberGenerator()
        var lastDraw: Double?
        var drawn: Double?
        var shown: [Double] = []
        for index in 0..<frames {
            let target = 100 + Double(index + 1) * period
            let callback = target - period + Double.random(in: -jitter...jitter, using: &rng)
            let now = start.addingTimeInterval(callback - 100)
            let elapsed = GeneratedBackgroundCadence.elapsed(
                startedAt: start, pausedAt: nil, targetHostTime: target, nowHostTime: callback, now: now)
            let time = GeneratedBackgroundCadence.quantized(elapsed)
            if GeneratedBackgroundCadence.shouldDraw(
                lastDrawHostTime: lastDraw, nowHostTime: callback, specChanged: false, timeChanged: time != drawn)
            {
                lastDraw = callback
                drawn = time
            }
            shown.append(drawn ?? 0)
        }
        return zip(shown.dropFirst(), shown).map { $0 - $1 }
    }

    @Test("LED 60 Hz, giờ gọi xê dịch 3 ms: mỗi nhịp một khung mới, bước thời gian đều 1/60 giây")
    func even60() {
        for step in Self.simulate(hz: 60, jitter: 0.003, frames: 600) {
            #expect(abs(step - 1.0 / 60) <= 0.0011)
        }
    }

    @Test("LED 50 Hz và 59,94 Hz: không khung lặp, không bước nhảy đôi")
    func evenOtherRates() {
        for hz in [50.0, 59.94] {
            for step in Self.simulate(hz: hz, jitter: 0.003, frames: 500) {
                #expect(abs(step - 1 / hz) <= 0.0011)
            }
        }
    }

    @Test("Thời gian tính theo lúc lên màn; tạm dừng đứng yên; lúc lên màn lỗi thì dùng giờ hiện tại")
    func elapsed() {
        let start = Date(timeIntervalSince1970: 0)
        let now = Date(timeIntervalSince1970: 10)
        let ahead = GeneratedBackgroundCadence.elapsed(
            startedAt: start, pausedAt: nil, targetHostTime: 50.016, nowHostTime: 50, now: now)
        #expect(abs(ahead - 10.016) < 1e-9)
        #expect(
            GeneratedBackgroundCadence.elapsed(
                startedAt: start, pausedAt: 3, targetHostTime: 50.016, nowHostTime: 50, now: now) == 3)
        #expect(
            GeneratedBackgroundCadence.elapsed(
                startedAt: start, pausedAt: nil, targetHostTime: 0, nowHostTime: 50, now: now) == 10)
        #expect(
            GeneratedBackgroundCadence.elapsed(
                startedAt: start, pausedAt: nil, targetHostTime: 90, nowHostTime: 50, now: now) == 10)
    }

    @Test("Hai đầu ra gọi sát nhau dùng chung khung; đổi thông số vẽ ngay; khung đầu luôn vẽ")
    func shouldDraw() {
        #expect(
            GeneratedBackgroundCadence.shouldDraw(
                lastDrawHostTime: nil, nowHostTime: 1, specChanged: false, timeChanged: false))
        #expect(
            !GeneratedBackgroundCadence.shouldDraw(
                lastDrawHostTime: 1, nowHostTime: 1.004, specChanged: false, timeChanged: true))
        #expect(
            GeneratedBackgroundCadence.shouldDraw(
                lastDrawHostTime: 1, nowHostTime: 1.004, specChanged: true, timeChanged: false))
        #expect(
            !GeneratedBackgroundCadence.shouldDraw(
                lastDrawHostTime: 1, nowHostTime: 2, specChanged: false, timeChanged: false))
    }

    @Test("Xoay vòng texture: không ghi vào texture đang xuất bản, texture vừa xuất bản chỉ bị ghi lại sau 3 lần vẽ")
    func slots() {
        #expect(GeneratedBackgroundCadence.nextSlot(lastWritten: nil, published: nil) == 0)
        #expect(GeneratedBackgroundCadence.nextSlot(lastWritten: 3, published: 0) == 1)
        var written: Int?
        var published: Int?
        var history: [Int] = []
        for _ in 0..<40 {
            let slot = GeneratedBackgroundCadence.nextSlot(lastWritten: written, published: published)
            #expect(slot != published)
            history.append(slot)
            published = written  // khung trước vẽ xong khi khung này bắt đầu
            written = slot
        }
        for index in 0..<(history.count - 3) {
            #expect(!history[(index + 1)...(index + 2)].contains(history[index]))
        }
    }

    @Test("Bên giữ nhịp: LED giữ nhịp trước bản xem trước; LED im quá 0,1 giây thì bên khác nhận nhịp")
    func clock() {
        #expect(
            GeneratedBackgroundCadence.holdsClock(
                callerIsLeader: false, callerIsMain: false, leaderIsMain: false, leaderAge: nil))
        #expect(
            !GeneratedBackgroundCadence.holdsClock(
                callerIsLeader: false, callerIsMain: false, leaderIsMain: true, leaderAge: 0.02))
        #expect(
            GeneratedBackgroundCadence.holdsClock(
                callerIsLeader: false, callerIsMain: true, leaderIsMain: false, leaderAge: 0.02))
        #expect(
            !GeneratedBackgroundCadence.holdsClock(
                callerIsLeader: false, callerIsMain: true, leaderIsMain: true, leaderAge: 0.02))
        #expect(
            GeneratedBackgroundCadence.holdsClock(
                callerIsLeader: false, callerIsMain: false, leaderIsMain: true, leaderAge: 0.5))
    }
}
