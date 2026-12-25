import CoreModel
import Foundation
import Testing

@testable import NodeSync

/// Dò lỗi 25/12, C2: máy lạ gửi `POST /node/report` có số cỡ 1e300 làm máy chủ văng vì `Int(Double)` không kẹp. Số
/// đi qua JSON không qua `init` làm sạch, nên chỗ hiện chữ phải tự kẹp.
@Suite("C2: số quá lớn trong báo cáo máy con không làm văng máy chủ")
struct NodeHugeNumberTests {
    private static let huge: [Double] = [1e300, -1e300, .infinity, -.infinity, .nan, 9.3e18, -9.3e18]

    @Test("Chữ hiện số, thời lượng, dung lượng, tỉ lệ khung chịu số cực lớn")
    func hostText() {
        for value in Self.huge {
            _ = NodeHostText.decimal(value)
            _ = NodeHostText.duration(value)
            _ = NodeHostText.aspect(PixelSize(width: value, height: 1080))
            _ = NodeHostText.aspect(PixelSize(width: 1920, height: value))
        }
        #expect(NodeHostText.decimal(0.44) == "0,4")
        #expect(NodeHostText.duration(.infinity) == NodeHostText.duration(0))
    }

    @Test("Bảng sẵn sàng với tần số quét 1e300 đọc từ JSON")
    func readinessFromJSON() throws {
        let json = Data(#"{"id":"A","name":"Màn","pixelSize":[1e300,1e300],"refreshRate":1e300}"#.utf8)
        let display = try JSONDecoder().decode(NodeDisplay.self, from: json)
        #expect(display.refreshRate == 1e300)
        var input = NodeRemoteReadinessInput()
        input.displays = 1
        input.assignedDisplays = 1
        input.minRefreshHz = display.refreshRate
        let row = NodeRemoteReadiness.findings(input).first { $0.check == .displays }
        #expect(row?.level == .ok)
        #expect(row?.values.last == String(Int.max))
    }
}
