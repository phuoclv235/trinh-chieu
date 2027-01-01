import AppKit
import CoreModel
import Lighting
import LightingIO
import SwiftUI

/// Ô Đèn ở dải màn hình Trực tiếp (TL.5 PR 4; mẫu `design/lighting.html?view=live`, Phuoc duyệt 2026-12-17; đặt cạnh
/// Phiên dịch theo đặc tả mục 3.6 vì màn thật không còn cột phải). Chỉ có mặt khi mảng Đèn bật. Lưới Cảnh đèn, dòng
/// cảnh đang sáng, cần tổng, Tắt đèn / "Bật lại đèn", dải rớt dây, dải chưa có đường xuất, lời mời "Cảnh đèn lần trước".
/// Ô hẹp (dưới 250) dùng bản hẹp của mẫu: chọn Cảnh đèn nền và nút Tắt đèn.
struct LightingLiveBlock: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let module = environment.lighting
        VStack(alignment: .leading, spacing: 8) {
            LightingLiveHeader(module: module)
            if let session = module.session, session.phase == .running {
                ViewThatFits(in: .horizontal) {
                    LightingLiveFull(module: module, session: session).frame(minWidth: 250)
                    LightingLiveCompact(module: module, session: session)
                }
            } else if let problem = module.startProblem {
                LiveMessage(systemImage: "exclamationmark.triangle", isLate: true) {
                    Text(verbatim: problem)
                    Button("Thử lại") { module.retry() }.buttonStyle(ControlButtonStyle(small: true))
                }
            } else {
                Text(
                    verbatim: module.session == nil
                        ? LightingLiveText.noLibrary : String(localized: "Đang mở mảng Đèn…")
                )
                .font(Typography.caption).foregroundStyle(Palette.text3)
            }
        }
    }
}

/// "Đèn" kèm trạng thái đường xuất ở bên phải.
private struct LightingLiveHeader: View {
    let module: LightingModule
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let route = LightingLiveText.route(module.session?.link)
        HStack(spacing: 6) {
            BandFoldButton()
            Image(systemName: "lightbulb").font(.system(size: 12)).foregroundStyle(Palette.text2)
                .accessibilityHidden(true)
            Text("Đèn").font(Typography.bodyStrong).foregroundStyle(Palette.text)
            Spacer(minLength: 6)
            if module.session != nil {
                HStack(spacing: 5) {
                    Lamp(style: route.lamp)
                    Text(verbatim: route.text).font(Typography.small).foregroundStyle(Palette.text3).lineLimit(1)
                }
                .fixedSize()
                IconButton(systemImage: "pencil", label: "Soạn Cảnh đèn", small: true) {
                    openWindow(id: LightSceneEditorWindow.windowID)
                }
                .help(Text("Soạn Cảnh đèn"))
            }
        }
    }
}

// MARK: - Bản đầy đủ

private struct LightingLiveFull: View {
    let module: LightingModule
    let session: LightingSession
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue
    /// Lượt nền đã đủ sáng (dừng thanh tiến độ, không còn đồng hồ nền khi đèn đứng yên).
    @State private var settledRun: UUID?

    var body: some View {
        let state = session.controller.state
        let fading = isFading(state.base)
        VStack(alignment: .leading, spacing: 8) {
            if state.isPreviewing {
                LiveMessage(systemImage: "eye", isAccent: true) {
                    Text("Đang xem thử trên đèn")
                    Button("Thôi xem thử") { module.stopPreview() }.buttonStyle(ControlButtonStyle(small: true))
                }
            }
            nowSection(state, fading: fading)
            if case .dropped(_, let since) = session.link {
                LiveMessage(systemImage: "exclamationmark.triangle", isLate: true) {
                    Text(LightingLiveText.droppedAttributed(since: since))
                }
            }
            if let note = module.liveNote {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: note).font(Typography.caption).foregroundStyle(Palette.late)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        module.dismissLiveNote()
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                    }
                    .buttonStyle(.hoverPlain).foregroundStyle(Palette.text3)
                    .accessibilityLabel(Text("Ẩn lời báo"))
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(state.scenes) { summary in
                    tile(summary, state: state, fading: fading)
                }
            }
            if state.scenes.isEmpty {
                Text(verbatim: LightingLiveText.noScenes).font(Typography.caption).foregroundStyle(Palette.text3)
            }
            GrandMasterRow(module: module, value: state.grandMaster)
            HStack(spacing: 6) {
                BlackoutButton(module: module, isBlackout: state.isBlackout, small: false)
                Button {
                    openWindow(id: LightSceneEditorWindow.windowID)
                } label: {
                    Label("Soạn cảnh", systemImage: "pencil")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet))
                .fixedSize()
            }
        }
        .task(id: state.base?.id) {
            guard let base = state.base else { return }
            let remaining = base.startedAt + base.fadeIn - session.now()
            if remaining > 0 { try? await Task.sleep(nanoseconds: UInt64(remaining * 1e9)) }
            guard !Task.isCancelled else { return }
            settledRun = base.id
        }
    }

    private func isFading(_ base: RunSummary?) -> Bool {
        guard let base, settledRun != base.id, base.fadeIn > 0 else { return false }
        return session.now() - base.startedAt < base.fadeIn
    }

    @ViewBuilder private func nowSection(_ state: LightingState, fading: Bool) -> some View {
        if let offer = state.recoveryOffer {
            LiveMessage(systemImage: "clock") {
                Text(verbatim: UIText.s("Cảnh đèn lần trước: %@", "\(offer)")).fontWeight(.medium).foregroundStyle(
                    Palette.text)
                Text(verbatim: LightingLiveText.offerDetail(savedAt: state.recoverySavedAt, now: Date()))
                Button("Chạy lại") { module.restoreLastSession() }.buttonStyle(ControlButtonStyle(small: true))
            }
        } else if LightingLiveText.hasNoRoute(session.link) {
            LiveMessage(systemImage: "exclamationmark.triangle") {
                Text(verbatim: LightingLiveText.noRoute)
                Button("Mở Cài đặt › Đèn") {
                    settingsTab = SettingsTab.lighting.rawValue
                    openSettings()
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
        }
        VStack(alignment: .leading, spacing: 4) {
            if let base = state.base {
                if fading {
                    TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                        let elapsed = session.now() - base.startedAt
                        VStack(alignment: .leading, spacing: 4) {
                            NowRow(
                                label: String(localized: "Nền"),
                                name: LightingLiveText.baseName(previous: module.previousBaseName, current: base.name),
                                trailing: LightingLiveText.fadeText(elapsed: elapsed, total: base.fadeIn))
                            FadeProgressBar(progress: elapsed / max(base.fadeIn, 0.01))
                        }
                    }
                } else if let item = itemName(setting: base.sceneID) {
                    NowRow(label: String(localized: "Nền"), name: base.name, trailing: "", byItem: item)
                } else {
                    NowRow(label: String(localized: "Nền"), name: base.name, trailing: String(localized: "đủ sáng"))
                }
            }
            let overlays = state.overlays.filter { $0.releasingSince == nil }
            if let first = overlays.first {
                NowRow(
                    label: String(localized: "Chồng"), name: overlays.map(\.name).joined(separator: ", "),
                    trailing: UIText.s("%@ cảnh", "\(overlays.count)")
                )
                .help(Text(verbatim: first.name))
            }
            if state.isBlackout {
                HStack(spacing: 6) {
                    Image(systemName: "eye.slash").accessibilityHidden(true)
                    Text(verbatim: LightingLiveText.blackoutLine)
                }
                .font(Typography.caption.weight(.semibold)).foregroundStyle(Palette.danger)
            }
        }
    }

    /// Tên mục đang chiếu nếu cảnh nền này do mục đó đặt (TL.8 mục 7.7: "theo mục …").
    private func itemName(setting sceneID: UUID) -> String? {
        let restore = environment.show?.state.itemRestore
        guard module.baseSetByItem(restore) == sceneID, let restore, let item = environment.planItem(id: restore.itemID)
        else { return nil }
        return PlanItemInfo(item: item, environment: environment).title
    }

    private func tile(_ summary: SceneSummary, state: LightingState, fading: Bool) -> some View {
        let isOverlayOn = state.overlays.contains { $0.sceneID == summary.id && $0.releasingSince == nil }
        let isOn = state.recoveryOffer == nil && (state.base?.sceneID == summary.id || isOverlayOn)
        let fade = session.controller.scenes[summary.id]?.fadeIn ?? 0
        return SceneButton(
            summary: summary, isOn: isOn, isGoing: fading && state.base?.sceneID == summary.id,
            isOffStage: state.isBlackout,
            help: LightingLiveText.tileHelp(stacking: summary.stacking, isOn: isOn, fade: fade)
        ) {
            module.pressScene(summary.id)
        }
        .equatable()
        // Kéo nút thả lên dòng mục là gắn vào mục (TL.8 mục 7.6); bấm như thường vẫn là chạy cảnh.
        .draggable(AppEnvironment.lightSceneDragPrefix + summary.id.uuidString)
        .contextMenu { sceneMenu(summary) }
    }

    /// Chuột phải nút Cảnh đèn (mẫu `design/lighting.html?view=live&state=cue`).
    @ViewBuilder private func sceneMenu(_ summary: SceneSummary) -> some View {
        Button("Chạy cảnh") { module.pressScene(summary.id) }
        Button("Sửa cảnh…") { openWindow(id: LightSceneEditorWindow.windowID) }
        if let item = environment.attachTargetItem,
            let scene = module.sceneDirectory.scene(summary.id)
        {
            Divider()
            Button {
                environment.attachToItem(.lightScene(scene), itemID: item.id)
            } label: {
                Text(
                    verbatim: UIText.s(
                        "Gắn vào mục đang chọn: %@", "\(PlanItemInfo(item: item, environment: environment).title)"))
            }
            .disabled(!environment.canEditItemActions)
        }
        if let scene = module.sceneDirectory.scene(summary.id) {
            Divider()
            AttachToSlideMenuItems(attachment: .lightScene(scene))
        }
    }
}

private struct NowRow: View {
    let label: String
    let name: String
    let trailing: String
    /// Cảnh nền do mục đang chiếu đặt: chữ nhỏ "theo mục …" sau tên (TL.8 mục 7.7).
    var byItem: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: label).foregroundStyle(Palette.text2)
            Text(verbatim: name).fontWeight(.medium).foregroundStyle(Palette.text).lineLimit(1).truncationMode(.tail)
            if let byItem {
                Text(verbatim: UIText.s("theo mục %@", "\(byItem)")).font(Typography.small).foregroundStyle(
                    Palette.text3
                )
                .lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 4)
            Text(verbatim: trailing).font(Typography.numberSmall).foregroundStyle(Palette.text3).fixedSize()
        }
        .font(Typography.caption)
    }
}

private struct FadeProgressBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.bgPressed)
                Capsule().fill(Palette.accent).frame(width: proxy.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

/// Khung lời báo trong ô (`.lt-msg`): biểu tượng bên trái, chữ 12 và nút bên phải.
private struct LiveMessage<Content: View>: View {
    let systemImage: String
    var isLate = false
    var isAccent = false
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: systemImage).font(.system(size: 12))
                .foregroundStyle(isLate ? Palette.late : (isAccent ? Palette.accent : Palette.text2))
                .padding(.top, 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) { content }
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: Metrics.radius).fill(isAccent ? Palette.accentSoft : Palette.bgWindow)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(
                    isLate ? Palette.late.opacity(0.45) : (isAccent ? Palette.accentLine : Palette.lineStrong),
                    lineWidth: 1))
    }
}

/// Cần tổng: giữ giá trị cục bộ khi kéo, gửi tối đa 30 lần mỗi giây và một lần khi thả (TL.5 mục 3.7).
private struct GrandMasterRow: View {
    let module: LightingModule
    let value: Double
    @State private var dragging: Double?
    @State private var lastSent = Date.distantPast

    var body: some View {
        let shown = dragging ?? value
        HStack(spacing: 8) {
            Text("Cần tổng").font(Typography.caption).foregroundStyle(Palette.text2)
            Slider(
                value: Binding(
                    get: { shown },
                    set: { next in
                        dragging = next
                        let now = Date()
                        if now.timeIntervalSince(lastSent) >= 1.0 / 30 {
                            lastSent = now
                            module.setGrandMaster(next)
                        }
                    }),
                in: 0...1
            ) { editing in
                if !editing, let final = dragging {
                    module.setGrandMaster(final)
                    dragging = nil
                }
            }
            .tint(Palette.accent)
            .controlSize(.small)
            .accessibilityLabel(Text("Cần tổng"))
            Text(verbatim: LightingLiveText.percent(shown)).font(Typography.number).foregroundStyle(Palette.text)
                .frame(width: 40, alignment: .trailing)
        }
    }
}

/// Tắt đèn: giữ nút 0,5 giây hoặc ⇧ bấm (quy tắc an toàn 1); bấm thường chỉ nhắc cách tắt. "Bật lại đèn" bấm một lần.
struct BlackoutButton: View {
    let module: LightingModule
    let isBlackout: Bool
    let small: Bool
    @State private var showsHint = false
    @State private var heldLong = false

    var body: some View {
        if isBlackout {
            Button {
                // D23: giữ nút tắt đèn thì nút đổi ngay, lượt bấm của lần giữ không về; xoá cờ ở đây.
                heldLong = false
                module.setBlackout(false)
            } label: {
                Label("Bật lại đèn", systemImage: "eye").frame(maxWidth: .infinity)
            }
            .buttonStyle(ControlButtonStyle(kind: .danger, small: small))
        } else {
            Button {
                if NSEvent.modifierFlags.contains(.shift) {
                    heldLong = false
                    module.setBlackout(true)
                } else if heldLong {
                    heldLong = false
                } else {
                    showsHint = true
                }
            } label: {
                Label("Tắt đèn", systemImage: "eye.slash").frame(maxWidth: .infinity)
            }
            .buttonStyle(ControlButtonStyle(small: small))
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                    heldLong = true
                    showsHint = false
                    module.setBlackout(true)
                }
            )
            .help(Text(verbatim: LightingLiveText.blackoutHint))
            .popover(isPresented: $showsHint, arrowEdge: .top) {
                Text(verbatim: LightingLiveText.blackoutHint).font(Typography.caption).padding(10)
            }
            .accessibilityAction(named: Text("Tắt đèn ngay")) { module.setBlackout(true) }
        }
    }
}

// MARK: - Bản hẹp

private struct LightingLiveCompact: View {
    let module: LightingModule
    let session: LightingSession

    var body: some View {
        let state = session.controller.state
        let bases = state.scenes.filter { $0.stacking == .base }
        VStack(alignment: .leading, spacing: 6) {
            Picker(
                "Cảnh đèn nền",
                selection: Binding(
                    get: { state.base?.sceneID },
                    set: { id in if let id { module.pressScene(id) } })
            ) {
                if state.base == nil { Text("Chưa chạy cảnh").tag(UUID?.none) }
                ForEach(bases) { scene in Text(verbatim: scene.name).tag(UUID?.some(scene.id)) }
            }
            .labelsHidden().pickerStyle(.menu)
            BlackoutButton(module: module, isBlackout: state.isBlackout, small: true)
        }
    }
}

// MARK: - Chữ

/// Chữ của ô Đèn, hàm thuần để test.
enum LightingLiveText {
    enum RouteKind: Equatable { case ok, late, idle }

    static let noLibrary = String(localized: "Mở một thư viện để dùng Cảnh đèn.")
    static let noScenes = String(
        localized: "Chưa có Cảnh đèn. Thêm đèn ở Cài đặt › Đèn: Hệ thống tự gom nhóm và tạo năm cảnh khởi đầu.")
    static let noRoute =
        String(
            localized: "Chưa chọn đường xuất nên đèn chưa nhận gì. Bấm cảnh vẫn được, Hệ thống nhớ để gửi khi cắm dây.")
    static let blackoutLine = String(localized: "Đèn sân khấu đang tắt · đèn hội trường giữ nguyên")
    static let blackoutHint = String(localized: "Giữ nút 0,5 giây (hoặc ⇧ bấm) để tắt đèn sân khấu")
    /// Màu khúc "giữ nguyên" của dải màu cảnh.
    static let keepColor = Color(red: 0x1B / 255, green: 0x1C / 255, blue: 0x22 / 255)

    /// Nhãn đường xuất ở đầu ô.
    static func route(_ link: LightingLinkStatus?) -> (text: String, lamp: Lamp.Style) {
        switch link {
        case .dropped: return (String(localized: "Rớt dây USB-DMX"), .steady(Palette.late))
        case .busy: return (String(localized: "Dây đang bận"), .steady(Palette.late))
        case .sending, .ready: return (String(localized: "Dây USB-DMX"), .steady(Palette.ok))
        case .noCable, .unconfirmed, .choose, nil: return (String(localized: "Chưa có đường xuất"), .idle)
        }
    }

    static func routeKind(_ link: LightingLinkStatus?) -> RouteKind {
        switch link {
        case .dropped, .busy: return .late
        case .sending, .ready: return .ok
        default: return .idle
        }
    }

    /// Chưa có dây dùng được (chưa thấy, chưa xác nhận, chưa chọn).
    static func hasNoRoute(_ link: LightingLinkStatus) -> Bool {
        switch link {
        case .noCable, .unconfirmed, .choose: return true
        default: return false
        }
    }

    /// "Rớt dây USB-DMX lúc 9:14. Đèn giữ cảnh cuối. Cắm lại là Hệ thống tự gửi tiếp, không cần làm gì."
    static func droppedText(since: Date) -> (lead: String, rest: String) {
        (
            UIText.s("Rớt dây USB-DMX lúc %@.", "\(LightingLinkStatus.timeText(since))"),
            String(localized: " Đèn giữ cảnh cuối. Cắm lại là Hệ thống tự gửi tiếp, không cần làm gì.")
        )
    }

    static func droppedAttributed(since: Date) -> AttributedString {
        let parts = droppedText(since: since)
        var lead = AttributedString(parts.lead)
        lead.foregroundColor = Palette.text
        lead.font = Typography.caption.weight(.medium)
        return lead + AttributedString(parts.rest)
    }

    /// "Đóng lúc 21:40 hôm qua, quá 12 giờ nên đèn chưa tự bật." Dưới 12 giờ là lần bạn tự bật lại công tắc.
    static func offerDetail(savedAt: Date?, now: Date, calendar: Calendar = .current) -> String {
        guard let savedAt else { return String(localized: "Đèn chưa tự bật lại; bấm Chạy lại nếu cần.") }
        let time = LightingLinkStatus.timeText(savedAt)
        let day: String
        if calendar.isDate(savedAt, inSameDayAs: now) {
            day = ""
        } else if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(savedAt, inSameDayAs: yesterday)
        {
            day = String(localized: " hôm qua")
        } else {
            let parts = calendar.dateComponents([.day, .month], from: savedAt)
            day = UIText.s(" ngày %@/%@", "\(parts.day ?? 0)", "\(parts.month ?? 0)")
        }
        if now.timeIntervalSince(savedAt) > LightingRecovery.maxAge {
            return UIText.s("Đóng lúc %@%@, quá 12 giờ nên đèn chưa tự bật.", "\(time)", "\(day)")
        }
        return UIText.s("Đóng lúc %@%@. Mảng Đèn vừa bật lại nên đèn chưa tự đổi.", "\(time)", "\(day)")
    }

    /// "Giảng luận → Thờ phượng" khi đang chuyển từ một cảnh nền khác.
    static func baseName(previous: String?, current: String) -> String {
        guard let previous, previous != current else { return current }
        return "\(previous) → \(current)"
    }

    /// "1,2 / 2 giây".
    static func fadeText(elapsed: Double, total: Double) -> String {
        UIText.s("%@ / %@ giây", "\(seconds(min(max(elapsed, 0), total)))", "\(seconds(total))")
    }

    /// Nhãn góc phải của cảnh chồng.
    static func tileTag(stacking: LightScene.Stacking, isOn: Bool) -> String? {
        stacking == .overlay ? (isOn ? String(localized: "Nhả") : String(localized: "Chồng")) : nil
    }

    static func tileHelp(stacking: LightScene.Stacking, isOn: Bool, fade: Double) -> String {
        switch stacking {
        case .overlay:
            return isOn
                ? String(localized: "Bấm để nhả") : String(localized: "Cảnh đèn chồng: bấm để bật, bấm lại để nhả")
        case .base: return UIText.s("Cảnh đèn nền: mờ chéo %@ giây", "\(seconds(fade))")
        }
    }

    static func percent(_ value: Double) -> String { "\(Int((min(max(value, 0), 1) * 100).rounded()))%" }

    /// Màu ánh sáng của một nhóm trên dải màu (nhân độ sáng); nhóm giữ nguyên là khúc tối.
    static func color(of swatch: GroupSwatch) -> Color {
        guard swatch.color != nil || swatch.intensity != nil else { return keepColor }
        let color = swatch.color ?? LightColor(red: 1, green: 0.96, blue: 0.89)
        let level = swatch.intensity ?? 1
        return Color(red: color.red * level, green: color.green * level, blue: color.blue * level)
    }

    /// Số giây kiểu Việt: "2", "1,2".
    static func seconds(_ value: Double) -> String {
        let tenths = (value * 10).rounded() / 10
        if tenths == tenths.rounded() { return "\(Int(tenths))" }
        return String(format: "%.1f", tenths).replacingOccurrences(of: ".", with: ",")
    }
}
