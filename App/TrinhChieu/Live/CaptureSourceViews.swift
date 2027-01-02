import AppKit
import CoreModel
import NodeSync
import RenderEngine
import SwiftUI

/// Bộ lọc "Nguồn vào" của khung Media (TZ.4 PR 2b, mẫu `design/input-sources.html`): thẻ Nguồn Zoom, thẻ từng Nguồn
/// bắt hình, ô Thêm nguồn; dòng báo khi chưa có quyền Ghi màn hình hoặc đang dùng hết 2 nguồn.
///
/// Ngăn riêng (Phuoc 2026-12-20 "Không gian này đang chiếm chỗ vì không phải lúc nào cũng dùng, và giao diện cũng xô
/// lệch"; chọn "Phương án B ngăn riêng nguồn vào", mẫu `design/input-sources-compact.html`): ngăn "Nguồn vào" cạnh Nền,
/// Clip, Lớp phủ, Âm thanh; ngăn Nền chỉ còn media. Một lưới chung Zoom, camera, bắt hình, hai ô Thêm cùng cỡ, thẳng
/// trái. Chỉ vẽ hình thu nhỏ của nguồn khi ngăn đang mở.
struct InputSourcesSection: View {
    /// Khoá nhớ ngăn "Nguồn vào" đang mở ở khung Media.
    static let tabOpenKey = "live.media.inputsOpen"
    let columns: [GridItem]
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue

    var body: some View {
        let sources = environment.captureSources
        let cameras = sources.list.cameras
        let captures = sources.list.sources.filter { !$0.kind.isCamera }
        VStack(alignment: .leading, spacing: 0) {
            header(cameras: cameras, captures: captures)
            note(sources)
            // Một lưới chung; camera vẫn có ngân sách riêng (ghi ở đầu ngăn).
            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                ZoomSourceCard().frame(maxWidth: .infinity, alignment: .topLeading)
                ForEach(cameras + captures) { source in
                    CaptureSourceCard(source: source).frame(maxWidth: .infinity, alignment: .topLeading)
                }
                AddCameraCard().frame(maxWidth: .infinity, alignment: .topLeading)
                AddWebPageCard().frame(maxWidth: .infinity, alignment: .topLeading)
                AddSourceCard().frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .padding(.top, 10)
            // TV.4: hàng vị trí nhớ của camera PTZ (mẫu `design/ptz.html` phương án (a)).
            PTZPresetRows()
            // TV.5: máy bận thì bộ tách nền hạ mức hay tạm tắt; một dòng nhẹ dưới lưới, không làm nhảy danh sách.
            ForEach(cameras.filter { sources.cutoutNotices[$0.id] != nil }) { camera in
                if let notice = sources.cutoutNotices[camera.id] {
                    Text(verbatim: "\(camera.name.isEmpty ? "Camera" : camera.name): \(notice.text)")
                        .font(Typography.caption).foregroundStyle(Palette.late)
                        .padding(.top, 8)
                }
            }
            // TH.1: máy khoá màn hình thì trang ngừng vẽ, đầu ra giữ khung cuối.
            if sources.webPages.screenLocked, sources.list.sources.contains(where: \.kind.isWebPage) {
                Text("Máy đang khoá màn hình: trang web ngừng vẽ, màn chiếu giữ khung cuối. Mở khoá là chạy lại.")
                    .font(Typography.caption).foregroundStyle(Palette.late)
                    .padding(.top, 10)
            }
            // TH.1 PR 3b: tiếng trang web chưa tới được đường tiếng clip.
            if let problem = sources.webPages.audio.problem {
                Text(verbatim: problem).font(Typography.caption).foregroundStyle(Palette.late)
                    .padding(.top, 10)
            }
            if let notice = sources.notice {
                Text(verbatim: notice).font(Typography.caption).foregroundStyle(Palette.late)
                    .padding(.top, 10)
            }
        }
        .padding(.bottom, 4)
        .sheet(item: Bindable(environment.ptz).controlling) { request in
            PTZControlSheet(request: request)
        }
        .onAppear { setThumbnails(true) }
        .onDisappear { setThumbnails(false) }
    }

    private func setThumbnails(_ visible: Bool) {
        environment.captureSources.setThumbnailsVisible(visible, hub: environment.zoomSource.hub)
    }

    /// Hàng đầu ngăn: nhãn lớp Zoom, tên, ngân sách nguồn.
    private func header(cameras: [InputSource], captures: [InputSource]) -> some View {
        HStack(spacing: 8) {
            LayerTag(kind: .zoom, size: 14)
            Text("Nguồn vào").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
                .fixedSize()
            Text(
                verbatim: InputSourcesText.budget(
                    cameras: cameras.count, viaNode: cameras.filter { $0.id.isNodeCamera }.count,
                    captures: captures.count + 1)
            )
            .font(Typography.caption).foregroundStyle(Palette.text3).lineLimit(1)
            .help(Text(verbatim: InputSourcesText.budgetHelp))
            Spacer(minLength: 0)
        }
        .frame(height: 34)
    }

    /// Sự cố của cả nhóm nguồn: một dòng ngay trên lưới.
    @ViewBuilder private func note(_ sources: CaptureSourcesController) -> some View {
        if !sources.hasPermission && sources.list.sources.contains(where: { !$0.kind.isCamera }) {
            NoteRow(
                title: String(localized: "Chưa có quyền Ghi màn hình."),
                detail: String(localized: "Nguồn Zoom vẫn chạy; các nguồn khác chờ tới khi bạn cho phép."),
                action: (String(localized: "Mở Cài đặt hệ thống"), Self.openPrivacySettings))
        } else if sources.hasCameraPermissionProblem {
            NoteRow(
                title: String(localized: "Chưa có quyền Camera."),
                detail: String(
                    localized: "Vùng camera trong các bố cục đang trống, nền trang lộ ra. Lời vẫn chiếu bình thường."),
                action: (String(localized: "Mở Cài đặt hệ thống"), Self.openCameraSettings))
        } else if let busy = sources.list.cameras.first(where: { sources.statuses[$0.id] == .waiting(.inUse) }) {
            NoteRow(
                title: UIText.s("“%@” đang bị ứng dụng khác dùng.", "\(busy.name)"),
                detail:
                    String(
                        localized:
                            "Giữ khung cuối 5 giây rồi để trống. Trong ứng dụng đó chọn camera khác, Hệ thống tự lấy lại hình."
                    ),
                action: nil)
        } else if let lost = sources.list.cameras.first(where: { environment.nodes.uplinkHeld[$0.id] == .nodeOffline }),
            case .nodeCamera(let ref) = lost.kind
        {
            // TM.12 (mẫu `camera-node-lost`): báo sau ân hạn 15 giây như cảnh báo máy con, đếm giây mỗi giây.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                if let seconds = environment.nodes.uplinkLostSeconds(lost.id, now: context.date), seconds >= 15 {
                    let note = NodeHostText.nodeCameraLostNote(
                        node: environment.nodes.nodeCameraNames(ref).node ?? NodeRegistry.defaultName,
                        camera: lost.name, seconds: seconds)
                    NoteRow(
                        title: note.title, detail: note.detail,
                        action: (NodeHostText.openNodeSettingsButton, openNodeSettings))
                }
            }
        } else if let first = sources.denied.first, let source = sources.list[first] {
            NoteRow(
                title: String(localized: "Đang dùng hết 2 nguồn bắt hình."),
                detail: UIText.s("“%@” chưa lên được; gỡ một nguồn khỏi cảnh để dùng nguồn này.", "\(source.name)"),
                action: nil)
        }
    }

    private func openNodeSettings() {
        settingsTab = SettingsTab.nodes.rawValue
        openSettings()
    }

    static func openCameraSettings() {
        let url = "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
        if let link = URL(string: url) { NSWorkspace.shared.open(link) }
    }

    static func openPrivacySettings() {
        ScreenCaptureAccess.expectGrant()
        let url = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        if let link = URL(string: url) { NSWorkspace.shared.open(link) }
    }
}

private struct NoteRow: View {
    let title: String
    let detail: String
    let action: (String, () -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late).accessibilityHidden(true)
            (Text(verbatim: title).bold().foregroundColor(Palette.text) + Text(verbatim: " " + detail))
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let action {
                Button(action.0, action: action.1).buttonStyle(ControlButtonStyle(small: true))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
    }
}

/// Thẻ một Nguồn bắt hình: bấm là lên Nền (bấm lại là bỏ xuống), chuột phải có Thiết lập, Đổi, Xoá.
struct CaptureSourceCard: View {
    let source: InputSource
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false
    /// G16: xoá nguồn hỏi lại trước (quy chuẩn chung mục 6.3), nói rõ khi nguồn đang lên màn.
    @State private var removing: InputSource?

    var body: some View {
        let sources = environment.captureSources
        let liveLayer = environment.show?.state.layer(holdingInput: source.id)
        let isLive = liveLayer != nil
        let state =
            webState()
            ?? nodeState()
            ?? Self.state(
                source, status: sources.statuses[source.id], denied: sources.denied.contains(source.id),
                permitted: sources.hasPermission, liveLayer: liveLayer, hint: sources.cadenceHint(for: source.id))
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Palette.bgStage
                if let image = sources.thumbnails[source.id] {
                    Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill)
                        .opacity(state.isWaiting ? 0.35 : 1)
                        .saturation(state.isWaiting ? 0.4 : 1)
                } else {
                    Image(systemName: Self.icon(source.kind)).font(.system(size: 18, weight: .light))
                        .foregroundStyle(Palette.text3).accessibilityHidden(true)
                }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            // Phuoc 2026-12-30: bỏ nhãn "Trên nền / Trên lớp phủ" trên hình, nguồn đang lên màn thở như Slides.
            .liveBreathing(isLive)
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(
                        isLive ? Palette.accent : (isHovered ? Palette.text3 : Palette.lineStrong),
                        lineWidth: isLive ? 2 : 1)
            )
            .overlay(alignment: .bottomLeading) {
                Badge(text: Self.rateBadge(source, running: sources.cameraFormats[source.id]), color: .white)
                    .padding(6)
            }
            .overlay(alignment: .topLeading) {
                if source.kind.isCamera, sources.isMainCamera(source.id) {
                    Badge(text: String(localized: "Chính"), color: Palette.accent).padding(6)
                        .help(Text("Camera chính: mọi bố cục có vùng Camera chính dùng camera này"))
                } else if source.kind.isCamera, isHovered {
                    // TM.12m `camera-switch`: đổi Camera chính một lần bấm, đúng chỗ dấu "Chính" sẽ hiện.
                    SetMainButton { sources.setMainCamera(source.id) }.padding(4)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if source.exposesWholeDisplay {
                    Badge(
                        text: String(localized: "Cả màn"), color: Palette.late, systemImage: "exclamationmark.triangle"
                    )
                    .padding(6)
                    .help(Text("Mọi thứ trên màn này sẽ lên màn chiếu, kể cả thông báo"))
                }
            }
            .overlay(alignment: .top) {
                if case .webPage(let page) = source.kind, page.videoOnlyLink != nil {
                    VideoOnlyMarks(video: sources.webPages.videos[source.id])
                }
            }
            HStack(spacing: 6) {
                Image(systemName: Self.icon(source.kind)).font(.system(size: 11))
                    .foregroundStyle(isLive ? Palette.accent : Palette.text3).accessibilityHidden(true)
                Text(verbatim: source.name.isEmpty ? String(localized: "Nguồn không tên") : source.name)
                    .font(Typography.control).foregroundStyle(isLive ? Palette.accent : Palette.text)
                    .lineLimit(1)
            }
            // TM.12: dòng tên máy con của camera cắm ở máy con.
            if case .nodeCamera(let ref) = source.kind {
                HStack(spacing: 6) {
                    Image(systemName: "display.2").font(.system(size: 10)).foregroundStyle(Palette.text3)
                        .accessibilityHidden(true)
                    Text(verbatim: environment.nodes.nodeCameraNames(ref).node ?? NodeRegistry.defaultName)
                        .font(.system(size: 11)).foregroundStyle(Palette.text2).lineLimit(1)
                }
            }
            HStack(spacing: 6) {
                Lamp(style: state.lamp)
                Text(verbatim: state.text).font(.system(size: 11))
                    .foregroundStyle(state.isWaiting ? Palette.late : Palette.text3).lineLimit(1)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture { environment.toggleCaptureSource(source.id) }
        .draggable(Self.dragPrefix + source.id.rawValue)
        .contextMenu {
            // T1.27 (mẫu `input-sources`): ba lớp; đang ở lớp nào thì mục của lớp đó là gỡ.
            ForEach(Self.layers, id: \.self) { layer in
                Button(liveLayer == layer ? Self.removeTitle(layer) : Self.putTitle(layer)) {
                    environment.toggleCaptureSource(source.id, on: layer)
                }
            }
            Menu("Ghim vào Bảng bấm nhanh") {
                ForEach(QuickInputLayer.allCases, id: \.self) { layer in
                    let target = QuickTarget.input(source.id, layer: layer)
                    Button(Self.quickTitle(layer)) { environment.toggleQuickPin(target) }
                        .disabled(environment.isQuickPinned(target))
                }
            }
            .disabled(!environment.canEditQuickBoard)
            if let pinned = pinnedQuickTarget() {
                Button("Gỡ khỏi Bảng bấm nhanh") { environment.toggleQuickPin(pinned) }
                    .disabled(!environment.canEditQuickBoard)
            }
            Divider()
            if source.kind.isCamera {
                Button("Camera chính") { sources.setMainCamera(source.id) }
                    .disabled(sources.isMainCamera(source.id))
                Button("Thiết lập: tên, định dạng, lật gương…") {
                    Task { await sources.openCameraSetup(editing: source) }
                }
            } else if source.kind.isWebPage {
                Button("Thiết lập trang: địa chỉ, cỡ khung, cỡ chữ…") {
                    sources.webPages.editing = WebPageDraft(editing: source)
                }
            } else {
                Button("Thiết lập: tên, cắt, tần số…") { sources.edit(source) }
            }
            Button("Chỉnh hình: sáng, màu, xoay…") { sources.openAdjust(source.id) }
            if let video = sources.webPages.videos[source.id] {
                let playing = video.phase == .playing || video.phase == .buffering
                Button(playing ? String(localized: "Dừng video") : String(localized: "Phát video")) {
                    sources.webPages.togglePlayback(source.id)
                }
                Button("Về đầu video") { sources.webPages.restart(source.id) }
                if case .failed(let error) = video.phase, error.offersWatchPage {
                    Button("Mở trang xem YouTube") { sources.webPages.openWatchPage(source.id) }
                }
                Divider()
            }
            if source.kind.isWebPage {
                Button("Mở cửa sổ điều khiển trang") { sources.webPages.openControls(source.id) }
                Button("Tải lại") { sources.webPages.reload(source.id) }
                Button(
                    sources.webPages.held.contains(source.id)
                        ? String(localized: "Thả hình") : String(localized: "Giữ hình")
                ) {
                    sources.webPages.setHold(!sources.webPages.held.contains(source.id), for: source.id)
                }
            }
            if let ptz = environment.ptzCamera(for: source.id) {
                Button("Điều khiển camera…") { environment.ptz.controlling = PTZControlRequest(deviceID: ptz.id) }
            }
            if !source.kind.isCamera, !source.kind.isWebPage {
                Button(Self.changeTitle(source.kind)) { sources.pick(Self.pickKind(source.kind), replacing: source) }
            }
            Divider()
            Button(
                source.kind.isCamera ? UIText.s("Xoá camera “%@”", "\(source.name)") : String(localized: "Xoá nguồn"),
                role: .destructive
            ) {
                removing = source
            }
        }
        .help(Text(verbatim: "\(source.name) · \(state.hint ?? state.text)"))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isLive ? [.isButton, .isSelected] : .isButton)
        // `.onTapGesture` không nhận AXPress: VoiceOver và điều khiển trợ năng bấm thẻ qua hành động mặc định này.
        .accessibilityAction { environment.toggleCaptureSource(source.id) }
        // Dải hỏi xoá nằm ngoài phần tử trợ năng gộp của thẻ để VoiceOver bấm riêng được Giữ lại, Xoá.
        .confirmingDelete(
            $removing,
            title: {
                $0.kind.isCamera
                    ? UIText.s("Xoá camera “%@”?", "\($0.name)") : UIText.s("Xoá nguồn “%@”?", "\($0.name)")
            },
            message: isLive
                ? String(localized: "Nguồn đang lên màn: xoá thì hình rời màn ngay. Không hoàn tác được.")
                : String(localized: "Thiết lập của nguồn mất hẳn, không hoàn tác được."),
            perform: { environment.removeCaptureSource($0.id) }
        )
    }

    /// Tiền tố chuỗi kéo thẻ Nguồn vào (thả lên hàng Nền, Lớp phủ của ô Lớp là lên lớp đó).
    static let dragPrefix = LibraryDrag.prefix + "input:"

    /// Lớp nguồn vào lên được, theo thứ tự menu.
    static let layers: [LayerKind] = [.zoom, .background, .overlay]

    static func putTitle(_ layer: LayerKind) -> String {
        switch layer {
        case .background: return String(localized: "Lên Nền")
        case .overlay: return String(localized: "Lên Lớp phủ")
        default: return String(localized: "Lên lớp Zoom")
        }
    }

    static func removeTitle(_ layer: LayerKind) -> String {
        switch layer {
        case .background: return String(localized: "Gỡ khỏi Nền")
        case .overlay: return String(localized: "Gỡ khỏi Lớp phủ")
        default: return String(localized: "Gỡ khỏi lớp Zoom")
        }
    }

    /// Nhãn trên thẻ khi nguồn đang lên lớp.
    static func onLayerText(_ layer: LayerKind) -> String {
        switch layer {
        case .background: return String(localized: "Trên nền")
        case .overlay: return String(localized: "Trên lớp phủ")
        default: return String(localized: "Trên lớp Zoom")
        }
    }

    static func quickTitle(_ layer: QuickInputLayer) -> String {
        switch layer {
        case .zoom: return String(localized: "Lớp Zoom")
        case .background: return String(localized: "Nền")
        case .overlay: return String(localized: "Lớp phủ")
        }
    }

    /// Ô ghim đầu tiên của nguồn này (lớp nào cũng được), cho mục "Gỡ khỏi Bảng bấm nhanh".
    private func pinnedQuickTarget() -> QuickTarget? {
        QuickInputLayer.allCases.map { QuickTarget.input(source.id, layer: $0) }
            .first { environment.isQuickPinned($0) }
    }

    /// TM.12: tình trạng camera máy con theo kế hoạch gửi về của `NodeBridge`; `nil` với nguồn khác.
    /// Thẻ Nguồn trang web: trạng thái theo trang (TH.1 PR 3).
    private func webState() -> CardState? {
        guard source.kind.isWebPage else { return nil }
        let pages = environment.captureSources.webPages
        let sources = environment.captureSources
        if !sources.hasPermission {
            return CardState(text: String(localized: "Chưa được phép"), lamp: .steady(Palette.late), isWaiting: true)
        }
        if sources.webPagesWaiting.contains(source.id), pages.statuses[source.id] == nil {
            var isVideo = false
            if case .webPage(let page) = source.kind { isVideo = page.videoOnlyLink != nil }
            return Self.waitingState(isVideo: isVideo)
        }
        if let video = pages.videos[source.id], !pages.held.contains(source.id), !sources.denied.contains(source.id) {
            _ = pages.bufferingTick
            return Self.videoState(video, now: ProcessInfo.processInfo.systemUptime)
        }
        return Self.webState(
            source, status: pages.statuses[source.id], denied: sources.denied.contains(source.id),
            liveLayer: environment.show?.state.layer(holdingInput: source.id), held: pages.held.contains(source.id),
            slow: pages.occlusionUnavailable,
            heldLong: pages.heldSince[source.id].map { Date().timeIntervalSince($0) > WebPageSources.holdReminder }
                ?? false)
    }

    private func nodeState() -> CardState? {
        guard case .nodeCamera(let ref) = source.kind else { return nil }
        let nodes = environment.nodes
        let state = NodeHostText.nodeCameraCardState(
            held: nodes.uplinkHeld[source.id], sending: nodes.uplinkSending.contains(source.id),
            receiving: nodes.uplinkReceiving(source.id), hasFrame: nodes.uplinkHasFrame(source.id),
            camera: nodes.nodeCameraNames(ref).camera ?? "")
        switch state.tone {
        case .running: return CardState(text: state.text, lamp: .breathing(Palette.accent), isWaiting: false)
        case .ready: return CardState(text: state.text, lamp: .steady(Palette.ok), isWaiting: false)
        case .waiting: return CardState(text: state.text, lamp: .steady(Palette.late), isWaiting: true)
        }
    }

    /// Thẻ nguồn Chỉ video (TH.2, mẫu `design/youtube-video-only.html` mục 2).
    static func videoState(_ video: YouTubePlayback, now: Double) -> CardState {
        let text = video.statusText(now: now)
        if video.isPreparing {
            return CardState(
                text: text, lamp: .breathing(Palette.freeze), isWaiting: false,
                hint: String(localized: "Video chạy ngầm vài giây để dấu phát của YouTube không lên LED"))
        }
        switch video.phase {
        case .failed(let error):
            return CardState(text: text, lamp: .steady(Palette.late), isWaiting: true, hint: error.advice)
        case .playing:
            return CardState(text: text, lamp: .breathing(Palette.accent), isWaiting: false)
        case .buffering where video.isWaitingForNetwork(now: now):
            return CardState(text: text, lamp: .steady(Palette.late), isWaiting: true)
        case .buffering:
            return CardState(text: text, lamp: .breathing(Palette.accent), isWaiting: false)
        case .loading:
            return CardState(text: text, lamp: .steady(Palette.late), isWaiting: false)
        case .ready, .paused, .ended:
            return CardState(text: text, lamp: .steady(Palette.ok), isWaiting: false)
        }
    }

    /// Trang chạy sẵn (Luôn chạy sẵn, Chỉ video) chưa mở vì đã đủ 2 trang web.
    static func waitingState(isVideo: Bool) -> CardState {
        CardState(
            text: String(localized: "Chưa chạy sẵn · đã đủ 2 trang web"), lamp: .steady(Palette.late),
            isWaiting: true,
            hint: isVideo ? waitingVideoHint : waitingPageHint)
    }

    private static var waitingVideoHint: String {
        String(localized: "Lên màn lúc này LED sẽ đen vài giây. Tắt \"Luôn chạy sẵn\" ở trang khác để chuẩn bị video.")
    }
    private static var waitingPageHint: String {
        String(localized: "Trang chỉ mở khi lên màn. Gỡ một trang khỏi màn hoặc tắt \"Luôn chạy sẵn\" ở trang khác.")
    }

    struct CardState: Equatable {
        let text: String
        let lamp: Lamp.Style
        let isWaiting: Bool
        /// Gợi ý dài hiện khi rê chuột (hệ khung camera lệch đầu ra).
        var hint: String? = nil
    }

    /// Dòng trạng thái dưới tên thẻ.
    static func state(
        _ source: InputSource, status: ScreenCaptureSupervisor.Status?, denied: Bool, permitted: Bool,
        liveLayer: LayerKind?, hint: String? = nil
    ) -> CardState {
        let what = detail(source.kind)
        let isCamera = source.kind.isCamera
        if !permitted && !isCamera {
            return CardState(text: String(localized: "Chưa được phép"), lamp: .steady(Palette.late), isWaiting: true)
        }
        if denied {
            return CardState(
                text: isCamera
                    ? String(localized: "Đang dùng hết 2 camera") : String(localized: "Đang dùng hết 2 nguồn bắt hình"),
                lamp: .steady(Palette.late), isWaiting: true)
        }
        switch status {
        case .connecting:
            return CardState(text: UIText.s("Đang nối · %@", "\(what)"), lamp: .steady(Palette.late), isWaiting: false)
        case .running:
            let base = liveLayer.map { "\(onLayerText($0)) · \(what)" } ?? UIText.s("Đang bắt · %@", "\(what)")
            return CardState(
                text: hint == nil ? base : UIText.s("%@ · lệch hệ khung", "\(base)"), lamp: .breathing(Palette.accent),
                isWaiting: false, hint: hint)
        case .waiting(let reason):
            let text: String
            switch reason {
            case .noTarget:
                text =
                    isCamera
                    ? String(localized: "Chưa cắm · cắm lại là tự chạy, cổng nào cũng được")
                    : UIText.s("Chờ %@", "\(what)")
            case .lost: text = String(localized: "Mất hình · giữ khung cuối 5 giây rồi trống")
            case .notPermitted:
                text = isCamera ? String(localized: "Chưa được phép dùng camera") : String(localized: "Chưa được phép")
            case .inUse: text = String(localized: "Ứng dụng khác đang dùng camera · thử lại sau 5 giây")
            case .failed, .timedOut: text = UIText.s("Đang thử lại · %@", "\(what)")
            }
            return CardState(text: text, lamp: .steady(Palette.late), isWaiting: true)
        case nil:
            return CardState(text: UIText.s("Sẵn sàng · %@", "\(what)"), lamp: .steady(Palette.ok), isWaiting: false)
        }
    }

    /// Nhãn góc dưới: camera ghi định dạng đang chạy (hoặc đã chọn, "Tự chọn"), nguồn khác ghi tần số.
    static func rateBadge(_ source: InputSource, running: CameraFormat?) -> String {
        guard source.kind.isCamera else { return "\(source.frameRate) k/g" }
        if let format = running ?? source.cameraFormat {
            return "\(format.height)p \(format.frameRate)"
        }
        return String(localized: "Tự chọn")
    }

    private static func detail(_ kind: InputSource.Kind) -> String {
        switch kind {
        case .window(let bundleID, let title, _):
            return title.isEmpty ? appName(bundleID) : UIText.s("cửa sổ %@", "\(appName(bundleID))")
        case .application(let bundleID): return UIText.s("mọi cửa sổ %@", "\(appName(bundleID))")
        case .display: return String(localized: "cả màn hình")
        case .zoomFeed: return "Zoom"
        case .camera(let identity): return identity.name.isEmpty ? "camera" : identity.name
        case .nodeCamera: return String(localized: "qua máy con")
        case .webPage(let page): return page.host
        }
    }

    /// Tên ứng dụng theo mã gói (ứng dụng chưa cài thì giữ mã gói).
    static func appName(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    static func icon(_ kind: InputSource.Kind) -> String {
        switch kind {
        case .window: return "macwindow"
        case .application: return "square.stack"
        case .display: return "display"
        case .zoomFeed: return "person.3"
        case .camera, .nodeCamera: return "video"
        case .webPage: return "globe"
        }
    }

    private static func pickKind(_ kind: InputSource.Kind) -> CaptureSourcesController.PickKind {
        switch kind {
        case .application: return .application
        case .display: return .display
        case .window, .zoomFeed, .camera, .nodeCamera, .webPage: return .window
        }
    }

    private static func changeTitle(_ kind: InputSource.Kind) -> String {
        switch kind {
        case .display: return String(localized: "Đổi màn hình…")
        case .application: return String(localized: "Đổi ứng dụng…")
        case .window, .zoomFeed, .camera, .nodeCamera, .webPage: return String(localized: "Đổi cửa sổ…")
        }
    }
}

/// Nút "Đặt làm chính" khi rê chuột lên thẻ camera chưa là chính (mẫu `camera-switch`): nền đen mờ, viền trắng mảnh.
private struct SetMainButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: NodeHostText.setMainLabel)
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 6)
                .frame(height: 17)
                .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.66)))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
        }
        .buttonStyle(.hoverPlain)
        .help(Text(verbatim: NodeHostText.setMainHelp))
    }
}

/// Nhãn nhỏ nền tối trên ảnh thẻ (tần số, "Cả màn").
private struct Badge: View {
    let text: String
    let color: Color
    var systemImage: String?

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 9, weight: .semibold)).accessibilityHidden(true)
            }
            Text(verbatim: text).font(.system(size: 10.5, weight: .medium).monospacedDigit())
        }
        .foregroundStyle(color)
        .padding(.horizontal, 5)
        .frame(height: 16)
        .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.66)))
    }
}

/// Chữ của dải Nguồn vào.
enum InputSourcesText {
    /// "tối đa 2 camera · 2 nguồn bắt hình cùng lúc · 0 camera · 1 nguồn".
    static func budget(cameras: Int, viaNode: Int = 0, captures: Int) -> String {
        let node = viaNode > 0 ? UIText.s(" · %@ qua máy con", "\(viaNode)") : ""
        return UIText.s(
            "tối đa %@ camera · 2 nguồn bắt hình cùng lúc · %@ camera%@ · %@ nguồn", "\(NodeUplinkBudget.maxCameras)",
            "\(cameras)", "\(node)", "\(captures)")
    }

    static let budgetHelp =
        String(
            localized: """
                Camera bật Luôn sẵn sàng chạy suốt khi Hệ thống mở; camera khác và nguồn bắt hình chỉ chạy khi có \
                trong cảnh \
                đang lên (màn LED, hình gửi Zoom, bản ghi, xem trước) · camera không tính vào 2 nguồn bắt hình
                """)
}

/// Ô vẽ nét đứt của hai thẻ Thêm: đúng khung 16:9 của thẻ nguồn, phủ hết bề ngang ô lưới, để mọi thẻ thẳng hàng.
private struct AddTileBox: View {
    let symbol: String
    let title: String
    let isHovered: Bool

    var body: some View {
        // Nút không viền (Phuoc 2026-12-30): ô thêm là khối xám, rê sáng nền.
        RoundedRectangle(cornerRadius: Metrics.radius)
            .fill(isHovered ? Palette.bgHover : Palette.bgRaised)
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: symbol).font(.system(size: 16))
                    Text(verbatim: title).font(Typography.caption).lineLimit(1)
                }
                .foregroundStyle(isHovered ? Palette.text : Palette.text2)
            }
            .contentShape(Rectangle())
    }
}

/// Ô "Thêm camera": mở hộp Thêm camera (TV.1 PR 3).
private struct AddCameraCard: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        Button {
            Task { await environment.chooseCamera() }
        } label: {
            AddTileBox(symbol: "video.badge.plus", title: String(localized: "Thêm camera"), isHovered: isHovered)
        }
        .buttonStyle(.plain)  // tự đổi màu khi rê
        .onHover { isHovered = $0 }
        .help(Text("Camera cắm USB, card thu HDMI, camera của máy hoặc iPhone qua Camera Liền mạch"))
        .accessibilityLabel(Text("Thêm camera"))
    }
}

/// Ô "Thêm nguồn": trình đơn ba loại, rồi bảng chọn của macOS.
private struct AddSourceCard: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        let sources = environment.captureSources
        Menu {
            Text("macOS mở bảng chọn để bạn chọn đúng thứ cần bắt")
            Button("Một cửa sổ…", systemImage: "macwindow") { sources.pick(.window) }
            Button("Mọi cửa sổ của một ứng dụng…", systemImage: "square.stack") { sources.pick(.application) }
            Button("Cả màn hình…", systemImage: "display") { sources.pick(.display) }
        } label: {
            AddTileBox(symbol: "plus", title: String(localized: "Thêm nguồn"), isHovered: isHovered)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)  // tự đổi màu khi rê
        .menuIndicator(.hidden)
        .onHover { isHovered = $0 }
        // Lời hướng dẫn cũ dưới lưới đã bỏ (Phuoc 2026-12-16 "Bỏ cụm text này"); giữ ý chính ở chú giải.
        .help(
            Text(
                verbatim:
                    "Đưa cửa sổ hay màn hình khác lên màn chiếu: trình duyệt, Keynote, PowerPoint, ứng dụng nhận màn của máy khác"
            )
        )
        .accessibilityLabel(Text("Thêm nguồn"))
    }
}

/// Hộp thiết lập một Nguồn bắt hình: khung cắt, tên, tần số, con trỏ chuột.
struct CaptureSourceSheet: View {
    let initial: InputSource
    @Environment(AppEnvironment.self) private var environment
    @State private var name = ""
    @State private var crop: UnitRect = .full
    @State private var frameRate = InputSource.defaultFrameRate
    @State private var showsCursor = false

    var body: some View {
        let sources = environment.captureSources
        let image = sources.thumbnails[initial.id]
        let isDisplay = initial.exposesWholeDisplay
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    verbatim: isDisplay
                        ? String(localized: "Thiết lập nguồn: cả màn hình")
                        : String(localized: "Thiết lập nguồn: cửa sổ")
                )
                .font(Typography.blockTitle).foregroundStyle(Palette.text)
                Text(verbatim: subtitle).font(Typography.caption).foregroundStyle(Palette.text2)
            }
            if isDisplay {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late)
                        .accessibilityHidden(true)
                    (Text("Mọi thứ trên màn này sẽ lên màn chiếu").bold().foregroundColor(Palette.text)
                        + Text(
                            verbatim: ", kể cả thông báo, tin nhắn và cửa sổ bạn mở sau. Nên chọn một cửa sổ nếu được."))
                        .font(Typography.caption).foregroundStyle(Palette.text2)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.late, lineWidth: 1))
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    CropCanvas(image: image, crop: $crop, label: cropLabel)
                    HStack(spacing: 8) {
                        Button("Toàn hình") { crop = .full }.buttonStyle(ControlButtonStyle(small: true))
                        if !isDisplay {
                            Button("Bỏ thanh trên của trình duyệt") {
                                crop = UnitRect(x: 0, y: 0.09, width: 1, height: 0.91)
                            }
                            .buttonStyle(ControlButtonStyle(small: true))
                        }
                    }
                }
                .frame(minWidth: 320)
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Tên").font(Typography.caption).foregroundStyle(Palette.text2)
                        TextField("", text: $name).textFieldStyle(.roundedBorder)
                            .accessibilityLabel(Text("Tên"))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Tần số").font(Typography.caption).foregroundStyle(Palette.text2)
                        SegmentedChoice(
                            options: [15, 30, 60].map { .init(value: $0, title: "\($0)") }, selection: $frameRate,
                            accessibilityTitle: Text("Tần số"))
                    }
                    Toggle(isOn: $showsCursor) {
                        Text("Hiện con trỏ chuột").font(Typography.control)
                    }
                    .toggleStyle(.switch)
                    VStack(alignment: .leading, spacing: 4) {
                        if let image {
                            fact(
                                String(localized: "Cỡ hình ra"),
                                UIText.s(
                                    "%@ × %@ (ảnh thử)", "\(Int(Double(image.width) * crop.width))",
                                    "\(Int(Double(image.height) * crop.height))")
                            )
                        }
                        fact(String(localized: "Mất hình"), String(localized: "giữ khung cuối 5 giây rồi trống"))
                        Text("Không lấy tiếng của ứng dụng").font(.system(size: 11))
                            .foregroundStyle(Palette.text3)
                    }
                }
                .frame(width: 210)
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Huỷ") { sources.cancelEditing() }
                    .buttonStyle(ControlButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button("Lưu nguồn") {
                    var source = initial
                    source.name = InputSource(name: name, kind: initial.kind).name
                    source.crop = crop.clamped
                    source.frameRate = frameRate
                    source.showsCursor = showsCursor
                    environment.saveCaptureSource(source)
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 620)
        .background(Palette.bgOverlay)
        .onAppear {
            name = initial.name
            crop = initial.crop
            frameRate = initial.frameRate
            showsCursor = initial.showsCursor
        }
    }

    private var subtitle: String {
        switch initial.kind {
        case .window(let bundleID, let title, _):
            return
                UIText.s(
                    "%@ · “%@”. Đóng mở lại cửa sổ, Hệ thống tự nhận lại theo tiêu đề.",
                    "\(CaptureSourceCard.appName(bundleID))", "\(title)")
        case .application(let bundleID):
            return UIText.s(
                "Mọi cửa sổ của %@. Cửa sổ của Hệ thống được loại khỏi hình.", "\(CaptureSourceCard.appName(bundleID))")
        case .display:
            return String(localized: "Cả màn hình. Cửa sổ của Hệ thống được loại khỏi hình.")
        case .zoomFeed:
            return ""
        case .camera(let identity):
            return UIText.s("Camera “%@”. Rút cắm hay đổi cổng, Hệ thống tự nhận lại.", "\(identity.name)")
        case .nodeCamera:
            return UIText.s(
                "Camera cắm ở máy con, gửi hình về máy này qua mạng nội bộ (%@).",
                "\(NodeHostText.nodeCameraDelayLabel)")
        case .webPage(let page):
            return UIText.s("Trang web %@.", "\(page.host)")
        }
    }

    private var cropLabel: String {
        if crop == .full { return "Toàn hình" }
        return
            UIText.s(
                "Cắt: trên %@%% · dưới %@%%", "\(Int((crop.y * 100).rounded()))",
                "\(Int(((1 - crop.y - crop.height) * 100).rounded()))")
    }

    private func fact(_ label: String, _ value: String) -> some View {
        (Text(verbatim: label + " ") + Text(verbatim: value).foregroundColor(Palette.text2))
            .font(.system(size: 11)).foregroundStyle(Palette.text3)
    }
}

/// Nhãn "Chỉ video" và vạch tiến độ mảnh trên hình thẻ nguồn (TH.2, mẫu mục 2).
private struct VideoOnlyMarks: View {
    /// `nil` khi trang chưa mở: chỉ có nhãn, chưa có vạch tiến độ.
    let video: YouTubePlayback?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Chỉ video").font(.system(size: 9, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                Spacer(minLength: 0)
            }
            .padding(6)
            Spacer(minLength: 0)
            if let video, video.duration > 0 {
                GeometryReader { proxy in
                    Rectangle().fill(Palette.accent)
                        .frame(width: proxy.size.width * min(max(video.shownTime / video.duration, 0), 1), height: 2)
                }
                .frame(height: 2)
                .accessibilityHidden(true)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .allowsHitTesting(false)
    }
}
