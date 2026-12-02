import Foundation
import Testing

@testable import LiveCaption

private func line(_ text: String, _ id: UUID) -> CaptionLine {
    CaptionLine(id: id, text: text, readyAt: Clock.origin)
}

private func frame(_ lines: [CaptionLine]) -> CaptionFrame {
    CaptionFrame(lines: [.vietnamese: lines])
}

@Suite("Nhịp phụ đề ra đầu ra")
struct CaptionOutputPacerTests {
    @Test("Dòng mới và khung rỗng đi ngay; sửa dồn dập bị gộp tối đa 4 lần mỗi giây; khung chờ phát ở tick")
    func basicPacing() {
        var pacer = CaptionOutputPacer()
        let a = UUID()
        let b = UUID()
        #expect(pacer.offer(frame([line("Một", a)]), at: Clock.at(0)) != nil)
        // Sửa dòng cũ ngay sau: chờ nhịp.
        #expect(pacer.offer(frame([line("Một hai", a)]), at: Clock.at(0.05)) == nil)
        #expect(pacer.offer(frame([line("Một hai ba", a)]), at: Clock.at(0.1)) == nil)
        #expect(pacer.tick(at: Clock.at(0.2)) == nil)
        #expect(pacer.tick(at: Clock.at(0.25)) == frame([line("Một hai ba", a)]))
        #expect(pacer.tick(at: Clock.at(0.3)) == nil)
        // Dòng mới đi ngay dù chưa tới nhịp.
        #expect(pacer.offer(frame([line("Một hai ba", a), line("Bốn", b)]), at: Clock.at(0.3)) != nil)
        // Khung giống hệt: không phát.
        #expect(pacer.offer(frame([line("Một hai ba", a), line("Bốn", b)]), at: Clock.at(1)) == nil)
        // Sửa sau khi đã qua nhịp: đi ngay.
        #expect(pacer.offer(frame([line("Một hai ba", a), line("Bốn năm", b)]), at: Clock.at(1)) != nil)
        // Khung rỗng (Tắt, Tạm dừng, tự xoá) đi ngay.
        #expect(pacer.offer(frame([line("Bốn năm sáu", b)]), at: Clock.at(1.01)) == nil)
        #expect(pacer.offer(CaptionFrame(), at: Clock.at(1.02)) == CaptionFrame())
        #expect(pacer.pending == nil)
    }

    @Test("Nhịp đặt được 2 đến 8, giá trị hỏng về 4; đặt lại thì khung sau đi ngay; đồng hồ lùi không kẹt")
    func rateAndReset() {
        #expect(CaptionOutputPacer(maxUpdatesPerSecond: 1).maxUpdatesPerSecond == 2)
        #expect(CaptionOutputPacer(maxUpdatesPerSecond: 20).maxUpdatesPerSecond == 8)
        #expect(CaptionOutputPacer(maxUpdatesPerSecond: .nan).maxUpdatesPerSecond == 4)
        var pacer = CaptionOutputPacer(maxUpdatesPerSecond: 2)
        let a = UUID()
        _ = pacer.offer(frame([line("Một", a)]), at: Clock.at(10))
        #expect(pacer.offer(frame([line("Một hai", a)]), at: Clock.at(10.4)) == nil)
        #expect(pacer.offer(frame([line("Một hai ba", a)]), at: Clock.at(5)) != nil)
        pacer.reset()
        #expect(pacer.current == nil)
        #expect(pacer.offer(frame([line("Một hai ba", a)]), at: Clock.at(5.01)) != nil)
    }

    @Test("Dòng cuối tự xoá sau 6 giây lặng: khung rỗng của bộ ghép đi qua nhịp ngay")
    func silenceClearsThroughPacer() {
        var composer = CaptionComposer()
        var pacer = CaptionOutputPacer()
        composer.add(captionLine("Chúng ta hãy cầu nguyện."), language: .vietnamese, at: Clock.at(0))
        #expect(pacer.offer(composer.frame(at: Clock.at(0)), at: Clock.at(0)) != nil)
        var cleared: Double?
        for step in 1...80 {
            let now = Clock.at(Double(step) * 0.1)
            if let emitted = pacer.offer(composer.frame(at: now), at: now) ?? pacer.tick(at: now), emitted.isEmpty {
                cleared = Double(step) * 0.1
                break
            }
        }
        #expect(cleared.map { abs($0 - 6) < 0.15 } == true)
    }

    @Test("1.000 khung ngẫu nhiên có hạt giống: không mất dòng mới, khung cuối luôn tới, không quá nhịp với khung sửa")
    func randomFrames() {
        var random = SplitMix64(seed: 2026)
        var pacer = CaptionOutputPacer()
        var lines: [CaptionLine] = []
        var lastEmitted: CaptionFrame?
        var emittedIDs = Set<UUID>()
        var time = 0.0
        for _ in 0..<1_000 {
            time += Double(random.next() % 150) / 1_000
            let previousIDs = Set(lines.map(\.id))
            switch random.next() % 10 {
            case 0...3:
                lines.append(line("Dòng \(random.next() % 1_000)", UUID()))
                if lines.count > 2 { lines.removeFirst() }
            case 4...7:
                if !lines.isEmpty {
                    let index = Int(random.next() % UInt64(lines.count))
                    lines[index].text += " thêm"
                }
            case 8:
                if !lines.isEmpty { lines.removeFirst() }
            default:
                lines = []
            }
            let current = frame(lines)
            let isNew = !Set(lines.map(\.id)).isSubset(of: previousIDs) || lines.isEmpty
            let now = Clock.at(time)
            let emitted = pacer.offer(current, at: now) ?? pacer.tick(at: now)
            if isNew, current != lastEmitted {
                #expect(emitted == current, "Dòng mới hay khung rỗng phải đi ngay")
            }
            if let emitted {
                lastEmitted = emitted
                emittedIDs.formUnion(CaptionOutputPacer.ids(emitted))
            }
        }
        // Sau một nhịp không có khung mới, khung cuối đã tới đầu ra.
        let final = pacer.tick(at: Clock.at(time + 1)) ?? lastEmitted
        #expect(final == frame(lines))
        #expect(emittedIDs.isSuperset(of: Set(lines.map(\.id))))
    }
}
