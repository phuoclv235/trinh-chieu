import CoreGraphics
import Testing

@testable import TrinhChieu

/// Ô đầu dòng của ô Lớp (Phuoc 2026-12-30): rộng cố định theo chiều cao dòng để tên lớp mọi dòng thẳng hàng; khối
/// sóng Âm thanh luôn trong giới hạn vẽ được.
@MainActor
@Suite("Ô Lớp: ô đầu dòng và khối sóng")
struct LayerRowLeadTests {
    @Test("Ô đầu dòng 16:9 theo chiều cao, tối đa 68, ô hẹp thì 30")
    func leadWidth() {
        #expect(LayerRow.leadWidth(height: 26, tight: false) == 46)
        #expect(LayerRow.leadWidth(height: 38, tight: false) == 68)
        #expect(LayerRow.leadWidth(height: 48, tight: false) == 68)
        #expect(LayerRow.leadWidth(height: 48, tight: true) == 30)
    }

    @Test("Sáu dòng vừa khay: đủ chỗ khe 4, dòng 26 tới 48; ô thấp khe 2, dòng co tới 20 thay vì cuộn")
    func rowFit() {
        #expect(LayerBar.rowFit(available: 400).height == 48)
        #expect(LayerBar.rowFit(available: 400).gap == 4)
        #expect(LayerBar.rowFit(available: 6 * 30 + 20).height == 30)
        #expect(LayerBar.rowFit(available: 6 * 30 + 20).gap == 4)
        #expect(LayerBar.rowFit(available: 6 * 26 + 20).height == 26)
        #expect(LayerBar.rowFit(available: 6 * 26 + 20).gap == 4)
        for available in stride(from: CGFloat(130), through: 175, by: 1) {
            let fit = LayerBar.rowFit(available: available)
            #expect(fit.gap == 2)
            #expect(fit.height * 6 + fit.gap * 5 <= available)
            #expect(fit.height >= 20 && fit.height <= 26)
        }
        #expect(LayerBar.rowFit(available: 100).height == 20)
        #expect(LayerBar.rowFit(available: 100).gap == 2)
    }

    @Test("Mức vạch sóng luôn trong 0,15...1 và đổi theo thời gian")
    func waveLevels() {
        var seen = Set<Int>()
        for step in 0..<400 {
            let time = Double(step) * 0.083
            for index in 0..<8 {
                let level = AudioWaveBox.level(index, time: time)
                #expect(level >= 0.15 && level <= 1)
                seen.insert(Int(level * 20))
            }
        }
        #expect(seen.count > 5)
    }
}
