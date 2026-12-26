import Foundation
import Testing

@testable import CoreModel

@Suite("Camera làm Nguồn vào (TV.1): danh sách, mã hoá, bí danh")
struct CameraSourceTests {
    static func camera(_ id: String, uid: String = "usb-1", model: String = "ILME-FX30", name: String = "FX30")
        -> InputSource
    {
        InputSource(
            id: InputSourceID(id), name: name,
            kind: .camera(CameraIdentity(uniqueID: uid, modelID: model, name: name)))
    }

    @Test("Khứ hồi JSON của nguồn camera kèm định dạng, lật gương và Camera chính")
    func roundTrip() throws {
        let fx30 = InputSource(
            id: InputSourceID("camera-a"), name: "Máy quay giữa",
            kind: .camera(CameraIdentity(uniqueID: "0x1100000054c0e7a", modelID: "ILME-FX30", name: "FX30")),
            cameraFormat: CameraFormat(width: 1920, height: 1080, frameRate: 25), mirrored: true)
        let list = InputSourceList(
            sources: [fx30, Self.camera("camera-b", uid: "usb-2", model: "UVC", name: "Card thu")],
            mainCameraID: InputSourceID("camera-a"))
        let data = try JSONEncoder().encode(list)
        let decoded = try JSONDecoder().decode(InputSourceList.self, from: data)
        #expect(decoded == list)
        #expect(decoded.mainCameraID == InputSourceID("camera-a"))
        #expect(decoded[InputSourceID("camera-a")]?.cameraFormat?.frameRate == 25)
        #expect(decoded[InputSourceID("camera-a")]?.mirrored == true)
        let fresh = InputSource.newCameraID()
        #expect(fresh.isCamera && fresh.rawValue.count == "camera-".count + 36)
        #expect(InputSourceID.mainCamera.isCamera && !InputSourceID.zoomWindow.isCamera)
    }

    @Test("JSON bản cũ không có cameraFormat, mirrored, mainCamera vẫn đọc; nguồn khác không ghi hai trường camera")
    func oldJSON() throws {
        let json = """
            {"sources":[{"id":"camera-x","kind":{"type":"camera","camera":{"uniqueID":"u"}}},
            {"id":"capture-1","name":"Safari","kind":{"type":"application","bundleID":"com.apple.Safari"}}]}
            """
        let list = try JSONDecoder().decode(InputSourceList.self, from: Data(json.utf8))
        #expect(list.sources.count == 2)
        #expect(list.mainCameraID == nil)
        #expect(
            list[InputSourceID("camera-x")]?.cameraFormat == nil && list[InputSourceID("camera-x")]?.mirrored == false)
        #expect(list[InputSourceID("camera-x")]?.kind == .camera(CameraIdentity(uniqueID: "u", modelID: "", name: "")))
        // Nguồn bắt hình: giá trị camera bị bỏ khi tạo và không ghi ra JSON.
        let capture = InputSource(
            name: "Safari", kind: .application(bundleID: "a"), cameraFormat: .preferred, mirrored: true)
        #expect(capture.cameraFormat == nil && capture.mirrored == false)
        let text = String(decoding: try JSONEncoder().encode(capture), as: UTF8.self)
        #expect(!text.contains("cameraFormat") && !text.contains("mirrored"))
    }

    @Test("Phần tử kind lạ hay camera hỏng bị bỏ từng cái; định dạng hỏng về tự chọn")
    func lossy() throws {
        let json = """
            {"sources":[{"id":"camera-x","kind":{"type":"ndi","name":"x"}},
            {"id":"camera-y","kind":{"type":"camera"}},
            {"id":"camera-z","kind":{"type":"camera","camera":{"uniqueID":"z"}},
             "cameraFormat":{"width":-1,"height":1080,"frameRate":30},"mirrored":"có"},
            {"id":"camera-w","kind":{"type":"camera","camera":{"uniqueID":"w"}},"cameraFormat":"4K"}],
            "mainCamera":42}
            """
        let list = try JSONDecoder().decode(InputSourceList.self, from: Data(json.utf8))
        #expect(list.sources.map(\.id.rawValue) == ["camera-z", "camera-w"])
        #expect(list.sources.allSatisfy { $0.cameraFormat == nil && !$0.mirrored })
        #expect(list.mainCameraID == nil)
    }

    @Test("resolved(.mainCamera) với 0, 1, 2 camera và khi camera chính đã bị xoá")
    func mainCameraAlias() {
        var list = InputSourceList(sources: [
            InputSource(id: InputSourceID("capture-1"), name: "Safari", kind: .application(bundleID: "a"))
        ])
        #expect(list.resolved(.mainCamera) == nil)
        #expect(list.inputRef(for: .mainCamera) == nil)
        list.upsert(Self.camera("camera-a"))
        #expect(list.resolved(.mainCamera) == InputSourceID("camera-a"))
        list.upsert(Self.camera("camera-b", uid: "usb-2"))
        #expect(list.resolved(.mainCamera) == InputSourceID("camera-a"))
        list.mainCameraID = InputSourceID("camera-b")
        #expect(list.resolved(.mainCamera) == InputSourceID("camera-b"))
        // InputRef mang mã thật để hub khung tìm được hình.
        #expect(list.inputRef(for: .mainCamera)?.id == InputSourceID("camera-b"))
        list.remove(InputSourceID("camera-b"))
        #expect(list.mainCameraID == nil)
        #expect(list.resolved(.mainCamera) == InputSourceID("camera-a"))
        // Camera chính trỏ tới mã không còn (cài đặt sửa tay): lấy camera đầu tiên.
        list.mainCameraID = InputSourceID("camera-gone")
        #expect(list.resolved(.mainCamera) == InputSourceID("camera-a"))
        #expect(list.resolved(InputSourceID("capture-1")) == InputSourceID("capture-1"))
        #expect(list.resolved(InputSourceID("capture-9")) == nil)
        #expect(list.cameras.map(\.id) == [InputSourceID("camera-a")])
    }

    @Test("Cảnh có camera không bao giờ đứng yên")
    func cameraSceneNotStatic() {
        let item = RenderItem.input(
            InputRef(id: InputSourceID("camera-a")), frame: PixelRect(size: .fullHD), fit: .fill)
        let scene = RenderScene(
            canvasSize: .fullHD, layers: [RenderLayer(kind: .background, contentID: UUID(), items: [item])])
        #expect(!SceneActivity.isStatic(scene: scene, context: SceneActivity.Context(sinceSceneChange: 60)))
    }
}

@Suite("Camera làm Nguồn vào (TV.1): nhận lại thiết bị")
struct CameraMatcherTests {
    let identity = CameraIdentity(uniqueID: "usb-port-1", modelID: "ILME-FX30", name: "FX30")

    func candidate(_ uid: String, _ model: String = "ILME-FX30", _ name: String = "FX30") -> CameraCandidate {
        CameraCandidate(uniqueID: uid, modelID: model, name: name)
    }

    @Test("Khớp mã thiết bị trước mọi thứ")
    func exactID() {
        let found = CameraMatcher.bestMatch(
            for: identity, among: [candidate("usb-port-2"), candidate("usb-port-1")], taken: [])
        #expect(found?.uniqueID == "usb-port-1")
    }

    @Test("Đổi cổng: mã khác, kiểu máy và tên giống thì vẫn nhận")
    func portChanged() {
        let found = CameraMatcher.bestMatch(
            for: identity, among: [candidate("webcam", "FaceTime", "FaceTime HD"), candidate("usb-port-3")], taken: [])
        #expect(found?.uniqueID == "usb-port-3")
        // Tên đổi (máy đặt tên khác) mà chỉ một máy cùng kiểu: vẫn nhận theo kiểu máy.
        let renamed = CameraMatcher.bestMatch(
            for: identity, among: [candidate("usb-9", "ILME-FX30", "Sony")], taken: [])
        #expect(renamed?.uniqueID == "usb-9")
    }

    @Test("Hai máy cùng kiểu, cùng tên mà không khớp mã: chờ người dùng chọn")
    func twinCameras() {
        #expect(CameraMatcher.bestMatch(for: identity, among: [candidate("a"), candidate("b")], taken: []) == nil)
        // Cùng kiểu nhưng chỉ một máy trùng tên: lấy máy đó.
        let one = CameraMatcher.bestMatch(
            for: identity, among: [candidate("a", "ILME-FX30", "FX30 (2)"), candidate("b")], taken: [])
        #expect(one?.uniqueID == "b")
        // Cùng kiểu, không máy nào trùng tên, hai máy: chờ.
        let none = CameraMatcher.bestMatch(
            for: identity, among: [candidate("a", "ILME-FX30", "X"), candidate("b", "ILME-FX30", "Y")], taken: [])
        #expect(none == nil)
    }

    @Test("Thiết bị đã gắn cho nguồn khác không bị lấy lần nữa")
    func taken() {
        let pool = [candidate("usb-port-1"), candidate("usb-port-2")]
        #expect(CameraMatcher.bestMatch(for: identity, among: pool, taken: ["usb-port-1"])?.uniqueID == "usb-port-2")
        #expect(CameraMatcher.bestMatch(for: identity, among: pool, taken: ["usb-port-1", "usb-port-2"]) == nil)
    }

    @Test("Kiểu máy rỗng không bao giờ dùng để khớp")
    func emptyModel() {
        let blank = CameraIdentity(uniqueID: "old", modelID: "", name: "Card thu")
        #expect(CameraMatcher.bestMatch(for: blank, among: [candidate("new", "", "Card thu")], taken: []) == nil)
        #expect(CameraMatcher.bestMatch(for: blank, among: [candidate("old", "", "Card thu")], taken: []) != nil)
        let empty = CameraIdentity(uniqueID: "", modelID: "", name: "")
        #expect(CameraMatcher.bestMatch(for: empty, among: [candidate("", "", "")], taken: []) == nil)
    }

    @Test("Tên 10.000 ký tự và ký tự điều khiển không làm hỏng")
    func hostileNames() {
        let long = String(repeating: "\u{202E}x\u{0}", count: 3_334)
        let odd = CameraIdentity(uniqueID: "u1", modelID: "M", name: long)
        #expect(CameraMatcher.bestMatch(for: odd, among: [candidate("u2", "M", long)], taken: [])?.uniqueID == "u2")
        let source = InputSource(id: InputSourceID("camera-a"), name: long, kind: .camera(odd))
        #expect(source.name.count <= InputSource.maxNameLength)
        #expect(!source.name.unicodeScalars.contains { $0.value == 0 || $0.value == 0x202E })
    }

    @Test("Gắn cả danh sách: nguồn khớp đúng mã giữ thiết bị của nó dù đứng sau")
    func assignList() {
        let list = InputSourceList(sources: [
            CameraSourceTests.camera("camera-a", uid: "gone"),
            CameraSourceTests.camera("camera-b", uid: "usb-1"),
        ])
        let result = CameraMatcher.assign(list, among: [candidate("usb-1"), candidate("usb-2")])
        #expect(result[InputSourceID("camera-b")]?.uniqueID == "usb-1")
        #expect(result[InputSourceID("camera-a")]?.uniqueID == "usb-2")
    }

    @Test("Hai camera cùng kiểu, một cái lỏng dây lúc mở máy: camera kia không lấy thiết bị của camera đã ghi (M5)")
    func twinLooseCableKeepsRoles() {
        let list = InputSourceList(sources: [
            CameraSourceTests.camera("camera-a", uid: "usb-1"),
            CameraSourceTests.camera("camera-b", uid: "usb-2"),
        ])
        let b = CameraIdentity(uniqueID: "usb-2", modelID: "ILME-FX30", name: "FX30")
        let reserved = CameraMatcher.reservedIDs(in: list, except: InputSourceID("camera-b"))
        #expect(reserved == ["usb-1"])
        // Chỉ máy của camera A đang cắm (B lỏng dây), A chưa chạy: B chờ, không lấy usb-1 theo kiểu máy.
        #expect(CameraMatcher.bestMatch(for: b, among: [candidate("usb-1")], taken: [], reserved: reserved) == nil)
        // B cắm lại sang cổng khác (mã mới): vẫn nhận theo kiểu máy.
        let replugged = CameraMatcher.bestMatch(
            for: b, among: [candidate("usb-1"), candidate("usb-7")], taken: [], reserved: reserved)
        #expect(replugged?.uniqueID == "usb-7")
        // Cả danh sách: A giữ máy của A dù B đứng trước.
        let swapped = InputSourceList(sources: [
            CameraSourceTests.camera("camera-b", uid: "usb-2"),
            CameraSourceTests.camera("camera-a", uid: "usb-1"),
        ])
        let result = CameraMatcher.assign(swapped, among: [candidate("usb-1")])
        #expect(result[InputSourceID("camera-a")]?.uniqueID == "usb-1")
        #expect(result[InputSourceID("camera-b")] == nil)
    }

    @Test("Phép kiểm trước buổi nhóm: tên camera cần dùng mà chưa cắm")
    func missingForPreflight() {
        let list = InputSourceList(
            sources: [
                CameraSourceTests.camera("camera-a", uid: "usb-1", name: "Máy giữa"),
                CameraSourceTests.camera("camera-b", uid: "web", model: "FaceTime", name: "Webcam"),
            ], mainCameraID: InputSourceID("camera-a"))
        #expect(CameraMatcher.missing(needed: [.mainCamera], in: list, among: []) == ["Máy giữa"])
        #expect(CameraMatcher.missing(needed: [.mainCamera], in: list, among: [candidate("usb-7")]).isEmpty)
        #expect(
            CameraMatcher.missing(needed: [InputSourceID("camera-b"), .mainCamera], in: list, among: []) == [
                "Máy giữa", "Webcam",
            ])
        #expect(CameraMatcher.missing(needed: [], in: list, among: []).isEmpty)
    }
}

@Suite("Camera làm Nguồn vào (TV.1): chọn định dạng")
struct CameraFormatPickerTests {
    func format(_ width: Int, _ height: Int, _ rate: Int) -> CameraFormat {
        CameraFormat(width: width, height: height, frameRate: rate)
    }

    /// Bảng định dạng FX30 khai qua USB (Sony helpguide): 4K 15, 4K 12,5 làm tròn 12, 1080p 60/50/30/25, 720p 30/25.
    var fx30USB: [CameraFormat] {
        [
            format(3840, 2160, 15), format(3840, 2160, 12), format(1920, 1080, 60), format(1920, 1080, 50),
            format(1920, 1080, 30), format(1920, 1080, 25), format(1280, 720, 30), format(1280, 720, 25),
        ]
    }

    @Test("FX30 qua USB: tự chọn ra 1080p 30, không lấy 4K 15")
    func fx30() {
        #expect(CameraFormatPicker.pick(wanted: nil, available: fx30USB) == .preferred)
        #expect(CameraFormatPicker.pick(wanted: format(1920, 1080, 50), available: fx30USB) == format(1920, 1080, 50))
        // Định dạng muốn không có: về tự chọn.
        #expect(CameraFormatPicker.pick(wanted: format(1920, 1080, 24), available: fx30USB) == .preferred)
        // Người dùng chọn hẳn 4K 15 thì tôn trọng.
        #expect(CameraFormatPicker.pick(wanted: format(3840, 2160, 15), available: fx30USB) == format(3840, 2160, 15))
    }

    @Test("Chỉ có 720p (USB 2.0) ra 720p 30; chỉ có 4K 15 ra 4K 15; rỗng ra nil")
    func fallbacks() {
        let usb2 = [format(1280, 720, 25), format(1280, 720, 30), format(640, 480, 30)]
        #expect(CameraFormatPicker.pick(wanted: nil, available: usb2) == format(1280, 720, 30))
        #expect(CameraFormatPicker.pick(wanted: nil, available: [format(3840, 2160, 15)]) == format(3840, 2160, 15))
        let slow = [format(3840, 2160, 15), format(3840, 2160, 12), format(1920, 1080, 10)]
        #expect(CameraFormatPicker.pick(wanted: nil, available: slow) == format(3840, 2160, 15))
        #expect(CameraFormatPicker.pick(wanted: nil, available: []) == nil)
        #expect(CameraFormatPicker.pick(wanted: .preferred, available: []) == nil)
    }

    @Test("Hoà khoảng cách chiều cao thì lấy nhỏ hơn; hoà tần số thì lấy cao hơn; bỏ định dạng hỏng")
    func ties() {
        let pool = [format(1280, 720, 30), format(2560, 1440, 30)]
        #expect(CameraFormatPicker.pick(wanted: nil, available: pool) == format(1280, 720, 30))
        let rates = [format(1920, 1080, 24), format(1920, 1080, 36)]
        #expect(CameraFormatPicker.pick(wanted: nil, available: rates) == format(1920, 1080, 36))
        let broken = [format(0, 0, 30), format(-5, 1080, 30), format(1920, 1080, 0), format(1280, 720, 30)]
        #expect(CameraFormatPicker.pick(wanted: nil, available: broken) == format(1280, 720, 30))
        #expect(CameraFormatPicker.pick(wanted: format(0, 0, 30), available: broken) == format(1280, 720, 30))
    }
}

@Suite("Camera làm Nguồn vào (TV.1): ngân sách riêng")
struct CameraDemandTests {
    func scene(_ ids: [String]) -> RenderScene {
        let items: [RenderItem] = ids.map {
            .input(InputRef(id: InputSourceID($0)), frame: PixelRect(size: .fullHD), fit: .fill)
        }
        return RenderScene(
            canvasSize: .fullHD, layers: [RenderLayer(kind: .background, contentID: UUID(), items: items)])
    }

    @Test("Ba camera với giới hạn 2: camera thứ ba bị từ chối")
    func threeCameras() {
        let demand = InputDemand.required(
            program: scene(["camera-a", "camera-b"]), broadcast: nil, preview: scene(["camera-c"]))
        #expect(demand.active == [InputSourceID("camera-a"), InputSourceID("camera-b")])
        #expect(demand.denied == [InputSourceID("camera-c")])
    }

    @Test("Hai camera cộng hai nguồn bắt hình cùng chạy được")
    func separateBudgets() {
        let demand = InputDemand.required(
            program: scene(["camera-a", "capture-1"]), broadcast: scene(["camera-b", "zoom-window"]), preview: nil)
        #expect(demand.active.count == 4 && demand.denied.isEmpty)
        let none = InputDemand.required(
            program: scene(["camera-a", "capture-1"]), broadcast: nil, preview: nil, cameraLimit: 0)
        #expect(none.active == [InputSourceID("capture-1")] && none.denied == [InputSourceID("camera-a")])
    }

    @Test("Camera chỉ có ở cảnh bản ghi vẫn chạy, ưu tiên hơn xem trước")
    func recordingOnly() {
        let only = InputDemand.required(
            program: scene([]), broadcast: nil, preview: nil, recording: scene(["camera-a"]))
        #expect(only.active == [InputSourceID("camera-a")])
        let ranked = InputDemand.required(
            program: nil, broadcast: nil, preview: scene(["camera-p"]), recording: scene(["camera-r"]),
            cameraLimit: 1)
        #expect(ranked.active == [InputSourceID("camera-r")] && ranked.denied == [InputSourceID("camera-p")])
    }

    @Test("Luôn sẵn sàng: tệp cũ coi là bật, tắt được và khứ hồi; nguồn khác luôn tắt, không ghi trường")
    func keepWarm() throws {
        let json = """
            {"sources":[{"id":"camera-x","kind":{"type":"camera","camera":{"uniqueID":"u"}}},
            {"id":"camera-y","kind":{"type":"camera","camera":{"uniqueID":"v"}},"keepWarm":false},
            {"id":"capture-1","name":"Safari","kind":{"type":"application","bundleID":"com.apple.Safari"}}]}
            """
        let list = try JSONDecoder().decode(InputSourceList.self, from: Data(json.utf8))
        #expect(list[InputSourceID("camera-x")]?.keepWarm == true)
        #expect(list[InputSourceID("camera-y")]?.keepWarm == false)
        #expect(list[InputSourceID("capture-1")]?.keepWarm == false)
        let again = try JSONDecoder().decode(InputSourceList.self, from: try JSONEncoder().encode(list))
        #expect(again == list)
        let capture = InputSource(name: "Safari", kind: .application(bundleID: "a"), keepWarm: true)
        #expect(!capture.keepWarm)
        #expect(!String(decoding: try JSONEncoder().encode(capture), as: UTF8.self).contains("keepWarm"))
        #expect(list.keepWarmCameras == [InputSourceID("camera-x")])
    }

    @Test("Camera chính lên đầu danh sách giữ ấm")
    func keepWarmOrder() {
        let list = InputSourceList(
            sources: [CameraSourceTests.camera("camera-a"), CameraSourceTests.camera("camera-b", uid: "usb-2")],
            mainCameraID: InputSourceID("camera-b"))
        #expect(list.keepWarmCameras == [InputSourceID("camera-b"), InputSourceID("camera-a")])
    }

    @Test("Ngân sách camera: camera trong cảnh trước, giữ ấm lấp chỗ trống, không trùng; giữ ấm không bị báo vượt")
    func keepWarmBudget() {
        let a = InputSourceID("camera-a")
        let b = InputSourceID("camera-b")
        let c = InputSourceID("camera-c")
        let none = InputDemand.cameras(inScenes: [], keepWarm: [a, b, c])
        #expect(none.active == [a, b] && none.denied.isEmpty)
        let scene = InputDemand.cameras(inScenes: [c], keepWarm: [a, b, c])
        #expect(scene.active == [c, a] && scene.denied.isEmpty)
        let over = InputDemand.cameras(inScenes: [c, b, a], keepWarm: [a])
        #expect(over.active == [c, b] && over.denied == [a])
        let zero = InputDemand.cameras(inScenes: [a], keepWarm: [b], limit: 0)
        #expect(zero.active.isEmpty && zero.denied == [a])
    }
}

@Suite("Camera (TV.1 PR 2b): gợi ý hệ khung")
struct CameraCadenceHintTests {
    @Test("Cùng hệ hay tần số lạ: không gợi ý")
    func sameFamily() {
        #expect(CameraCadenceHint.message(cameraRate: 30, outputRate: 30) == nil)
        #expect(CameraCadenceHint.message(cameraRate: 60, outputRate: 30) == nil)
        #expect(CameraCadenceHint.message(cameraRate: 29, outputRate: 30) == nil)
        #expect(CameraCadenceHint.message(cameraRate: 50, outputRate: 25) == nil)
        #expect(CameraCadenceHint.message(cameraRate: 15, outputRate: 30) == nil)
    }

    @Test("Camera hệ 25 mà đầu ra 30 (và ngược lại): gợi ý nêu đúng số")
    func mismatch() {
        let hint = CameraCadenceHint.message(cameraRate: 25, outputRate: 30)
        #expect(hint?.contains("hệ 25") == true && hint?.contains("đầu ra 30") == true)
        #expect(CameraCadenceHint.message(cameraRate: 30, outputRate: 25)?.contains("hệ 30") == true)
        #expect(CameraCadenceHint.message(cameraRate: 50, outputRate: 60) != nil)
    }
}
