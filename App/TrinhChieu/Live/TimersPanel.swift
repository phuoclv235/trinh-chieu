import AppKit
import CoreModel
import SwiftUI

/// Tên của bốn khe Đồng hồ ("Giảng", "Làm chứng"…), lưu ở máy này, không vào tệp buổi nhóm.
enum TimerNames {
    static func key(_ slot: Int) -> String { "timers.name.\(slot)" }

    static func name(_ slot: Int) -> String {
        UserDefaults.standard.string(forKey: key(slot)) ?? ""
    }

    /// "Đồng hồ 1 · Giảng", hoặc "Đồng hồ 1" khi chưa đặt tên.
    static func title(_ slot: Int) -> String {
        let name = name(slot)
        return name.isEmpty ? UIText.s("Đồng hồ %@", "\(slot)") : UIText.s("Đồng hồ %@ · %@", "\(slot)", "\(name)")
    }
}

/// Bảng Đồng hồ đang mở hay không (chỉ trong phiên chạy; bảng không tự mở lại khi khởi động). Đổi giá trị là mở hay đóng
/// bảng nổi dưới nút Đồng hồ (`FloatingPanelAnchor`); bảng đã kéo ra thành cửa sổ vẫn tính là đang mở.
@MainActor @Observable
final class TimersPanelState {
    static let shared = TimersPanelState()
    var isShown = false
}

/// Nút "Đồng hồ" trên thanh công cụ (TD.5 PR 2): mở, đóng bảng Đồng hồ. Đèn nhỏ sáng khi có khe đang chạy.
/// Lịch sử: 20/12 tấm thả dưới nút che dải màn hình nên đổi thành cửa sổ nổi (mẫu `design/timers-dock.html`, B); Phuoc
/// 2026-12-30 "Bảng nổi cho đồng hồ đếm ngược luôn", chọn A của mẫu `design/timers-popover.html`: bảng nổi neo ngay dưới
/// nút như bảng Kiểm tra, giữ mở khi làm việc; cần thấy ô Zoom, Màn nhắc thì kéo đầu bảng ra, bảng thành cửa sổ nổi.
struct TimersButton: View {
    @Environment(AppEnvironment.self) private var environment
    @Bindable private var panel = TimersPanelState.shared

    var body: some View {
        let running = environment.show?.state.timers.values.contains(where: \.isRunning) ?? false
        // TB.5: khối đếm ngược đang trên LED thì đèn cam đất (mẫu `design/countdown-led.html`).
        let onLED = environment.ledCountdownSlot != nil
        let environment = environment
        IconButton(systemImage: "stopwatch", label: "Đồng hồ", isOn: panel.isShown) {
            panel.isShown.toggle()
        }
        .overlay(alignment: .topTrailing) {
            if onLED {
                Lamp(style: .steady(Palette.accent))
                    .offset(x: -3, y: 3)
                    .allowsHitTesting(false)
                    .help(Text("Đếm ngược đang trên LED"))
            } else if running {
                Lamp(style: .steady(Palette.ok))
                    .offset(x: -3, y: 3)
                    .allowsHitTesting(false)
            }
        }
        .background(
            FloatingPanelAnchor(isPresented: $panel.isShown) {
                TimersPanel(close: { TimersPanelState.shared.isShown = false })
                    .environment(environment)
            }
        )
        .help(
            Text(
                verbatim: panel.isShown
                    ? String(localized: "Đóng bảng Đồng hồ")
                    : String(localized: "Mở bảng Đồng hồ (kéo bảng ra để thành cửa sổ riêng)"))
        )
        .disabled(environment.show == nil)
        // Đóng chương trình thì đóng bảng (nút bị tắt, không còn gì để đếm).
        .onChange(of: environment.show == nil) { _, closed in
            if closed { panel.isShown = false }
        }
    }
}

/// Nội dung bảng Đồng hồ: đầu bảng (tên, gợi ý kéo, ×), bốn khe một hàng (tên, giá trị, Chạy hoặc Dừng, Đặt lại, LED,
/// Kiểu); hàng đặt nhanh cho khe đang chọn.
struct TimersPanel: View {
    /// Bề rộng bảng.
    static let width: CGFloat = 380
    /// Đóng bảng (nút ×, Esc).
    var close: () -> Void = {}
    @Environment(AppEnvironment.self) private var environment
    @State private var selected = AppEnvironment.selectedTimerSlot
    /// Khe đang mở bảng Kiểu đếm ngược.
    @State private var styling: Int?
    @State private var renaming: Int?
    /// Khe đang rê chuột: dòng sáng lên như mọi nút (Phuoc 2026-12-31).
    @State private var hoveredSlot: Int?
    @State private var draftName = ""
    @FocusState private var nameFocused: Bool

    /// Phút của các nút đặt nhanh.
    static let quickMinutes = [5, 10, 15, 30, 45]
    /// Đếm ngược còn dưới mức này thì chữ vàng.
    static let warnBelow: Double = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Hairline()
            Text("Bấm tên để đổi tên")
                .font(Typography.small)
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .padding(.bottom, 2)
            TimelineView(DiagnosticSwitches.periodic(by: 1)) { context in
                VStack(spacing: 0) {
                    ForEach(Array(TimerState.slots), id: \.self) { slot in
                        row(slot: slot, now: context.date)
                    }
                }
            }
            .padding(.horizontal, 6)
            quickRow
        }
        .frame(width: Self.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(Palette.bgOverlay)
        .onChange(of: selected) { _, slot in AppEnvironment.selectedTimerSlot = slot }
        // Bấm tên khe: bảng lấy phím và đặt con trỏ vào ô tên ngay, gõ được liền (Mac Studio 31/12: phải bấm thêm lần
        // nữa); xong (Enter, Esc) thì trả phím về cửa sổ chính cho Space, mũi tên.
        .onChange(of: renaming) { _, slot in
            if slot != nil {
                FloatingPanelWindow.beginTyping()
            } else {
                nameFocused = false
                FloatingPanelWindow.endTyping()
            }
        }
        // Esc đóng bảng khi bảng đang nhận phím. Bảng chỉ nhận phím khi gõ chữ (`FloatingPanelAnchor`, để Space, mũi tên
        // vẫn điều khiển trình chiếu sau khi bấm bảng); đang đổi tên thì Esc chỉ huỷ đổi tên.
        .background {
            if renaming == nil {
                Button("Đóng", action: close)
                    .keyboardShortcut(.cancelAction)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
    }

    /// Đầu bảng như mẫu `design/timers-popover.html`: tên, gợi ý kéo để tách, nút ×.
    private var header: some View {
        HStack(spacing: 8) {
            // Cả vùng tên và gợi ý là chỗ nắm để kéo bảng ra (`FloatingPanelDragArea` phủ lên, nhận cú bấm trước chữ).
            HStack(spacing: 8) {
                Text("Đồng hồ")
                    .font(Typography.controlStrong)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Label {
                    Text("Kéo để tách")
                } icon: {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                }
                .labelStyle(.titleAndIcon)
                .font(Typography.small)
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
            }
            .frame(maxHeight: .infinity)
            .overlay(FloatingPanelDragArea())
            .help(Text("Kéo bảng ra khỏi nút để thành cửa sổ nổi riêng, không che dải màn hình"))
            IconButton(systemImage: "xmark", label: "Đóng", small: true, action: close)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .frame(height: 34)
    }

    // MARK: - Một khe

    private func row(slot: Int, now: Date) -> some View {
        let timer = environment.show?.state.timers[slot]
        let status = Self.status(timer, now: now)
        return HStack(spacing: 4) {
            Lamp(style: status.lamp)
                .padding(.trailing, 2)
            VStack(alignment: .leading, spacing: 1) {
                nameView(slot)
                Text(verbatim: status.detail)
                    .font(Typography.small)
                    .foregroundStyle(Palette.text3)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: status.value)
                .font(.system(size: 20, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(status.valueColor)
                .padding(.trailing, 2)
            if let timer {
                IconButton(
                    systemImage: timer.isRunning ? "pause.fill" : "play.fill", label: timer.isRunning ? "Dừng" : "Chạy",
                    small: true
                ) {
                    environment.send(timer.isRunning ? .pauseTimer(slot) : .startTimer(slot))
                }
                IconButton(systemImage: "arrow.counterclockwise", label: "Đặt lại", small: true) {
                    environment.send(.resetTimer(slot))
                }
                ledButton(slot)
                IconButton(systemImage: "gearshape", label: "Kiểu đếm ngược", small: true) {
                    selected = slot
                    styling = slot
                }
                .popover(
                    isPresented: Binding(
                        get: { styling == slot },
                        set: { if !$0, styling == slot { styling = nil } }),
                    arrowEdge: .trailing
                ) {
                    CountdownStylePanel(slot: slot)
                        .environment(environment)
                }
            } else {
                // Khe chưa đặt: bấm để chọn, rồi đặt bằng hàng đặt nhanh bên dưới.
                IconButton(systemImage: "play.fill", label: "Chọn để đặt nhanh", small: true) {
                    selected = slot
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .fill(selected == slot ? Palette.bgHover : (hoveredSlot == slot ? Palette.hoverLift : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hoveredSlot = $0 ? slot : (hoveredSlot == slot ? nil : hoveredSlot) }
        .onTapGesture { selected = slot }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: TimerNames.title(slot)))
    }

    /// Nút "LED" (TB.5, mẫu `.btn.live`; gọn lại theo `design/timers-dock.html`): nền cam nhạt, cam đất đặc khi khối
    /// của khe này đang trên LED. Bấm lại để gỡ.
    private func ledButton(_ slot: Int) -> some View {
        let isOn = environment.ledCountdownSlot == slot
        return Button {
            selected = slot
            environment.setLedCountdown(slot: isOn ? nil : slot)
        } label: {
            Text(verbatim: "LED")
                .font(Typography.controlStrong)
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(isOn ? Palette.onAccent : Palette.accent)
                .padding(.horizontal, 6)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: Metrics.radius).fill(isOn ? Palette.accent : Palette.accentSoft)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .help(
            Text(
                verbatim: isOn
                    ? String(localized: "Đang trên LED; bấm để gỡ (⌃⌘D)")
                    : UIText.s("Đưa đếm ngược của %@ lên LED (⌃⌘D)", "\(TimerNames.title(slot))"))
        )
        .accessibilityLabel(
            Text(verbatim: isOn ? String(localized: "Gỡ đếm ngược khỏi LED") : String(localized: "Lên LED"))
        )
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .contextMenu {
            // TB.5 PR 3: ô "Đếm ngược LED" trên Bảng bấm nhanh (bấm là lên, bấm lại là gỡ).
            let target = QuickTarget.ledCountdown(slot: slot)
            Button {
                environment.toggleQuickPin(target)
            } label: {
                Text(
                    verbatim: environment.isQuickPinned(target)
                        ? String(localized: "Gỡ khỏi Bảng bấm nhanh") : String(localized: "Ghim vào Bảng bấm nhanh"))
            }
            .disabled(!environment.canEditQuickBoard)
        }
    }

    @ViewBuilder private func nameView(_ slot: Int) -> some View {
        if renaming == slot {
            TextField(text: $draftName) { Text("Tên đồng hồ") }
                .textFieldStyle(.roundedBorder)
                .font(Typography.controlStrong)
                .frame(maxWidth: 160)
                .focused($nameFocused)
                // Đặt con trỏ sau khi ô đã có trong cây và bảng đã thành cửa sổ nhận phím (Mac Studio 31/12: đặt ngay
                // lúc bấm thì ô chưa có, bảng đã nhận phím mà gõ vẫn không vào).
                .onAppear {
                    FloatingPanelWindow.beginTyping()
                    DispatchQueue.main.async { nameFocused = true }
                }
                .onSubmit { commitName(slot) }
                .onExitCommand { renaming = nil }
        } else {
            let name = TimerNames.name(slot)
            Text(verbatim: name.isEmpty ? "\(slot)" : "\(slot) · \(name)")
                .font(Typography.controlStrong)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .onTapGesture {
                    selected = slot
                    draftName = name
                    renaming = slot
                }
                .help(Text("Bấm để đổi tên"))
        }
    }

    private func commitName(_ slot: Int) {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(name.isEmpty ? nil : String(name.prefix(24)), forKey: TimerNames.key(slot))
        renaming = nil
    }

    // MARK: - Đặt nhanh

    /// Một hàng khi cột đủ rộng, hai hàng khi cột hẹp.
    private var quickRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                quickSlotLabel
                minuteChips
                otherChips
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    quickSlotLabel
                    minuteChips
                }
                HStack(spacing: 4) { otherChips }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: UIText.s("Đặt nhanh Đồng hồ %@", "\(selected)")))
    }

    private var quickSlotLabel: some View {
        Text(verbatim: "\(selected)")
            .font(Typography.numberSmall)
            .foregroundStyle(Palette.text3)
            .frame(minWidth: 10)
            .help(Text(verbatim: UIText.s("Đặt nhanh Đồng hồ %@", "\(selected)")))
    }

    @ViewBuilder private var minuteChips: some View {
        ForEach(Self.quickMinutes, id: \.self) { minutes in
            chip("\(minutes)′") {
                environment.send(.setTimer(selected, .countdown(duration: Double(minutes * 60))))
            }
        }
    }

    @ViewBuilder private var otherChips: some View {
        chip(String(localized: "Tới giờ…")) { askTargetTime() }
        chip(String(localized: "Đếm lên")) { environment.send(.setTimer(selected, .countUp)) }
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(Typography.caption)
                .foregroundStyle(Palette.text2)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 7)
                .frame(height: 22)
                .background(Capsule().fill(Palette.bgRaised))
                .contentShape(Capsule())
        }
        .buttonStyle(.hoverPlain)
    }

    /// "Tới giờ…": gõ giờ trong ngày, ví dụ 10:30.
    private func askTargetTime() {
        let slot = selected
        let alert = NSAlert()
        alert.messageText = String(localized: "Đếm ngược tới giờ")
        alert.informativeText = String(
            localized: "Gõ giờ và phút trong ngày, ví dụ 10:30. Giờ đã qua thì đếm âm (quá giờ).")
        alert.addButton(withTitle: String(localized: "Đặt"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        // Điền sẵn mốc 15 phút kế tiếp và bôi đen: bấm Đặt ngay cũng có giờ (Mac Studio 31/12: ô trống chỉ có chữ mờ
        // "10:30" nên bấm Đặt không ăn), gõ đè là thay.
        let field = NSTextField(string: Self.suggestedTime(after: Date()))
        field.placeholderString = "10:30"
        field.frame = NSRect(x: 0, y: 0, width: 160, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        DispatchQueue.main.async { field.selectText(nil) }
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let time = Self.clockTime(field.stringValue) else {
            NSSound.beep()
            return
        }
        environment.send(.setTimer(slot, .countdownTo(hour: time.hour, minute: time.minute)))
    }

    /// Mốc tròn 15 phút kế tiếp sau `date` (giờ máy), dạng "10:45"; gần nửa đêm thì quay về "00:00".
    static func suggestedTime(after date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let total = ((parts.hour ?? 0) * 60 + (parts.minute ?? 0)) / 15 * 15 + 15
        let wrapped = total % (24 * 60)
        return String(format: "%02ld:%02ld", wrapped / 60, wrapped % 60)
    }

    /// "10:30", "10.30", "9h30" thành giờ và phút; sai dạng thì `nil`.
    static func clockTime(_ text: String) -> (hour: Int, minute: Int)? {
        let parts = text.trimmingCharacters(in: .whitespaces).lowercased()
            .split(whereSeparator: { $0 == ":" || $0 == "." || $0 == "h" }).map(String.init)
        guard (1...2).contains(parts.count), let hour = Int(parts[0]), (0..<24).contains(hour) else { return nil }
        let minute = parts.count == 2 ? Int(parts[1]) : 0
        guard let minute, (0..<60).contains(minute) else { return nil }
        return (hour, minute)
    }

    // MARK: - Trạng thái một khe

    struct Status: Equatable {
        var value: String
        var detail: String
        var lamp: Lamp.Style
        var valueColor: Color
    }

    static func status(_ timer: TimerState?, now: Date) -> Status {
        guard let timer else {
            return Status(value: "--:--", detail: String(localized: "chưa đặt"), lamp: .idle, valueColor: Palette.text3)
        }
        let value = timer.value(at: now)
        let text = DynamicText.duration(value, roundingUp: timer.countsDown)
        var detail: String
        switch timer.setup {
        case .countdown(let duration):
            detail = UIText.s("đếm ngược %@", "\(DynamicText.duration(duration, roundingUp: true))")
        case .countdownTo(let hour, let minute):
            detail = String(format: "tới %02ld:%02ld", hour, minute)
        case .countUp:
            detail = String(localized: "đếm lên")
        }
        if !timer.isRunning {
            detail += String(localized: " · đang dừng")
        }
        let lamp: Lamp.Style = timer.isRunning ? .steady(Palette.ok) : .off
        guard timer.countsDown else {
            return Status(value: text, detail: detail, lamp: lamp, valueColor: Palette.text)
        }
        if value < 0 {
            return Status(
                value: text, detail: String(localized: "quá giờ"), lamp: .steady(Palette.danger),
                valueColor: Palette.danger)
        }
        if value < warnBelow {
            return Status(
                value: text, detail: timer.isRunning ? String(localized: "còn dưới 2 phút") : detail,
                // G41: đang dừng thì đèn tắt, chỉ chữ giữ màu vàng: không trông như đang chạy.
                lamp: timer.isRunning ? .steady(Palette.late) : .off, valueColor: Palette.late)
        }
        return Status(value: text, detail: detail, lamp: lamp, valueColor: Palette.text)
    }
}
