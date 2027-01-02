import CoreModel
import IOSurface
import LightingIO
import RenderEngine
import SwiftUI

/// Dải màn hình trên cùng của chế độ Trực tiếp (T1.20 phương án B, thay cột phải). Ba nhóm từ trái sang phải:
/// Phiên dịch, đầu ra phụ (Zoom, Màn hình nhắc; nút ngay dưới khung), LED (Cảnh, Lớp đang lên màn, khung Đầu ra
/// chính lớn nhất dải, sát mép phải dưới các nút Tập dượt, Đóng băng). Cửa sổ hẹp hơn 1700: ô đầu thành ba thẻ
/// Phiên dịch, Màn nhắc, Zoom. Mỗi ô có bề rộng cố định hoặc co được và cắt phần thừa: khối nào lỡ rộng cũng không
/// tràn.
struct LiveMonitorBand: View {
    let height: CGFloat
    let isWide: Bool
    /// Bấm đúp khung LED: phóng khung LED chiếm cả dải.
    @Binding var isLEDExpanded: Bool
    /// Bấm đúp khung nhỏ Màn hình nhắc: đổi chỗ tạm với khung LED.
    @State private var swapsStage = false
    /// Các ô đang gập thành thanh dọc (mã ô, ngăn bằng dấu phẩy), nhớ theo máy (T1.20 mục 3.3c).
    /// Mặc định ô Phiên dịch gập (Phuoc 2026-12-03: "Phiên dịch ko phải lúc nào cũng dùng").
    @AppStorage("live.bandFolded") private var foldedRaw = Cell.interpretation.rawValue
    /// Bạn tự gập ô Phiên dịch lúc đang dịch: giữ gập, không tự mở lại cho tới lần bật dịch sau.
    @State private var keepsInterpretationFolded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(InterpretationController.self) private var interpretation

    /// Tiêu đề ô cộng khoảng cách tới khung, và lề trên dưới của ô LED: dải 315 cho khung 440 × 248.
    private static let chrome: CGFloat = 67
    /// Bề rộng nhỏ nhất của ô Phiên dịch (và ô thẻ ở cửa sổ hẹp) khi mở: đủ "Bật dịch" và ba nút LED, Zoom, Nhắc.
    private static let interpretationMinimum: CGFloat = 196
    /// Bề rộng ô Đèn: lưới hai cột Cảnh đèn như cột phải 320 của mẫu TL.4m trừ lề.
    private static let lightingWidth: CGFloat = 284

    /// Các ô gập được. Ô LED không gập.
    enum Cell: String, CaseIterable {
        case layers
        case looks
        case stage
        case zoom
        case interpretation
        /// Ô Đèn (TL.5 PR 4): chỉ có khi mảng Đèn bật, ngay sau ô Phiên dịch.
        case lighting
        case tools

        var title: String {
            switch self {
            case .layers: String(localized: "Lớp")
            case .looks: String(localized: "Cảnh")
            case .stage: String(localized: "Màn hình nhắc")
            case .zoom: "Zoom"
            case .interpretation: String(localized: "Phiên dịch")
            case .lighting: String(localized: "Đèn")
            case .tools: String(localized: "Công cụ")
            }
        }
    }

    var body: some View {
        let bigRole: OutputRole = swapsStage ? .stage : .program
        // Thanh tua nổi trên đáy khung LED (Phuoc 2026-12-29): khung LED cao hết ô, 414 × 233 (dải 300).
        let frameHeight = max(90, height - Self.chrome)
        let ledWidth = (frameHeight * 16 / 9).rounded() + 24
        let folded = Set(foldedRaw.split(separator: ",").compactMap { Cell(rawValue: String($0)) })
        // Từ trái sang phải; khung LED ở cuối, sát mép phải (T1.20 bản 5).
        // Ô Đèn chỉ có khi mảng Đèn bật (TL.5 mục 3.6); cửa sổ hẹp thì thành thẻ "Đèn" trong ô thẻ.
        let lighting = environment.lighting.isEnabled
        let cells: [Cell] =
            isWide
            ? (lighting
                ? [.interpretation, .lighting, .zoom, .stage, .looks, .layers]
                : [.interpretation, .zoom, .stage, .looks, .layers])
            : [.tools, .looks, .layers]
        // Có ô khác đang gập: ô Cảnh nhận phần dư, ô Phiên dịch (hoặc ô thẻ) giữ bề rộng gọn.
        let looksGrows = !folded.contains(.looks) && cells.contains { folded.contains($0) && $0 != .looks }
        HStack(spacing: 0) {
            if !isLEDExpanded {
                if let first = cells.first, folded.contains(first), !looksGrows {
                    Spacer(minLength: 0)
                }
                ForEach(cells, id: \.self) { cell in
                    // Mỗi ô một khay, cách nhau khe đen (mẫu `design/khong-vien/`, Phuoc duyệt 2026-12-30).
                    if folded.contains(cell) {
                        FoldedBar(title: cell.title, lamp: lamp(for: cell)) { toggleFold(cell) }
                            .liveTray()
                    } else {
                        content(for: cell, looksGrows: looksGrows)
                            .environment(\.bandFold, BandFoldAction { toggleFold(cell) })
                            .liveTray()
                    }
                    Color.clear.frame(width: LiveTray.gap)
                }
            }
            // Khung LED sát mép phải, ngay dưới các nút Tập dượt, Đóng băng (Phuoc 2026-12-03).
            // Khung LED co lại (không dưới 240) khi dải thiếu chỗ, để ô Phiên dịch không bị ép còn vài điểm (thử trên
            // Mac 2026-12-03: dải cao, ô Zoom mở ở 1920 thì ô Phiên dịch chỉ còn 25 điểm).
            OutputPreviewCard(
                role: bigRole, inset: 12, frameAlignment: isLEDExpanded ? .top : .topLeading,
                showsTransport: bigRole == .program
            )
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { isLEDExpanded.toggle() }
            .returnsToSlidesOnTap()
            .help(
                Text(
                    verbatim: isLEDExpanded
                        ? String(localized: "Bấm đúp hoặc Esc để thu lại")
                        : String(localized: "Bấm đúp để phóng to"))
            )
            .frame(
                minWidth: isLEDExpanded ? nil : min(240, ledWidth),
                maxWidth: isLEDExpanded ? .infinity : ledWidth
            )
            .layoutPriority(isLEDExpanded ? 0 : 1)
            // Nội dung thẻ (hàng Chỉnh vị trí) lỡ rộng hơn thẻ cũng không đè sang ô bên cạnh.
            .liveTray()
        }
        .frame(height: height)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .clipped()
        .background {
            if isLEDExpanded {
                // Esc thu khung LED về như cũ.
                Button("") { isLEDExpanded = false }
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onChange(of: isWide) { _, wide in
            if !wide { swapsStage = false }
        }
        .task(id: interpretation.isRunning) {
            // Bật dịch: ô Phiên dịch tự mở dạng gọn. Tắt dịch: tự gập sau 3 giây (T1.20 mục 3.1c).
            if interpretation.isRunning {
                if !keepsInterpretationFolded { setFolded(.interpretation, false) }
            } else {
                keepsInterpretationFolded = false
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled, !interpretation.isRunning else { return }
                setFolded(.interpretation, true)
            }
        }
    }

    @ViewBuilder private func content(for cell: Cell, looksGrows: Bool) -> some View {
        switch cell {
        case .layers:
            // Ô rộng 260 (Phuoc 2026-12-29, trước 330): thanh tua nổi trên đáy khung LED, dòng giãn theo chiều cao ô.
            LayerBar(compact: !isWide, tracksTransport: true)
                .padding(12)
                .frame(width: LayerBar.cellWidth + 24)
        case .looks:
            // Lưới hai cột ô ngang (thu gọn 20/12, phương án B Phuoc chọn): 260 thay 290 cũ.
            LookStrip(compact: !isWide)
                .padding(12)
                .frame(minWidth: isWide ? 260 : 250, maxWidth: looksGrows ? .infinity : (isWide ? 260 : 250))
        case .stage:
            StageCell(role: swapsStage ? .program : .stage, onSwap: { swapsStage.toggle() })
                .padding(12)
                .frame(width: 322)
        case .zoom:
            // Ô Zoom rộng 420 (Phuoc 2026-12-20 "Cho không gian chỗ Zoom rộng chiều ngang hơn"), đệm 12 như mọi ô.
            ZoomCell(availableHeight: height - 24).environment(\.choiceIndicator, .plate)
                .padding(12)
                .frame(width: 420)
        case .interpretation:
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    InterpretationCompactBlock()
                    // Lời nhắn hội chúng (TI.1 PR 4) ngay dưới Phiên dịch, như mẫu M3; tự ẩn khi chưa bật.
                    AudienceMessagesBlock()
                }
                .padding(12)
            }
            .scrollIndicators(.never)
            .frame(minWidth: Self.interpretationMinimum, maxWidth: looksGrows ? 215 : .infinity)
        case .lighting:
            ScrollView {
                LightingLiveBlock().padding(12)
            }
            .scrollIndicators(.never)
            .frame(width: Self.lightingWidth)
        case .tools:
            BandTabs()
                .frame(minWidth: Self.interpretationMinimum, maxWidth: looksGrows ? 232 : .infinity)
        }
    }

    private func toggleFold(_ cell: Cell) {
        let isFolded = foldedRaw.split(separator: ",").contains { $0 == cell.rawValue }
        if cell == .interpretation && interpretation.isRunning {
            keepsInterpretationFolded = !isFolded
        }
        setFolded(cell, !isFolded)
    }

    private func setFolded(_ cell: Cell, _ fold: Bool) {
        var folded = Set(foldedRaw.split(separator: ",").map(String.init))
        let changed = fold ? folded.insert(cell.rawValue).inserted : folded.remove(cell.rawValue) != nil
        guard changed else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
            foldedRaw = folded.sorted().joined(separator: ",")
        }
    }

    /// Chấm trạng thái trên thanh gập: ô có cảnh báo thì vàng.
    private func lamp(for cell: Cell) -> Lamp.Style {
        switch cell {
        case .zoom:
            if case .lost = zoomPhase { return .steady(Palette.late) }
            return .idle
        case .interpretation:
            if interpretation.status == InterpretationController.restingStatus { return .steady(Palette.late) }
            return interpretation.isRunning ? .breathing(Palette.ok) : .off
        case .lighting:
            return LightingLiveText.route(environment.lighting.session?.link).lamp
        default:
            return .idle
        }
    }

    @Environment(AppEnvironment.self) private var environment

    private var zoomPhase: ZoomSourceController.Phase {
        environment.zoomSource.phase
    }
}

// MARK: - Gập ô

/// Việc gập ô của dải, đưa xuống tiêu đề ô qua môi trường.
struct BandFoldAction {
    let fold: @MainActor () -> Void
}

private struct BandFoldKey: EnvironmentKey {
    static var defaultValue: BandFoldAction? { nil }
}

extension EnvironmentValues {
    var bandFold: BandFoldAction? {
        get { self[BandFoldKey.self] }
        set { self[BandFoldKey.self] = newValue }
    }
}

/// Nút `‹` ở đầu tiêu đề một ô của dải: gập ô thành thanh dọc. Ngoài dải thì không hiện.
struct BandFoldButton: View {
    @Environment(\.bandFold) private var action
    @State private var isHovered = false

    var body: some View {
        if let action {
            Button(action: action.fold) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isHovered ? Palette.text : Palette.text3)
                    .frame(width: 18, height: 18)
                    .background(
                        RoundedRectangle(cornerRadius: Metrics.radiusControl).fill(isHovered ? Palette.bgHover : .clear)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)  // tự đổi màu khi rê
            .onHover { isHovered = $0 }
            .help(Text("Gập ô này"))
            .accessibilityLabel(Text("Gập ô"))
        }
    }
}

/// Ô đã gập: thanh dọc rộng 34 ghi tên ô và chấm trạng thái; bấm để mở lại.
private struct FoldedBar: View {
    let title: String
    let lamp: Lamp.Style
    let unfold: () -> Void

    var body: some View {
        Button(action: unfold) {
            VStack(spacing: 10) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Palette.text3)
                Lamp(style: lamp)
                Text(verbatim: title)
                    .blockTitleStyle()
                    .fixedSize()
                    .rotationEffect(.degrees(-90))
                    .frame(width: 20, height: 120)
                Spacer(minLength: 0)
            }
            .padding(.top, 12)
            .frame(width: 34)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .help(Text(verbatim: UIText.s("Mở ô %@", "\(title)")))
        .accessibilityLabel(Text(verbatim: UIText.s("Mở ô %@", "\(title)")))
    }
}

// MARK: - Màn hình nhắc

/// Ô Màn hình nhắc: khung xem trước, rồi đếm ngược (thời gian bấm để đặt, Bắt đầu đếm hoặc Tạm dừng, Đặt lại), rồi ô
/// Thông báo kèm nút Gửi. Mỗi nút làm đúng việc của mục cùng tên trong menu Đồng hồ (TD.5).
struct StageCell: View {
    var role: OutputRole = .stage
    /// Tắt khi nằm trong thẻ của ô đầu: tên thẻ đã ghi tên ô kèm đèn (2026-12-31).
    var showsTitle = true
    /// Chiều cao ô khi nằm trong thẻ cuộn được: khung xem trước co lại để hàng đếm ngược và hàng lời nhắn luôn thấy,
    /// không bị cắt ở đáy (cửa sổ 1280, 2026-12-31).
    var availableHeight: CGFloat?
    /// Phần cao cố định ngoài khung xem trước: hàng đầu 24, hàng đếm ngược, hàng lời nhắn và ba khe 8.
    nonisolated static let rowsHeight: CGFloat = 104
    var onSwap: (() -> Void)?
    @Environment(AppEnvironment.self) private var environment
    @State private var message = ""
    /// Gửi xong thì nhả con trỏ gõ: Space, mũi tên lại sang trang ngay (thử trên Mac 2026-12-03: ô giữ con trỏ sau
    /// Enter, Space gõ vào ô thay vì sang trang).
    @FocusState private var messageFocused: Bool
    /// Ô lời nhắn hẹp (cửa sổ 1180): chữ gợi ý ngắn "Lời nhắn" thay câu dài bị cắt cứng "Thông báo cho ng".
    @State private var messageNarrow = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                BandFoldButton()
                if showsTitle {
                    Lamp(style: environment.outputs.attached[role] != nil ? .breathing(Palette.ok) : .idle)
                    Text(verbatim: role.localizedName).blockTitleStyle()
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if role == .stage {
                    StageLookMenu()
                    StageBlocksButton()
                }
            }
            .frame(height: 24)
            OutputPreviewCard(role: role, inset: 0, showsHeader: false)
                .frame(maxWidth: 290)
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxHeight: availableHeight.map { max(60, $0 - Self.rowsHeight) })
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { onSwap?() }
                .returnsToSlidesOnTap()
                .help(Text(verbatim: onSwap == nil ? "" : "Bấm đúp để đổi chỗ với khung LED"))
            countdownRow
            messageRow
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var timer: TimerState? {
        environment.show?.state.timers[StageLayout.countdownSlot]
    }

    private var countdownRow: some View {
        HStack(spacing: 6) {
            Button {
                environment.askCountdown()
            } label: {
                // Vẽ ngoài SwiftUI theo nhịp (``TickingText``): không dàn lại cửa sổ chính mỗi giây.
                TickingText(
                    interval: 1, font: TickingText.mono(15, .semibold), color: Palette.text,
                    widthSample: "−00:00", tint: { countdownTint(at: $0) }, text: { countdownText(at: $0) }
                )
                .frame(minWidth: 56, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.hoverPlain)
            .help(Text("Đặt thời gian đếm ngược"))
            Spacer(minLength: 0)
            Button {
                environment.toggleCountdown()
            } label: {
                // Nút thường kèm ▶ (Phuoc 2026-12-20 "Bỏ màu cam nút này"): màu cam dành cho thứ đang lên màn. Ô hẹp
                // (cửa sổ 1180) thì chỉ còn ▶, không cắt "Bắt đầ…"; tên đủ ở chú giải.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        countdownSymbol
                        Text(timer?.isRunning == true ? "Tạm dừng" : "Bắt đầu đếm")
                            .lineLimit(1)
                            .fixedSize()
                    }
                    countdownSymbol
                }
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .layoutPriority(-1)
            .help(Text("Bắt đầu hoặc tạm dừng đếm ngược trên màn hình nhắc (⌃⌘T)"))
            .accessibilityLabel(Text(timer?.isRunning == true ? "Tạm dừng" : "Bắt đầu đếm"))
            Button {
                environment.send(.resetTimer(StageLayout.countdownSlot))
            } label: {
                Image(systemName: "arrow.counterclockwise").font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .disabled(timer == nil)
            .help(Text("Đặt lại đếm ngược"))
            .accessibilityLabel(Text("Đặt lại đếm ngược"))
        }
    }

    private var countdownSymbol: some View {
        Image(systemName: timer?.isRunning == true ? "pause.fill" : "play.fill")
            .font(.system(size: 9, weight: .semibold))
    }

    private var messageRow: some View {
        let showing = environment.show?.state.stageMessage
        return HStack(spacing: 6) {
            TextField(text: $message) {
                Text(
                    verbatim: showing
                        ?? (messageNarrow
                            ? String(localized: "Lời nhắn") : String(localized: "Thông báo cho người đứng trên bục"))
                )
            }
            .textFieldStyle(.roundedBorder)
            .controlSize(.small)
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.size.width < 190
            } action: { narrow in
                messageNarrow = narrow
            }
            .help(Text("Thông báo cho người đứng trên bục"))
            .focused($messageFocused)
            .onSubmit(sendMessage)
            .onKeyPress(.return, phases: .down) { press in
                // ⌥↩: gửi và nhấp nháy luôn (mẫu `design/stage-message-flash.html`).
                guard press.modifiers.contains(.option) else { return .ignored }
                sendMessage(flashing: true)
                return .handled
            }
            flashButton(showing: showing)
            if showing != nil && message.isEmpty {
                Button {
                    environment.send(.setStageMessage(nil))
                } label: {
                    Text("Xoá")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text("Xoá thông báo đang hiện trên màn hình nhắc"))
            } else {
                Button(action: sendMessage) {
                    Text("Gửi")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(message.trimmingCharacters(in: .whitespaces).isEmpty)
                .help(Text("Hiện một dòng trên màn hình nhắc (⌃⌘M)"))
            }
        }
    }

    /// Nút tia chớp (Phuoc 2026-12-30, mẫu A): lời nhắn đang hiện chớp 10 giây trên màn hình nhắc rồi đứng yên;
    /// đang chớp thì nút đỏ, bấm để dừng sớm. Chưa có lời nhắn thì mờ.
    private func flashButton(showing: String?) -> some View {
        let flashing = environment.show?.state.stageMessageFlashStart != nil
        return Button {
            environment.toggleStageMessageFlash()
        } label: {
            Image(systemName: flashing ? "bolt.fill" : "bolt")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(flashing ? Palette.danger : Palette.text)
                .frame(width: 10)
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .disabled(showing == nil)
        .help(flashing ? Text("Dừng nhấp nháy lời nhắn (⌃⇧⌘M)") : flashTip)
        .accessibilityLabel(Text(flashing ? "Dừng nhấp nháy lời nhắn" : "Nhấp nháy lời nhắn"))
    }

    private var flashTip: Text {
        Text("Nhấp nháy lời nhắn 10 giây (⌃⇧⌘M). Gõ rồi ⌥↩ để gửi kèm nhấp nháy")
    }

    private func sendMessage() {
        sendMessage(flashing: false)
    }

    private func sendMessage(flashing: Bool) {
        messageFocused = false
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            if flashing { environment.toggleStageMessageFlash() }
            return
        }
        if flashing {
            environment.sendStageMessageFlashing(text)
        } else {
            environment.send(.setStageMessage(text))
        }
        message = ""
    }

    private func countdownText(at now: Date) -> String {
        guard let timer, timer.countsDown else { return "–:––" }
        // Làm tròn như màn hình nhắc và khối đếm ngược trên LED (lõi, đếm ngược làm tròn lên): trước đây ô này làm
        // tròn xuống nên luôn ít hơn bản xem trước màn nhắc 1 giây.
        return Self.countdownText(seconds: LedCountdownLayout.shownSeconds(timer, now: now))
    }

    /// `4:58`, âm thì `−0:12`.
    nonisolated static func countdownText(seconds: Int) -> String {
        let total = abs(seconds)
        let sign = seconds < 0 ? "−" : ""
        return sign + String(format: "%d:%02d", total / 60, total % 60)
    }

    private func countdownTint(at now: Date) -> Color {
        guard let timer, timer.countsDown else { return Palette.text3 }
        let value = timer.value(at: now)
        if value < 0 { return Palette.danger }
        if value < 120 { return Palette.late }
        return Palette.text
    }
}

// MARK: - Zoom

/// Ô Zoom: khung xem trước với công tắc Nhận về (hình cửa sổ Zoom đang bắt) và Gửi đi (đúng hình Cửa sổ phát
/// hoặc camera ảo đang đưa lên Zoom).
///
/// Ô rộng (dải 1512, 1920): phương án 3 Phuoc chọn 2027-01-01 (mẫu `design/zoom-cell-rail.html`): khung 320 × 180,
/// ray 5 nút biểu tượng bên phải (``ZoomOutputRail``), dưới khung một hàng (``ZoomReceiveBottomRow`` hay
/// ``ZoomSendBottomRow``). Ô thẻ hẹp (`compact`): khung trên, ba hàng như PR 392.
struct ZoomCell: View {
    /// Bề ngang chung của ô rộng (ô 420, đệm 12): khung 320 + khoảng 12 + ray nút 64.
    ///
    /// Bố cục "Xem trước lớn, ray biểu tượng" (Phuoc chọn phương án 3 ngày 2027-01-01 sau "Làm phương án mới hoàn toàn,
    /// không kế thừa từ hiện tại", mẫu `design/zoom-cell-rail.html`): khung 320 × 180 bên trái, ray 5 nút biểu tượng
    /// có tên bên phải (LED, Mờ nền, Dải, Nhắc, Bảng), dưới khung một hàng cao 30. Hai tab Nhận về, Gửi đi chung khung
    /// và ray ("Làm luôn bản màn gửi đi"), đổi tab chỉ hàng dưới khung đổi.
    static let width: CGFloat = 396
    /// Bề ngang khung xem trước ở ô rộng: 320 × 180.
    static let previewWidth: CGFloat = 320
    /// Cao khung xem trước ở ô rộng (16:9 của ``previewWidth``).
    static let previewHeight: CGFloat = 180
    /// Khoảng giữa khung và ray nút, bằng đệm ô (Phuoc 2026-12-20 "Chừa padding đều").
    static let gap: CGFloat = 12
    /// Ray nút lên màn bên phải khung.
    static let railWidth: CGFloat = 64
    /// Bề ngang công tắc Nhận về · Gửi đi ở hàng đầu ô rộng.
    static let tabsWidth: CGFloat = 120
    /// Cao hàng dưới khung (Bố cục, Tiếng, trạng thái hai dòng; hay các nút của tab Gửi đi).
    static let bottomRowHeight: CGFloat = 30
    /// Phần cố định của ô rộng ngoài khung: hàng đầu 24, khe 8, khe 8, hàng dưới 30.
    static let wideChrome: CGFloat = 24 + 8 + 8 + bottomRowHeight

    /// Ô thẻ ở cửa sổ hẹp: khung trên, nút thành hàng dưới.
    var compact = false
    /// Chiều cao thẻ dành cho ô (ô thẻ nằm trong khung cuộn nên không tự biết): khung xem trước co lại để hàng nút
    /// LED, Màn nhắc luôn thấy (Phuoc 2026-12-28 "Giao diện bị cắt", cửa sổ 1512: thẻ rộng làm khung cao quá).
    var availableHeight: CGFloat?

    @Environment(AppEnvironment.self) private var environment
    @AppStorage("live.zoomCell.sending") private var showsSending = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Ô thẻ hẹp (196 điểm, tiếng Anh "Incoming · Outgoing" dài): bỏ chữ "Zoom" (đã có ở tên thẻ) để hàng đầu
            // không rộng hơn ô mà đẩy cả ô tràn sang trái.
            if compact {
                ViewThatFits(in: .horizontal) {
                    headerRow(title: true, arrows: false)
                    headerRow(title: false, arrows: false)
                    headerRow(title: false, arrows: true)
                }
                .frame(height: 24)
            } else {
                wideHeader
            }
            if compact {
                compactBody
            } else {
                wideBody
            }
            captions
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Hàng đầu ô. `arrows`: công tắc Nhận về · Gửi đi chỉ còn ↓ ↑ (tên ở `help`) để nút phòng không bị bóp còn "Ti"
    /// ở ô thẻ 1180 (Phuoc 2026-12-28).
    private func headerRow(title: Bool, arrows: Bool) -> some View {
        let receive = String(localized: "Nhận về")
        let send = String(localized: "Gửi đi")
        return HStack(spacing: 6) {
            BandFoldButton()
            Lamp(style: lampStyle)
            if title {
                Text(verbatim: "Zoom").blockTitleStyle()
            }
            ZoomRoomButton().fixedSize()
            Spacer(minLength: 0)
            // Nút mũi tên ↓ ↑ khi thiếu chỗ: tên thật ở chú giải và nhãn trợ năng từng nút.
            SegmentPair(
                left: arrows ? "↓" : receive, right: arrows ? "↑" : send, isRight: $showsSending,
                leftName: receive, rightName: send)
        }
    }

    // MARK: Ô rộng

    /// Hàng đầu ô rộng: nhóm tên phòng bên trái, công tắc tab sát mép phải (thẳng mép phải ray nút).
    private var wideHeader: some View {
        HStack(spacing: Self.gap) {
            HStack(spacing: 6) {
                BandFoldButton()
                Lamp(style: lampStyle)
                Text(verbatim: "Zoom").blockTitleStyle()
                ZoomRoomButton().fixedSize()
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            SegmentPair(
                left: String(localized: "Nhận về"), right: String(localized: "Gửi đi"), isRight: $showsSending,
                fixedWidth: Self.tabsWidth
            )
        }
        .frame(width: Self.width, height: Metrics.controlHeightSmall, alignment: .leading)
    }

    @ViewBuilder private var wideBody: some View {
        let inMeeting = environment.zoomMeeting.isInMeeting
        HStack(alignment: .top, spacing: Self.gap) {
            // Dải thấp thì khung thấp theo, vẫn đứng trong ô 320 để mọi mép khác của lưới giữ nguyên.
            preview
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(width: Self.previewWidth, height: frameHeight, alignment: .topLeading)
            ZoomOutputRail(height: frameHeight, inMeeting: inMeeting)
                .frame(width: Self.railWidth)
        }
        .frame(width: Self.width, height: frameHeight, alignment: .topLeading)
        .layoutPriority(1)
        Group {
            if showsSending {
                ZoomSendBottomRow()
            } else {
                ZoomReceiveBottomRow(inMeeting: inMeeting)
            }
        }
        .frame(width: Self.width, height: Self.bottomRowHeight, alignment: .leading)
    }

    /// Cao khung xem trước ô rộng: 180 khi dải đủ cao, thấp nhất 130.
    private var frameHeight: CGFloat {
        guard let availableHeight else { return Self.previewHeight }
        return min(Self.previewHeight, max(130, availableHeight - Self.wideChrome))
    }

    // MARK: Ô thẻ hẹp

    @ViewBuilder private var compactBody: some View {
        let hasRows = showsSending || environment.zoomMeeting.isInMeeting
        // Tỉ lệ trước rồi mới giới hạn bề ngang: làm ngược lại thì chiều cao vẫn tính theo bề ngang cả ô (khung trong
        // khung cuộn không có chiều cao đề nghị) nên khung cao quá, đẩy nút LED, Màn nhắc khuất ở cửa sổ 1512.
        preview
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(maxWidth: compactPreviewWidth(hasRows: hasRows))
        if showsSending {
            SendLookRow()
            SendBridgeRow()
        } else if environment.zoomMeeting.isInMeeting {
            StageModeRow(compact: true)
            ZoomAudioRow(compact: true)
            if environment.zoomMeeting.roomSpotlightAvailable, !environment.zoomMeeting.roomSpotlight.isEmpty {
                HStack {
                    Spacer(minLength: 0)
                    RoomSpotlightClearButton(compact: true)
                }
                .frame(maxWidth: Self.width)
            }
        }
        if hasRows {
            // Vạch mảnh tách điều khiển của Zoom với hai nút lên màn.
            Rectangle().fill(Palette.line).frame(maxWidth: Self.width).frame(height: 1).padding(.vertical, -2)
        }
        HStack(spacing: 6) {
            ledButton
            // Nút Dải chỉ hiện khi bật được (trong phòng, hay hình mẫu ở bản Debug).
            if environment.canShowZoomRibbon {
                ZoomRibbonButton()
                ZoomRibbonStyleButton()
            }
            stageButton
        }
        .frame(maxWidth: Self.width)
        .disabled(environment.show == nil)
    }

    /// Bề ngang khung xem trước ở ô thẻ: không quá ``width`` và không cao quá phần còn lại sau hàng đầu, hàng nút
    /// (và hai hàng điều khiển khi đang trong phòng hay ở Gửi đi).
    private func compactPreviewWidth(hasRows: Bool) -> CGFloat {
        guard let availableHeight else { return Self.width }
        // Hàng đầu 24 + nút 24 + ba khoảng 8; có hàng điều khiển thì thêm hai hàng 24, vạch và hai khoảng.
        // CI-69: tách và ghi kiểu từng phần, cả biểu thức số nguyên lẫn CGFloat trên một dòng làm trình biên dịch
        // trên máy CI macOS báo "unable to type-check this expression in reasonable time".
        let baseRows: CGFloat = 24 + 24 + 8 * 3
        let controlRows: CGFloat = hasRows ? 24 * 2 + 1 + 8 * 2 : 0
        var reserved: CGFloat = baseRows + controlRows
        // Hàng "Gỡ tiêu điểm" (TZ.20) khi phòng đang có tiêu điểm.
        let meeting = environment.zoomMeeting
        if !showsSending, meeting.isInMeeting, meeting.roomSpotlightAvailable, !meeting.roomSpotlight.isEmpty {
            reserved += 24 + 8
        }
        let height = max(60, availableHeight - reserved)
        return min(Self.width, (height * 16 / 9).rounded(.down))
    }

    // MARK: Phần chung

    @ViewBuilder private var preview: some View {
        if showsSending {
            // Phuoc 2026-12-30 (mẫu `design/send-status.html` phương án A): chưa gửi thì khung tối kèm lý do, đang gửi
            // thì huy hiệu đỏ "ĐANG GỬI" và viền đỏ, để khỏi tưởng hình đang lên Zoom.
            OutputPreviewCard(role: .broadcast, inset: 0, showsHeader: false)
                .overlay { SendPreviewStatus() }
        } else if environment.zoomMeeting.currentRoom != nil {
            // Ô rộng đã có dòng trạng thái phòng ngay dưới, nhãn trên hình lặp lại (Phuoc 2026-12-31 "chữ trùng").
            ZoomMeetingFrame(showsLabel: compact)
        } else {
            ZoomReceiveFrame()
        }
    }

    private var ledButton: some View {
        Button {
            Task { await environment.toggleZoomSource() }
        } label: {
            // Ô thẻ hẹp ở cửa sổ 1180 lúc trong phòng (thêm nút Dải): thiếu chỗ thì bỏ phím rồi chỉ còn biểu tượng.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    Text(verbatim: "LED").lineLimit(1)
                    KeyCap(keys: "F4", bare: true)
                }
                Text(verbatim: "LED").lineLimit(1)
                Image(systemName: "rectangle.inset.filled").accessibilityLabel(Text(verbatim: "LED"))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ControlButtonStyle(kind: environment.isZoomSourceLive ? .primary : .standard, small: true))
        .help(Text("Đưa hoặc gỡ lớp Zoom trên LED (F4)"))
    }

    private var stageButton: some View {
        Button {
            Task { await environment.cycleStageZoom() }
        } label: {
            ViewThatFits(in: .horizontal) {
                Text(verbatim: stageTitle).lineLimit(1)
                Image(systemName: "text.below.photo").accessibilityLabel(Text(verbatim: stageTitle))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(
            ControlButtonStyle(
                kind: (environment.show?.state.stageInput ?? .off) == .off ? .standard : .primary, small: true)
        )
        .help(Text(verbatim: StageInputTitles.toggle(environment.show?.state.stageInput ?? .off) + " (⌃⌘Z)"))
    }

    @ViewBuilder private var captions: some View {
        let zoom = environment.zoomSource
        if case .lost = zoom.phase {
            Text(verbatim: zoom.detail(isLive: environment.isZoomSourceLive))
                .font(Typography.caption).foregroundStyle(Palette.late).lineLimit(1)
        } else if compact, !showsSending, environment.zoomMeeting.isInMeeting,
            let notice = environment.zoomMeeting.receiveNotice
        {
            // Ô rộng gộp lời báo vào dòng trạng thái phòng (`ZoomRoomStatusLine`), không chiếm thêm một dòng.
            // TZ.15 mục 4.5: thiếu hình thì cảnh báo nhẹ, hạ độ nét thì chỉ chú thích.
            Text(verbatim: notice.text)
                .font(Typography.caption).foregroundStyle(notice.isWarning ? Palette.late : Palette.text2)
                .lineLimit(1)
        }
    }

    private var lampStyle: Lamp.Style {
        if environment.zoomMeeting.currentRoom != nil {
            switch environment.zoomMeeting.status {
            case .receiving: return environment.isZoomSourceLive ? .breathing(Palette.ok) : .steady(Palette.ok)
            case .failed, .meetingEnded, .sdkOutdated: return .steady(Palette.danger)
            default: return .steady(Palette.late)
            }
        }
        switch environment.zoomSource.phase {
        case .lost: return .steady(Palette.late)
        case .ready: return environment.isZoomSourceLive ? .breathing(Palette.ok) : .steady(Palette.ok)
        default: return .idle
        }
    }

    private var stageTitle: String {
        switch environment.show?.state.stageInput ?? .off {
        case .off: return String(localized: "Màn nhắc")
        case .corner: return String(localized: "Nhắc: góc")
        case .side: return String(localized: "Nhắc: cạnh")
        case .full: return String(localized: "Nhắc: kín")
        }
    }
}

/// Dòng trạng thái phòng dưới khung Zoom (Phuoc 2026-12-20, dồn trái): số người dự (không tính Oneway Studio), số
/// người bật camera, người đang nói.
/// Trạng thái phòng ở cuối hàng dưới khung ô rộng (phương án 3, 2027-01-01): hai dòng canh phải, dòng trên số người và
/// số camera (thiếu hình thì "hiện X/Y camera" màu vàng), dòng dưới người đang nói; nút Gỡ tiêu điểm đứng trước.
private struct ZoomRoomStatusLine: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let meeting = environment.zoomMeeting
        let guests = meeting.guests
        let cameras = guests.filter(\.hasVideo).count
        let talking = guests.first(where: \.isTalking)
        let speaker = meeting.speakerID.flatMap { id in guests.first { $0.id == id } } ?? talking
        let notice = meeting.receiveNotice
        HStack(spacing: 6) {
            // Gỡ nhanh tiêu điểm của cả phòng Zoom (Phuoc 2026-12-28), chỉ hiện khi phòng đang có tiêu điểm.
            if meeting.roomSpotlightAvailable, !meeting.roomSpotlight.isEmpty {
                RoomSpotlightClearButton(compact: true)
            }
            Spacer(minLength: 0)
            if !meeting.isInMeeting {
                Text("Chưa vào phòng").font(Typography.caption).foregroundStyle(Palette.text3).lineLimit(1)
            } else {
                VStack(alignment: .trailing, spacing: 1) {
                    HStack(spacing: 4) {
                        Circle().fill(guests.isEmpty ? Palette.text3 : Palette.ok).frame(width: 6, height: 6)
                        Self.counts(people: guests.count, cameras: cameras, notice: notice)
                            .foregroundStyle(Palette.text2)
                        if notice == .degraded {
                            // Hạ độ nét chỉ là chú thích: biểu tượng cuối dòng, câu đầy đủ khi rê (Phuoc 2026-12-30).
                            Image(systemName: "dial.low")
                                .font(.system(size: 10))
                                .foregroundStyle(Palette.text3)
                                .help(Text(verbatim: ZoomReceiveFeedback.Notice.degraded.text))
                                .accessibilityLabel(Text(verbatim: ZoomReceiveFeedback.Notice.degraded.text))
                        }
                    }
                    if let name = speaker?.displayName, !name.isEmpty {
                        Text(verbatim: UIText.s("Đang nói: %@", "\(name)"))
                            .foregroundStyle(Palette.text3)
                    }
                }
                .font(Typography.caption)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(notice.map { Text(verbatim: $0.text) } ?? Text(verbatim: ""))
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// Dòng số người, số camera; có lời báo thiếu hình thì phần camera đổi thành "hiện X/Y camera" màu vàng.
    static func counts(people: Int, cameras: Int, notice: ZoomReceiveFeedback.Notice?) -> Text {
        let head = Text(verbatim: UIText.s("%@ người", "\(people)") + " · ")
        guard case .missing(let shown, let total) = notice else {
            return head + Text(verbatim: UIText.s("%@ bật camera", "\(cameras)"))
        }
        return head
            + Text(verbatim: UIText.s("hiện %@/%@ camera", "\(shown)", "\(total)")).foregroundStyle(Palette.late)
    }
}

/// Cột biểu tượng đầu hàng của ô Zoom (rộng 16): giữ mọi hàng cùng mép trái điều khiển.
struct ZoomRowIcon: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 11))
            .foregroundStyle(Palette.text3)
            .frame(width: 16)
            .accessibilityHidden(true)
    }
}

/// Khung "Nhận về" khi đã vào phòng bằng Cầu nối (TZ.8 đợt 1a): hình người đang nói nhận qua SDK, đúng Nguồn vào
/// `zoom-speaker` sẽ lên LED khi bấm F5. Chưa có hình thì hiện trạng thái phòng (đang vào, chờ quyền, lỗi).
/// Hàng Lưới, Tiêu điểm, Người nói dưới khung Sân khấu (mẫu `zoom-stage.html`, trạng thái "dot1").
/// Tiếng Zoom ra hội trường, độc lập với hình trên LED (Phuoc 2026-12-10): Theo hình, Bật, Tắt.
private struct ZoomAudioRow: View {
    /// Ô thẻ hẹp: giãn đủ hàng. Ô rộng: bề rộng tự nhiên, đứng cuối hàng Bố cục.
    var compact = true
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        @Bindable var environment = environment
        HStack(spacing: 6) {
            if !compact {
                ZoomRowIcon(systemName: environment.zoomAudioMode == .off ? "speaker.slash" : "speaker.wave.2")
            }
            SegmentedChoice(
                options: ZoomAudioMode.allCases.map {
                    .init(
                        value: $0, title: $0.title,
                        systemImage: compact ? ZoomReceiveBottomRow.audioIcons[$0] : nil)
                },
                selection: $environment.zoomAudioMode,
                accessibilityTitle: Text("Tiếng Zoom ra hội trường"),
                small: true, fills: compact
            )
            .fixedSize(horizontal: !compact, vertical: false)
            .help(Text("Tiếng người dự ra loa hội trường: theo hình Zoom trên LED, luôn bật hoặc tắt"))
            if compact {
                // Nút gạt Mờ nền nhỏ cuối hàng (Phuoc 2027-01-01 "là một nút gạt thôi").
                ZoomBackdropToggle()
            }
        }
        .frame(maxWidth: compact ? ZoomCell.width : nil).frame(height: Metrics.controlHeightSmall)
    }
}

/// Nút gạt "Mờ nền" nhỏ cuối hàng Tiếng của ô thẻ hẹp (Phuoc 2026-12-31 "Đưa nút on/off mờ nền khi bật Zoom ra ngoài
/// bảng điều khiển luôn"; 2027-01-01 "Nút Mờ nền là một nút gạt thôi"): cùng công tắc với Cài đặt › Zoom "Làm mờ, tối
/// nền khi bật Zoom" (`ShowSettings.zoomBackdrop`), gạt là đổi ngay trên LED và xem trước. Ô rộng dùng nút Mờ nền ở
/// ray (``ZoomOutputRail``).
private struct ZoomBackdropToggle: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Toggle(
            isOn: Binding(get: { environment.settings.value.zoomBackdrop }, set: { environment.setZoomBackdrop($0) })
        ) {
            Text("Làm mờ, tối nền khi bật Zoom")
        }
        .labelsHidden()
        .toggleStyle(.switch)
        .controlSize(.mini)
        .help(Text(verbatim: Self.help(keys: environment.keyLabel(.toggleZoomBackdrop))))
    }

    static func help(keys: String?) -> String {
        var text = String(localized: "Làm mờ, tối Nền và Trang chiếu dưới hình Zoom trên LED")
        if let keys {
            text += " · " + keys
        }
        return text
    }
}

/// Ray nút lên màn bên phải khung ô rộng (phương án 3, Phuoc chọn 2027-01-01, mẫu `design/zoom-cell-rail.html`). Trên
/// cùng là khối LED: nút cha LED F4 to, hai nút con "Mờ" (Mờ nền) và "Dải" cạnh nhau bên dưới (Phuoc 2027-01-01 "2 nút
/// Mờ nền và Dải là con của nút LED nên để theo kiểu parent child", "Theo kiểu con cạnh nhau mà có chữ, Mờ & Dải").
/// Hai nút con chỉ hiện trên LED khi lớp Zoom đang lên: LED tắt thì chúng mờ đi nhưng vẫn bấm được để đặt trước. Dưới
/// khối là Nhắc và Bảng đứng riêng. Chung cho hai tab. Chưa vào phòng thì Dải và Bảng mờ, không ẩn, để nút không nhảy.
private struct ZoomOutputRail: View {
    let height: CGFloat
    let inMeeting: Bool
    @Environment(AppEnvironment.self) private var environment
    @AppStorage(LiveCenterPane.storageKey) private var showsStageBoard = false
    @State private var showsRibbonStyle = false

    /// Đệm trong và khe giữa các nút trong khối LED.
    private static let groupInset: CGFloat = 3

    var body: some View {
        let inset = Self.groupInset
        let groupHeight = (height * 0.53).rounded(.down)
        let childHeight = ((groupHeight - inset * 3) * 0.42).rounded(.down)
        let ledHeight = groupHeight - inset * 3 - childHeight
        let restHeight = ((height - groupHeight - 6 - 4) / 2).rounded(.down)
        let labeled = restHeight >= 30
        let stage = environment.show?.state.stageInput ?? .off
        let backdrop = environment.settings.value.zoomBackdrop
        let ribbonLive = environment.isZoomRibbonLive
        let zoomLive = environment.isZoomSourceLive
        VStack(spacing: 4) {
            VStack(spacing: inset) {
                RailButton(
                    icon: "rectangle.inset.filled", title: "LED", isOn: zoomLive, labeled: ledHeight >= 30,
                    height: ledHeight, iconSize: 18
                ) {
                    Task { await environment.toggleZoomSource() }
                }
                .help(Text("Đưa hoặc gỡ lớp Zoom trên LED (F4)"))
                .disabled(environment.show == nil)
                HStack(spacing: inset) {
                    RailButton(
                        icon: "circle.lefthalf.filled", title: UIText.isEnglish ? "Dim" : "Mờ", isOn: backdrop,
                        labeled: childHeight >= 28, height: childHeight, blursIconWhenOn: true,
                        accessibilityTitle: String(localized: "Mờ nền")
                    ) {
                        environment.setZoomBackdrop(!backdrop)
                    }
                    .opacity(zoomLive ? 1 : 0.55)
                    .help(Text(verbatim: ZoomBackdropToggle.help(keys: environment.keyLabel(.toggleZoomBackdrop))))
                    ribbonButton(isOn: ribbonLive, height: childHeight, dimmed: !zoomLive)
                }
            }
            .padding(inset)
            .frame(height: groupHeight, alignment: .top)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radiusControl + inset)
                    .fill(Palette.bgRaised.opacity(0.45))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radiusControl + inset)
                    .strokeBorder(Palette.line, lineWidth: 1)
            )
            Color.clear.frame(height: 2)
            RailButton(
                icon: "text.below.photo", title: String(localized: "Nhắc"), isOn: stage != .off, labeled: labeled,
                height: restHeight
            ) {
                Task { await environment.cycleStageZoom() }
            }
            .help(Text(verbatim: StageInputTitles.toggle(stage) + " (⌃⌘Z)"))
            .disabled(environment.show == nil)
            RailButton(
                icon: "rectangle.leadinghalf.inset.filled", title: String(localized: "Bảng"), isOn: showsStageBoard,
                labeled: labeled, height: restHeight
            ) {
                LiveCenterPane.set(boardOpen: !showsStageBoard)
            }
            .disabled(!inMeeting)
            .opacity(inMeeting ? 1 : 0.4)
            .help(
                inMeeting
                    ? Text("Bảng Sân khấu: chọn người lên khung, đổi bố cục (⌥S)") : Text("Dùng được khi vào phòng")
            )
            .accessibilityLabel(Text("Bảng Sân khấu"))
        }
        .frame(height: height, alignment: .top)
    }

    /// Nút con "Dải": chuột phải mở kiểu dải, ghim Bảng bấm nhanh.
    private func ribbonButton(isOn: Bool, height: CGFloat, dimmed: Bool) -> some View {
        RailButton(
            icon: "rectangle.bottomthird.inset.filled", title: String(localized: "Dải"), isOn: isOn,
            labeled: height >= 28, height: height, drawsRibbon: true, accessibilityTitle: String(localized: "Dải Zoom")
        ) {
            environment.toggleZoomRibbon()
        }
        .disabled(environment.show == nil || !environment.canShowZoomRibbon)
        .opacity(environment.canShowZoomRibbon ? (dimmed ? 0.55 : 1) : 0.4)
        .help(
            Text(
                verbatim: environment.canShowZoomRibbon
                    ? String(localized: "Dải Zoom dưới màn LED (⌃⌘U). Chuột phải: kiểu dải, ghim Bảng bấm nhanh")
                    : String(localized: "Dùng được khi vào phòng"))
        )
        .contextMenu {
            Button {
                showsRibbonStyle = true
            } label: {
                Text("Kiểu Dải Zoom…")
            }
            Button {
                environment.toggleQuickPin(.zoomRibbon)
            } label: {
                Text(
                    verbatim: environment.isQuickPinned(.zoomRibbon)
                        ? String(localized: "Gỡ khỏi Bảng bấm nhanh")
                        : String(localized: "Ghim vào Bảng bấm nhanh"))
            }
            .disabled(!environment.canEditQuickBoard)
        }
        .popover(isPresented: $showsRibbonStyle, arrowEdge: .leading) {
            ZoomRibbonPanel().environment(environment)
        }
    }
}

/// Một nút của ray ô Zoom: biểu tượng trên, tên dưới. Đang bật thì nền vẫn xám, biểu tượng và chữ cam, chấm đèn xanh lá
/// nhỏ góc trên phải (Phuoc 2027-01-01 "Nút to mà màu cam cả nút thì nhìn hơi nặng", chọn kiểu A ở mẫu
/// `design/zoom-cell-rail.html`), không tô cam đặc.
private struct RailButton: View {
    let icon: String
    let title: String
    let isOn: Bool
    let labeled: Bool
    let height: CGFloat
    /// Nút Mờ nền (Phuoc 2027-01-01 "Nút mờ nền không có chấm đèn / Bấm vào thì hình tròn trên cũng blur"): không chấm
    /// đèn, bật thì biểu tượng nhoè đi như nền trên LED.
    var blursIconWhenOn = false
    /// Nút Dải (Phuoc 2027-01-01 "Dải cũng ko có chấm đèn, bấm thì tô đặc phần dải của icon"): vẽ khung màn với dải ở
    /// đáy, bật thì dải tô đặc, tắt thì chỉ nét viền; không chấm đèn.
    var drawsRibbon = false
    /// Cỡ biểu tượng; nút LED lớn hơn, màn không chân đế (Phuoc 2027-01-01 "Cho icon của Led lớn hơn, và ko có chân đế
    /// màn").
    var iconSize: CGFloat = 12
    /// Tên đầy đủ cho trợ năng khi chữ trên nút là tên ngắn ("Mờ" của Mờ nền).
    var accessibilityTitle: String?
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                if drawsRibbon {
                    RibbonGlyph(filled: isOn)
                } else {
                    Image(systemName: icon).font(.system(size: iconSize, weight: .medium))
                        .blur(radius: blursIconWhenOn && isOn ? 1.6 : 0)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: isOn)
                }
                if labeled {
                    Text(verbatim: title).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .frame(height: max(20, height))
            .background(RoundedRectangle(cornerRadius: Metrics.radiusControl).fill(background))
            .overlay(alignment: .topTrailing) {
                if isOn && !blursIconWhenOn && !drawsRibbon {
                    // Đèn trạng thái xanh lá như mọi đèn "đang lên" (Phuoc 2027-01-01 "Chấm đèn xanh lá").
                    Circle().fill(isEnabled ? Palette.ok : Palette.textDisabled)
                        .frame(width: 5, height: 5)
                        .shadow(color: Palette.ok.opacity(isEnabled ? 0.8 : 0), radius: 3)
                        .padding(4)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: Metrics.radiusControl))
        }
        .buttonStyle(.plain)  // tự đổi màu khi rê
        .onHover { isHovered = $0 }
        .accessibilityLabel(Text(verbatim: accessibilityTitle ?? title))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var foreground: Color {
        guard isEnabled else { return Palette.textDisabled }
        return isOn ? Palette.accent : (isHovered ? Palette.text : Palette.text2)
    }

    private var background: Color {
        guard isEnabled else { return Palette.bgRaised.opacity(0.5) }
        return isHovered ? Palette.bgHover : Palette.bgRaised
    }
}

/// Biểu tượng nút Dải: khung màn 16 × 12 nét 1.2, dải ở đáy ra sát viền khung (Phuoc 2027-01-01 "Icon dải cho khung dải
/// ra viền của khung led luôn"): tắt thì một vạch ngang chia khung, bật thì tô đặc cả phần dưới vạch.
private struct RibbonGlyph: View {
    let filled: Bool

    var body: some View {
        ZStack(alignment: .bottom) {
            if filled {
                UnevenRoundedRectangle(cornerRadii: .init(bottomLeading: 2, bottomTrailing: 2)).frame(height: 4.6)
            } else {
                Rectangle().frame(height: 1.2).padding(.bottom, 3.4)
            }
            RoundedRectangle(cornerRadius: 2).strokeBorder(lineWidth: 1.2)
        }
        .frame(width: 16, height: 12)
        .accessibilityHidden(true)
    }
}

/// Hàng dưới khung tab Nhận về ở ô rộng: Bố cục và Tiếng chỉ biểu tượng (tên khi rê), trạng thái phòng canh phải.
private struct ZoomReceiveBottomRow: View {
    let inMeeting: Bool
    @Environment(AppEnvironment.self) private var environment

    static let stageIcons: [ZoomMeetingController.StageMode: String] = [
        .grid: "square.grid.2x2", .spotlight: "rectangle.inset.topleft.filled", .speaker: "person.wave.2",
    ]
    static let audioIcons: [ZoomAudioMode: String] = [
        .withVideo: "speaker.wave.1", .on: "speaker.wave.3", .off: "speaker.slash",
    ]

    var body: some View {
        @Bindable var environment = environment
        let meeting = environment.zoomMeeting
        HStack(spacing: 8) {
            SegmentedChoice(
                options: ZoomMeetingController.StageMode.allCases.map {
                    .init(value: $0, title: $0.title, systemImage: Self.stageIcons[$0])
                },
                selection: Binding(get: { meeting.stageMode }, set: { meeting.setStageMode($0) }),
                accessibilityTitle: Text("Bố cục Sân khấu"),
                small: true, fills: true
            )
            .frame(width: 96)
            .disabled(meeting.status != .receiving)
            .opacity(inMeeting ? 1 : 0.4)
            SegmentedChoice(
                options: ZoomAudioMode.allCases.map {
                    .init(value: $0, title: $0.title, systemImage: Self.audioIcons[$0])
                },
                selection: $environment.zoomAudioMode,
                accessibilityTitle: Text("Tiếng Zoom ra hội trường"),
                small: true, fills: true
            )
            .frame(width: 96)
            .help(Text("Tiếng người dự ra loa hội trường: theo hình Zoom trên LED, luôn bật hoặc tắt"))
            ZoomRoomStatusLine()
        }
    }
}

/// Hàng dưới khung tab Gửi đi ở ô rộng: đèn và công tắc Gửi lên phòng, bố cục gửi (hai bố cục nhanh, Khác), rồi hai nút
/// biểu tượng Kèm nguồn vào, Mờ phông. Tình trạng gửi đã hiện trên khung (``SendPreviewStatus``), đèn có chú giải.
private struct ZoomSendBottomRow: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let send = environment.zoomSend
        HStack(spacing: 6) {
            Lamp(style: SendBridgeRow.lamp(send.state))
                .help(Text(verbatim: SendBridgeRow.statusTitle(enabled: send.isEnabled, state: send.state)))
            Toggle(isOn: Binding(get: { send.isEnabled }, set: { send.setEnabled($0) })) {
                Text("Gửi lên phòng")
            }
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .help(Text("Gửi hình này lên phòng Zoom như camera của Oneway Studio (không cần ứng dụng Zoom)"))
            SendLookChoice().frame(width: 180).padding(.leading, 4)
            SendLookMenu().frame(width: 64)
            Spacer(minLength: 0)
            SendInputsButton(iconOnly: true)
            BlurCameraButton(iconOnly: true)
        }
    }
}

private struct StageModeRow: View {
    /// Ô thẻ hẹp: giãn đủ hàng, kèm ô vuông Bảng ⌥S. Ô rộng: bề rộng tự nhiên, nút Bảng ở cột lên màn.
    var compact = true
    @Environment(AppEnvironment.self) private var environment
    @AppStorage(LiveCenterPane.storageKey) private var showsStageBoard = false

    var body: some View {
        let meeting = environment.zoomMeeting
        HStack(spacing: 6) {
            // Ô thẻ hẹp: mục chỉ biểu tượng như hàng dưới khung ô rộng (mẫu `design/zoom-cell-rail.html`), tên ở chú
            // giải và nhãn trợ năng, để ở cửa sổ 1180 không cắt chữ.
            if !compact { ZoomRowIcon(systemName: "square.grid.2x2") }
            SegmentedChoice(
                options: ZoomMeetingController.StageMode.allCases.map {
                    .init(
                        value: $0, title: $0.title,
                        systemImage: compact ? ZoomReceiveBottomRow.stageIcons[$0] : nil)
                },
                selection: Binding(get: { meeting.stageMode }, set: { meeting.setStageMode($0) }),
                accessibilityTitle: Text("Bố cục Sân khấu"),
                small: true, fills: compact
            )
            .fixedSize(horizontal: !compact, vertical: false)
            .disabled(meeting.status != .receiving)
            if compact {
                IconButton(
                    systemImage: "rectangle.leadinghalf.inset.filled", label: "Bảng Sân khấu", shortcutHint: "⌥S",
                    isOn: showsStageBoard, small: true
                ) {
                    LiveCenterPane.set(boardOpen: !showsStageBoard)
                }
            }
        }
        .frame(maxWidth: compact ? ZoomCell.width : nil).frame(height: Metrics.controlHeightSmall)
    }
}

/// Bố cục của màn hình nhắc: "Màn nhắc mặc định" (chữ trang, trang kế, ghi chú) hoặc một Cảnh đầu ra như LED (nền,
/// trang, hình Zoom, phụ đề). Đồng hồ, đếm ngược, thông báo và hình Zoom của ⌃⌘Z vẫn đè lên ở mọi bố cục.
private struct StageLookMenu: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let current = environment.stageLookID
        let looks = environment.availableLooks(for: .stage)
        let name = looks.first { $0.id == current }?.name ?? String(localized: "Mặc định")
        Menu {
            Button {
                environment.setOutputLook(.stage, lookID: StageLayout.promptLookID)
            } label: {
                if current == StageLayout.promptLookID {
                    Label("Màn nhắc mặc định", systemImage: "checkmark")
                } else {
                    Text("Màn nhắc mặc định")
                }
            }
            Divider()
            ForEach(looks, id: \.id) { look in
                Button {
                    environment.setOutputLook(.stage, lookID: look.id)
                } label: {
                    if look.id == current {
                        Label(look.name, systemImage: "checkmark")
                    } else {
                        Text(verbatim: look.name)
                    }
                }
            }
        } label: {
            Text(verbatim: name).lineLimit(1)
        }
        .menuStyle(.button)
        .buttonStyle(ControlButtonStyle(small: true))
        .fixedSize()
        .menuHover()
        .help(Text("Bố cục của màn hình nhắc"))
    }
}

/// Gửi hình gửi Zoom thẳng lên phòng qua Cầu nối (TZ.14), không cần ứng dụng Zoom hay camera ảo. Bật trước khi vào
/// phòng cũng được: vào phòng là gửi.
private struct SendBridgeRow: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let send = environment.zoomSend
        let state = send.state
        HStack(spacing: 6) {
            SendInputsButton()
            Spacer(minLength: 4)
            Lamp(style: Self.lamp(state))
            Text(verbatim: Self.statusTitle(enabled: send.isEnabled, state: state))
                .font(Typography.caption)
                .foregroundStyle(Self.statusColor(enabled: send.isEnabled, state: state))
                .lineLimit(1)
                .truncationMode(.tail)
            Toggle(
                isOn: Binding(get: { send.isEnabled }, set: { send.setEnabled($0) })
            ) {
                Text("Gửi lên phòng")
            }
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .help(Text("Gửi hình này lên phòng Zoom như camera của Oneway Studio (không cần ứng dụng Zoom)"))
        }
        .frame(maxWidth: ZoomCell.width).frame(height: 20)
        SendInputsBlockedNotice()
    }

    /// Chữ trạng thái cạnh công tắc: công tắc là ý muốn gửi, chữ là việc đang xảy ra (Phuoc 2026-12-30: "Không gửi"
    /// cạnh công tắc đang bật trông như lỗi).
    static func statusTitle(enabled: Bool, state: ZoomSendState) -> String {
        guard enabled else { return String(localized: "Tắt gửi") }
        if state == .off { return String(localized: "Bật · chờ vào phòng") }
        return state.title
    }

    static func statusColor(enabled: Bool, state: ZoomSendState) -> Color {
        guard enabled else { return Palette.text2 }
        switch state {
        case .off, .waiting: return Palette.late
        case .sending: return Palette.ok
        case .failed: return Palette.danger
        }
    }

    static func lamp(_ state: ZoomSendState) -> Lamp.Style {
        switch state {
        case .off: .idle
        case .waiting: .steady(Palette.late)
        case .sending: .breathing(Palette.ok)
        case .failed: .steady(Palette.danger)
        }
    }
}

/// Gửi đi: chọn hình gửi lên Zoom (Cửa sổ phát, camera ảo), riêng với LED. Hình gửi đi không bao giờ mang hình
/// Zoom (lõi dựng riêng, bỏ mọi nguồn vào), nên Sân khấu Zoom trên LED không quay ngược vào Zoom.
private struct SendLookRow: View {
    @Environment(AppEnvironment.self) private var environment

    static func usesCamera(_ look: OutputLook) -> Bool {
        look.regions.contains { region in
            if case .input(let id) = region.component {
                return id.isCamera && !OutputLook.isZoomPlacementRegion(region)
            }
            return false
        }
    }

    var body: some View {
        let current = environment.currentLookID(for: .broadcast)
        let looks = environment.availableLooks(for: .broadcast)
        HStack(spacing: 6) {
            // Ô thẻ hẹp (cửa sổ dưới 1700): chỉ biểu tượng, tên ở chú giải khi rê, để "Nền và chữ" không bị cắt.
            SendLookChoice(iconOnly: true)
            SendLookMenu().fixedSize()
            // "Phông camera: Mờ" (TV.6, mẫu `design/text-motion.html`): chỉ khi bố cục gửi đi có camera.
            if let look = looks.first(where: { $0.id == current }), Self.usesCamera(look) {
                BlurCameraButton()
            }
        }
        .frame(maxWidth: ZoomCell.width).frame(height: Metrics.controlHeightSmall)
        .help(Text("Hình gửi lên Zoom riêng với LED, không bao giờ có hình Zoom"))
    }
}

/// Hai bố cục gửi Zoom bấm nhanh: Nền và chữ, Chỉ nền.
private struct SendLookChoice: View {
    @Environment(AppEnvironment.self) private var environment
    var iconOnly = false

    static let icons: [UUID: String] = [
        OutputLook.fullScreenID: "doc.richtext",
        OutputLook.BuiltIn.backgroundOnly.id: "photo",
    ]

    static var quick: [SegmentedChoice<UUID>.Option] {
        [
            .init(value: OutputLook.fullScreenID, title: "Nền và chữ"),
            .init(value: OutputLook.BuiltIn.backgroundOnly.id, title: "Chỉ nền"),
        ]
    }

    private var options: [SegmentedChoice<UUID>.Option] {
        Self.quick.map { .init(value: $0.value, title: $0.title, systemImage: iconOnly ? Self.icons[$0.value] : nil) }
    }

    var body: some View {
        let current = environment.currentLookID(for: .broadcast)
        SegmentedChoice(
            options: options,
            selection: Binding(
                get: { current },
                set: { environment.setOutputLook(.broadcast, lookID: $0) }),
            accessibilityTitle: Text("Hình gửi lên Zoom"),
            small: true, fills: true
        )
    }
}

/// Nút "Khác": chọn bố cục gửi Zoom ngoài hai bố cục bấm nhanh.
private struct SendLookMenu: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let current = environment.currentLookID(for: .broadcast)
        let looks = environment.availableLooks(for: .broadcast)
        let isQuick = SendLookChoice.quick.contains { $0.value == current }
        let hasCamera = !environment.captureSources.list.cameras.isEmpty
        let otherName = isQuick ? nil : looks.first { $0.id == current }?.name
        Menu {
            ForEach(looks, id: \.id) { look in
                Button {
                    environment.setOutputLook(.broadcast, lookID: look.id)
                } label: {
                    if look.id == current {
                        Label(look.name, systemImage: "checkmark")
                    } else {
                        Text(verbatim: look.name)
                    }
                }
                // Bố cục có camera mờ khi máy chưa có camera nào (TV.2 PR 2).
                .disabled(!hasCamera && SendLookRow.usesCamera(look))
            }
            if !hasCamera {
                Text("Chưa có camera. Thêm ở khung Media › Nguồn vào")
            }
        } label: {
            Text(verbatim: otherName ?? String(localized: "Khác")).lineLimit(1).frame(maxWidth: .infinity)
        }
        .menuStyle(.button)
        .buttonStyle(ControlButtonStyle(kind: otherName == nil ? .standard : .primary, small: true))
        .menuHover()
        .help(Text("Chọn bố cục khác cho hình gửi lên Zoom"))
    }
}

/// TZ.19 (mẫu `design/send-inputs.html`, trạng thái 3): hình Zoom không quay vòng lại Zoom.
private struct SendInputsBlockedNotice: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if environment.settings.value.broadcastSendInputs && environment.zoomLayerInputBlockedOnBroadcast {
            Label {
                Text("Không gửi lại hình Zoom, Zoom thấy trang chiếu").lineLimit(1)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
            }
            .font(Typography.caption)
            .foregroundStyle(Palette.late)
            .frame(maxWidth: ZoomCell.width, alignment: .leading)
        }
    }
}

private struct ZoomMeetingFrame: View {
    /// Nhãn "N người · người nói" trên hình: chỉ ô thẻ hẹp (không có dòng trạng thái phòng).
    var showsLabel = true
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let meeting = environment.zoomMeeting
        let stage = environment.zoomStage
        ZStack {
            // Nền đen như khung Gửi đi: hai tab cùng một khung, thấy rõ mép (Phuoc 2026-12-31).
            Color.black
            ZoomLiveView { stage.latestSurface() }
                .contentShape(Rectangle())
                .onTapGesture { LiveCenterPane.set(boardOpen: true) }
                .help(Text("Bấm để mở Bảng Zoom (⌥S)"))
            if meeting.status != .receiving || meeting.speakerID == nil {
                Text(verbatim: ZoomStatusText.detail(meeting.status, breakout: meeting.breakout))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text2)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(8)
                    .allowsHitTesting(false)
            }
            if showsLabel, meeting.status == .receiving, let name = speakerName(meeting) {
                VStack {
                    Spacer()
                    HStack {
                        Text(verbatim: UIText.s("%@ người · %@", "\(meeting.guests.count)", "\(name)"))
                            .font(Typography.small).foregroundStyle(.white).lineLimit(1)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 3).fill(.black.opacity(0.66)))
                        Spacer()
                    }
                }
                .padding(6)
                .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
    }

    private func speakerName(_ meeting: ZoomMeetingController) -> String? {
        meeting.speakerID.flatMap { meeting.roster[$0]?.displayName }
    }
}

/// Khung "Nhận về": ảnh cửa sổ Zoom đang bắt, làm mới mỗi giây khi đang hiện (ảnh nhỏ 480 điểm, không mở thêm luồng
/// bắt hình). Chưa có quyền Ghi màn hình hoặc chưa chọn cửa sổ thì hiện nút mở bảng cài nguồn Zoom.
private struct ZoomReceiveFrame: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let zoom = environment.zoomSource
        ZStack {
            // Nền đen như khung Gửi đi: hai tab cùng một khung, thấy rõ mép (Phuoc 2026-12-31).
            Color.black
            if zoom.isReady {
                ZoomLiveView { zoom.latestSurface() }
            } else {
                VStack(spacing: 6) {
                    Text(verbatim: zoom.detail(isLive: false))
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    if !zoom.isReady {
                        Button {
                            Task {
                                await zoom.refreshPermission(userInitiated: true)
                                zoom.isPresentingSetup = true
                            }
                        } label: {
                            Text(
                                verbatim: needsPermission
                                    ? String(localized: "Cấp quyền…") : String(localized: "Chọn cửa sổ Zoom…"))
                        }
                        .buttonStyle(ControlButtonStyle(small: true))
                    }
                }
                .padding(8)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
    }

    private var needsPermission: Bool {
        switch environment.zoomSource.phase {
        case .needsPermission, .denied: return true
        default: return false
        }
    }
}

/// Công tắc hai nấc nhỏ ở dòng tiêu đề ô.
private struct SegmentPair: View {
    let left: String
    let right: String
    @Binding var isRight: Bool
    /// Ô rộng: bề ngang cố định (cột nút), cao 24 như nút nhỏ, hai nửa bằng nhau.
    var fixedWidth: CGFloat?
    /// Tên đầy đủ từng nửa cho trình đọc màn hình và chú giải, khi chữ hiện là mũi tên.
    var leftName: String?
    var rightName: String?

    var body: some View {
        HStack(spacing: 0) {
            segment(left, name: leftName, selected: !isRight) { isRight = false }
            Rectangle().fill(Palette.lineStrong).frame(width: 1)
            segment(right, name: rightName, selected: isRight) { isRight = true }
        }
        .frame(width: fixedWidth, height: fixedWidth == nil ? 20 : Metrics.controlHeightSmall)
        .background(Palette.bgRaised)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.bgRaised))
        .fixedSize()
    }

    private func segment(_ title: String, name: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(Typography.caption)
                .foregroundStyle(selected ? Palette.text : Palette.text3)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, fixedWidth == nil ? 7 : 4)
                .frame(maxWidth: fixedWidth == nil ? nil : .infinity, maxHeight: .infinity)
                .background(selected ? Palette.bgPressed : Color.clear)
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .accessibilityLabel(Text(verbatim: name ?? title))
        .help(Text(verbatim: name ?? ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Thẻ (cửa sổ hẹp)

/// Ô đầu khi cửa sổ hẹp hơn 1700: ba thẻ Phiên dịch, Màn nhắc, Zoom; nhớ thẻ đang mở, đèn trạng thái trên thẻ.
private struct BandTabs: View {
    enum Tab: String, CaseIterable {
        case interpretation
        /// Thẻ "Đèn" (TL.5 PR 4): chỉ có khi mảng Đèn bật.
        case lighting
        case stage
        case zoom

        var title: String {
            switch self {
            case .interpretation: String(localized: "Phiên dịch")
            case .lighting: String(localized: "Đèn")
            case .stage: String(localized: "Màn nhắc")
            case .zoom: "Zoom"
            }
        }

        /// Biểu tượng thay chữ khi ô hẹp (mẫu "cắt chữ cửa sổ hẹp" phương án 1A, Phuoc chọn 2026-12-30).
        var symbol: String {
            switch self {
            case .interpretation: "captions.bubble"
            case .lighting: "lightbulb"
            case .stage: "display"
            case .zoom: "video"
            }
        }
    }

    /// Dưới bề rộng này tab không chọn chỉ còn biểu tượng kèm đèn nhỏ, tab đang chọn giữ đủ chữ (1A, như tab Thư viện).
    nonisolated static let narrowWidth: CGFloat = 260

    @State private var isNarrow = false
    @AppStorage("live.bandTab") private var tabRaw = Tab.interpretation.rawValue
    @Environment(AppEnvironment.self) private var environment
    @Environment(InterpretationController.self) private var interpretation

    var body: some View {
        let tabs = Tab.allCases.filter { $0 != .lighting || environment.lighting.isEnabled }
        let tab = Tab(rawValue: tabRaw).flatMap { tabs.contains($0) ? $0 : nil } ?? .interpretation
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                BandFoldButton().padding(.leading, 8)
                ForEach(tabs, id: \.self) { item in
                    let selected = item == tab
                    let iconOnly = isNarrow && !selected
                    Button {
                        tabRaw = item.rawValue
                    } label: {
                        Group {
                            if iconOnly {
                                Image(systemName: item.symbol)
                                    .font(.system(size: 12, weight: .medium))
                                    .overlay(alignment: .topTrailing) {
                                        Lamp(style: lamp(for: item)).offset(x: 7, y: -4)
                                    }
                            } else {
                                HStack(spacing: 5) {
                                    Lamp(style: lamp(for: item))
                                    // In hoa như tên khối (Phuoc 2026-12-31 "tab phiên dịch ... cũng cho nó in hoa").
                                    Text(verbatim: item.title).font(.system(size: 11, weight: .bold)).tracking(0.6)
                                        .textCase(.uppercase).lineLimit(1)
                                }
                            }
                        }
                        .foregroundStyle(selected ? Palette.text : Palette.text2)
                        .frame(maxWidth: iconOnly ? 34 : .infinity)
                        .frame(height: 30)
                        .tabIndicatorAnchor(item)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.hoverPlain)
                    .help(Text(verbatim: item.title))
                    .accessibilityLabel(Text(verbatim: item.title))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: Bool.self) { proxy in
                proxy.size.width < Self.narrowWidth
            } action: { narrow in
                isNarrow = narrow
            }
            // Vạch cam trượt giữa các tab như tab Thư viện và Media (Phuoc duyệt mẫu `design/khong-vien/` 2026-12-30).
            .slidingTabIndicator(selected: tab, color: Palette.accent, inset: 8)
            Hairline()
            Group {
                switch tab {
                case .interpretation:
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            InterpretationCompactBlock(showsTitle: false)
                            AudienceMessagesBlock()
                        }
                        .padding(12)
                    }
                    .scrollIndicators(.never)
                case .lighting:
                    ScrollView { LightingLiveBlock().padding(12) }.scrollIndicators(.never)
                case .stage:
                    GeometryReader { proxy in
                        ScrollView {
                            StageCell(showsTitle: false, availableHeight: proxy.size.height - 24).padding(12)
                        }
                        .scrollIndicators(.never)
                    }
                case .zoom:
                    GeometryReader { proxy in
                        ScrollView {
                            ZoomCell(compact: true, availableHeight: proxy.size.height - 24).padding(12)
                                .environment(\.choiceIndicator, .plate)
                        }
                        .scrollIndicators(.never)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // Nội dung thẻ lỡ rộng hơn ô cũng không vẽ lấn ra ngoài mép cửa sổ (Phuoc 2026-12-28).
            .clipped()
            .environment(\.bandFold, nil)
        }
    }

    private func lamp(for tab: Tab) -> Lamp.Style {
        switch tab {
        case .interpretation:
            if interpretation.status == InterpretationController.restingStatus { return .steady(Palette.late) }
            return interpretation.isRunning ? .breathing(Palette.ok) : .off
        case .lighting:
            return LightingLiveText.route(environment.lighting.session?.link).lamp
        case .stage:
            // Như đèn của ô Màn hình nhắc: xanh lá thở khi màn nhắc đang gắn (Phuoc 2026-12-31 "đang online thì để màu
            // xanh lá thay vì màu cam"); trước đây đèn cam theo đếm ngược.
            return environment.outputs.attached[.stage] != nil ? .breathing(Palette.ok) : .idle
        case .zoom:
            if case .lost = environment.zoomSource.phase { return .steady(Palette.late) }
            return environment.zoomSource.isReady ? .steady(Palette.ok) : .off
        }
    }
}

/// Nút nhanh "Phông camera: Mờ" ở hàng Gửi đi của ô Zoom (TV.6): làm mờ phông camera trên hình gửi Zoom cho buổi này,
/// LED giữ nguyên. Camera chưa cho phép tách nền thì nút mờ và chỉ chỗ bật.
private struct BlurCameraButton: View {
    /// Ô rộng: luôn hiện, rộng đúng cột nút; bố cục gửi đi không có camera thì mờ (không ẩn, để hàng không xô lệch).
    var fills = false
    /// Ô rộng phương án 3: nút vuông chỉ biểu tượng ở cuối hàng dưới khung tab Gửi đi.
    var iconOnly = false
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let on = environment.broadcastBlurCamera
        let canCut = environment.captureSources.list.cameras.contains { $0.matteMode == .person }
        let current = environment.currentLookID(for: .broadcast)
        let look = environment.availableLooks(for: .broadcast).first { $0.id == current }
        let lookHasCamera = look.map(SendLookRow.usesCamera) ?? false
        let usable = !(fills || iconOnly) || lookHasCamera
        Group {
            if iconOnly {
                RailButton(
                    icon: "person.and.background.dotted", title: String(localized: "Mờ phông"), isOn: on && usable,
                    labeled: false, height: Metrics.controlHeightSmall
                ) {
                    environment.toggleBroadcastBlurCamera()
                }
                .frame(width: 30)
            } else {
                Button {
                    environment.toggleBroadcastBlurCamera()
                } label: {
                    Text("Mờ phông").lineLimit(1).frame(maxWidth: fills ? .infinity : nil)
                }
                .buttonStyle(ControlButtonStyle(kind: on && usable ? .primary : .standard, small: true))
                .fixedSize(horizontal: !fills, vertical: true)
            }
        }
        .disabled((!canCut && !on) || !usable)
        .opacity(usable ? 1 : 0.4)
        .accessibilityAddTraits(on ? .isSelected : [])
        .help(
            Text(
                verbatim: canCut
                    ? String(
                        localized: "Làm mờ phông camera trên hình gửi Zoom (LED giữ nguyên). ⌘K \"Mờ phông camera\"")
                    : String(localized: "Cho phép tách nền ở khung Media › Nguồn vào › chuột phải camera › Thiết lập")))
    }
}

/// Lớp phủ trạng thái gửi trên khung xem trước của tab Gửi đi (Phuoc 2026-12-30, mẫu `design/send-status.html`
/// phương án A). Khung vẫn hiện hình sẽ gửi để soạn trước giờ nhóm; chưa gửi thì phủ tối kèm lý do, chờ Zoom thì thêm
/// nhãn vàng "SẮP GỬI", đang gửi thì huy hiệu đỏ "ĐANG GỬI" và viền đỏ như đèn ON AIR.
private struct SendPreviewStatus: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let send = environment.zoomSend
        let state = send.isEnabled ? send.state : .off
        switch state {
        case .sending:
            RoundedRectangle(cornerRadius: Metrics.radius)
                .strokeBorder(Palette.dangerFill, lineWidth: 2)
                .overlay(alignment: .topLeading) {
                    badge(Text("ĐANG GỬI"), fill: Palette.dangerFill, text: .white).padding(6)
                }
                .allowsHitTesting(false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Đang gửi lên Zoom"))
        case .off, .waiting, .failed:
            let reason = Self.reason(enabled: send.isEnabled, state: state)
            ZStack {
                RoundedRectangle(cornerRadius: Metrics.radius).fill(Color.black.opacity(0.62))
                VStack(spacing: 3) {
                    Text(verbatim: reason.title).font(Typography.controlStrong).foregroundStyle(Palette.text)
                    Text(verbatim: reason.detail).font(Typography.caption).foregroundStyle(Palette.text2)
                        .multilineTextAlignment(.center)
                }
                .padding(10)
            }
            .overlay(alignment: .topLeading) {
                if state == .waiting {
                    badge(Text("SẮP GỬI"), fill: Palette.late.opacity(0.18), text: Palette.late).padding(6)
                }
            }
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
        }
    }

    static func reason(enabled: Bool, state: ZoomSendState) -> (title: String, detail: String) {
        guard enabled else {
            return (
                String(localized: "Đang tắt gửi lên Zoom"),
                String(localized: "Bật công tắc bên dưới để gửi")
            )
        }
        switch state {
        case .waiting:
            return (
                String(localized: "Sắp gửi"),
                String(localized: "Zoom chưa nhận camera của Oneway Studio")
            )
        case .failed:
            return (
                String(localized: "Gửi hình lỗi"),
                String(localized: "Hình chưa lên Zoom, LED vẫn chạy bình thường")
            )
        case .off, .sending:
            return (
                String(localized: "Chưa gửi lên Zoom"),
                String(localized: "Chưa vào phòng. Vào phòng là tự gửi")
            )
        }
    }

    private func badge(_ label: Text, fill: Color, text: Color) -> some View {
        label
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(text)
            .padding(.horizontal, 6).frame(height: 16)
            .background(RoundedRectangle(cornerRadius: 4).fill(fill))
    }
}

/// "Kèm nguồn vào" (trước 2026-12-30 tên "Nguồn vào LED"; TZ.19, mẫu `design/send-inputs.html` phương án A): bật thì nguồn đang ở lớp Zoom của LED (chụp
/// cửa sổ, màn hình, camera) lên cả hình gửi Zoom; hình Zoom và cửa sổ phần mềm họp luôn bị chặn ở lõi.
private struct SendInputsButton: View {
    var fills = false
    /// Ô rộng phương án 3: nút vuông chỉ biểu tượng, sáng cam khi bật; bị chặn vì đang có hình Zoom thì chấm vàng.
    var iconOnly = false
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let on = environment.settings.value.broadcastSendInputs
        if iconOnly {
            let blocked = on && environment.zoomLayerInputBlockedOnBroadcast
            RailButton(
                icon: "plus.rectangle.on.rectangle", title: String(localized: "Kèm nguồn vào"), isOn: on,
                labeled: false,
                height: Metrics.controlHeightSmall
            ) {
                environment.setBroadcastSendInputs(!on)
            }
            .frame(width: 30)
            .overlay(alignment: .topTrailing) {
                if blocked {
                    Circle().fill(Palette.late).frame(width: 6, height: 6).padding(3).allowsHitTesting(false)
                }
            }
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityLabel(Text("Gửi cả nguồn vào lên Zoom"))
            .help(
                Text(
                    verbatim: blocked
                        ? String(localized: "Không gửi lại hình Zoom, Zoom thấy trang chiếu")
                        : String(
                            localized:
                                "Gửi cả nguồn vào lên Zoom: cửa sổ, màn hình, camera đang trên LED cũng lên Zoom. Hình Zoom không bao giờ gửi lại. ⌘K \"Gửi cả nguồn vào\""
                        )))
        } else {
            textButton(on: on)
        }
    }

    private func textButton(on: Bool) -> some View {
        Button {
            environment.setBroadcastSendInputs(!on)
        } label: {
            HStack(spacing: 5) {
                Circle().fill(on ? Palette.accent : Palette.textDisabled).frame(width: 6, height: 6)
                Text("Kèm nguồn vào").lineLimit(1)
                if on {
                    Text("Bật").font(Typography.caption).foregroundStyle(Palette.text2)
                }
            }
            .frame(maxWidth: fills ? .infinity : nil)
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .overlay(alignment: .leading) {
            if on {
                // Vạch cam bên trái như mẫu: thấy ngay đang bật mà nút không đổi cỡ.
                Rectangle().fill(Palette.accent).frame(width: 3).padding(.vertical, 1)
            }
        }
        .fixedSize(horizontal: !fills, vertical: true)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityLabel(Text("Gửi cả nguồn vào lên Zoom"))
        .help(
            Text(
                verbatim:
                    "Gửi cả nguồn vào lên Zoom: cửa sổ, màn hình, camera đang trên LED cũng lên Zoom. Hình Zoom không bao giờ gửi lại. ⌘K \"Gửi cả nguồn vào\""
            ))
    }
}
