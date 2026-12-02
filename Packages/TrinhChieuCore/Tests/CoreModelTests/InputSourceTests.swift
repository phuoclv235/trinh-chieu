import Foundation
import Testing

@testable import CoreModel

@Suite("Nguồn bắt hình (TZ.4): danh sách và mã hoá")
struct InputSourceTests {
    let safari = InputSource(
        id: InputSourceID("capture-safari"), name: "Safari",
        kind: .window(
            bundleID: "com.apple.Safari", lastTitle: "Bản tin", lastSize: PixelSize(width: 1280, height: 800)),
        crop: UnitRect(x: 0, y: 0.1, width: 1, height: 0.9), frameRate: 60, showsCursor: true)

    @Test("Khứ hồi JSON đủ ba loại; mã mới dạng capture-<uuid>")
    func codingRoundTrip() throws {
        let list = InputSourceList(sources: [
            safari,
            InputSource(name: "Keynote", kind: .application(bundleID: "com.apple.iWork.Keynote"), frameRate: 15),
            InputSource(name: "Màn điều khiển", kind: .display(stableID: "37D8832A-2D66-02CA-B9F7-8F30A301B230")),
            InputSource(
                id: .zoomWindow, name: "Zoom",
                kind: .window(bundleID: "us.zoom.xos", lastTitle: "Zoom Meeting", lastSize: nil)),
        ])
        let data = try JSONEncoder().encode(list)
        #expect(try JSONDecoder().decode(InputSourceList.self, from: data) == list)
        let fresh = InputSource.newID().rawValue
        #expect(fresh.hasPrefix("capture-") && fresh.count == "capture-".count + 36)
        #expect(fresh == fresh.lowercased())
    }

    @Test("Loại lạ, phần tử hỏng bị bỏ từng phần tử; trường thiếu lấy mặc định; mã trùng giữ cái đầu")
    func tolerantDecoding() throws {
        let json = #"""
            {"sources":[
              {"id":"capture-a","name":"A","kind":{"type":"camera","deviceID":"x"}},
              {"id":"capture-b","kind":{"type":"application","bundleID":"com.example.b"},"frameRate":24,
               "crop":"hỏng"},
              {"id":"capture-c","name":"C"},
              17,
              {"id":"capture-b","name":"Trùng","kind":{"type":"display","stableID":"d"}},
              {"id":"capture-d","name":"D","kind":{"type":"window","bundleID":"com.example.d"}}
            ],"future":true}
            """#
        let list = try JSONDecoder().decode(InputSourceList.self, from: Data(json.utf8))
        let ids = list.sources.map { $0.id.rawValue }
        #expect(ids == ["capture-b", "capture-d"])
        let first = try #require(list.sources.first)
        #expect(first.name == "" && first.frameRate == 30 && first.crop == .full && !first.showsCursor)
        #expect(list.sources.last?.kind == .window(bundleID: "com.example.d", lastTitle: "", lastSize: nil))
        #expect(try JSONDecoder().decode(InputSourceList.self, from: Data("{}".utf8)).sources.isEmpty)
    }

    @Test("Tần số ngoài 15, 30, 60 về 30; vùng cắt kẹp lại")
    func normalizes() {
        for rate in [0, 24, -60, Int.max] {
            #expect(InputSource(name: "x", kind: .application(bundleID: "a"), frameRate: rate).frameRate == 30)
        }
        let crop = UnitRect(x: -1, y: .nan, width: 5, height: 0)
        #expect(InputSource(name: "x", kind: .application(bundleID: "a"), crop: crop).crop.isClamped)
    }

    @Test("Trần 12 nguồn; thay tại chỗ; bỏ; đổi tên")
    func listOperations() {
        var list = InputSourceList()
        var added: [Bool] = []
        for index in 0..<InputSourceList.maxSources {
            added.append(list.upsert(InputSource(name: "Nguồn \(index)", kind: .application(bundleID: "a\(index)"))))
        }
        #expect(added.allSatisfy { $0 })
        let thirteenth = InputSource(name: "Thứ 13", kind: .application(bundleID: "z"))
        let overflow = list.upsert(thirteenth)
        #expect(!overflow)
        #expect(list.sources.count == 12)
        var changed = list.sources[3]
        changed.frameRate = 15
        let replaced = list.upsert(changed)
        #expect(replaced)
        #expect(list.sources[3].frameRate == 15 && list.sources.count == 12)
        let renamed = list.rename(changed.id, to: "  Màn LED phụ \n")
        #expect(renamed)
        #expect(list[changed.id]?.name == "Màn LED phụ")
        let removed = list.remove(changed.id)
        let removedAgain = list.remove(changed.id)
        let renamedMissing = list.rename(changed.id, to: "x")
        #expect(removed && !removedAgain && !renamedMissing)
        let addedAfterRemove = list.upsert(thirteenth)
        #expect(addedAfterRemove)
        let many = (0..<20).map { InputSource(name: "\($0)", kind: .application(bundleID: "\($0)")) }
        #expect(InputSourceList(sources: many).sources.count == 12)
    }

    @Test("Tham chiếu cho bộ dựng cảnh; nguồn không có thì nil")
    func inputRef() {
        let list = InputSourceList(sources: [safari])
        #expect(list.inputRef(for: safari.id) == InputRef(id: safari.id, crop: safari.crop))
        #expect(list.inputRef(for: .zoomWindow) == nil)
        #expect(!safari.exposesWholeDisplay)
        #expect(InputSource(name: "Màn", kind: .display(stableID: "d")).exposesWholeDisplay)
    }

    @Test("Tên 10.000 ký tự và ký tự điều khiển: không sập, tên gọn")
    func hostileNames() throws {
        let long = String(repeating: "Bản tin ", count: 1_250)
        let control = "A\u{0}\u{7}B\u{202E}C\u{1B}[31mD\r\n"
        let source = InputSource(
            name: long + control, kind: .window(bundleID: "x", lastTitle: long + control, lastSize: nil))
        #expect(source.name.count == InputSource.maxNameLength)
        #expect(InputSource(name: control, kind: .application(bundleID: "x")).name == "ABC[31mD")
        let data = try JSONEncoder().encode(InputSourceList(sources: [source]))
        let decoded = try JSONDecoder().decode(InputSourceList.self, from: data)
        #expect(decoded.sources.first?.kind == source.kind)
        let candidate = WindowCandidate(
            bundleID: "x", title: long + control, size: PixelSize(width: 10, height: 10), isOnScreen: true)
        #expect(WindowMatcher.bestMatch(for: source.kind, among: [candidate]) == candidate)
    }
}

@Suite("Nguồn bắt hình (TZ.4): nhận lại cửa sổ")
struct WindowMatcherTests {
    typealias Window = WindowCandidate

    func window(_ app: String, _ title: String, _ width: Double, _ height: Double, onScreen: Bool = true) -> Window {
        Window(bundleID: app, title: title, size: PixelSize(width: width, height: height), isOnScreen: onScreen)
    }

    let kind = InputSource.Kind.window(
        bundleID: "com.apple.Safari", lastTitle: "Bản tin", lastSize: PixelSize(width: 1280, height: 800))

    @Test("Đúng tiêu đề thì chọn, kể cả khi có cửa sổ lớn hơn")
    func exactTitle() {
        let target = window("com.apple.Safari", "Bản tin", 1280, 800)
        let candidates = [
            window("com.apple.Safari", "Trang khác", 2560, 1440), target,
            window("com.google.Chrome", "Bản tin", 1280, 800),
        ]
        #expect(WindowMatcher.bestMatch(for: kind, among: candidates) == target)
    }

    @Test("Tiêu đề đổi: cửa sổ lớn nhất đang hiện của ứng dụng đó")
    func titleChanged() {
        let biggest = window("com.apple.Safari", "Trang mới", 1920, 1080)
        let candidates = [
            window("com.apple.Safari", "Nhỏ", 800, 600), biggest,
            window("com.apple.Safari", "Thu nhỏ", 3840, 2160, onScreen: false),
            window("com.google.Chrome", "To", 5000, 5000),
        ]
        #expect(WindowMatcher.bestMatch(for: kind, among: candidates) == biggest)
    }

    @Test("Ứng dụng chưa mở hoặc chỉ có cửa sổ thu nhỏ: chờ cửa sổ")
    func notRunning() {
        #expect(WindowMatcher.bestMatch(for: kind, among: []) == nil)
        #expect(WindowMatcher.bestMatch(for: kind, among: [window("com.google.Chrome", "Bản tin", 1, 1)]) == nil)
        let hidden = [window("com.apple.Safari", "Khác", 1280, 800, onScreen: false)]
        #expect(WindowMatcher.bestMatch(for: kind, among: hidden) == nil)
    }

    @Test("Cửa sổ đúng tiêu đề đang thu nhỏ: chờ nó hiện lại, không bắt nhầm cửa sổ khác")
    func minimizedExactTitle() {
        let candidates = [
            window("com.apple.Safari", "Bản tin", 1280, 800, onScreen: false),
            window("com.apple.Safari", "Khác", 1920, 1080),
        ]
        #expect(WindowMatcher.bestMatch(for: kind, among: candidates) == nil)
    }

    @Test("Hai cửa sổ cùng tiêu đề: kích thước gần lần cuối nhất; bằng nhau thì cái đứng trước")
    func duplicateTitles() {
        let near = window("com.apple.Safari", "Bản tin", 1300, 800)
        let far = window("com.apple.Safari", "Bản tin", 2560, 1440)
        #expect(WindowMatcher.bestMatch(for: kind, among: [far, near]) == near)
        let twinA = window("com.apple.Safari", "Bản tin", 1280, 800)
        var twinB = twinA
        twinB.isOnScreen = true
        #expect(WindowMatcher.bestMatch(for: kind, among: [twinA, twinB]) == twinA)
        let unknownSize = InputSource.Kind.window(bundleID: "com.apple.Safari", lastTitle: "Bản tin", lastSize: nil)
        #expect(WindowMatcher.bestMatch(for: unknownSize, among: [near, far]) == far)
    }

    @Test("Ứng dụng: cửa sổ lớn nhất đang hiện; màn hình và mã gói rỗng: nil; kích thước hỏng không sập")
    func otherKinds() {
        let big = window("com.apple.iWork.Keynote", "Bài", 1920, 1080)
        let candidates = [window("com.apple.iWork.Keynote", "Nhỏ", 100, 100), big]
        let keynote = InputSource.Kind.application(bundleID: "com.apple.iWork.Keynote")
        #expect(WindowMatcher.bestMatch(for: keynote, among: candidates) == big)
        #expect(WindowMatcher.bestMatch(for: .display(stableID: "d"), among: candidates) == nil)
        #expect(WindowMatcher.bestMatch(for: .application(bundleID: ""), among: [window("", "x", 1, 1)]) == nil)
        let empty = InputSource.Kind.window(bundleID: "", lastTitle: "x", lastSize: nil)
        #expect(WindowMatcher.bestMatch(for: empty, among: [window("", "x", 1, 1)]) == nil)
        let broken = [
            window("com.apple.Safari", "Bản tin", .nan, .infinity), window("com.apple.Safari", "Bản tin", -5, 10),
        ]
        #expect(WindowMatcher.bestMatch(for: kind, among: broken) != nil)
    }
}

@Suite("Nguồn bắt hình (TZ.4): nguồn nào cần chụp")
struct InputDemandTests {
    func scene(_ ids: [String]) -> RenderScene {
        let items: [RenderItem] = ids.map {
            .input(InputRef(id: InputSourceID($0)), frame: PixelRect(size: .fullHD), fit: .fill)
        }
        let layer = RenderLayer(kind: .background, contentID: UUID(), items: items)
        return RenderScene(canvasSize: .fullHD, layers: [layer])
    }

    @Test("Không cảnh nào dùng nguồn: không chụp gì")
    func nothingUsed() {
        let empty = RenderScene(canvasSize: .fullHD, layers: [])
        let demand = InputDemand.required(program: empty, broadcast: nil, preview: empty)
        #expect(demand.active.isEmpty && demand.denied.isEmpty)
    }

    @Test("Ba nguồn, giới hạn 2: nguồn ở đầu ra chính được ưu tiên hơn nguồn chỉ ở xem trước")
    func programFirst() {
        let demand = InputDemand.required(
            program: scene(["b", "c"]), broadcast: nil, preview: scene(["a", "b"]), limit: 2)
        #expect(demand.active == [InputSourceID("b"), InputSourceID("c")])
        #expect(demand.denied == [InputSourceID("a")])
    }

    @Test("Cửa sổ phát trước xem trước; trùng mã chỉ tính một lần; giới hạn âm hay 0 thì từ chối hết")
    func orderAndLimits() {
        let demand = InputDemand.required(
            program: scene(["a", "a"]), broadcast: scene(["z", "a"]), preview: scene(["y"]))
        #expect(demand.active == [InputSourceID("a"), InputSourceID("z")])
        #expect(demand.denied == [InputSourceID("y")])
        let none = InputDemand.required(program: scene(["a"]), broadcast: nil, preview: nil, limit: -3)
        #expect(none.active.isEmpty && none.denied == [InputSourceID("a")])
        let all = InputDemand.required(program: scene(["a"]), broadcast: nil, preview: scene(["b"]), limit: .max)
        #expect(all.active.count == 2 && all.denied.isEmpty)
    }
}
