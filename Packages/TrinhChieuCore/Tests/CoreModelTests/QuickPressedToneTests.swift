import Foundation
import Testing

@testable import CoreModel

/// Số dập Ép tối (Phuoc chọn 2027-01-02): số phải đọc rõ trên mọi hình, kể cả nền trắng, đỏ gắt, vàng chói.
struct QuickPressedToneTests {
    typealias RGB = QuickPressedTone.RGB

    /// Các nền khó của mẫu `so-dap-moi`: trắng, đen, đỏ gắt, vàng, xanh trời sáng, xám giữa, tím, lục.
    let hard: [RGB] = [
        (1, 1, 1), (0, 0, 0), (0.95, 0.1, 0.1), (1, 0.9, 0.1), (0.55, 0.8, 1), (0.5, 0.5, 0.5), (0.5, 0.2, 0.8),
        (0.1, 0.7, 0.3),
    ]

    @Test func everyToneStaysDark() {
        for color in hard {
            let toned = QuickPressedTone.tone(color)
            let lightness = QuickPressedTone.toHSL(toned).lightness
            #expect(lightness >= 0.099 && lightness <= QuickPressedTone.lightnessCap + 0.001)
        }
    }

    @Test func numberReadsOnEveryHardBackground() {
        for color in hard {
            let toned = QuickPressedTone.tone(color)
            let number = QuickPressedTone.number(dominant: color)
            // Mức AA của WCAG cho chữ lớn là 3:1, chữ thường 4,5:1; nền trắng ép tối là ca khó nhất (khoảng 5,3:1).
            #expect(QuickPressedTone.contrast(number, toned) >= 4.5)
        }
    }

    /// Hoa văn dày (xen trắng và màu gắt từng điểm ảnh): số theo sắc chủ đạo của cả hình vẫn đọc rõ trên điểm ảnh sáng
    /// nhất sau khi ép, kể cả khi chưa làm nhoè.
    @Test func numberReadsOnDensePattern() {
        let pattern: [RGB] = (0..<64).map { index in
            [(1, 1, 1), (0.95, 0.1, 0.1), (1, 0.9, 0.1), (0.1, 0.2, 0.95)][index % 4]
        }
        let number = QuickPressedTone.number(dominant: QuickPressedTone.dominant(pattern))
        for color in pattern {
            #expect(QuickPressedTone.contrast(number, QuickPressedTone.tone(color)) >= 4.5)
        }
    }

    /// Thân số dập chìm (mức 2: đỉnh tối tới 30 %): từ đỉnh tới đáy đạt 4,5:1 trên 8 nền khó; hình tối được tối đủ đỉnh.
    @Test func debossedFaceReadsOnEveryHardBackground() {
        for color in hard {
            let face = QuickPressedTone.face(dominant: color, brightest: color, maxDarkening: 0.3)
            let toned = QuickPressedTone.tone(color)
            #expect(QuickPressedTone.contrast(face.top, toned) >= 4.5)
            #expect(QuickPressedTone.contrast(face.bottom, toned) >= 4.5)
            #expect(QuickPressedTone.luminance(face.top) <= QuickPressedTone.luminance(face.bottom))
        }
        let black = QuickPressedTone.face(dominant: (0, 0, 0), brightest: (0, 0, 0), maxDarkening: 0.3)
        #expect(abs(black.top.red - black.bottom.red * 0.7) < 0.001)
    }

    /// Hoa văn dày: đỉnh số tính theo điểm sáng nhất của hình, nên vẫn đạt trên mọi điểm ảnh.
    @Test func debossedFaceReadsOnDensePattern() {
        let pattern: [RGB] = (0..<64).map { index in
            [(0.1, 0.1, 0.1), (0.95, 0.1, 0.1), (1, 0.9, 0.1), (1, 1, 1)][index % 4]
        }
        // Vàng ép ra sáng hơn trắng ép (trắng chạm trần độ sáng), nên điểm sáng nhất là vàng.
        let brightest = QuickPressedTone.brightest(pattern)
        #expect(brightest.red == 1 && brightest.green == 0.9)
        let face = QuickPressedTone.face(
            dominant: QuickPressedTone.dominant(pattern), brightest: brightest, maxDarkening: 0.3)
        for color in pattern {
            #expect(QuickPressedTone.contrast(face.top, QuickPressedTone.tone(color)) >= 4.5)
        }
    }

    @Test func toneKeepsHue() {
        let red = QuickPressedTone.tone((0.95, 0.1, 0.1))
        #expect(red.red > red.green && red.red > red.blue)
        let blue = QuickPressedTone.tone((0.2, 0.4, 0.95))
        #expect(blue.blue > blue.red)
    }

    @Test func dominantPrefersSaturatedPixels() {
        // Nửa xám, một ít đỏ rực: sắc chủ đạo ngả đỏ.
        let samples: [RGB] = Array(repeating: (0.5, 0.5, 0.5), count: 6) + [(0.9, 0.1, 0.1), (0.9, 0.1, 0.1)]
        let dominant = QuickPressedTone.dominant(samples)
        #expect(dominant.red > dominant.green + 0.1)
        let empty = QuickPressedTone.dominant([RGB]())
        #expect(empty.red == 0.5 && empty.green == 0.5)
    }

    @Test func hslRoundTrips() {
        for color in hard {
            let hsl = QuickPressedTone.toHSL(color)
            let back = QuickPressedTone.fromHSL(hue: hsl.hue, saturation: hsl.saturation, lightness: hsl.lightness)
            #expect(abs(back.red - color.red) < 1e-9)
            #expect(abs(back.green - color.green) < 1e-9)
            #expect(abs(back.blue - color.blue) < 1e-9)
        }
    }

    @Test func cubeHasOneEntryPerCell() {
        let cube = QuickPressedTone.cube(size: 16)
        #expect(cube.count == 16 * 16 * 16 * 4)
        // Ô cuối (trắng) ép về xám tối.
        let last = Array(cube.suffix(4))
        #expect(last[0] > 0.21 && last[0] < 0.23 && last[3] == 1)
        // Số không hợp lệ không văng.
        let odd = QuickPressedTone.tone((.nan, 2, -1))
        #expect(odd.red.isFinite && odd.green.isFinite)
    }
}

/// In số đo mặt số trên 8 nền khó (chạy tay: `TC_PRINT_DEBOSS=1 swift test --filter printDebossTable`).
@Test func printDebossTable() {
    guard ProcessInfo.processInfo.environment["TC_PRINT_DEBOSS"] == "1" else { return }
    let names = ["trắng", "đen", "đỏ gắt", "vàng", "xanh trời", "xám giữa", "tím", "lục"]
    for (name, color) in zip(names, QuickPressedToneTests().hard) {
        let face = QuickPressedTone.face(dominant: color, brightest: color, maxDarkening: 0.3)
        let toned = QuickPressedTone.tone(color)
        let top = QuickPressedTone.contrast(face.top, toned)
        let bottom = QuickPressedTone.contrast(face.bottom, toned)
        let darkening = 1 - face.top.red / max(face.bottom.red, 0.0001)
        print(
            "DEBOSS \(name) nền L=\(QuickPressedTone.toHSL(toned).lightness) đỉnh tối \(darkening) đỉnh \(top) đáy \(bottom)"
        )
    }
}
