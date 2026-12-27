// Tệp mẫu vi phạm cho scripts/tests/lint-do-ben-test.sh. Mỗi dòng có "VI PHẠM" phải bị báo đúng một lần.
import Foundation

final class Mau {
    unowned let owner: AnyObject  // VI PHẠM
    init(owner: AnyObject) { self.owner = owner }

    func chay(data: Data, items: [String: Int], any: Any) throws -> Int {
        let value = try! JSONSerialization.jsonObject(with: data)  // VI PHẠM
        let number = items["a"]!  // VI PHẠM
        let text = String(describing: value).randomElement()!  // VI PHẠM
        let cast = any as! Int  // VI PHẠM
        precondition(number > 0)  // VI PHẠM
        if cast < 0 { preconditionFailure("âm") }  // VI PHẠM
        if text == "x" { fatalError("x") }  // VI PHẠM
        let url = URL(string: "https://" + "a.b")!  // VI PHẠM
        let index = Dictionary(uniqueKeysWithValues: items.map { ($0.key, $0.value) })  // VI PHẠM
        let wide = Int((Double(number) * 1e300).rounded())  // VI PHẠM
        let low = Int64(floor(Double(cast)))  // VI PHẠM
        return number + cast + url.path.count + index.count + wide + Int(low)
    }

    // Tên máy qua DNS: có thể chờ mạng hàng chục giây.
    func tenMay() -> String {
        let host = ProcessInfo.processInfo.hostName  // VI PHẠM
        let other = Host.current().localizedName ?? ""  // VI PHẠM
        return host + other
    }

    // TR.9 mục 3.3: nuốt lỗi im lặng.
    func imLang(data: Data) {
        try? data.write(to: URL(fileURLWithPath: "/tmp/x"))  // VI PHẠM
        _ = try? JSONSerialization.jsonObject(with: data)  // VI PHẠM
        do { try data.write(to: URL(fileURLWithPath: "/tmp/y")) } catch {}  // VI PHẠM
        do {
            try data.write(to: URL(fileURLWithPath: "/tmp/z"))
        } catch {  // VI PHẠM
            // chỉ có chú thích thường vẫn là im lặng
        }
    }
}
