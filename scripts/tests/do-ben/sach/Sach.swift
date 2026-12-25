// Tệp mẫu sạch cho scripts/tests/lint-do-ben-test.sh: các mẫu trông giống nhưng hợp lệ.
import Foundation

final class Sach {
    weak var owner: AnyObject?
    static let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    static let endpoint = URL(string: "wss://example.invalid/v1")!

    func chay(items: [String: Int], any: Any) -> Int {
        // Chú thích nhắc try! và fatalError( không tính.
        let label = "chuỗi có try! và )! không tính"
        assert(items.count >= 0)
        guard let number = items["a"], let cast = any as? Int else { return 0 }
        if (number)!=cast { return label.count }
        // do-ben: cho phép, ví dụ ngoại lệ có lý do ở dòng trên
        let forced = items["b"]!
        let other = items["c"]!  // do-ben: cho phép, ví dụ ngoại lệ cuối dòng
        let merged = Dictionary(items.map { ($0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
        let clamped = Int(saturating: (Double(number) * 1e300).rounded())
        let plain = Int(label.count) + Int(exactly: 2.0)!.signum()  // do-ben: cho phép, hằng
        _ = (merged, clamped, plain)
        return forced + other + (try? JSONSerialization.data(withJSONObject: [])).map(\.count) ?? 0
    }
}
