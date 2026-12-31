import Testing

@testable import TrinhChieu

/// Viền Tập dượt bo theo góc cửa sổ (Phuoc 31/12): bảng dự phòng khi không đọc được bán kính thật.
@MainActor struct WindowCornerTests {
    @Test func fallbackBeforeMacOS26IsTen() {
        #expect(WindowCornerRadius.fallback(hasToolbar: true, majorVersion: 15) == 10)
        #expect(WindowCornerRadius.fallback(hasToolbar: false, majorVersion: 15) == 10)
    }

    @Test func fallbackOnMacOS26DependsOnToolbar() {
        #expect(WindowCornerRadius.fallback(hasToolbar: true, majorVersion: 26) == 26)
        #expect(WindowCornerRadius.fallback(hasToolbar: false, majorVersion: 26) == 16)
        #expect(WindowCornerRadius.fallback(hasToolbar: true, majorVersion: 27) == 26)
    }
}
