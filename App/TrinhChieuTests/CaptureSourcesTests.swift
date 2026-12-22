import CoreModel
import Foundation
import LibraryStore
import RenderEngine
import Testing

@testable import TrinhChieu

/// Nguồn bắt hình trong ứng dụng (TZ.4 PR 2b): lưu cài đặt, chọn nguồn cần chụp theo cảnh, dòng trạng thái thẻ.
@MainActor @Suite("Nguồn bắt hình")
struct CaptureSourcesTests {
    static let safari = InputSource(
        name: "Trang chủ Hội Thánh", kind: .window(bundleID: "com.apple.Safari", lastTitle: "Trang chủ", lastSize: nil),
        crop: UnitRect(x: 0, y: 0.09, width: 1, height: 0.91), frameRate: 15)
    static let desk = InputSource(name: "Màn điều khiển", kind: .display(stableID: "37D8832A"))
    static let keynote = InputSource(name: "Thông báo", kind: .application(bundleID: "com.apple.iWork.Keynote"))

    @Test("Danh sách nguồn lưu cùng cài đặt; cài đặt cũ không có trường này thì danh sách rỗng")
    func settingsRoundTrip() throws {
        var settings = AppSettings()
        settings.inputSources = InputSourceList(sources: [Self.safari, Self.desk])
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
        #expect(decoded.inputSources == settings.inputSources)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"advanceToNextItem":false}"#.utf8))
        #expect(old.inputSources.sources.isEmpty)
        let broken = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"inputSources":{"sources":7}}"#.utf8))
        #expect(broken.inputSources.sources.isEmpty)
    }

    @Test("Chỉ chụp nguồn đang có trong cảnh; tối đa 2, nguồn thứ ba báo đang dùng hết; Nguồn Zoom không tính")
    func demandFromScenes() {
        let controller = CaptureSourcesController()
        var list = InputSourceList()
        list.upsert(Self.safari)
        list.upsert(Self.desk)
        list.upsert(Self.keynote)
        controller.replaceListForTesting(list)
        controller.updateDemand(program: nil, broadcast: nil, preview: nil)
        #expect(controller.denied.isEmpty)
        let program = Self.scene([.zoomWindow, Self.safari.id, Self.desk.id])
        let preview = Self.scene([Self.keynote.id, InputSourceID("capture-khong-co")])
        controller.updateDemand(program: program, broadcast: program, preview: preview)
        #expect(controller.denied == [Self.keynote.id])
    }

    @Test("Vùng cắt của nguồn vào nguồn nội dung; nguồn đã xoá bị bỏ, Nguồn Zoom giữ nguyên")
    func syncRefs() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try await LibraryStore.open(at: folder, fileWatcher: NoFileWatching())
        let content = LibraryProvider(store: store)
        content.inputs[.zoomWindow] = InputRef(id: .zoomWindow, crop: .full)
        AppEnvironment.syncInputRefs(InputSourceList(sources: [Self.safari, Self.desk]), into: content)
        #expect(content.inputRef(for: Self.safari.id)?.crop == Self.safari.crop)
        AppEnvironment.syncInputRefs(InputSourceList(sources: [Self.safari]), into: content)
        #expect(content.inputRef(for: Self.desk.id) == nil)
        #expect(content.inputRef(for: .zoomWindow) != nil)
    }

    @Test("Dòng trạng thái thẻ theo quyền, giới hạn và trạng thái chụp")
    func cardState() {
        let state = { (status: ScreenCaptureSupervisor.Status?, denied: Bool, permitted: Bool) in
            CaptureSourceCard.state(Self.desk, status: status, denied: denied, permitted: permitted, liveLayer: nil)
        }
        #expect(state(nil, false, false).text == "Chưa được phép")
        #expect(state(.running, true, true).text == "Đang dùng hết 2 nguồn bắt hình")
        #expect(state(nil, false, true).text == "Sẵn sàng · cả màn hình")
        #expect(state(.running, false, true).text == "Đang bắt · cả màn hình")
        #expect(state(.waiting(.lost), false, true).isWaiting)
        #expect(state(.waiting(.noTarget), false, true).text == "Chờ cả màn hình")
        let on = { (layer: LayerKind) in
            CaptureSourceCard.state(Self.desk, status: .running, denied: false, permitted: true, liveLayer: layer).text
        }
        #expect(on(.zoom) == "Trên lớp Zoom · cả màn hình")
        #expect(on(.background) == "Trên nền · cả màn hình")
        #expect(on(.overlay) == "Trên lớp phủ · cả màn hình")
    }

    @Test("Thẻ camera: chưa cắm, chưa được phép, bị chiếm, nhãn định dạng; quyền Ghi màn hình không chặn camera")
    func cameraCardState() {
        let identity = CameraIdentity(uniqueID: "usb-1", modelID: "UVC", name: "Sony FX30")
        let camera = InputSource(id: InputSource.newCameraID(), name: "Camera bục giảng", kind: .camera(identity))
        let state = { (status: ScreenCaptureSupervisor.Status?, denied: Bool) in
            CaptureSourceCard.state(camera, status: status, denied: denied, permitted: false, liveLayer: nil)
        }
        #expect(state(nil, false).text == "Sẵn sàng · Sony FX30")
        #expect(state(.waiting(.noTarget), false).text.hasPrefix("Chưa cắm"))
        #expect(state(.waiting(.notPermitted), false).text == "Chưa được phép dùng camera")
        #expect(state(.waiting(.inUse), false).text.hasPrefix("Ứng dụng khác đang dùng camera"))
        #expect(state(.running, true).text == "Đang dùng hết 2 camera")
        #expect(CaptureSourceCard.rateBadge(camera, running: nil) == "Tự chọn")
        #expect(CaptureSourceCard.rateBadge(camera, running: .preferred) == "1080p 30")
        #expect(CaptureSourceCard.rateBadge(Self.desk, running: nil) == "\(Self.desk.frameRate) k/g")
    }

    private static func scene(_ ids: [InputSourceID]) -> RenderScene {
        let canvas = PixelSize(width: 1920, height: 1080)
        let items = ids.map {
            RenderItem.input(InputRef(id: $0, crop: .full), frame: PixelRect(size: canvas), fit: .fill)
        }
        return RenderScene(
            canvasSize: canvas, layers: [RenderLayer(kind: .background, contentID: UUID(), items: items)])
    }
}
