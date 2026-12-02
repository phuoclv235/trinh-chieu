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
        return forced + other + (try? JSONSerialization.data(withJSONObject: [])).map(\.count) ?? 0
    }
}
