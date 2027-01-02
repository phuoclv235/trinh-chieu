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
            #expect(lightness >= 0.099 && lightness <= 0.301)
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
        #expect(last[0] > 0.29 && last[0] < 0.31 && last[3] == 1)
        // Số không hợp lệ không văng.
        let odd = QuickPressedTone.tone((.nan, 2, -1))
        #expect(odd.red.isFinite && odd.green.isFinite)
    }
}
