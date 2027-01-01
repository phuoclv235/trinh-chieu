import CoreModel
import Foundation
import Testing

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

@Suite("Chỗ đỗ và vòng đời trang web")
struct WebPageParkTests {
    let size = CGSize(width: 1920, height: 1080)
    let control = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    @Test("Một màn: đỗ góc dưới trái, chạm đúng `overlap` điểm mỗi chiều")
    func singleScreen() throws {
        let frame = try #require(WebPagePark.place(size: size, control: control, screens: [control]))
        let touch = frame.intersection(control)
        #expect(touch.width == WebPagePark.overlap && touch.height == WebPagePark.overlap)
        #expect(touch.minX == 0 && touch.minY == 0)
    }

    @Test("Ba màn: không bao giờ chạm LED hay màn nhắc; LED bên trái thì sang góc khác")
    func threeScreens() throws {
        let led = CGRect(x: -3840, y: 0, width: 3840, height: 2160)
        let prompter = CGRect(x: 1920, y: 0, width: 1920, height: 1080)
        let screens = [control, led, prompter]
        let frame = try #require(WebPagePark.place(size: size, control: control, screens: screens))
        #expect(Self.area(frame, led) == 0 && Self.area(frame, prompter) == 0)
        // Ba màn thẳng hàng đáy: góc nào cũng đụng màn bên cạnh, nên lộ một dải cao `overlap` ở cạnh dưới màn điều khiển.
        let touch = frame.intersection(control)
        #expect(touch.height == WebPagePark.overlap && touch.width <= 1920)
    }

    @Test("Màn LED cao hơn đặt bên trái, màn nhắc thấp hơn bên phải: vẫn tìm được góc")
    func staggered() throws {
        let led = CGRect(x: -3840, y: 0, width: 3840, height: 2160)
        let prompter = CGRect(x: 1920, y: 400, width: 1280, height: 720)
        let frame = try #require(WebPagePark.place(size: size, control: control, screens: [control, led, prompter]))
        #expect(Self.area(frame, led) == 0 && Self.area(frame, prompter) == 0)
        let touch = frame.intersection(control)
        #expect(touch.width == WebPagePark.overlap && touch.height == WebPagePark.overlap)
    }

    @Test("Bị bao kín cả bốn góc, hay cỡ hỏng: không đỗ được")
    func noSpot() {
        let around = [
            CGRect(x: -1920, y: -1080, width: 5760, height: 1080), CGRect(x: -1920, y: 1080, width: 5760, height: 1080),
            CGRect(x: -1920, y: 0, width: 1920, height: 1080), CGRect(x: 1920, y: 0, width: 1920, height: 1080),
        ]
        // Bao kín cả trên lẫn dưới: không chỗ nào chỉ chạm màn điều khiển.
        #expect(WebPagePark.place(size: size, control: control, screens: [control] + around) == nil)
        #expect(WebPagePark.place(size: CGSize(width: 1, height: 1), control: control, screens: [control]) == nil)
        #expect(
            WebPagePark.place(size: CGSize(width: Double.nan, height: 1080), control: control, screens: [control])
                == nil)
    }

    @Test("Màn điều khiển: màn chứa cửa sổ chính, trừ khi đó là màn đầu ra")
    func controlScreen() {
        let led = CGRect(x: 1920, y: 0, width: 3840, height: 2160)
        #expect(WebPagePark.controlScreen(screens: [control, led], main: control, outputs: [led]) == control)
        #expect(WebPagePark.controlScreen(screens: [control, led], main: led, outputs: [led]) == control)
        #expect(WebPagePark.controlScreen(screens: [led], main: nil, outputs: [led]) == nil)
    }

    @Test("Vòng đời: giữ 5 phút sau lần cần cuối; sập thì chờ 1, 2, 5, 10, 10 giây rồi thôi")
    func lifecycle() {
        var life = WebPageLifecycle()
        let start = Date(timeIntervalSince1970: 0)
        #expect(!life.keeps(at: start, needed: false, keepAlive: false))
        life.needed(at: start)
        #expect(life.keeps(at: start.addingTimeInterval(299), needed: false, keepAlive: false))
        #expect(!life.keeps(at: start.addingTimeInterval(301), needed: false, keepAlive: false))
        #expect(life.keeps(at: start.addingTimeInterval(9999), needed: false, keepAlive: true))
        let waits = (0..<6).map { _ in life.didCrash() }
        #expect(waits == [1, 2, 5, 10, 10, nil])
        life.didLoad()
        #expect(life.didCrash() == 1)
    }

    /// Diện tích phần chung (chạm mép là 0: không điểm ảnh nào lộ trên màn đó).
    static func area(_ a: CGRect, _ b: CGRect) -> Double {
        let hit = a.intersection(b)
        return hit.isNull ? 0 : Double(hit.width * hit.height)
    }
}

@Suite("Cửa sổ điều khiển trang: chỗ đặt (TH.1, thử tay 25/12)")
struct WebPageControlLayoutTests {
    @Test("Trang vừa màn: đặt giữa, thanh ngay trên trang, không chồng")
    func fits() {
        let visible = CGRect(x: 0, y: 0, width: 1920, height: 994)
        let layout = WebPagePark.controlLayout(
            page: CGSize(width: 1280, height: 720), barHeight: 46, visible: visible)
        #expect(layout.page.midX == visible.midX)
        #expect(layout.bar.minY == layout.page.maxY)
        #expect(visible.contains(layout.page.union(layout.bar)))
    }

    @Test("Trang 1920×1080 trên màn chỉ còn 994: thanh sát mép trên, thấy được; trang treo dưới thanh")
    func tallerThanScreen() {
        let visible = CGRect(x: 0, y: 0, width: 1920, height: 994)
        let layout = WebPagePark.controlLayout(
            page: CGSize(width: 1920, height: 1080), barHeight: 46, visible: visible)
        #expect(layout.bar.maxY == visible.maxY)
        #expect(visible.contains(layout.bar))
        #expect(layout.bar.minY == layout.page.maxY)
        #expect(layout.page.size == CGSize(width: 1920, height: 1080))
        #expect(layout.page.intersection(layout.bar).height <= 0)
    }

    @Test("Trang rộng hơn màn: canh mép trái vùng dùng được")
    func widerThanScreen() {
        let visible = CGRect(x: 100, y: 50, width: 1440, height: 850)
        let layout = WebPagePark.controlLayout(
            page: CGSize(width: 1920, height: 600), barHeight: 46, visible: visible)
        #expect(layout.page.minX == 100)
        #expect(layout.bar.minX == 100)
        #expect(layout.bar.width == 1440)
        #expect(visible.contains(layout.bar))
    }
}
