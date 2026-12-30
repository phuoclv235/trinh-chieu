import CoreModel
import SwiftUI

/// Thanh công cụ tự vẽ của cửa sổ chính (mẫu `design/live.html`): chế độ, ô mở Bảng lệnh, giờ thật, chỉ báo khung
/// hình, Tập dượt, Đóng băng, ẩn hiện dải màn hình.
struct MainToolbar: View {
    @Binding var mode: WorkspaceMode
    @Binding var showsBand: Bool
    @State private var isFullScreen = false
    /// Cửa sổ hẹp hơn `narrowBelow`: cụm máy con và nút "Gửi tiếng" cần chỗ, ô tìm co lại.
    @State private var isNarrow = false
    /// Ngưỡng thanh công cụ gọn. Từ 1400 nâng lên 1600 (Mac Studio 30/12, PR 670): ở 1512 chế độ rộng (ô tìm 220, phím
    /// in trên nút, nút Kiểm tra đủ chữ) cần khoảng 1556 điểm nên nút cuối "Ẩn hoặc hiện dải màn hình" bị ép còn 3 điểm.
    /// 1920 vẫn rộng, còn dư chỗ cho chấm Từ xa, máy con và "Gửi tiếng".
    static let narrowBelow: CGFloat = 1600

    var body: some View {
        HStack(spacing: 8) {
            ModeSwitcher(mode: $mode)
            if mode == .editor {
                EditorToolbarItems(mode: $mode)
            } else {
                liveItems
            }
        }
        .environment(\.toolbarIsCompact, isNarrow)
        // Toàn màn hình không có ba nút đỏ vàng xanh: bỏ khoảng chừa cho chúng.
        .padding(.leading, isFullScreen ? 12 : Metrics.trafficLightInset)
        .padding(.trailing, 16)
        // Canh trái: nếu nội dung vẫn rộng hơn cửa sổ thì chỉ tràn về phía phải, không bao giờ trượt sang trái nằm dưới
        // ba nút đỏ vàng xanh (thử tay 26/12 ở cửa sổ 1180: nút Trực tiếp bị đè, nút Khoá chạm mép phải).
        // `minWidth: 0`: thanh công cụ không đặt bề rộng tối thiểu cho cửa sổ. Thiếu nó thì bề rộng tối thiểu của nội dung
        // ở chế độ rộng (ô tìm 220, có phím in trên nút) chặn cửa sổ không kéo nhỏ dưới khoảng 1343 điểm, nên không bao
        // giờ sang được chế độ hẹp (thử tay 27/12 sau Window > Fill). Cửa sổ tối thiểu 1180 do `RootView` đặt.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .frame(height: Metrics.toolbarHeight)
        .onGeometryChange(for: Bool.self) {
            $0.size.width < Self.narrowBelow
        } action: {
            isNarrow = $0
        }
        // Liền một dải trên mặt bàn đen, không khay nền (Phuoc 2026-12-30 19:49 "Toolbar đầu trên có thể theo kiểu liền
        // lạc, không có ô nền dưới", thay khay riêng của PR 638): nút đứng thẳng trên nền #000 như các khay bên dưới.
        .background {
            ZStack {
                Palette.bgDesk
                WindowDragArea()
                FullScreenReader(isFullScreen: $isFullScreen)
            }
        }
    }

    @ViewBuilder private var liveItems: some View {
        // Cửa sổ hẹp: ô tìm và khoảng trống co thêm. Thử tay 26/12 ở 1180 tiếng Việt: nút cuối còn tràn 10 điểm qua lề
        // phải 12 khi ô tìm tối thiểu 120 và khoảng trống 12.
        Spacer(minLength: isNarrow ? 8 : 12)
        // Cửa sổ hẹp: ô tìm chỉ còn kính lúp vuông (⌘K ở lời nhắc) để nhường chỗ cho nút Kiểm tra (30/12). Ước tính ở
        // 1180 tiếng Việt: ô 88 → 30 trả lại 58 điểm, nút Kiểm tra gọn (biểu tượng + số) chiếm khoảng 50.
        PaletteLauncher(isIconOnly: isNarrow)
            .frame(minWidth: isNarrow ? Metrics.controlHeight : 220, maxWidth: isNarrow ? Metrics.controlHeight : 440)
        Spacer(minLength: isNarrow ? 8 : 12)
        HStack(spacing: 8) {
            ToolbarClock()
            FrameMeter()
            RecordButton()
            BroadcastMeter()
            Group {
                RemoteIndicator()
                NodeIndicator()
                ProgramAudioToggle(isCompact: isNarrow)
            }
            // Nút Kiểm tra gom cảnh báo (PR 636), đứng ngay trước nút LIVE (Phuoc 2026-12-30 19:49 "Nút kiểm tra
            // hiện kế bên nút Trực Tiếp. bấm vào mở ra cửa sổ"; mẫu tổng dòng 30).
            StatusCheckButton()
            LiveOutputToggle()
            RehearsalToggle()
            FreezeToggle()
            LockToggle()
            TimersButton()
            IconButton(
                systemImage: "rectangle.tophalf.inset.filled",
                label: "Ẩn hoặc hiện dải màn hình",
                shortcutHint: "⌥⌘0",
                isOn: showsBand && mode == .live
            ) {
                showsBand.toggle()
            }
            .keyboardShortcut("0", modifiers: [.command, .option])
            .disabled(mode != .live)
        }
        .fixedSize()
    }
}

/// Chấm điều khiển từ xa (giai đoạn 5, X5): chỉ hiện khi có điện thoại đang nối; bấm mở Cài đặt > Từ xa.
struct RemoteIndicator: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue

    var body: some View {
        let count = environment.remoteWeb.connected.count
        if count > 0 {
            // Tiếng Anh cần số ít riêng ("1 phone"); UIText.s không có quy tắc số nhiều.
            let summary =
                count == 1
                ? UIText.t(String(localized: "1 điện thoại đang điều khiển từ xa"))
                : UIText.s("%@ điện thoại đang điều khiển từ xa", "\(count)")
            Button {
                settingsTab = SettingsTab.remote.rawValue
                openSettings()
            } label: {
                HStack(spacing: 6) {
                    Lamp(style: .steady(Palette.ok))
                    Image(systemName: "iphone").font(.system(size: 12)).foregroundStyle(Palette.text2)
                    if count > 1 {
                        Text(verbatim: "\(count)").font(Typography.numberSmall).foregroundStyle(Palette.text2)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: Metrics.controlHeight)
                .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Text(verbatim: summary))
            .accessibilityLabel(Text(verbatim: summary))
        }
    }
}

/// Điều khiển phân đoạn Trực tiếp / Soạn thảo (`⌘1`, `⌘2`).
struct ModeSwitcher: View {
    @Binding var mode: WorkspaceMode

    var body: some View {
        HStack(spacing: 0) {
            segment(.live, title: "Live", key: "1")
            Rectangle().fill(Palette.lineStrong).frame(width: 1)
            segment(.editor, title: "Editor", key: "2")
        }
        .frame(height: Metrics.controlHeight)
        .background(Palette.bgRaised)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Mode"))
    }

    private func segment(_ value: WorkspaceMode, title: LocalizedStringKey, key: KeyEquivalent) -> some View {
        let selected = mode == value
        return Button {
            mode = value
        } label: {
            Text(title)
                .font(Typography.controlStrong)
                .foregroundStyle(selected ? Palette.text : Palette.text2)
                .padding(.horizontal, 12)
                .frame(maxHeight: .infinity)
                .background(selected ? Palette.bgPressed : Color.clear)
                .overlay(alignment: .bottom) {
                    if selected {
                        Rectangle().fill(Palette.accent).frame(height: 2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(key, modifiers: .command)
        .help(Text(title) + Text(verbatim: " (⌘\(key.character))"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Giờ thật trên thanh công cụ (T1.20): giờ, kèm "Trễ n phút" hoặc "Đúng giờ" khi đang chiếu một mục chương trình.
/// Bấm để xem bảng nổi "Mục này bắt đầu", "So với dự kiến", "Kết thúc dự kiến".
struct ToolbarClock: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showsDetails = false

    var body: some View {
        Button {
            showsDetails.toggle()
        } label: {
            // Chỉ giờ chạy theo đồng hồ, vẽ trong Canvas trên chỗ cố định (`TickingText`): không dàn lại thanh công cụ
            // và cửa sổ mỗi giây. Nhãn sớm/trễ tính từ giờ bắt đầu thật và dự kiến, không cần đồng hồ.
            HStack(spacing: 8) {
                TickingText(
                    interval: 1, font: TickingText.mono(13, .semibold), color: Palette.text,
                    widthSample: "00:00:00"
                ) { date in
                    LiveClock.timeText(date)
                }
                if let timing, Punctuality.showsOnToolbar(actual: timing.0, planned: timing.1) {
                    let isLate = Punctuality.isLate(actual: timing.0, planned: timing.1)
                    Text(verbatim: LiveClockBlock.punctualityText(Punctuality(actual: timing.0, planned: timing.1)))
                        .font(Typography.caption)
                        .foregroundStyle(isLate ? Palette.late : Palette.ok)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: Metrics.controlHeight)
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text("Giờ thật; bấm để xem giờ của mục đang chiếu"))
        .accessibilityLabel(Text("Giờ thật"))
        .popover(isPresented: $showsDetails, arrowEdge: .bottom) {
            LiveClockBlock()
                .frame(width: 300)
        }
    }

    /// Giờ bắt đầu thật và dự kiến của mục chương trình đang chiếu; `nil` khi không chiếu mục nào có giờ.
    private var timing: (Date, Date)? {
        guard let item = environment.livePlanItemID, let plan = environment.activePlan,
            let actual = environment.actualStart(of: item), let planned = PlanSchedule(plan: plan).starts[item]
        else { return nil }
        return (actual, planned)
    }
}

/// Ô tìm trên thanh công cụ: bấm để mở Bảng lệnh (cũng mở bằng `⌘K`).
struct PaletteLauncher: View {
    /// Cửa sổ hẹp: chỉ kính lúp.
    var isIconOnly = false
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        Button {
            environment.openCommandPalette()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.text3)
                    .accessibilityHidden(true)
                if !isIconOnly {
                    Text("Search songs, Bible verses, commands…")
                        .font(Typography.body)
                        .foregroundStyle(Palette.text3)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    KeyCap(keys: "⌘K")
                }
            }
            .padding(.horizontal, isIconOnly ? 0 : 10)
            .frame(maxWidth: .infinity)
            .frame(height: Metrics.controlHeight)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(isHovered ? Palette.text3 : Palette.lineStrong, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(Text("Open command palette") + Text(verbatim: " (⌘K)"))
        .accessibilityLabel(Text("Open command palette"))
    }
}

extension EnvironmentValues {
    /// Thanh công cụ đang ở cửa sổ hẹp (dưới `MainToolbar.narrowBelow`, 1600 điểm): các nút bỏ phím tắt in trên nút
    /// để vừa bề rộng.
    @Entry var toolbarIsCompact = false
}

/// Công tắc trạng thái trên thanh công cụ (`.state-btn`): khối rõ, có đèn và phím tắt.
private struct StateToggleLabel: View {
    let title: LocalizedStringKey
    let keys: String
    let isOn: Bool
    let tint: Color
    let soft: Color
    let breathes: Bool
    @Environment(\.toolbarIsCompact) private var isCompact
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Lamp(style: isOn ? (breathes ? .breathing(tint) : .steady(tint)) : .off)
            Text(title).font(Typography.controlStrong)
            // Cửa sổ hẹp: bỏ phím tắt in trên nút (vẫn có trong lời nhắc khi rê chuột) để thanh công cụ vừa bề rộng.
            if !isCompact { KeyCap(keys: keys, bare: true) }
        }
        .foregroundStyle(isOn ? tint : Palette.text)
        .padding(.horizontal, 10)
        .frame(height: Metrics.controlHeight)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(isOn ? soft : Palette.bgRaised))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(isOn ? tint : (isHovered ? Palette.text3 : Palette.lineStrong), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}

/// Nút LIVE (T1.25): gắn hoặc gỡ màn LED của Đầu ra chính. Bật: nền cam đặc, chữ "LIVE", công tắc gạt phải.
/// Tắt: nền tối, chữ "LIVE TẮT", công tắc gạt trái. Không đụng lớp nào: lớp, clip, Zoom vẫn chạy trên xem trước.
struct LiveOutputToggle: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let isOn = environment.isMainOutputLive
        Button {
            environment.toggleMainOutput()
        } label: {
            HStack(spacing: 8) {
                Text(verbatim: isOn ? "LIVE" : String(localized: "LIVE TẮT"))
                    .font(.system(size: 13, weight: .bold))
                    .tracking(0.5)
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule().fill(isOn ? Color.black.opacity(0.34) : Palette.bgPressed)
                    Circle().fill(isOn ? Palette.onAccent : Palette.text3).frame(width: 14, height: 14).padding(2)
                }
                .frame(width: 30, height: 18)
            }
            .foregroundStyle(isOn ? Palette.onAccent : Palette.text2)
            .padding(.leading, 11)
            .padding(.trailing, 6)
            .frame(height: Metrics.controlHeight)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(isOn ? Palette.accent : Palette.bgStage))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(isOn ? Palette.accent : Palette.lineStrong, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Không có phím tắt (Phuoc 2026-12-23 "Bật tắt nút Live, không phím tắt"): lỡ tay bấm phím giữa buổi nhóm là
        // gỡ màn LED, lộ màn nền máy lên LED. Chỉ bấm nút, công tắc ở bảng ⚙ khung LED hay Bảng lệnh ⌘K.
        .help(
            Text(
                verbatim: isOn
                    ? String(localized: "Live đang bật: hình đang ra màn LED. Bấm để gỡ màn LED")
                    : String(
                        localized:
                            "Live đang tắt: Hệ thống không chiếm màn LED, hình chỉ hiện ở khung xem trước. Bấm để gắn màn LED"
                    )
            )
        )
        .accessibilityLabel(Text("Live, gắn màn LED"))
        .accessibilityValue(Text(isOn ? LocalizedStringKey("On") : LocalizedStringKey("Off")))
    }
}

/// Tập dượt (`⌘R`): chạy thật nhưng đầu ra chính không đổi.
struct RehearsalToggle: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let isOn = environment.show?.state.isRehearsal ?? false
        Button {
            // Đọc trạng thái lúc bấm: phím tắt có thể giữ hành động của lần dựng giao diện trước.
            environment.send(.setRehearsal(!(environment.show?.state.isRehearsal ?? false)))
        } label: {
            StateToggleLabel(
                title: isOn ? "Rehearsing" : "Rehearsal", keys: "⌘R", isOn: isOn, tint: Palette.warn,
                soft: Palette.warnSoft, breathes: true)
        }
        .buttonStyle(.plain)
        .keyboardShortcut("r", modifiers: .command)
        .disabled(environment.show == nil)
        .help(Text("Run the show while the main output stays unchanged") + Text(verbatim: " (⌘R)"))
        .accessibilityLabel(Text("Rehearsal"))
        .accessibilityValue(Text(isOn ? LocalizedStringKey("On") : LocalizedStringKey("Off")))
    }
}

/// Đóng băng (`⌘⇧F`): giữ nguyên hình đang chiếu.
struct FreezeToggle: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let isOn = environment.show?.state.isFrozen ?? false
        Button {
            // Đọc trạng thái lúc bấm: `⌘⇧F` giữ hành động của lần dựng giao diện trước (nhãn không đổi chữ nên nút
            // không dựng lại), nên lần bấm thứ hai vẫn gửi "bật" và không tắt được đóng băng (T1.12).
            environment.send(.setFreeze(!(environment.show?.state.isFrozen ?? false)))
        } label: {
            StateToggleLabel(
                title: "Freeze", keys: "⌘⇧F", isOn: isOn, tint: Palette.freeze, soft: Palette.freezeSoft,
                breathes: false)
        }
        .buttonStyle(.plain)
        .keyboardShortcut("f", modifiers: [.command, .shift])
        .disabled(environment.show == nil)
        .help(Text("Hold the picture currently shown") + Text(verbatim: " (⌘⇧F)"))
        .accessibilityLabel(Text("Freeze"))
        .accessibilityValue(Text(isOn ? LocalizedStringKey("On") : LocalizedStringKey("Off")))
    }
}

/// Khoá khi đang nhóm (`⌘L`, TD.2): chặn xoá, kéo, sửa mục của chương trình đang chạy; chiếu vẫn như thường.
/// Đang khoá dùng chữ sáng và gạch chân trung tính, không cam đất (cam đất chỉ nghĩa "đang lên màn"), không đỏ.
/// Thao tác bị chặn thì nút rung nhẹ.
struct LockToggle: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.toolbarIsCompact) private var isCompact
    @State private var isHovered = false
    @State private var shake: CGFloat = 0

    var body: some View {
        let isOn = environment.isShowLocked
        Button {
            environment.toggleShowLock()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isOn ? "lock.fill" : "lock.open")
                    .font(.system(size: 11, weight: .semibold))
                    .accessibilityHidden(true)
                Text(verbatim: isOn ? String(localized: "Đang khoá") : String(localized: "Khoá")).font(
                    Typography.controlStrong)
                if !isCompact { KeyCap(keys: "⌘L", bare: true) }
            }
            .foregroundStyle(isOn ? Palette.text : Palette.text2)
            .padding(.horizontal, 10)
            .frame(height: Metrics.controlHeight)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius).fill(isOn ? Palette.bgPressed : Palette.bgRaised)
            )
            .overlay(alignment: .bottom) {
                if isOn {
                    Rectangle().fill(Palette.text2).frame(height: 2).padding(.horizontal, 1)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(isOn || isHovered ? Palette.text3 : Palette.lineStrong, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
        }
        .buttonStyle(.plain)
        .modifier(ShakeEffect(amount: shake))
        .keyboardShortcut("l", modifiers: .command)
        .disabled(environment.show == nil)
        .help(
            Text(
                verbatim: isOn
                    ? String(localized: "Đang khoá khi đang nhóm. Bấm để mở khoá (⌘L)")
                    : String(localized: "Khoá khi đang nhóm (⌘L)"))
        )
        .accessibilityLabel(Text("Khoá khi đang nhóm"))
        .accessibilityValue(Text(isOn ? LocalizedStringKey("On") : LocalizedStringKey("Off")))
        .onChange(of: environment.lockFeedback.blockCount) { _, _ in
            guard !reduceMotion else { return }
            // G45: tăng thêm một nhịp, không đặt 0 rồi 1 trong cùng lượt (SwiftUI gộp lại, chỉ rung được lần đầu).
            // sin(n·4π) = 0 ở mọi số nguyên n nên nút luôn về đúng chỗ.
            withAnimation(.linear(duration: 0.36)) { shake = shake.rounded() + 1 }
        }
    }
}

/// Rung ngang hai nhịp, biên độ 3 điểm (`@keyframes shake` của mẫu).
private struct ShakeEffect: GeometryEffect {
    var amount: CGFloat
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 3 * sin(amount * .pi * 4), y: 0))
    }
}

/// Chỉ báo khung hình: chấm xanh, vàng, đỏ theo `RenderStatistics`; bấm để xem chi tiết từng đầu ra.
struct FrameMeter: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showsDetails = false

    var body: some View {
        let health = environment.frameHealth
        Button {
            showsDetails.toggle()
        } label: {
            HStack(spacing: 8) {
                Lamp(style: lampStyle(health.level))
                // Bề rộng cố định theo nhãn dài nhất (Phuoc 2026-12-20: "giữ cố định vị trí các ô ở trên khi độ dài
                // ngắn của ô khung hình/giây thay đổi"): các nhãn mẫu ẩn giữ chỗ, số đổi không xô các ô bên cạnh.
                ZStack(alignment: .leading) {
                    ForEach(Self.widthSamples, id: \.self) { sample in
                        Text(verbatim: sample).hidden()
                    }
                    Text(verbatim: headline(health))
                        .foregroundStyle(Palette.text2)
                }
                .font(Typography.numberSmall.monospacedDigit())
                .lineLimit(1)
                .fixedSize()
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 10)
            .frame(height: Metrics.controlHeight)
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: summary(health)))
        .accessibilityLabel(Text("Frame rate"))
        .accessibilityValue(Text(verbatim: summary(health)))
        .popover(isPresented: $showsDetails, arrowEdge: .bottom) {
            FrameDetails(health: health) {
                showsDetails = false
                environment.diagnostics.openHealthBoard()
            }
        }
    }

    /// Các nhãn có thể hiện; ô rộng bằng nhãn dài nhất.
    private static var widthSamples: [String] {
        [
            String(localized: "No output"), String(localized: "Đứng yên"),
            String(format: String(localized: "%lld fps"), 120),
        ]
    }

    private func lampStyle(_ level: FrameHealth.Level) -> Lamp.Style {
        switch level {
        case .idle: return .idle
        case .smooth: return .breathing(Palette.ok)
        case .degraded: return .steady(Palette.late)
        case .poor: return .steady(Palette.danger)
        }
    }

    private func headline(_ health: FrameHealth) -> String {
        guard let fps = health.headlineFramesPerSecond else { return String(localized: "No output") }
        if health.isStill {
            return String(localized: "Đứng yên")
        }
        return String(format: String(localized: "%lld fps"), fps)
    }

    private func summary(_ health: FrameHealth) -> String {
        switch health.level {
        case .idle: return String(localized: "No output is attached")
        case .smooth: return String(localized: "Frames are steady, none dropped")
        case .degraded, .poor:
            return String(format: String(localized: "%lld frames dropped in the last minute"), health.droppedLastMinute)
        }
    }
}

private struct FrameDetails: View {
    let health: FrameHealth
    /// "Mở Bảng Tình trạng" (TR.9, `⌥⌘I`).
    let openBoard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Frames per output").font(Typography.bodyStrong)
            if health.outputs.isEmpty {
                Text("No output is attached").font(Typography.control).foregroundStyle(Palette.text3)
            }
            ForEach(health.outputs) { output in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: output.role.localizedName).font(Typography.controlStrong)
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 2) {
                        row("Frames per second", value: "\(output.framesPerSecond)")
                        row("Dropped in last minute", value: "\(output.droppedLastMinute)")
                        row("GPU time per frame", value: String(format: "%.1f ms", output.gpuMilliseconds))
                        row("Pipeline latency", value: String(format: "%.0f ms", output.latencyMilliseconds))
                        row("Scene change to screen", value: sceneLatency(output))
                    }
                }
            }
            Hairline()
            Button(action: openBoard) {
                HStack {
                    Text("Mở Bảng Tình trạng")
                    Spacer()
                    Text(verbatim: "⌥⌘I").font(Typography.numberSmall).foregroundStyle(Palette.text3)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .font(Typography.control)
            .foregroundStyle(Palette.text)
        }
        .padding(16)
        .frame(width: 300, alignment: .leading)
    }

    /// "18 ms · 1,1 khung": thời gian từ lúc gửi cảnh mới (bấm thẻ) tới lúc lên màn.
    private func sceneLatency(_ output: FrameHealth.OutputSummary) -> String {
        guard let milliseconds = output.sceneLatencyMilliseconds, let frames = output.sceneLatencyFrames else {
            return "–"
        }
        return String(format: String(localized: "%.0f ms · %.1f frames"), milliseconds, frames)
    }

    private func row(_ title: LocalizedStringKey, value: String) -> some View {
        GridRow {
            Text(title).font(Typography.caption).foregroundStyle(Palette.text3)
            Text(verbatim: value).font(Typography.number).foregroundStyle(Palette.text)
        }
    }
}
