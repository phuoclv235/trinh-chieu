import Foundation
import Testing

@testable import ControlWeb

@Suite("Giai đoạn 5 X4: ba tệp của trang remote")
struct RemoteAssetsTests {
    static func text(_ data: Data?) -> String {
        data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    @Test("Đủ ba tệp trong gói, gọn dưới 60 KB")
    func bundled() {
        let assets = RemoteAssets.bundled
        let sizes = [assets.index, assets.script, assets.style].map { $0?.count ?? 0 }
        #expect(sizes.allSatisfy { $0 > 0 })
        #expect(sizes.reduce(0, +) < 60_000)
    }

    @Test("Không tải gì từ ngoài, không mã nội tuyến, không kiểu nội tuyến, không innerHTML")
    func selfContained() {
        let assets = RemoteAssets.bundled
        let html = Self.text(assets.index)
        let script = Self.text(assets.script)
        let style = Self.text(assets.style)
        for source in [html, script, style] {
            #expect(!source.contains("http://") && !source.contains("https://"))
            #expect(!source.contains("@import"))
        }
        #expect(!script.contains("innerHTML") && !script.contains("insertAdjacentHTML") && !script.contains("eval("))
        #expect(!script.contains("document.write") && !script.contains("new Function"))
        #expect(!script.contains(".style."), "kiểu nội tuyến bị CSP chặn")
        #expect(html.range(of: #"\son[a-z]+\s*="#, options: .regularExpression) == nil)
        let scripts = html.components(separatedBy: "<script").dropFirst()
        #expect(scripts.count == 1)
        #expect(scripts.allSatisfy { $0.hasPrefix(" src=") })
        #expect(!html.contains("<style") && !html.contains("style=\""))
    }

    @Test("Trang gửi đúng tên hành động và đường của giao thức")
    func protocolNames() {
        let script = Self.text(RemoteAssets.bundled.script)
        for name in [
            "/remote/pair", "/remote/events", "/remote/do", "/remote/state", "\"next\"", "\"previous\"", "goToSlide",
            "goToPlanItem", "quickSlot", "runQuickItem", "clearLayer", "clearAll", "toggleAudioPause", "resync",
            "revoked", "lastSeq",
        ] {
            #expect(script.contains(name), "\(name)")
        }
    }

    @Test("Trang giữ lời văn của mẫu đã duyệt")
    func approvedCopy() {
        let page = Self.text(RemoteAssets.bundled.index) + Self.text(RemoteAssets.bundled.script)
        for copy in [
            "Ghép điện thoại với Hệ thống", "Tên thiết bị này", "Chỉ dùng được trong Wi-Fi của ban kỹ thuật.",
            "Thiết bị này đã bị gỡ", "Nhập mã ghép mới", "Mất kết nối với máy trình chiếu", "Máy trình chiếu đang Khoá",
            "Đang lên màn", "Trang kế", "Chương trình", "Bấm nhanh", "Xoá tất cả", "Chỉ sang trang",
            "Điều khiển đầy đủ",
        ] {
            #expect(page.contains(copy), "\(copy)")
        }
    }
}
