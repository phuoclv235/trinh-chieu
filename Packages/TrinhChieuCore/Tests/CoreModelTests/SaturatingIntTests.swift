import CoreModel
import Testing

@Suite("Int(saturating:): đổi số thực sang số nguyên không văng")
struct SaturatingIntTests {
    @Test("NaN, vô hạn, ngoài khoảng và số thường")
    func values() {
        #expect(Int(saturating: .nan) == 0)
        #expect(Int(saturating: .infinity) == .max)
        #expect(Int(saturating: -.infinity) == .min)
        #expect(Int(saturating: 1e300) == .max)
        #expect(Int(saturating: -1e300) == .min)
        #expect(Int(saturating: Double(Int.max)) == .max)
        #expect(Int(saturating: Double(Int.min)) == .min)
        #expect(Int(saturating: 9.2e18) == 9_200_000_000_000_000_000)
        #expect(Int(saturating: 2.9) == 2)
        #expect(Int(saturating: -2.9) == -2)
    }
}
