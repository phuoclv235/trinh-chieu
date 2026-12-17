import AppKit
import CoreModel
import RenderEngine
import SwiftUI

/// Bộ lọc "Nguồn vào" của khung Media (TZ.4 PR 2b, mẫu `design/input-sources.html`): thẻ Nguồn Zoom, thẻ từng Nguồn
/// bắt hình, ô Thêm nguồn; dòng báo khi chưa có quyền Ghi màn hình hoặc đang dùng hết 2 nguồn.
struct InputSourcesSection: View {
    let columns: [GridItem]
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let sources = environment.captureSources
        VStack(alignment: .leading, spacing: 0) {
            note(sources)
            HStack(spacing: 8) {
                Text(verbatim: "Nguồn vào").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
                Text(
                    verbatim:
                        "chỉ bắt khi đang dùng · tối đa 2 nguồn cùng lúc · \(sources.list.sources.count + 1) nguồn"
                )
                .font(Typography.caption).foregroundStyle(Palette.text3).lineLimit(1)
                .help(
                    Text(
                        verbatim:
                            "Chỉ bắt hình khi nguồn đang có trong cảnh lên màn hoặc xem trước · tối đa 2 nguồn cùng lúc · hình thu nhỏ 5 khung mỗi giây"
                    ))
                Spacer(minLength: 0)
            }
            .padding(.top, 12)
            .padding(.bottom, 8)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                ZoomSourceCard()
                ForEach(sources.list.sources) { source in
                    CaptureSourceCard(source: source)
                }
                AddSourceCard()
            }
            if let notice = sources.notice {
                Text(verbatim: notice).font(Typography.caption).foregroundStyle(Palette.late)
                    .padding(.top, 10)
            }
        }
        .onAppear { sources.setThumbnailsVisible(true, hub: environment.zoomSource.hub) }
        .onDisappear { sources.setThumbnailsVisible(false, hub: environment.zoomSource.hub) }
    }

    /// Sự cố của cả nhóm nguồn: một dòng ngay trên lưới.
    @ViewBuilder private func note(_ sources: CaptureSourcesController) -> some View {
        if !sources.hasPermission && !sources.list.sources.isEmpty {
            NoteRow(
                title: "Chưa có quyền Ghi màn hình.",
                detail: "Nguồn Zoom vẫn chạy; các nguồn khác chờ tới khi bạn cho phép.",
                action: ("Mở Cài đặt hệ thống", Self.openPrivacySettings))
        } else if let first = sources.denied.first, let source = sources.list[first] {
            NoteRow(
                title: "Đang dùng hết 2 nguồn bắt hình.",
                detail: "“\(source.name)” chưa lên được; gỡ một nguồn khỏi cảnh để dùng nguồn này.", action: nil)
        }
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
        let state = Self.state(
            source, status: sources.statuses[source.id], denied: sources.denied.contains(source.id),
            permitted: sources.hasPermission, isLive: isLive, format: sources.cameraFormats[source.id],
            hint: sources.cadenceHint(for: source.id))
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
                Badge(text: "\(source.frameRate) k/g", color: .white).padding(6)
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
            Button("Thiết lập: tên, cắt, tần số…") { sources.edit(source) }
            if !source.kind.isCamera {
                Button(Self.changeTitle(source.kind)) { sources.pick(Self.pickKind(source.kind), replacing: source) }
            }
            Divider()
            Button("Xoá nguồn", role: .destructive) { environment.removeCaptureSource(source.id) }
        }
        .help(Text(verbatim: "\(source.name) · \(state.hint ?? state.text)"))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isLive ? [.isButton, .isSelected] : .isButton)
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
        format: CameraFormat? = nil, hint: String? = nil
    ) -> CardState {
        var what = detail(source.kind)
        if let format {
            what += " \(format.height)p\(format.frameRate)"
        }
        if !permitted {
            return CardState(text: "Chưa được phép", lamp: .steady(Palette.late), isWaiting: true)
        }
        if denied {
            return CardState(text: "Đang dùng hết 2 nguồn bắt hình", lamp: .steady(Palette.late), isWaiting: true)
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
            case .noTarget: text = "Chờ \(what)"
            case .lost: text = "Mất hình · giữ khung cuối 5 giây rồi trống"
            case .notPermitted: text = "Chưa được phép"
            case .inUse: text = "Ứng dụng khác đang dùng camera · đang thử lại"
            case .failed, .timedOut: text = "Đang thử lại · \(what)"
            }
            return CardState(text: text, lamp: .steady(Palette.late), isWaiting: true)
        case nil:
            return CardState(text: "Sẵn sàng · \(what)", lamp: .steady(Palette.ok), isWaiting: false)
        }
    }

    private static func detail(_ kind: InputSource.Kind) -> String {
        switch kind {
        case .window(let bundleID, let title, _):
            return title.isEmpty ? appName(bundleID) : "cửa sổ \(appName(bundleID))"
        case .application(let bundleID): return "mọi cửa sổ \(appName(bundleID))"
        case .display: return "cả màn hình"
        case .zoomFeed: return "Zoom"
        case .camera: return "camera"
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
        case .camera: return "video"
        }
    }

    private static func pickKind(_ kind: InputSource.Kind) -> CaptureSourcesController.PickKind {
        switch kind {
        case .application: return .application
        case .display: return .display
        case .window, .zoomFeed, .camera: return .window
        }
    }

    private static func changeTitle(_ kind: InputSource.Kind) -> String {
        switch kind {
        case .display: return "Đổi màn hình…"
        case .application: return "Đổi ứng dụng…"
        case .window, .zoomFeed, .camera: return "Đổi cửa sổ…"
        }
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
            VStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 16))
                Text(verbatim: "Thêm nguồn").font(Typography.caption)
            }
            .foregroundStyle(isHovered ? Palette.text : Palette.text2)
            .frame(maxWidth: .infinity)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(
                        isHovered ? Palette.accentLine : Palette.lineStrong,
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
            .contentShape(Rectangle())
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
