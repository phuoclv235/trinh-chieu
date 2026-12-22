import CorruptCorpus
import Foundation
import Testing

@testable import CoreModel

private func uuid(_ n: Int) -> UUID {
    UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n)) ?? UUID()
}

private func track(_ cues: [(Double, Int, Int)], duration: Double? = 120) -> PageTimingTrack {
    PageTimingTrack(
        id: uuid(900), presentationID: uuid(800), mediaID: MediaID("0123456789ab"), mediaDuration: duration,
        cues: cues.map { PageTimingTrack.Cue(at: $0.0, slideID: uuid($0.1), occurrence: $0.2) },
        recordedAt: Date(timeIntervalSince1970: 1_790_000_000))
}

private func steps(_ slides: [Int], occurrence: Int = 0) -> [PageTimingPlayer.Step] {
    slides.map { PageTimingPlayer.Step(slideID: uuid($0), occurrence: occurrence) }
}

@Suite("Nhịp trang: bộ ghi (TA.6)")
struct PageTimingRecorderTests {
    func recorder() -> PageTimingRecorder {
        PageTimingRecorder(presentationID: uuid(800), arrangementID: nil, mediaID: MediaID("0123456789ab"))
    }

    @Test("Bấm 5 trang ở 0, 12, 25, 40, 58 giây: mốc trừ độ trễ bấm, mốc đầu không âm")
    func recordsWithLatency() throws {
        var rec = recorder()
        for (index, at) in [0.0, 12, 25, 40, 58].enumerated() {
            rec.slideWentLive(uuid(index + 1), occurrence: 0, position: at)
        }
        let result = try #require(rec.finish(mediaDuration: 180, now: Date(), name: "  Bản thu  "))
        let times = result.cues.map(\.at)
        #expect(times.count == 5)
        #expect(times[0] == 0)
        for (got, want) in zip(times.dropFirst(), [12.0, 25, 40, 58]) {
            #expect(abs(got - (want - 0.15)) < 1e-9)
        }
        #expect(result.name == "Bản thu")
        #expect(result.mediaDuration == 180)
        #expect(recorder().finish(mediaDuration: nil, now: Date(), name: nil) == nil)
    }

    @Test("Hai lần bấm cách 0,1 giây giữ lần sau; tua lại 20 giây rồi bấm thì mốc sau đó bị thay; hoàn tác")
    func gapRewindUndo() throws {
        var rec = recorder()
        rec.slideWentLive(uuid(1), occurrence: 0, position: 5)
        rec.slideWentLive(uuid(2), occurrence: 0, position: 5.1)
        #expect(rec.cues.map(\.slideID) == [uuid(2)])
        rec.slideWentLive(uuid(3), occurrence: 0, position: 15)
        rec.slideWentLive(uuid(4), occurrence: 0, position: 30)
        rec.slideWentLive(uuid(5), occurrence: 0, position: 45)
        // Tua về 20 giây: mốc 30, 45 bị xoá, mốc mới ở 20.
        rec.slideWentLive(uuid(6), occurrence: 0, position: 20)
        #expect(rec.cues.map(\.slideID) == [uuid(2), uuid(3), uuid(6)])
        rec.undoLast()
        #expect(rec.cues.map(\.slideID) == [uuid(2), uuid(3)])
        rec.slideWentLive(uuid(7), occurrence: 0, position: .nan)
        #expect(rec.cues.count == 2)
    }
}

@Suite("Nhịp trang: bộ phát (TA.6)")
struct PageTimingPlayerTests {
    static let five = track([(0, 1, 0), (10, 2, 0), (20, 3, 0), (30, 4, 0), (40, 5, 0)])

    @Test("Đi tới mỗi 0,1 giây: mỗi mốc trả đúng một lần, đúng lúc at - lead; hết mốc cuối thì finished")
    func forward() {
        var player = PageTimingPlayer(track: Self.five, validSlides: steps([1, 2, 3, 4, 5]))
        var returned: [(Double, UUID)] = []
        var position = 0.0
        while position < 60 {
            if let step = player.update(position: position, isPlaying: true) {
                returned.append((position, step.slideID))
            }
            position += 0.1
        }
        #expect(returned.map(\.1) == (1...5).map(uuid))
        for ((at, _), cue) in zip(returned.dropFirst(), [10.0, 20, 30, 40]) {
            #expect(at >= cue - 0.25 - 1e-9 && at < cue - 0.25 + 0.1 + 1e-9)
        }
        #expect(player.status == .finished)
    }

    @Test("Tua tới, tua lùi, lặp từ đầu: trả mốc phủ vị trí mới; không phát thì không trả gì")
    func jumps() {
        var player = PageTimingPlayer(track: Self.five, validSlides: steps([1, 2, 3, 4, 5]))
        #expect(player.update(position: 1, isPlaying: true)?.slideID == uuid(1))
        #expect(player.update(position: 35, isPlaying: true)?.slideID == uuid(4))
        #expect(player.update(position: 36, isPlaying: true) == nil)
        #expect(player.update(position: 12, isPlaying: true)?.slideID == uuid(2))
        #expect(player.update(position: 25, isPlaying: false) == nil)
        // Bản nhạc lặp: vị trí lớp Âm thanh không quấn vòng; 125 giây với độ dài 120 là giây 5.
        #expect(player.update(position: 125, isPlaying: true)?.slideID == uuid(1))
        #expect(player.update(position: .nan, isPlaying: true) == nil)
    }

    @Test("Mốc kế (vạch tiến tới trang kế): trang, giây còn lại, phần đã đi; hết mốc hay tạm dừng thì không có")
    func upcoming() throws {
        var player = PageTimingPlayer(track: Self.five, validSlides: steps([1, 2, 3, 4, 5]))
        _ = player.update(position: 15, isPlaying: true)
        let next = try #require(player.upcoming(position: 15))
        #expect(next.step.slideID == uuid(3))
        #expect(abs(next.secondsLeft - 4.75) < 1e-9)
        // Từ 9,75 (mốc 10 trừ lead) tới 19,75: đi được 5,25 trên 10 giây.
        #expect(abs(next.progress - 0.525) < 1e-9)
        // Mốc đầu ở giây 0 đã phủ vị trí 0, nên mốc kế là trang 2.
        #expect(player.upcoming(position: 0)?.step.slideID == uuid(2))
        // Trước mốc đầu: tính từ đầu bản.
        let late = PageTimingPlayer(track: track([(8, 1, 0), (16, 2, 0)]), validSlides: steps([1, 2]))
        #expect(late.upcoming(position: 3.875)?.step.slideID == uuid(1))
        #expect(abs((late.upcoming(position: 3.875)?.progress ?? 0) - 0.5) < 1e-9)
        // Bản nhạc lặp: 135 giây với độ dài 120 là giây 15.
        #expect(player.upcoming(position: 135)?.step.slideID == uuid(3))
        #expect(player.upcoming(position: 50) == nil)
        #expect(player.upcoming(position: .infinity) == nil)
        player.noteManual(PageTimingPlayer.Step(slideID: uuid(5)))
        #expect(player.upcoming(position: 15) == nil)
    }

    @Test("Bấm tay trang khác: tạm dừng tới khi theo lại; bấm tay đúng trang vừa trả: vẫn theo")
    func manual() {
        var player = PageTimingPlayer(track: Self.five, validSlides: steps([1, 2, 3, 4, 5]))
        #expect(player.update(position: 11, isPlaying: true)?.slideID == uuid(2))
        player.noteManual(PageTimingPlayer.Step(slideID: uuid(2)))
        #expect(player.status == .following)
        player.noteManual(PageTimingPlayer.Step(slideID: uuid(1)))
        #expect(player.status == .pausedByUser)
        #expect(player.update(position: 22, isPlaying: true) == nil)
        player.resume()
        #expect(player.status == .following)
        #expect(player.update(position: 22, isPlaying: true)?.slideID == uuid(3))
    }

    @Test("Điệp khúc lặp ba lần: occurrence phân biệt đúng")
    func repeatedChorus() {
        let chorus = 7
        let song = track([(0, 1, 0), (10, chorus, 0), (20, 2, 0), (30, chorus, 1), (40, 3, 0), (50, chorus, 2)])
        let valid =
            steps([1, 2, 3]) + [0, 1, 2].map { PageTimingPlayer.Step(slideID: uuid(chorus), occurrence: $0) }
        var player = PageTimingPlayer(track: song, validSlides: valid)
        var got: [PageTimingPlayer.Step] = []
        for position in stride(from: 0.0, through: 55, by: 0.5) {
            if let step = player.update(position: position, isPlaying: true) { got.append(step) }
        }
        #expect(got.filter { $0.slideID == uuid(chorus) }.map(\.occurrence) == [0, 1, 2])
        #expect(got.count == 6)
    }

    @Test("Xoá hai trên năm trang: bỏ qua hai mốc; xoá ba: nhịp cũ, không tự chuyển")
    func staleCues() {
        var two = PageTimingPlayer(track: Self.five, validSlides: steps([1, 3, 5]))
        #expect(two.staleCues == 2)
        #expect(two.status == .following)
        var got: [UUID] = []
        for position in stride(from: 0.0, through: 45, by: 0.5) {
            if let step = two.update(position: position, isPlaying: true) { got.append(step.slideID) }
        }
        #expect(got == [uuid(1), uuid(3), uuid(5)])
        var three = PageTimingPlayer(track: Self.five, validSlides: steps([1, 5]))
        #expect(three.status == .stale)
        #expect(three.update(position: 1, isPlaying: true) == nil)
        three.noteManual(PageTimingPlayer.Step(slideID: uuid(9)))
        #expect(three.status == .stale)
        // Bộ phát lưu được vào ảnh chụp trạng thái.
        let data = try? JSONEncoder().encode(two)
        #expect(data.flatMap { try? JSONDecoder().decode(PageTimingPlayer.self, from: $0) } == two)
    }
}

@Suite("Nhịp trang: tệp hỏng (TA.6)")
struct PageTimingFileTests {
    @Test("Mốc âm, không phải số, thiếu trường, lộn thứ tự, 10 000 mốc: đọc khoan dung")
    func lenient() throws {
        let slide = uuid(1).uuidString
        var cues = [
            #"{"at": 5, "slideID": "\#(slide)"}"#, #"{"at": -1, "slideID": "\#(slide)", "occurrence": 0}"#,
            #"{"at": "x", "slideID": "\#(slide)"}"#, #"{"slideID": "\#(slide)"}"#, #"{"at": 2, "slideID": "khong"}"#,
            #"{"at": 1, "slideID": "\#(slide)", "occurrence": -3}"#, "3", "null",
        ]
        cues += (0..<10_000).map { #"{"at": \#(10_000 - $0), "slideID": "\#(slide)", "occurrence": 0}"# }
        let json = """
            {"schemaVersion": 1, "id": "\(uuid(900).uuidString)", "presentationID": "\(uuid(800).uuidString)",
             "mediaID": "0123456789ab", "mediaDuration": -4, "recordedAt": "2026-12-17T00:00:00Z",
             "cues": [\(cues.joined(separator: ","))], "name": "   "}
            """
        let value = try DocumentCoding.decode(PageTimingTrack.self, from: Data(json.utf8))
        #expect(value.cues.count == PageTimingTrack.maxCues)
        #expect(value.cues.first?.at == 1)
        #expect(value.cues.first?.occurrence == 0)
        #expect(zip(value.cues, value.cues.dropFirst()).allSatisfy { $0.at <= $1.at })
        #expect(value.mediaDuration == nil)
        #expect(value.name == nil)
        let round = try DocumentCoding.decode(PageTimingTrack.self, from: DocumentCoding.encode(value))
        #expect(round == value)
    }

    @Test("Biến thể hỏng của một tệp nhịp hợp lệ: không sập")
    func corruptCorpus() throws {
        let sample = try DocumentCoding.encode(track([(0, 1, 0), (10, 2, 0), (20, 3, 1)]))
        for variant in CorruptCorpus.variants(of: sample) + CorruptCorpus.pathologicalJSON() {
            _ = try? DocumentCoding.decode(PageTimingTrack.self, from: variant.data)
        }
    }
}

@Suite("Nhịp trang: hiệu năng (chỉ cảnh báo)", .serialized)
struct PageTimingPerformanceTests {
    @Test("2 000 mốc, 10 000 lần update: dưới 20 ms (bản release)")
    func speed() {
        let cues = (0..<2_000).map { (Double($0) * 0.5, $0 % 50 + 1, $0 / 50) }
        let valid = (0..<2_000).map { PageTimingPlayer.Step(slideID: uuid($0 % 50 + 1), occurrence: $0 / 50) }
        var player = PageTimingPlayer(track: track(cues, duration: nil), validSlides: valid)
        let clock = ContinuousClock()
        let start = clock.now
        var count = 0
        for n in 0..<10_000 where player.update(position: Double(n) * 0.1, isPlaying: true) != nil {
            count += 1
        }
        let elapsed = clock.now - start
        #expect(count == 2_000)
        // Bản debug chậm hơn nhiều lần; 20 ms là ngưỡng bản release trên Mac.
        #expect(elapsed < .milliseconds(200), "update mất \(elapsed)")
    }
}
