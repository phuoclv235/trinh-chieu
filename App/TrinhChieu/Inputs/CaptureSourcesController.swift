import AppKit
import CoreGraphics
import CoreImage
import CoreModel
import Metal
import NodeSync
import Observation
import RenderEngine
import ScreenCaptureKit
import os

/// Nguồn bắt hình của máy này (TZ.4 PR 2b): danh sách lưu trong cài đặt, chạy chụp theo cảnh đang lên qua
/// ``ScreenCaptureSupervisor``, thêm nguồn bằng bảng chọn của macOS, hình thu nhỏ cho thẻ trong khung Media.
///
/// Nguồn Zoom (`zoom-window`, TZ.3) giữ đường chụp riêng của ``ZoomSourceController`` và không tính vào giới hạn 2
/// nguồn; luồng Zoom qua Cầu nối (`zoom-*`, TZ.7) cũng vậy.
@MainActor @Observable final class CaptureSourcesController {
    /// Thứ người dùng muốn thêm, theo ba mục của trình đơn "Thêm nguồn".
    enum PickKind: Sendable {
        case window
        case application
        case display
    }

    /// Danh sách nguồn (cài đặt ứng dụng).
    private(set) var list = InputSourceList()
    /// Trạng thái nguồn đang được cần (không có: nguồn không có trong cảnh nào).
    private(set) var statuses: [InputSourceID: ScreenCaptureSupervisor.Status] = [:]
    /// Định dạng thật của camera đang chạy (cập nhật khi trạng thái đổi), để thẻ hiện cỡ, số khung và gợi ý hệ khung.
    private(set) var cameraFormats: [InputSourceID: CameraFormat] = [:]
    /// Tần số so hệ khung của camera: hình gửi Zoom và camera ảo chạy 30 khung. Khi có Ghi hình (TG.1) thì lấy tần số
    /// ghi.
    var outputFrameRate = 30
    /// Nguồn cần mà vượt giới hạn 2 nguồn cùng lúc.
    private(set) var denied: [InputSourceID] = []
    /// Trang chạy sẵn (Luôn chạy sẵn, Chỉ video) chưa mở vì đã đủ 2 trang: thẻ báo rõ (TH.2: video chưa mồi thì lên màn
    /// là LED đen vài giây).
    private(set) var webPagesWaiting: Set<InputSourceID> = []
    /// Ảnh thu nhỏ từng nguồn: lúc thêm, và mỗi 0,2 giây khi đang chụp mà khung Media đang hiện bộ lọc Nguồn vào.
    private(set) var thumbnails: [InputSourceID: CGImage] = [:]
    /// Quyền Ghi màn hình (đọc lại mỗi lần cập nhật thẻ).
    private(set) var hasPermission = ScreenCaptureAccess.isGranted
    /// Nguồn đang mở hộp thiết lập (nguồn mới vừa chọn, hoặc nguồn có sẵn).
    var editing: InputSource?
    /// Nguồn mới chưa lưu vào danh sách (bấm Huỷ thì bỏ).
    private(set) var editingIsNew = false
    /// Lời báo một dòng khi thêm nguồn không được (bảng chọn lỗi, đã đủ 12 nguồn).
    var notice: String?
    /// Hộp Thêm camera hoặc thiết lập camera đang mở (TV.1 PR 3).
    var cameraSetup: CameraSetupRequest?
    /// Mã trong hub của hình xem trước trong hộp camera: phiên xem trước riêng, hoặc nguồn đang chạy trên đúng thiết bị.
    private(set) var cameraPreviewID: InputSourceID?
    /// Nguồn đang mở hộp Chỉnh hình (N3a.3).
    var adjusting: SourceAdjustRequest?
    /// Khung thô (chưa chỉnh) mới nhất của nguồn đang chỉnh hình, rộng 960 điểm ảnh: hộp tự áp phép chỉnh lên để vẽ, và
    /// đọc màu ở đây khi Lấy trắng.
    private(set) var adjustFrame: CGImage?

    @ObservationIgnored private var supervisor: ScreenCaptureSupervisor?
    /// Theo dõi app được kích hoạt lại: nhận quyền Ghi màn hình vừa bật sau khi bạn bấm mở Cài đặt hệ thống.
    @ObservationIgnored private var activationObserver: (any NSObjectProtocol)?
    /// Các trang của Nguồn trang web (TH.1): tạo, đỗ, giải phóng; bộ chụp chụp cửa sổ trang.
    let webPages = WebPageSources()
    /// Camera (TV.1 PR 2): ngân sách và đường bắt riêng, cùng bảng trạng thái với Nguồn bắt hình.
    @ObservationIgnored private var cameraSupervisor: CameraCaptureSupervisor?
    /// Camera rớt (`false`), có lại (`true`), thôi dùng (`nil`) cho sổ sự kiện và Bảng Tình trạng (TR.9 PR 6).
    @ObservationIgnored var onCameraLink: ((InputSourceID, Bool?) -> Void)?
    /// Bộ tách người (TV.5 PR 2): chỉ chạy cho camera đang được xin tách ở cảnh đang lên.
    @ObservationIgnored private var mattes: PersonMatteEngine?
    /// Lời báo tách nền theo camera (hạ mức, tạm tắt vì máy bận). Giao diện hiện ở PR 3.
    private(set) var cutoutNotices: [InputSourceID: CutoutNotice] = [:]
    @ObservationIgnored private var load: @MainActor () -> InputSourceList = { InputSourceList() }
    @ObservationIgnored private var save: @MainActor (InputSourceList) -> Void = { _ in }
    @ObservationIgnored private var onListChange: @MainActor (InputSourceList) -> Void = { _ in }
    @ObservationIgnored private var picker: PickerObserver?
    @ObservationIgnored private var thumbnailTask: Task<Void, Never>?
    @ObservationIgnored private let ciContext = CIContext(options: [.cacheIntermediates: false])
    @ObservationIgnored private let logger = Logger(.input, "CaptureSources")
    /// Hub nguồn vào: nhận bảng Chỉnh hình nguồn (N3a.2) mỗi khi danh sách đổi.
    @ObservationIgnored private weak var hub: InputFrameHub?
    /// Nhu cầu camera máy con (TM.12): không đi qua ``CameraCaptureSupervisor`` mà chuyển cho `NodeBridge`
    /// (`setUplinkDemand`), ngân sách riêng 2 camera máy con. Gọi khi nhu cầu đổi.
    @ObservationIgnored var onNodeCameraDemand: (([NodeUplinkDemand]) -> Void)?
    /// Có camera máy con chọn được (hộp Thêm camera vẫn mở khi máy này không có camera nào).
    @ObservationIgnored var hasNodeCameras: () -> Bool = { false }
    @ObservationIgnored private var sceneNodeDemand: [NodeUplinkDemand] = []
    @ObservationIgnored private var previewNodeDemand: NodeUplinkDemand?
    @ObservationIgnored private var sentNodeDemand: [NodeUplinkDemand]?
    /// Trễ tiếng gửi Zoom (TV.3b, mili giây) mỗi khi đổi: lớn nhất trong các camera đang chạy.
    @ObservationIgnored var onSendAudioDelay: (@MainActor (Int) -> Void)? {
        didSet { publishAudioDelay(force: true) }
    }
    @ObservationIgnored private var sentAudioDelay: Int?
    /// Clip có tiếng đang phát (``ClipAudioActivity``): tiếng clip đi chung đường Wing lên Zoom mà hình clip không
    /// trễ, nên lúc này bỏ Trễ tiếng của camera (Phuoc chọn 2026-12-30).
    @ObservationIgnored var clipAudioPlaying = false {
        didSet { if clipAudioPlaying != oldValue { publishAudioDelay() } }
    }

    /// Camera đang cắm, hỏi ở nền có thời hạn, không xin quyền Camera và không đặt lời báo (Kiểm tra trước buổi nhóm dò
    /// camera thiếu, dò lỗi 25/12 R5). Hộp thêm camera dùng ``cameraCandidates()``.
    func connectedCameraCandidates() async -> [CameraCandidate] {
        await cameraSupervisor?.candidates() ?? []
    }

    /// Gắn đọc ghi cài đặt và Hub nguồn vào. Gọi một lần khi khởi động.
    func start(
        hub: InputFrameHub, load: @escaping @MainActor () -> InputSourceList,
        save: @escaping @MainActor (InputSourceList) -> Void,
        onListChange: @escaping @MainActor (InputSourceList) -> Void
    ) {
        guard supervisor == nil, let device = MTLCreateSystemDefaultDevice() else { return }
        self.load = load
        self.save = save
        self.onListChange = onListChange
        let supervisor = ScreenCaptureSupervisor(hub: hub, device: device)
        supervisor.onStatusChange = { [weak self] id, status in
            self?.statuses[id] = status
            self?.hasPermission = ScreenCaptureAccess.isGranted
            self?.publishAudioDelay()
        }
        self.supervisor = supervisor
        // Vòng thử lại nền của bộ chụp chỉ đọc quyền (không làm macOS hiện hộp xin quyền lặp, Phuoc 02/01/2027). Bạn bấm
        // "Mở Cài đặt hệ thống", bật quyền rồi quay lại app: hỏi ScreenCaptureKit một lần để nhận quyền mà không cần mở
        // lại app; lượt thử lại kế tiếp của bộ chụp sẽ chụp được.
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard await ScreenCaptureAccess.confirmAfterSettings() else { return }
                self?.hasPermission = true
            }
        }
        webPages.onWindowsChange = { [weak supervisor] windows in supervisor?.webPageWindows = windows }
        webPages.hub = hub
        webPages.onZoomChange = { [weak self] id, zoom in self?.setWebPageZoom(zoom, for: id) }
        let cameras = CameraCaptureSupervisor(hub: hub, device: device)
        cameras.onStatusChange = { [weak self, weak cameras] id, status in
            let previous = self?.statuses[id]
            self?.statuses[id] = status
            self?.reportCameraLink(id, from: previous, to: status)
            self?.cameraFormats[id] = cameras?.runningFormat(of: id)
            self?.publishAudioDelay()
        }
        cameras.onIdentityChange = { [weak self] id, identity in
            self?.rebind(id, to: identity)
        }
        cameras.watchDevices()
        cameraSupervisor = cameras
        let mattes = PersonMatteEngine(device: device) { [weak hub] id in
            hub?.source(id) as? any PixelBufferFrameSource
        }
        mattes.onNotice = { [weak self] id, notice in
            Task { @MainActor in self?.cutoutNotices[id] = notice }
        }
        hub.setMatteSource(mattes)
        self.mattes = mattes
        list = load()
        self.hub = hub
        hub.setAdjusts(from: list.sources)
        supervisor.sources = list
        cameras.sources = list
        onListChange(list)
    }

    /// Chỉ cho test: đặt danh sách mà không chạy chụp.
    func replaceListForTesting(_ list: InputSourceList) {
        self.list = list
    }

    /// Dừng mọi luồng khi thoát.
    func stop() async {
        thumbnailTask?.cancel()
        webPages.stopAll()
        await supervisor?.stopAll()
        await cameraSupervisor?.stopAll()
        mattes?.stopAll()
    }

    /// Áp lực đầu ra chính (rớt khung LED), cho bộ tách người nhường LED trước.
    func setOutputPressure(_ pressure: OutputPressure) {
        mattes?.pressure = pressure
    }

    // MARK: - Cảnh đang lên

    /// Nguồn có trong cảnh đầu ra chính, Cửa sổ phát, rồi xem trước. Chỉ tính nguồn của danh sách này.
    func updateDemand(program: RenderScene?, broadcast: RenderScene?, preview: RenderScene?) {
        var ordered: [InputSourceID] = []
        var orderedCameras: [InputSourceID] = []
        var orderedPages: [InputSourceID] = []
        // Trang đang lên đầu ra chính hay Cửa sổ phát (không tính xem trước): chỉ các trang này phát tiếng (TH.1 mục 7).
        var airPages: Set<InputSourceID> = []
        var nodeDemand: [NodeUplinkDemand] = []
        var seen: Set<InputSourceID> = []
        for (index, scene) in [program, broadcast, preview].enumerated() {
            for raw in InputDemand.inputs(in: scene) {
                if index < 2, let id = list.resolved(raw), list[id]?.kind.isWebPage == true { airPages.insert(id) }
                guard let id = list.resolved(raw), seen.insert(id).inserted, let source = list[id] else { continue }
                switch source.kind {
                // TH.1: nguồn trang web có ngân sách riêng (`InputDemand.webPages`).
                case .webPage: orderedPages.append(id)
                case .zoomFeed: continue
                // TM.12: camera máy con đang lên hình (đầu ra chính, Cửa sổ phát, xem trước).
                case .nodeCamera(let ref): nodeDemand.append(NodeUplinkDemand(id: id, camera: ref, rank: .onAir))
                case .camera: orderedCameras.append(id)
                case .window, .application, .display: ordered.append(id)
                }
            }
        }
        let result = InputDemand.split(ordered, limit: InputDemand.defaultLimit)
        // "Luôn sẵn sàng": camera cắm máy này giữ ngân sách của bộ chạy camera; camera máy con đi đường riêng.
        var hostWarm: [InputSourceID] = []
        for id in list.keepWarmCameras {
            switch list[id]?.kind {
            case .nodeCamera(let ref)?: nodeDemand.append(NodeUplinkDemand(id: id, camera: ref, rank: .keepWarm))
            case .camera?: hostWarm.append(id)
            default: continue
            }
        }
        sceneNodeDemand = nodeDemand
        publishNodeDemand()
        let cameraResult = InputDemand.cameras(inScenes: orderedCameras, keepWarm: hostWarm)
        let pages = InputDemand.webPages(inScenes: orderedPages, keepAlive: list.keepAliveWebPages)
        let waiting = Set(pages.waiting)
        if webPagesWaiting != waiting { webPagesWaiting = waiting }
        webPages.update(list: list, active: pages.active, onAir: airPages)
        let allDenied = result.denied + cameraResult.denied + pages.denied
        if denied != allDenied { denied = allDenied }
        supervisor?.setDemand(result.active + pages.active)
        cameraSupervisor?.setDemand(cameraResult.active)
        // TV.5: tách người chỉ cho camera đang chạy và được xin tách ở ít nhất một cảnh (cảnh đã giải bí danh).
        let running = Set(cameraResult.active)
        let cutouts = InputDemand.cutouts(in: [program, broadcast, preview].compactMap { $0 })
            .filter { running.contains($0) && list[$0]?.matteMode == .person }
        var ceilings: [InputSourceID: CutoutQuality] = [:]
        for id in cutouts {
            ceilings[id] = list[id]?.cutoutQuality
        }
        mattes?.setDemand(cutouts, ceilings: ceilings)
    }

    // MARK: - Camera máy con (TM.12)

    /// Xem trước một camera máy con ở hộp Thêm camera (hạng thấp nhất); `nil` thì thôi.
    func setNodeCameraPreview(_ demand: NodeUplinkDemand?) {
        previewNodeDemand = demand
        publishNodeDemand()
    }

    private func publishNodeDemand() {
        var all = sceneNodeDemand
        if let previewNodeDemand { all.append(previewNodeDemand) }
        guard all != sentNodeDemand else { return }
        sentNodeDemand = all
        onNodeCameraDemand?(all)
    }

    // MARK: - Camera

    /// Gợi ý nhẹ khi camera `id` đang chạy ở hệ khung lệch ``outputFrameRate`` (25 với 30); không tự đổi gì.
    func cadenceHint(for id: InputSourceID) -> String? {
        guard let format = cameraFormats[id] else { return nil }
        return CameraCadenceHint.message(cameraRate: format.frameRate, outputRate: outputFrameRate)
    }

    /// Camera đang cắm (đã loại camera ảo của Hệ thống). Xin quyền Camera lần đầu (chỉ khi người dùng muốn thêm
    /// camera); bị từ chối thì báo một dòng và trả rỗng.
    func cameraCandidates() async -> [CameraCandidate] {
        notice = nil
        guard await CameraCaptureSupervisor.requestAccess() else {
            notice = String(
                localized: "Hệ thống chưa được phép dùng camera. Bật trong Cài đặt hệ thống, Quyền riêng tư, Camera.")
            return []
        }
        let found = await cameraSupervisor?.candidates() ?? []
        if found.isEmpty {
            notice = String(localized: "Không thấy camera nào. Kiểm dây cắm hoặc card thu hình rồi thử lại.")
        }
        return found
    }

    /// Mở hộp camera: `existing` là camera cần thiết lập, `nil` là thêm camera mới. Xin quyền Camera lần đầu; chưa
    /// được phép hay không thấy camera nào (khi thêm mới) thì chỉ báo một dòng.
    func openCameraSetup(editing existing: InputSource? = nil) async {
        let found = await cameraCandidates()
        let viaNode = hasNodeCameras()
        if existing == nil, found.isEmpty, !viaNode { return }
        if existing != nil || viaNode { notice = nil }
        cameraSetup = CameraSetupRequest(existing: existing, candidates: found)
    }

    /// Định dạng thiết bị `uniqueID` cho ô Định dạng: chỉ từ 24 khung, lớn trước.
    func cameraFormatChoices(uniqueID: String) async -> [CameraFormat] {
        let all = await cameraSupervisor?.formats(uniqueID: uniqueID) ?? []
        return all.filter { $0.frameRate >= CameraFormat.minimumAutoFrameRate }.sorted(by: >)
    }

    /// Định dạng "Tự chọn" sẽ lấy trong `available`.
    func autoCameraFormat(_ available: [CameraFormat]) -> CameraFormat? {
        CameraFormatPicker.pick(wanted: nil, available: available)
    }

    /// Đổi hình xem trước của hộp camera sang thiết bị `uniqueID`.
    func previewCamera(uniqueID: String, format: CameraFormat?, mirrored: Bool) async {
        guard let cameraSupervisor else { return }
        setNodeCameraPreview(nil)
        if cameraPreviewID?.isNodeCamera == true {
            cameraPreviewID = nil
            thumbnails[CameraCaptureSupervisor.previewID] = nil
        }
        let id = await cameraSupervisor.startPreview(uniqueID: uniqueID, format: format, mirrored: mirrored)
        guard cameraSetup != nil else {
            await cameraSupervisor.stopPreview()
            return
        }
        cameraPreviewID = id
    }

    /// TM.12: xem trước camera máy con trong hộp camera: tắt phiên xem trước tại chỗ, xin máy con gửi về (hạng thấp
    /// nhất, không chiếm chỗ của camera đang lên hình).
    func previewNodeCamera(_ id: InputSourceID, ref: NodeCameraRef) async {
        thumbnails[CameraCaptureSupervisor.previewID] = nil
        cameraPreviewID = nil
        await cameraSupervisor?.stopPreview()
        guard cameraSetup != nil else { return }
        cameraPreviewID = id
        setNodeCameraPreview(NodeUplinkDemand(id: id, camera: ref, rank: .preview))
    }

    /// Đóng hộp camera, tắt hình xem trước.
    func closeCameraSetup() {
        setNodeCameraPreview(nil)
        cameraSetup = nil
        cameraPreviewID = nil
        thumbnails[CameraCaptureSupervisor.previewID] = nil
        Task { await cameraSupervisor?.stopPreview() }
    }

    /// Lưu camera từ hộp (thêm mới hoặc thay tại chỗ); `isMain` đặt hay bỏ dấu Camera chính.
    func saveCamera(_ source: InputSource, isMain: Bool) {
        var next = list
        guard next.upsert(source) else {
            notice = UIText.s("Đã đủ %@ nguồn. Xoá bớt một nguồn để thêm nguồn mới.", "\(InputSourceList.maxSources)")
            return
        }
        if isMain {
            next.mainCameraID = source.id
        } else if next.mainCameraID == source.id {
            next.mainCameraID = nil
        }
        // Đóng phiên xem trước trước khi camera thật mở cùng thiết bị.
        let supervisor = cameraSupervisor
        setNodeCameraPreview(nil)
        cameraSetup = nil
        cameraPreviewID = nil
        thumbnails[CameraCaptureSupervisor.previewID] = nil
        Task {
            await supervisor?.stopPreview()
            self.apply(next)
        }
    }

    /// Đặt `id` làm Camera chính (mọi bố cục có vùng Camera chính đổi theo).
    func setMainCamera(_ id: InputSourceID) {
        guard list[id]?.kind.isCamera == true, list.mainCameraID != id else { return }
        var next = list
        next.mainCameraID = id
        apply(next)
    }

    /// Có camera trong danh sách mà macOS chưa cho dùng camera.
    var hasCameraPermissionProblem: Bool {
        list.cameras.contains { statuses[$0.id] == .waiting(.notPermitted) }
    }

    /// Camera `id` là Camera chính (kể cả khi chưa đặt: camera đầu tiên đóng vai đó).
    func isMainCamera(_ id: InputSourceID) -> Bool {
        list.resolved(.mainCamera) == id
    }

    /// Làm mới ảnh xem trước của hộp camera (hộp gọi 5 lần mỗi giây khi đang mở).
    func refreshCameraPreview(hub: InputFrameHub) {
        guard let id = cameraPreviewID, let image = thumbnail(of: id, hub: hub, width: 640) else { return }
        thumbnails[CameraCaptureSupervisor.previewID] = image
    }

    /// Thêm camera `candidate` vào cuối danh sách (đã có nguồn cho đúng thiết bị đó thì thôi). Trả mã nguồn.
    @discardableResult
    func addCamera(_ candidate: CameraCandidate) -> InputSourceID? {
        if let existing = list.cameras.first(where: { source in
            if case .camera(let identity) = source.kind { return identity.uniqueID == candidate.uniqueID }
            return false
        }) {
            return existing.id
        }
        let source = InputSource(
            id: InputSource.newCameraID(), name: candidate.name,
            kind: .camera(candidate.identity))
        var next = list
        guard next.upsert(source) else {
            notice = UIText.s("Đã đủ %@ nguồn. Xoá bớt một nguồn để thêm nguồn mới.", "\(InputSourceList.maxSources)")
            return nil
        }
        apply(next)
        return source.id
    }

    /// Camera được nhận lại qua thiết bị có mã khác (đổi cổng cắm): lưu định danh mới, giữ mọi thiết lập khác.
    private func rebind(_ id: InputSourceID, to identity: CameraIdentity) {
        guard var source = list[id], case .camera = source.kind else { return }
        source.kind = .camera(identity)
        var next = list
        guard next.upsert(source) else { return }
        logger.info("Camera \(id.rawValue, privacy: .public) nhận lại qua thiết bị mới")
        apply(next)
    }

    // MARK: - Chỉnh hình nguồn (N3a.3)

    /// Mở hộp Chỉnh hình cho nguồn `id`.
    func openAdjust(_ id: InputSourceID) {
        guard list[id] != nil else { return }
        adjustFrame = nil
        adjusting = SourceAdjustRequest(sourceID: id)
    }

    /// Đẩy phép chỉnh lên bộ trộn ngay (kéo là thấy ở LED, hình gửi Zoom, xem trước), chưa lưu cài đặt. `nil`: vẽ
    /// nguyên khung (giữ "So với gốc").
    func previewAdjust(_ adjust: SourceAdjust?, for id: InputSourceID) {
        hub?.setAdjust(adjust, for: id)
    }

    /// Lưu phép chỉnh vào cài đặt (hộp gọi sau 0,3 giây ngừng kéo, và khi đóng).
    func commitAdjust(_ adjust: SourceAdjust, for id: InputSourceID) {
        guard var source = list[id] else { return }
        let cleaned = adjust.clamped()
        let stored: SourceAdjust? = cleaned.isNone ? nil : cleaned
        guard source.adjust != stored else {
            hub?.setAdjust(stored, for: id)
            return
        }
        source.adjust = stored
        var next = list
        guard next.upsert(source) else { return }
        apply(next)
    }

    /// Đẩy Khoá màu lên bộ trộn ngay (TV.7, kéo thanh là LED đổi theo), chưa lưu. `nil` hay tắt: không khoá.
    func previewChroma(_ key: ChromaKey?, for id: InputSourceID) {
        hub?.setChroma(key, for: id)
    }

    /// Lưu cách tách nền của nguồn `id` (TV.7 mục 6): Không tách, Tách người (chỉ camera), Khoá màu. Tham số khoá màu
    /// luôn được giữ, kể cả khi chọn nấc khác, để chọn lại là có ngay.
    func commitMatte(_ choice: MatteMode, chroma: ChromaKey, for id: InputSourceID) {
        guard var source = list[id] else { return }
        var key = chroma
        key.enabled = choice == .chroma
        // Chưa từng khoá màu và tham số vẫn mặc định: không ghi gì ra tệp.
        var untouched = ChromaKey()
        untouched.enabled = false
        source.chromaKey = source.chromaKey == nil && key == untouched ? nil : key
        if source.kind.isCamera { source.allowsCutout = choice == .person }
        guard source != list[id] else {
            hub?.setChroma(source.chromaKey, for: id)
            return
        }
        var next = list
        guard next.upsert(source) else { return }
        apply(next)
    }

    /// Lưu Trễ tiếng của camera `id` (TV.3b, mili giây, kẹp trong ``InputSource/audioDelayRange``).
    func commitAudioDelay(_ milliseconds: Int, for id: InputSourceID) {
        guard var source = list[id], source.kind.isCamera else { return }
        let range = InputSource.audioDelayRange
        let clamped = min(max(milliseconds, range.lowerBound), range.upperBound)
        guard source.audioDelayMilliseconds != clamped else { return }
        source.audioDelayMilliseconds = clamped
        var next = list
        guard next.upsert(source) else { return }
        apply(next)
    }

    /// Chép phần màu (Sáng, Tương phản, Bão hoà, Nhiệt màu, Xanh – hồng) sang các nguồn `targets`; Xoay 180° của
    /// nguồn đích giữ nguyên.
    func copyAdjust(_ adjust: SourceAdjust, to targets: [InputSourceID]) {
        var next = list
        var changed = false
        for id in targets {
            guard var source = next[id] else { continue }
            source.adjust = SourceAdjustRequest.copyingColor(of: adjust, onto: source.adjust)
            changed = next.upsert(source) || changed
        }
        if changed { apply(next) }
    }

    /// Đóng hộp Chỉnh hình.
    func closeAdjust() {
        adjusting = nil
        adjustFrame = nil
    }

    /// Làm mới khung thô của hộp Chỉnh hình (hộp gọi 5 lần mỗi giây khi đang mở). Nguồn chưa chạy thì giữ khung cũ.
    func refreshAdjustFrame(hub: InputFrameHub) {
        guard let id = adjusting?.sourceID, let image = thumbnail(of: id, hub: hub, width: 960) else { return }
        adjustFrame = image
    }

    /// Nguồn `id` đang có hình (đang chạy).
    func isRunning(_ id: InputSourceID) -> Bool {
        statuses[id] == .running
    }

    // MARK: - Sửa danh sách

    /// Lưu nguồn đang sửa (nguồn mới thì thêm vào cuối).
    func commitEditing(_ source: InputSource) {
        var next = list
        guard next.upsert(source) else {
            notice = UIText.s("Đã đủ %@ nguồn. Xoá bớt một nguồn để thêm nguồn mới.", "\(InputSourceList.maxSources)")
            return
        }
        editing = nil
        editingIsNew = false
        apply(next)
    }

    /// Mở hộp thiết lập cho nguồn có sẵn.
    func edit(_ source: InputSource) {
        editingIsNew = false
        editing = source
    }

    func cancelEditing() {
        if editingIsNew, let id = editing?.id { thumbnails[id] = nil }
        editing = nil
        editingIsNew = false
    }

    /// Lưu một Nguồn trang web từ hộp Thêm/Thiết lập; `false` khi đã đủ số nguồn (báo ở dòng dưới lưới).
    func saveWebPage(_ source: InputSource) -> Bool {
        var next = list
        guard next.upsert(source) else {
            notice = UIText.s("Đã đủ %@ nguồn. Xoá bớt một nguồn để thêm nguồn mới.", "\(InputSourceList.maxSources)")
            return false
        }
        apply(next)
        return true
    }

    /// Thu phóng chỉnh ở cửa sổ điều khiển trang: lưu vào nguồn để lần mở sau giữ cỡ chữ.
    func setWebPageZoom(_ zoom: Double, for id: InputSourceID) {
        guard var source = list[id], case .webPage(var page) = source.kind, page.pageZoom != zoom else { return }
        page.pageZoom = zoom
        source.kind = .webPage(page)
        var next = list
        guard next.upsert(source) else { return }
        apply(next)
    }

    func remove(_ id: InputSourceID) {
        var next = list
        guard next.remove(id) else { return }
        thumbnails[id] = nil
        statuses[id] = nil
        apply(next)
    }

    private func apply(_ next: InputSourceList) {
        list = next
        hub?.setAdjusts(from: next.sources)
        supervisor?.sources = next
        cameraSupervisor?.sources = next
        save(next)
        onListChange(next)
        publishAudioDelay()
    }

    /// Trễ tiếng gửi Zoom hiện tại (TV.3b): lớn nhất trong các camera đang chạy; 0 khi clip có tiếng đang phát.
    var sendAudioDelay: Int {
        let running = Set(statuses.compactMap { $0.value == .running ? $0.key : nil })
        return InputSource.sendAudioDelay(of: list.sources, running: running, clipAudioPlaying: clipAudioPlaying)
    }

    /// Đang chạy mà sang chờ là rớt; về chạy là có lại; bỏ khỏi danh sách là thôi dùng (không tính rớt).
    private func reportCameraLink(
        _ id: InputSourceID, from previous: ScreenCaptureSupervisor.Status?, to status: ScreenCaptureSupervisor.Status?
    ) {
        switch status {
        case .running:
            onCameraLink?(id, true)
        case .waiting, .connecting:
            if previous == .running { onCameraLink?(id, false) }
        case nil:
            onCameraLink?(id, nil)
        }
    }

    private func publishAudioDelay(force: Bool = false) {
        let delay = sendAudioDelay
        guard force || delay != sentAudioDelay else { return }
        sentAudioDelay = delay
        onSendAudioDelay?(delay)
    }

    // MARK: - Thêm nguồn bằng bảng chọn của macOS

    /// Mở bảng chọn của macOS. `replacing`: "Đổi cửa sổ…" giữ mã, tên, vùng cắt của nguồn cũ.
    func pick(_ kind: PickKind, replacing: InputSource? = nil) {
        notice = nil
        if replacing == nil, list.sources.count >= InputSourceList.maxSources {
            notice = UIText.s("Đã đủ %@ nguồn. Xoá bớt một nguồn để thêm nguồn mới.", "\(InputSourceList.maxSources)")
            return
        }
        guard #available(macOS 15.2, *) else {
            notice = String(localized: "Thêm nguồn cần macOS 15.2 trở lên.")
            return
        }
        let observer = PickerObserver { [weak self] result in
            Task { @MainActor in self?.picked(result, kind: kind, replacing: replacing) }
        }
        picker = observer
        observer.present(kind)
    }

    private func picked(_ result: PickerObserver.Result, kind: PickKind, replacing: InputSource?) {
        picker = nil
        switch result {
        case .cancelled:
            return
        case .failed(let message):
            logger.error("Bảng chọn lỗi: \(message, privacy: .public)")
            hasPermission = ScreenCaptureAccess.isGranted
            notice = hasPermission ? String(localized: "Không mở được bảng chọn của macOS. Bạn thử lại.") : nil
        case .chosen(let choice):
            var source =
                replacing
                ?? InputSource(name: choice.name, kind: choice.kind)
            if replacing != nil {
                source.kind = choice.kind
            }
            if let image = choice.image { thumbnails[source.id] = image }
            editingIsNew = replacing == nil
            editing = source
        }
    }

    // MARK: - Hình thu nhỏ

    /// Khung Media đang hiện bộ lọc Nguồn vào: làm mới ảnh của nguồn đang chụp 5 lần mỗi giây.
    func setThumbnailsVisible(_ visible: Bool, hub: InputFrameHub) {
        thumbnailTask?.cancel()
        thumbnailTask = nil
        hasPermission = ScreenCaptureAccess.isGranted
        guard visible else { return }
        thumbnailTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refreshThumbnails(hub: hub)
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    /// Z24: đọc khung từ GPU và thu nhỏ ở nền, không trên luồng chính; lượt trước chưa xong thì bỏ lượt này.
    private func refreshThumbnails(hub: InputFrameHub) {
        guard !thumbnailsRendering else { return }
        let images = statuses.compactMap { id, status -> (InputSourceID, CIImage)? in
            guard status == .running, let image = Self.ciImage(of: id, hub: hub, width: 320) else { return nil }
            return (id, image)
        }
        guard !images.isEmpty else { return }
        thumbnailsRendering = true
        let work = ThumbnailWork(context: ciContext, images: images)
        Task { [weak self] in
            let rendered = await Task.detached(priority: .utility) { work.render() }.value
            guard let self else { return }
            thumbnailsRendering = false
            for (id, image) in rendered.pairs where statuses[id] == .running {
                thumbnails[id] = image
            }
        }
    }

    @ObservationIgnored private var thumbnailsRendering = false

    private struct ThumbnailWork: @unchecked Sendable {
        let context: CIContext
        let images: [(InputSourceID, CIImage)]

        func render() -> RenderedThumbnails {
            RenderedThumbnails(
                pairs: images.compactMap { id, image in
                    context.createCGImage(image, from: image.extent).map { (id, $0) }
                })
        }
    }

    private struct RenderedThumbnails: @unchecked Sendable {
        let pairs: [(InputSourceID, CGImage)]
    }

    /// Ảnh khung mới nhất của `id`, thu về rộng `width` điểm ảnh; `nil` khi chưa có khung.
    /// Một khung của nguồn `id` rộng `width` điểm ảnh (hình thu nhỏ vị trí nhớ camera PTZ, TV.4). `nil` khi nguồn
    /// chưa chạy.
    func snapshot(of id: InputSourceID, hub: InputFrameHub, width: CGFloat = 320) -> CGImage? {
        thumbnail(of: id, hub: hub, width: width)
    }

    /// P28: như `snapshot` nhưng đọc GPU và thu nhỏ ở nền (bảng Điều khiển camera gọi nhiều lần mỗi giây).
    func snapshotAsync(of id: InputSourceID, hub: InputFrameHub, width: CGFloat) async -> CGImage? {
        guard let image = Self.ciImage(of: id, hub: hub, width: width) else { return nil }
        let work = ThumbnailWork(context: ciContext, images: [(id, image)])
        return await Task.detached(priority: .utility) { work.render() }.value.pairs.first?.1
    }

    private func thumbnail(of id: InputSourceID, hub: InputFrameHub, width: CGFloat) -> CGImage? {
        guard let image = Self.ciImage(of: id, hub: hub, width: width) else { return nil }
        return ciContext.createCGImage(image, from: image.extent)
    }

    /// Ảnh CI (chưa dựng) của khung mới nhất, đã lật dọc và thu về rộng `width`.
    private static func ciImage(of id: InputSourceID, hub: InputFrameHub, width: CGFloat) -> CIImage? {
        guard let frame = hub.latestTexture(for: id, consumer: .program),
            let image = CIImage(
                mtlTexture: frame.texture, options: [.colorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any])
        else { return nil }
        // Texture Metal gốc ở trên cùng là dòng 0: lật dọc cho đúng chiều.
        let scale = width / max(image.extent.width, 1)
        let flipped = image.transformed(
            by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -image.extent.height)
        )
        .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return flipped
    }
}

/// Hộp Chỉnh hình đang mở cho một nguồn (N3a.3).
struct SourceAdjustRequest: Identifiable, Equatable {
    let id = UUID()
    let sourceID: InputSourceID

    /// Phép chỉnh của nguồn đích sau khi chép phần màu của `adjust`: giữ Xoay 180° của đích. Kết quả không chỉnh gì
    /// thì `nil` (không ghi vào cài đặt).
    static func copyingColor(of adjust: SourceAdjust, onto target: SourceAdjust?) -> SourceAdjust? {
        var result = adjust.clamped()
        result.rotate180 = target?.rotate180 ?? false
        return result.isNone ? nil : result
    }
}

/// Hộp camera đang mở: thêm mới (`existing` là `nil`) hay thiết lập camera có sẵn; danh sách thiết bị lúc mở.
struct CameraSetupRequest: Identifiable {
    let id = UUID()
    let existing: InputSource?
    let candidates: [CameraCandidate]
}

extension InputDemand {
    /// Cắt danh sách nguồn đã xếp ưu tiên theo giới hạn chụp cùng lúc.
    static func split(_ ordered: [InputSourceID], limit: Int) -> (active: [InputSourceID], denied: [InputSourceID]) {
        let count = min(max(0, limit), ordered.count)
        return (Array(ordered.prefix(count)), Array(ordered.dropFirst(count)))
    }
}

/// Bảng chọn của macOS (`SCContentSharingPicker`): người dùng chọn cửa sổ, ứng dụng hay màn hình bằng giao diện quen
/// thuộc của Apple; kết quả đổi thành ``InputSource/Kind``. Mỗi lần mở một đối tượng, tự gỡ khi xong.
private final class PickerObserver: NSObject, SCContentSharingPickerObserver, @unchecked Sendable {
    struct Choice: @unchecked Sendable {
        let kind: InputSource.Kind
        let name: String
        let image: CGImage?
    }

    enum Result: @unchecked Sendable {
        case chosen(Choice)
        case cancelled
        case failed(String)
    }

    private let done: @Sendable (Result) -> Void
    private var finished = false

    init(done: @escaping @Sendable (Result) -> Void) {
        self.done = done
    }

    @MainActor func present(_ kind: CaptureSourcesController.PickKind) {
        let picker = SCContentSharingPicker.shared
        var configuration = SCContentSharingPickerConfiguration()
        switch kind {
        case .window: configuration.allowedPickerModes = [.singleWindow]
        case .application: configuration.allowedPickerModes = [.singleApplication]
        case .display: configuration.allowedPickerModes = [.singleDisplay]
        }
        if let own = Bundle.main.bundleIdentifier {
            configuration.excludedBundleIDs = [own]
        }
        configuration.allowsChangingSelectedContent = false
        picker.defaultConfiguration = configuration
        picker.add(self)
        picker.isActive = true
        switch kind {
        case .window: picker.present(using: .window)
        case .application: picker.present(using: .application)
        case .display: picker.present(using: .display)
        }
    }

    private func finish(_ result: Result) {
        guard !finished else { return }
        finished = true
        DispatchQueue.main.async {
            let picker = SCContentSharingPicker.shared
            picker.remove(self)
            picker.isActive = false
        }
        done(result)
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        finish(.cancelled)
    }

    func contentSharingPickerStartDidFailWithError(_ error: any Error) {
        finish(.failed(String(describing: error)))
    }

    func contentSharingPicker(
        _ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?
    ) {
        guard #available(macOS 15.2, *) else {
            finish(.failed("macOS cũ"))
            return
        }
        guard let choice = Self.choice(from: filter) else {
            finish(.failed("Không nhận ra thứ đã chọn"))
            return
        }
        // Ảnh đầu cho thẻ và khung cắt; lỗi chụp ảnh không chặn việc thêm nguồn.
        let box = FilterBox(filter: filter)
        Task {
            let image = await Self.snapshot(box)
            self.finish(.chosen(Choice(kind: choice.kind, name: choice.name, image: image)))
        }
    }

    private struct FilterBox: @unchecked Sendable {
        let filter: SCContentFilter
    }

    private struct ImageBox: @unchecked Sendable {
        let image: CGImage
    }

    private struct ShotBox: @unchecked Sendable {
        let filter: SCContentFilter
        let configuration: SCStreamConfiguration
    }

    @available(macOS 15.2, *)
    private static func choice(from filter: SCContentFilter) -> (kind: InputSource.Kind, name: String)? {
        if let window = filter.includedWindows.first {
            let bundleID = window.owningApplication?.bundleIdentifier ?? ""
            let title = window.title ?? ""
            let appName = window.owningApplication?.applicationName ?? ""
            let size = PixelSize(width: Double(window.frame.width), height: Double(window.frame.height))
            let name = title.isEmpty ? appName : title
            return (.window(bundleID: bundleID, lastTitle: title, lastSize: size), name)
        }
        if let application = filter.includedApplications.first {
            return (.application(bundleID: application.bundleIdentifier), application.applicationName)
        }
        if let display = filter.includedDisplays.first,
            let uuid = CGDisplayCreateUUIDFromDisplayID(display.displayID)?.takeRetainedValue(),
            let stableID = CFUUIDCreateString(nil, uuid) as String?
        {
            let screen = NSScreen.screens.first {
                ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
                    == display.displayID
            }
            return (.display(stableID: stableID), screen?.localizedName ?? String(localized: "Màn hình"))
        }
        return nil
    }

    /// Một ảnh rộng 960 điểm ảnh, thời hạn 3 giây.
    /// `nonisolated`: `SCShareableContent.info(for:)` là lời gọi đồng bộ tới tiến trình chụp của macOS, không được chạy
    /// trên luồng chính (có thể chờ lâu khi hộp quyền đang hiện).
    private nonisolated static func snapshot(_ box: FilterBox) async -> CGImage? {
        let info = SCShareableContent.info(for: box.filter)
        let size = info.contentRect.size
        guard size.width > 0, size.height > 0 else { return nil }
        let configuration = SCStreamConfiguration()
        configuration.width = 960
        configuration.height = max(2, Int(960 * size.height / size.width))
        configuration.showsCursor = false
        let shot = ShotBox(filter: box.filter, configuration: configuration)
        // Z7: hạn 3 giây thật (nhóm tác vụ chờ cả việc chụp treo nên hạn cũ không có tác dụng).
        let image = await Preflight.withDeadline(.seconds(3)) {
            (try? await SCScreenshotManager.captureImage(
                contentFilter: shot.filter, configuration: shot.configuration)).map(ImageBox.init)
        }
        return image?.image
    }
}
