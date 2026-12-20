import AppKit
import CoreModel
import NodeSync
import RenderEngine
import SwiftUI

/// Bộ lọc "Nguồn vào" của khung Media (TZ.4 PR 2b, mẫu `design/input-sources.html`): thẻ Nguồn Zoom, thẻ từng Nguồn
/// bắt hình, ô Thêm nguồn; dòng báo khi chưa có quyền Ghi màn hình hoặc đang dùng hết 2 nguồn.
///
/// Thu gọn (Phuoc 2026-12-20 "Không gian này đang chiếm chỗ vì không phải lúc nào cũng dùng, và giao diện cũng xô
/// lệch", mẫu `design/input-sources-compact.html` phương án A): một dải "Nguồn vào" gập được, mặc định gập thành một
/// hàng chip (bấm chip là lên Nền như bấm thẻ); mở ra là một lưới chung Zoom, camera, bắt hình, hai ô Thêm cùng cỡ,
/// thẳng trái. Gập thì thôi vẽ hình thu nhỏ của nguồn. Hệ thống nhớ gập hay mở (`live.inputSourcesExpanded`).
struct InputSourcesSection: View {
    let columns: [GridItem]
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue
    @AppStorage(Self.expandedKey) private var isExpanded = false

    static let expandedKey = "live.inputSourcesExpanded"

    var body: some View {
        let sources = environment.captureSources
        let cameras = sources.list.cameras
        let captures = sources.list.sources.filter { !$0.kind.isCamera }
        VStack(alignment: .leading, spacing: 0) {
            foldRow(cameras: cameras, captures: captures)
            note(sources)
            if isExpanded {
                // Một lưới chung; camera vẫn có ngân sách riêng (ghi ở chú giải của dải).
                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    ZoomSourceCard().frame(maxWidth: .infinity, alignment: .topLeading)
                    ForEach(cameras + captures) { source in
                        CaptureSourceCard(source: source).frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    AddCameraCard().frame(maxWidth: .infinity, alignment: .topLeading)
                    AddSourceCard().frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .padding(.top, 10)
                // TV.5: máy bận thì bộ tách nền hạ mức hay tạm tắt; một dòng nhẹ dưới lưới, không làm nhảy danh sách.
                ForEach(cameras.filter { sources.cutoutNotices[$0.id] != nil }) { camera in
                    if let notice = sources.cutoutNotices[camera.id] {
                        Text(verbatim: "\(camera.name.isEmpty ? "Camera" : camera.name): \(notice.text)")
                            .font(Typography.caption).foregroundStyle(Palette.late)
                            .padding(.top, 8)
                    }
                }
            }
            if let notice = sources.notice {
                Text(verbatim: notice).font(Typography.caption).foregroundStyle(Palette.late)
                    .padding(.top, 10)
            }
        }
        .padding(.bottom, isExpanded ? 4 : 0)
        .onAppear { setThumbnails(isExpanded) }
        .onDisappear { setThumbnails(false) }
        .onChange(of: isExpanded) { _, expanded in setThumbnails(expanded) }
    }

    private func setThumbnails(_ visible: Bool) {
        environment.captureSources.setThumbnailsVisible(visible, hub: environment.zoomSource.hub)
    }

    /// Hàng đầu dải: mũi tên gập mở, tên; gập thì thêm chip từng nguồn và chip Thêm, mở thì ghi ngân sách.
    private func foldRow(cameras: [InputSource], captures: [InputSource]) -> some View {
        HStack(spacing: 8) {
            Button {
                isExpanded.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.text3)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 12)
                    Text(verbatim: "Nguồn vào").font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.text2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(Text(verbatim: isExpanded ? "Gập Nguồn vào thành một hàng" : "Mở Nguồn vào: hình thu nhỏ, thiết lập"))
            .accessibilityLabel(Text(verbatim: "Nguồn vào"))
            .accessibilityValue(Text(verbatim: isExpanded ? "Đang mở" : "Đang gập"))
            if isExpanded {
                Text(
                    verbatim: InputSourcesText.budget(
                        cameras: cameras.count, viaNode: cameras.filter { $0.id.isNodeCamera }.count,
                        captures: captures.count + 1)
                )
                .font(Typography.caption).foregroundStyle(Palette.text3).lineLimit(1)
                .help(Text(verbatim: InputSourcesText.budgetHelp))
                Spacer(minLength: 0)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ZoomSourceChip()
                        ForEach(cameras + captures) { source in
                            SourceChip(source: source) { isExpanded = true }
                        }
                        AddSourceChip()
                    }
                    .padding(.vertical, 1)
                }
            }
        }
        .frame(height: 34)
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// Sự cố của cả nhóm nguồn: một dòng ngay trên lưới.
    @ViewBuilder private func note(_ sources: CaptureSourcesController) -> some View {
        if !sources.hasPermission && sources.list.sources.contains(where: { !$0.kind.isCamera }) {
            NoteRow(
                title: "Chưa có quyền Ghi màn hình.",
                detail: "Nguồn Zoom vẫn chạy; các nguồn khác chờ tới khi bạn cho phép.",
                action: ("Mở Cài đặt hệ thống", Self.openPrivacySettings))
        } else if sources.hasCameraPermissionProblem {
            NoteRow(
                title: "Chưa có quyền Camera.",
                detail: "Vùng camera trong các bố cục đang trống, nền trang lộ ra. Lời vẫn chiếu bình thường.",
                action: ("Mở Cài đặt hệ thống", Self.openCameraSettings))
        } else if let busy = sources.list.cameras.first(where: { sources.statuses[$0.id] == .waiting(.inUse) }) {
            NoteRow(
                title: "“\(busy.name)” đang bị ứng dụng khác dùng.",
                detail:
                    "Giữ khung cuối 5 giây rồi để trống. Trong ứng dụng đó chọn camera khác, Hệ thống tự lấy lại hình.",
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
                title: "Đang dùng hết 2 nguồn bắt hình.",
                detail: "“\(source.name)” chưa lên được; gỡ một nguồn khỏi cảnh để dùng nguồn này.", action: nil)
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

    var body: some View {
        let sources = environment.captureSources
        let isLive = environment.show?.state.pinnedInput?.id == source.id
        let state =
            nodeState()
            ?? Self.state(
                source, status: sources.statuses[source.id], denied: sources.denied.contains(source.id),
                permitted: sources.hasPermission, isLive: isLive, hint: sources.cadenceHint(for: source.id))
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
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(
                        isLive ? Palette.accent : (isHovered ? Palette.text3 : Palette.lineStrong),
                        lineWidth: isLive ? 2 : 1)
            )
            .overlay(alignment: .topTrailing) {
                if isLive {
                    Pill(text: "Trên nền", foreground: Palette.onAccent, background: Palette.accent).padding(6)
                }
            }
            .overlay(alignment: .bottomLeading) {
                Badge(text: Self.rateBadge(source, running: sources.cameraFormats[source.id]), color: .white)
                    .padding(6)
            }
            .overlay(alignment: .topLeading) {
                if source.kind.isCamera, sources.isMainCamera(source.id) {
                    Badge(text: "Chính", color: Palette.accent).padding(6)
                        .help(Text(verbatim: "Camera chính: mọi bố cục có vùng Camera chính dùng camera này"))
                } else if source.kind.isCamera, isHovered {
                    // TM.12m `camera-switch`: đổi Camera chính một lần bấm, đúng chỗ dấu "Chính" sẽ hiện.
                    SetMainButton { sources.setMainCamera(source.id) }.padding(4)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if source.exposesWholeDisplay {
                    Badge(text: "Cả màn", color: Palette.late, systemImage: "exclamationmark.triangle")
                        .padding(6)
                        .help(Text(verbatim: "Mọi thứ trên màn này sẽ lên màn chiếu, kể cả thông báo"))
                }
            }
            HStack(spacing: 6) {
                Image(systemName: Self.icon(source.kind)).font(.system(size: 11))
                    .foregroundStyle(isLive ? Palette.accent : Palette.text3).accessibilityHidden(true)
                Text(verbatim: source.name.isEmpty ? "Nguồn không tên" : source.name)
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
        .contextMenu {
            Button(isLive ? "Bỏ khỏi Nền" : "Lên Nền") { environment.toggleCaptureSource(source.id) }
            Divider()
            if source.kind.isCamera {
                Button("Camera chính") { sources.setMainCamera(source.id) }
                    .disabled(sources.isMainCamera(source.id))
                Button("Thiết lập: tên, định dạng, lật gương…") {
                    Task { await sources.openCameraSetup(editing: source) }
                }
            } else {
                Button("Thiết lập: tên, cắt, tần số…") { sources.edit(source) }
            }
            Button("Chỉnh hình: sáng, màu, xoay…") { sources.openAdjust(source.id) }
            if !source.kind.isCamera {
                Button(Self.changeTitle(source.kind)) { sources.pick(Self.pickKind(source.kind), replacing: source) }
            }
            Divider()
            Button(source.kind.isCamera ? "Xoá camera “\(source.name)”" : "Xoá nguồn", role: .destructive) {
                environment.removeCaptureSource(source.id)
            }
        }
        .help(Text(verbatim: "\(source.name) · \(state.hint ?? state.text)"))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isLive ? [.isButton, .isSelected] : .isButton)
    }

    /// TM.12: tình trạng camera máy con theo kế hoạch gửi về của `NodeBridge`; `nil` với nguồn khác.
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

    struct CardState: Equatable {
        let text: String
        let lamp: Lamp.Style
        let isWaiting: Bool
        /// Gợi ý dài hiện khi rê chuột (hệ khung camera lệch đầu ra).
        var hint: String? = nil
    }

    /// Dòng trạng thái dưới tên thẻ.
    static func state(
        _ source: InputSource, status: ScreenCaptureSupervisor.Status?, denied: Bool, permitted: Bool, isLive: Bool,
        hint: String? = nil
    ) -> CardState {
        let what = detail(source.kind)
        let isCamera = source.kind.isCamera
        if !permitted && !isCamera {
            return CardState(text: "Chưa được phép", lamp: .steady(Palette.late), isWaiting: true)
        }
        if denied {
            return CardState(
                text: isCamera ? "Đang dùng hết 2 camera" : "Đang dùng hết 2 nguồn bắt hình",
                lamp: .steady(Palette.late), isWaiting: true)
        }
        switch status {
        case .connecting:
            return CardState(text: "Đang nối · \(what)", lamp: .steady(Palette.late), isWaiting: false)
        case .running:
            let base = isLive ? "Trên nền · \(what)" : "Đang bắt · \(what)"
            return CardState(
                text: hint == nil ? base : "\(base) · lệch hệ khung", lamp: .breathing(Palette.accent),
                isWaiting: false, hint: hint)
        case .waiting(let reason):
            let text: String
            switch reason {
            case .noTarget: text = isCamera ? "Chưa cắm · cắm lại là tự chạy, cổng nào cũng được" : "Chờ \(what)"
            case .lost: text = "Mất hình · giữ khung cuối 5 giây rồi trống"
            case .notPermitted: text = isCamera ? "Chưa được phép dùng camera" : "Chưa được phép"
            case .inUse: text = "Ứng dụng khác đang dùng camera · thử lại sau 5 giây"
            case .failed, .timedOut: text = "Đang thử lại · \(what)"
            }
            return CardState(text: text, lamp: .steady(Palette.late), isWaiting: true)
        case nil:
            return CardState(text: "Sẵn sàng · \(what)", lamp: .steady(Palette.ok), isWaiting: false)
        }
    }

    /// Nhãn góc dưới: camera ghi định dạng đang chạy (hoặc đã chọn, "Tự chọn"), nguồn khác ghi tần số.
    static func rateBadge(_ source: InputSource, running: CameraFormat?) -> String {
        guard source.kind.isCamera else { return "\(source.frameRate) k/g" }
        if let format = running ?? source.cameraFormat {
            return "\(format.height)p \(format.frameRate)"
        }
        return "Tự chọn"
    }

    private static func detail(_ kind: InputSource.Kind) -> String {
        switch kind {
        case .window(let bundleID, let title, _):
            return title.isEmpty ? appName(bundleID) : "cửa sổ \(appName(bundleID))"
        case .application(let bundleID): return "mọi cửa sổ \(appName(bundleID))"
        case .display: return "cả màn hình"
        case .zoomFeed: return "Zoom"
        case .camera(let identity): return identity.name.isEmpty ? "camera" : identity.name
        case .nodeCamera: return "qua máy con"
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
        }
    }

    private static func pickKind(_ kind: InputSource.Kind) -> CaptureSourcesController.PickKind {
        switch kind {
        case .application: return .application
        case .display: return .display
        case .window, .zoomFeed, .camera, .nodeCamera: return .window
        }
    }

    private static func changeTitle(_ kind: InputSource.Kind) -> String {
        switch kind {
        case .display: return "Đổi màn hình…"
        case .application: return "Đổi ứng dụng…"
        case .window, .zoomFeed, .camera, .nodeCamera: return "Đổi cửa sổ…"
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
        .buttonStyle(.plain)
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
        let node = viaNode > 0 ? " · \(viaNode) qua máy con" : ""
        return "tối đa \(NodeUplinkBudget.maxCameras) camera · 2 nguồn bắt hình cùng lúc · "
            + "\(cameras) camera\(node) · \(captures) nguồn"
    }

    static let budgetHelp =
        "Camera bật Luôn sẵn sàng chạy suốt khi Hệ thống mở; camera khác và nguồn bắt hình chỉ chạy khi có trong cảnh "
        + "đang lên (màn LED, hình gửi Zoom, bản ghi, xem trước) · camera không tính vào 2 nguồn bắt hình"
}

/// Khung chung của chip ở hàng gập: cao 24, viền mảnh; đang trên Nền thì viền và nền cam nhạt.
private struct ChipFrame<Content: View>: View {
    let isOn: Bool
    var dashed = false
    var isHovered = false
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 5) { content }
            .font(.system(size: 11.5))
            .foregroundStyle(isOn ? Palette.text : (isHovered ? Palette.text : Palette.text2))
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 6).fill(isOn ? Palette.accentSoft : Palette.bgStage))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(
                        isOn ? Palette.accent : (isHovered ? Palette.text3 : Palette.lineStrong),
                        style: StrokeStyle(lineWidth: 1, dash: dashed ? [4, 3] : []))
            )
            .fixedSize()
    }
}

/// Chip Nguồn Zoom ở hàng gập: bấm là bật, tắt như `F4`.
private struct ZoomSourceChip: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        let isLive = environment.isZoomSourceLive
        Button {
            Task { await environment.toggleZoomSource() }
        } label: {
            ChipFrame(isOn: isLive, isHovered: isHovered) {
                Image(systemName: "person.3").font(.system(size: 10))
                    .foregroundStyle(isLive ? Palette.accent : Palette.text3).accessibilityHidden(true)
                Text("Zoom source").lineLimit(1)
                KeyCap(keys: "F4", bare: true)
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(Text("Turn the Zoom source on or off as the background") + Text(verbatim: " (F4)"))
        .accessibilityAddTraits(isLive ? .isSelected : [])
    }
}

/// Chip một camera hay Nguồn bắt hình ở hàng gập: bấm là lên Nền (bấm lại là bỏ xuống); chuột phải mở dải để thiết
/// lập. Nguồn đang chờ (chưa cắm, mất hình, hết ngân sách) có chấm vàng.
private struct SourceChip: View {
    let source: InputSource
    let expand: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        let sources = environment.captureSources
        let isLive = environment.show?.state.pinnedInput?.id == source.id
        let state = CaptureSourceCard.state(
            source, status: sources.statuses[source.id], denied: sources.denied.contains(source.id),
            permitted: sources.hasPermission, isLive: isLive)
        let name = source.name.isEmpty ? "Nguồn không tên" : source.name
        Button {
            environment.toggleCaptureSource(source.id)
        } label: {
            ChipFrame(isOn: isLive, isHovered: isHovered) {
                Image(systemName: CaptureSourceCard.icon(source.kind)).font(.system(size: 10))
                    .foregroundStyle(isLive ? Palette.accent : Palette.text3).accessibilityHidden(true)
                Text(verbatim: name).lineLimit(1).frame(maxWidth: 140, alignment: .leading)
                if state.isWaiting {
                    Circle().fill(Palette.late).frame(width: 6, height: 6).accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button(isLive ? "Bỏ khỏi Nền" : "Lên Nền") { environment.toggleCaptureSource(source.id) }
            Button("Mở Nguồn vào để thiết lập") { expand() }
        }
        .help(Text(verbatim: "\(name) · \(state.text)"))
        .accessibilityLabel(Text(verbatim: "\(name), \(state.text)"))
        .accessibilityAddTraits(isLive ? .isSelected : [])
    }
}

/// Chip "+" ở hàng gập: thêm camera hay một nguồn bắt hình mà không cần mở dải.
private struct AddSourceChip: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        let sources = environment.captureSources
        Menu {
            Button("Camera…", systemImage: "video.badge.plus") { Task { await environment.chooseCamera() } }
            Divider()
            Button("Một cửa sổ…", systemImage: "macwindow") { sources.pick(.window) }
            Button("Mọi cửa sổ của một ứng dụng…", systemImage: "square.stack") { sources.pick(.application) }
            Button("Cả màn hình…", systemImage: "display") { sources.pick(.display) }
        } label: {
            ChipFrame(isOn: false, dashed: true, isHovered: isHovered) {
                Image(systemName: "plus").font(.system(size: 10, weight: .semibold))
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { isHovered = $0 }
        .help(Text(verbatim: "Thêm camera hay nguồn bắt hình"))
        .accessibilityLabel(Text(verbatim: "Thêm nguồn vào"))
    }
}

/// Ô vẽ nét đứt của hai thẻ Thêm: đúng khung 16:9 của thẻ nguồn, phủ hết bề ngang ô lưới, để mọi thẻ thẳng hàng.
private struct AddTileBox: View {
    let symbol: String
    let title: String
    let isHovered: Bool

    var body: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: symbol).font(.system(size: 16))
                    Text(verbatim: title).font(Typography.caption).lineLimit(1)
                }
                .foregroundStyle(isHovered ? Palette.text : Palette.text2)
            }
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(
                        isHovered ? Palette.accentLine : Palette.lineStrong,
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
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
            AddTileBox(symbol: "video.badge.plus", title: "Thêm camera", isHovered: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(Text(verbatim: "Camera cắm USB, card thu HDMI, camera của máy hoặc iPhone qua Camera Liền mạch"))
        .accessibilityLabel(Text(verbatim: "Thêm camera"))
    }
}

/// Ô "Thêm nguồn": trình đơn ba loại, rồi bảng chọn của macOS.
private struct AddSourceCard: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        let sources = environment.captureSources
        Menu {
            Text(verbatim: "macOS mở bảng chọn để bạn chọn đúng thứ cần bắt")
            Button("Một cửa sổ…", systemImage: "macwindow") { sources.pick(.window) }
            Button("Mọi cửa sổ của một ứng dụng…", systemImage: "square.stack") { sources.pick(.application) }
            Button("Cả màn hình…", systemImage: "display") { sources.pick(.display) }
        } label: {
            AddTileBox(symbol: "plus", title: "Thêm nguồn", isHovered: isHovered)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .onHover { isHovered = $0 }
        // Lời hướng dẫn cũ dưới lưới đã bỏ (Phuoc 2026-12-16 "Bỏ cụm text này"); giữ ý chính ở chú giải.
        .help(
            Text(
                verbatim:
                    "Đưa cửa sổ hay màn hình khác lên màn chiếu: trình duyệt, Keynote, PowerPoint, ứng dụng nhận màn của máy khác"
            )
        )
        .accessibilityLabel(Text(verbatim: "Thêm nguồn"))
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
                Text(verbatim: isDisplay ? "Thiết lập nguồn: cả màn hình" : "Thiết lập nguồn: cửa sổ")
                    .font(Typography.blockTitle).foregroundStyle(Palette.text)
                Text(verbatim: subtitle).font(Typography.caption).foregroundStyle(Palette.text2)
            }
            if isDisplay {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late)
                        .accessibilityHidden(true)
                    (Text(verbatim: "Mọi thứ trên màn này sẽ lên màn chiếu").bold().foregroundColor(Palette.text)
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
                        Text(verbatim: "Tên").font(Typography.caption).foregroundStyle(Palette.text2)
                        TextField("", text: $name).textFieldStyle(.roundedBorder)
                            .accessibilityLabel(Text(verbatim: "Tên"))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "Tần số").font(Typography.caption).foregroundStyle(Palette.text2)
                        SegmentedChoice(
                            options: [15, 30, 60].map { .init(value: $0, title: "\($0)") }, selection: $frameRate,
                            accessibilityTitle: Text(verbatim: "Tần số"))
                        Text(verbatim: "Trang chiếu: 15 là đủ. Video trong trình duyệt: 30.")
                            .font(.system(size: 11)).foregroundStyle(Palette.text3)
                    }
                    Toggle(isOn: $showsCursor) {
                        Text(verbatim: "Hiện con trỏ chuột").font(Typography.control)
                    }
                    .toggleStyle(.switch)
                    VStack(alignment: .leading, spacing: 4) {
                        if let image {
                            fact(
                                "Cỡ hình ra",
                                "\(Int(Double(image.width) * crop.width)) × \(Int(Double(image.height) * crop.height)) (ảnh thử)"
                            )
                        }
                        fact("Mất hình", "giữ khung cuối 5 giây rồi trống")
                        Text(verbatim: "Không lấy tiếng của ứng dụng").font(.system(size: 11))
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
                "\(CaptureSourceCard.appName(bundleID)) · “\(title)”. Đóng mở lại cửa sổ, Hệ thống tự nhận lại theo tiêu đề."
        case .application(let bundleID):
            return "Mọi cửa sổ của \(CaptureSourceCard.appName(bundleID)). Cửa sổ của Hệ thống được loại khỏi hình."
        case .display:
            return "Cả màn hình. Cửa sổ của Hệ thống được loại khỏi hình."
        case .zoomFeed:
            return ""
        case .camera(let identity):
            return "Camera “\(identity.name)”. Rút cắm hay đổi cổng, Hệ thống tự nhận lại."
        case .nodeCamera:
            return "Camera cắm ở máy con, gửi hình về máy này qua mạng nội bộ (\(NodeHostText.nodeCameraDelayLabel))."
        }
    }

    private var cropLabel: String {
        if crop == .full { return "Toàn hình" }
        return
            "Cắt: trên \(Int((crop.y * 100).rounded()))% · dưới \(Int(((1 - crop.y - crop.height) * 100).rounded()))%"
    }

    private func fact(_ label: String, _ value: String) -> some View {
        (Text(verbatim: label + " ") + Text(verbatim: value).foregroundColor(Palette.text2))
            .font(.system(size: 11)).foregroundStyle(Palette.text3)
    }
}
