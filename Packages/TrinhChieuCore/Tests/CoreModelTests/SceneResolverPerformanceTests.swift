import Foundation
import Testing

@testable import CoreModel

/// Nghiệm thu 4 của T1.5: dựng cảnh cho một trang bình thường dưới 0,5 ms (trung bình 1.000 lần, đo trên Linux CI).
/// Số đo ghi ra luồng lỗi chuẩn (dòng "ĐO HIỆU NĂNG"). Máy ảo macOS của GitHub Actions dao động mạnh nên chỉ áp ngưỡng
/// chặn thoái lui lớn (gấp 4 lần).
@MainActor @Suite("SceneResolver: hiệu năng", .serialized)
struct SceneResolverPerformanceTests {
    #if os(Linux)
        static let budget: Duration = .microseconds(500)
    #else
        static let budget: Duration = .milliseconds(2)
    #endif

    @Test("resolve một trang bài hát (nền video của mẫu, chữ có ô mẫu) trung bình dưới 0,5 ms")
    func resolveBudget() {
        let library = ResolverLibrary()
        let resolver = SceneResolver()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let live = LivePosition(source: library.songSource, slideIndex: 0, slideID: fixedID(1), wentLiveAt: start)
        let theme = library.theme
        let state = ShowState(
            live: live,
            layers: [.background: .background(theme.background, origin: theme.id), .slide: .slide(slideID: fixedID(1))])
        // Làm nóng: lần đầu nạp lịch, bộ nhớ đệm của Foundation.
        _ = resolver.resolve(state: state, provider: library.provider, now: start)
        let iterations = 1_000
        var layerCount = 0
        let elapsed = ContinuousClock().measure {
            for index in 0..<iterations {
                let now = start.addingTimeInterval(Double(index))
                layerCount += resolver.resolve(state: state, provider: library.provider, now: now).program.layers.count
            }
        }
        let average = elapsed / iterations
        let microseconds = Double(average.components.attoseconds) / 1e12 + Double(average.components.seconds) * 1e6
        FileHandle.standardError.write(Data("ĐO HIỆU NĂNG: SceneResolver.resolve trung bình \(microseconds) µs\n".utf8))
        #expect(layerCount == iterations * 2)
        #expect(average < Self.budget, "Trung bình \(average)")
    }

    /// `resolve` chạy khi trạng thái đổi (bấm lệnh), không phải mỗi khung hình, nên 2 ms vẫn xa ngân sách một khung
    /// 16,7 ms. Lần đo đầu trên Linux CI: khoảng 1,1 ms (trang thường khoảng 0,16 ms).
    #if os(Linux)
        static let layeredBudget: Duration = .milliseconds(2)
    #else
        static let layeredBudget: Duration = .milliseconds(8)
    #endif

    /// TB.3 PR 2: bố cục 16 lớp (nền, trang, 7 ảnh, 7 mảng màu), 2 lớp mờ, lớp nào cũng có bộ lọc.
    @Test("resolve bố cục 16 lớp có bộ lọc trung bình dưới 2 ms (Linux)")
    func layeredBudget16() {
        let library = ResolverLibrary()
        var regions = [
            LookRegion(component: .background, filters: LookFilters(saturation: 0.5, blurRadius: 10)),
            LookRegion(component: .slide, filters: LookFilters(contrast: 1.2)),
        ]
        for index in 0..<7 {
            let frame = UnitRect(x: 0.1 * Double(index), y: 0.05, width: 0.1, height: 0.1)
            regions.append(
                LookRegion(
                    component: .image(library.photo), frame: frame, opacity: 0.9,
                    filters: LookFilters(cornerRadius: 0.2, flipHorizontal: index.isMultiple(of: 2))))
            let band = UnitRect(x: 0, y: 0.5 + 0.05 * Double(index), width: 1, height: 0.05)
            let blur = index == 0 ? 8.0 : 0
            let crop = EdgeInsets(top: 0, right: 0.1, bottom: 0, left: 0.1)
            regions.append(
                LookRegion(
                    component: .color(.black), frame: band, filters: LookFilters(crop: crop, blurRadius: blur)))
        }
        let look = OutputLook(id: fixedID(960), name: "16 lớp", canvasSize: .fullHD, regions: regions)
        library.provider.looks = [look.id: look]
        let resolver = SceneResolver()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let live = LivePosition(source: library.songSource, slideIndex: 0, slideID: fixedID(1), wentLiveAt: start)
        let theme = library.theme
        let layers: [LayerKind: LayerState] = [
            .background: .background(theme.background, origin: theme.id), .slide: .slide(slideID: fixedID(1)),
        ]
        let state = ShowState(live: live, layers: layers, looks: [.program: look.id])
        _ = resolver.resolve(state: state, provider: library.provider, now: start)
        let iterations = 1_000
        var layerCount = 0
        let elapsed = ContinuousClock().measure {
            for index in 0..<iterations {
                let now = start.addingTimeInterval(Double(index))
                layerCount += resolver.resolve(state: state, provider: library.provider, now: now).program.layers.count
            }
        }
        let average = elapsed / iterations
        let microseconds = Double(average.components.attoseconds) / 1e12 + Double(average.components.seconds) * 1e6
        FileHandle.standardError.write(Data("ĐO HIỆU NĂNG: resolve 16 lớp trung bình \(microseconds) µs\n".utf8))
        #expect(layerCount == iterations * 16)
        #expect(average < Self.layeredBudget, "Trung bình \(average)")
    }
}
