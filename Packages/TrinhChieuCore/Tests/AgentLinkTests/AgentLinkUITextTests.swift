import Synchronization
import Testing

@testable import AgentLink

@Suite("Chữ giao diện của cổng Trợ lý", .serialized)
struct AgentLinkUITextTests {
    @Test("Tra nhiều lần không ăn thêm ngăn xếp (N1: hàm cất trong Mutex bị bọc thêm một lớp mỗi lần tra)")
    func repeatedLookupKeepsStackFlat() throws {
        let key = "n1 kiểm ngăn xếp"
        let addresses = Mutex<[UInt]>([])
        // Suite khác chạy song song cũng tra qua bộ này: phải điền chữ y như khi chưa gắn bộ tra.
        AgentLinkUIText.setLookup { asked, arguments in
            var marker = 0
            let address = withUnsafeMutablePointer(to: &marker) { UInt(bitPattern: $0) }
            if asked == key { addresses.withLock { $0.append(address) } }
            return AgentLinkUIText.fill(asked, arguments)
        }
        defer { AgentLinkUIText.setLookup(nil) }
        for _ in 0..<2_000 {
            _ = AgentLinkUIText.t(key)
        }
        let seen = addresses.withLock { $0 }
        let first = try #require(seen.first)
        let last = try #require(seen.last)
        #expect(seen.count == 2_000)
        #expect(max(first, last) - min(first, last) < 1_024)
    }
}
