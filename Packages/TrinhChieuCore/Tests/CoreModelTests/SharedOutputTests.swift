import Foundation
import Testing

@testable import CoreModel

@Suite("Chia sẻ hình (TX.1): kiểu nền, cài đặt, kế hoạch gắn, bộ canh giữ LED")
struct SharedOutputTests {
    static func scene(_ kinds: [LayerKind]) -> RenderScene {
        let layers = kinds.map { kind in
            RenderLayer(
                kind: kind, contentID: UUID(),
                items: [.color(.black, frame: PixelRect(size: .fullHD))])
        }
        return RenderScene(revision: 7, canvasSize: .fullHD, layers: layers, transition: .cut)
    }

    @Test("Như màn chiếu giữ nguyên cảnh; Bỏ nền chỉ bỏ lớp Nền; Chỉ chữ giữ Trang chiếu, Lớp phủ, Thông báo, Che")
    func filtering() {
        let all = LayerKind.allCases
        let scene = Self.scene(all)
        #expect(scene.filtered(for: .asOutput) == scene)
        #expect(scene.filtered(for: .noBackground).layers.map(\.kind) == all.filter { $0 != .background })
        #expect(
            scene.filtered(for: .textAndOverlays).layers.map(\.kind) == [.slide, .overlay, .message, .mask])
        let filtered = scene.filtered(for: .textAndOverlays)
        #expect(filtered.revision == 7 && filtered.canvasSize == .fullHD && filtered.transition == scene.transition)
        #expect(!SharedOutputFill.asOutput.isTransparent)
        #expect(SharedOutputFill.noBackground.isTransparent && SharedOutputFill.textAndOverlays.isTransparent)
    }

    @Test("Cảnh trống và cảnh chỉ có nền: kiểu trong suốt ra cảnh không lớp nào")
    func emptyScenes() {
        let empty = RenderScene.empty(canvas: .fullHD)
        #expect(empty.filtered(for: .textAndOverlays).layers.isEmpty)
        #expect(empty.filtered(for: .noBackground).layers.isEmpty)
        #expect(empty.filtered(for: .asOutput) == empty)
    }

    @Test("Lớp có khe (vùng của Cảnh đầu ra) lọc theo loại, thứ tự giữ nguyên")
    func keyedLayers() {
        let key = UUID()
        var scene = Self.scene([.background, .slide, .clip, .slide])
        scene.layers[3].key = key
        let result = scene.filtered(for: .textAndOverlays)
        #expect(result.layers.map(\.kind) == [.slide, .slide])
        #expect(result.layers[1].key == key)
    }

    @Test("Cài đặt khứ hồi JSON; thiếu khối là tắt kèm một hình mặc định; giá trị lạ về mặc định")
    func settingsCoding() throws {
        let settings = SharedOutputSettings(
            enabled: true,
            outputs: [
                .init(name: "Lời", target: .broadcast, fill: .noBackground, size: .uhd2160, frameRate: 60),
                .init(name: "LED", fill: .asOutput),
            ])
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(SharedOutputSettings.self, from: data) == settings)
        let empty = try JSONDecoder().decode(SharedOutputSettings.self, from: Data("{}".utf8))
        #expect(empty == .default)
        #expect(!empty.enabled && empty.outputs.count == 1 && empty.outputs[0].fill == .textAndOverlays)
        let odd = """
            {"enabled":"có","outputs":[{"name":"A","fill":"alpha","size":"8k","frameRate":24,"target":"zoom"},
            42, {"name":"B"}]}
            """
        let decoded = try JSONDecoder().decode(SharedOutputSettings.self, from: Data(odd.utf8))
        #expect(!decoded.enabled)
        #expect(decoded.outputs.map(\.name) == ["A", "B"])
        #expect(decoded.outputs[0].fill == .textAndOverlays && decoded.outputs[0].size == .hd1080)
        #expect(decoded.outputs[0].frameRate == 30 && decoded.outputs[0].target == .program)
    }

    @Test("Kế hoạch: tắt là rỗng; bỏ hình thứ ba; tên rỗng, trùng, dài, ký tự điều khiển được chuẩn hoá")
    func planning() {
        let canvas: (OutputTarget) -> PixelSize = { _ in PixelSize(width: 3840, height: 2160) }
        var settings = SharedOutputSettings(
            enabled: false, outputs: [.init(name: "  "), .init(name: "lời trong suốt"), .init(name: "C")])
        #expect(SharedOutputPlanner.plans(for: settings, canvas: canvas).isEmpty)
        settings.enabled = true
        let plans = SharedOutputPlanner.plans(for: settings, canvas: canvas)
        #expect(plans.map(\.outputID) == ["share-1", "share-2"])
        #expect(plans.map(\.serverName) == ["Lời trong suốt", "lời trong suốt 2"])
        #expect(plans[0].pixelSize == PixelSize(width: 1920, height: 1080))
        let long = String(repeating: "Bài ca ", count: 20)
        #expect(SharedOutputPlanner.cleanName(long, index: 0).count <= SharedOutputPlanner.maxNameLength)
        #expect(SharedOutputPlanner.cleanName("Lời\u{0007}\nmới", index: 0) == "Lờimới")
        #expect(SharedOutputPlanner.cleanName("", index: 1) == "Màn LED")
        #expect(SharedOutputPlanner.cleanName("", index: 5) == "Hình chia sẻ 6")
    }

    @Test("Cỡ: 1080p, 4K, bằng khung vẽ (cạnh chẵn, thu về 4K khi khung lạ quá lớn, khung hỏng về 2 × 2)")
    func sizes() {
        let p = SharedOutputPlanner.self
        #expect(p.pixelSize(.uhd2160, canvas: .fullHD) == PixelSize(width: 3840, height: 2160))
        #expect(
            p.pixelSize(.sameAsOutput, canvas: PixelSize(width: 1281, height: 721))
                == PixelSize(width: 1280, height: 720))
        #expect(
            p.pixelSize(.sameAsOutput, canvas: PixelSize(width: 7680, height: 2160))
                == PixelSize(width: 3840, height: 1080))
        #expect(
            p.pixelSize(.sameAsOutput, canvas: PixelSize(width: .nan, height: -5)) == PixelSize(width: 2, height: 2))
    }

    @Test("Bộ canh: bận 3 giây thì giảm nhịp, vẫn bận 10 giây thì dừng, yên 30 giây thì nâng từng bậc")
    func governorSteps() {
        var g = SharedOutputGovernor()
        var t: Duration = .zero
        func step(_ p: OutputPressure, seconds: Int) {
            for _ in 0..<seconds {
                g.observe(pressure: p, now: t)
                t += .seconds(1)
            }
        }
        step(.strained, seconds: 3)
        #expect(g.tier == .full)
        step(.strained, seconds: 1)
        #expect(g.tier == .reduced)
        #expect(g.notice == "Hệ thống giảm nhịp hình chia sẻ để giữ màn LED")
        #expect(SharedOutputTier.reduced.frameRate(chosen: 60) == 15)
        step(.strained, seconds: 9)
        #expect(g.tier == .reduced)
        step(.strained, seconds: 1)
        #expect(g.tier == .paused)
        step(.normal, seconds: 30)
        #expect(g.tier == .paused)
        step(.normal, seconds: 1)
        #expect(g.tier == .reduced)
        step(.normal, seconds: 31)
        #expect(g.tier == .full && g.notice == nil)
    }

    @Test("Bộ canh: quá tải 2 giây thì dừng ngay; nâng hụt thì lần chờ sau gấp đôi; đặt lại về đủ nhịp")
    func governorEmergencyAndBackoff() {
        var g = SharedOutputGovernor()
        var t: Duration = .zero
        func step(_ p: OutputPressure, seconds: Int) {
            for _ in 0..<seconds {
                g.observe(pressure: p, now: t)
                t += .seconds(1)
            }
        }
        step(.overloaded, seconds: 3)
        #expect(g.tier == .paused)
        step(.normal, seconds: 31)
        #expect(g.tier == .reduced)
        // Nâng hụt: quá tải lại ngay sau khi nâng.
        step(.overloaded, seconds: 3)
        #expect(g.tier == .paused)
        step(.normal, seconds: 31)
        #expect(g.tier == .paused)
        step(.normal, seconds: 30)
        #expect(g.tier == .reduced)
        g.reset(now: t)
        #expect(g.tier == .full)
        // Đồng hồ đi lùi không làm hỏng trạng thái.
        g.observe(pressure: .strained, now: .zero)
        #expect(g.tier == .full)
    }

    @Test("Câu chữ: số app nhận, tên kiểu nền và nguồn")
    func texts() {
        #expect(SharedOutputText.clientsStatus(0) == "Chưa app nào nhận")
        #expect(SharedOutputText.clientsStatus(1) == "1 app đang nhận")
        #expect(SharedOutputText.clientsStatus(3) == "3 app đang nhận")
        #expect(SharedOutputText.fillName(.textAndOverlays) == "Chỉ chữ và lớp phủ")
        #expect(SharedOutputText.targetName(.broadcast) == "Hình gửi Zoom")
        #expect(SharedOutputText.governorNotice(.full) == nil)
    }
}
