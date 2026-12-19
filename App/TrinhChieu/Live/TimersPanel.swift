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
        return name.isEmpty ? "Đồng hồ \(slot)" : "Đồng hồ \(slot) · \(name)"
    }
}

/// Nút "Đồng hồ" trên thanh công cụ (TD.5 PR 2): mở khối bốn khe. Đèn nhỏ sáng khi có khe đang chạy. Mẫu đặt khối này
/// ở cột phải; từ T1.20 màn Trực tiếp không còn cột phải nên khối mở thành tấm nổi ngay dưới nút.
struct TimersButton: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var isShown = false

    var body: some View {
        let running = environment.show?.state.timers.values.contains(where: \.isRunning) ?? false
        // TB.5: khối đếm ngược đang trên LED thì đèn cam đất (mẫu `design/countdown-led.html`).
        let onLED = environment.ledCountdownSlot != nil
        IconButton(systemImage: "stopwatch", label: "Đồng hồ", isOn: running || isShown || onLED) {
            isShown.toggle()
        }
        .overlay(alignment: .topTrailing) {
            if onLED {
                Lamp(style: .steady(Palette.accent))
                    .offset(x: -3, y: 3)
                    .allowsHitTesting(false)
                    .help(Text(verbatim: "Đếm ngược đang trên LED"))
            } else if running {
                Lamp(style: .steady(Palette.ok))
                    .offset(x: -3, y: 3)
                    .allowsHitTesting(false)
            }
        }
        .disabled(environment.show == nil)
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            TimersPanel()
                .environment(environment)
        }
    }
}

/// Khối Đồng hồ: bốn khe, mỗi khe tên, giá trị lớn, Chạy hoặc Dừng, Đặt lại; hàng đặt nhanh cho khe đang chọn.
struct TimersPanel: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var selected = AppEnvironment.selectedTimerSlot
    /// Khe đang mở bảng Kiểu đếm ngược.
    @State private var styling: Int?
    @State private var renaming: Int?
    @State private var draftName = ""

    /// Phút của các nút đặt nhanh.
    static let quickMinutes = [5, 10, 15, 30, 45]
    /// Đếm ngược còn dưới mức này thì chữ vàng.
    static let warnBelow: Double = 120

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(verbatim: "Đồng hồ")
                    .font(Typography.bodyStrong)
                    .foregroundStyle(Palette.text)
                Text(verbatim: "bấm tên để đổi tên")
                    .font(Typography.small)
                    .foregroundStyle(Palette.text3)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 6)
            TimelineView(DiagnosticSwitches.periodic(by: 1)) { context in
                VStack(spacing: 2) {
                    ForEach(Array(TimerState.slots), id: \.self) { slot in
                        row(slot: slot, now: context.date)
                    }
                }
            }
            .padding(.horizontal, 8)
            Hairline().padding(.top, 8)
            quickRow
        }
        .frame(width: 470)
        .background(Palette.bgOverlay)
        .onChange(of: selected) { _, slot in AppEnvironment.selectedTimerSlot = slot }
    }

    // MARK: - Một khe

    private func row(slot: Int, now: Date) -> some View {
        let timer = environment.show?.state.timers[slot]
        let status = Self.status(timer, now: now)
        return HStack(spacing: 10) {
            Lamp(style: status.lamp)
            VStack(alignment: .leading, spacing: 1) {
                nameView(slot)
                Text(verbatim: status.detail)
                    .font(Typography.small)
                    .foregroundStyle(Palette.text3)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: status.value)
                .font(.system(size: 22, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(status.valueColor)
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
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: Metrics.radius).fill(selected == slot ? Palette.bgHover : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture { selected = slot }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: TimerNames.title(slot)))
    }

    /// "Lên LED" (TB.5, mẫu `.btn.live`): nền cam nhạt, cam đất đặc khi khối của khe này đang trên LED. Bấm lại để gỡ.
    private func ledButton(_ slot: Int) -> some View {
        let isOn = environment.ledCountdownSlot == slot
        return Button {
            selected = slot
            environment.setLedCountdown(slot: isOn ? nil : slot)
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: isOn ? "Trên LED" : "Lên LED")
                    .font(Typography.controlStrong)
                if selected == slot {
                    Text(verbatim: "⌃⌘D")
                        .font(Typography.numberSmall)
                        .opacity(0.75)
                }
            }
            .foregroundStyle(isOn ? Palette.onAccent : Palette.accent)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(isOn ? Palette.accent : Palette.accentSoft))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(isOn ? Palette.accent : Palette.accentLine, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: isOn ? "Gỡ đếm ngược khỏi LED" : "Đưa đếm ngược của \(TimerNames.title(slot)) lên LED"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .contextMenu {
            // TB.5 PR 3: ô "Đếm ngược LED" trên Bảng bấm nhanh (bấm là lên, bấm lại là gỡ).
            let target = QuickTarget.ledCountdown(slot: slot)
            Button {
                environment.toggleQuickPin(target)
            } label: {
                Text(verbatim: environment.isQuickPinned(target) ? "Gỡ khỏi Bảng bấm nhanh" : "Ghim vào Bảng bấm nhanh")
            }
            .disabled(!environment.canEditQuickBoard)
        }
    }

    @ViewBuilder private func nameView(_ slot: Int) -> some View {
        if renaming == slot {
            TextField(text: $draftName) { Text(verbatim: "Tên đồng hồ") }
                .textFieldStyle(.roundedBorder)
                .font(Typography.controlStrong)
                .frame(maxWidth: 160)
                .onSubmit { commitName(slot) }
                .onExitCommand { renaming = nil }
        } else {
            let name = TimerNames.name(slot)
            Text(verbatim: name.isEmpty ? "\(slot)" : "\(slot) · \(name)")
                .font(Typography.controlStrong)
                .foregroundStyle(Palette.text)
                .onTapGesture {
                    selected = slot
                    draftName = name
                    renaming = slot
                }
                .help(Text(verbatim: "Bấm để đổi tên"))
        }
    }

    private func commitName(_ slot: Int) {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(name.isEmpty ? nil : String(name.prefix(24)), forKey: TimerNames.key(slot))
        renaming = nil
    }

    // MARK: - Đặt nhanh

    private var quickRow: some View {
        HStack(spacing: 6) {
            Text(verbatim: "\(selected)")
                .font(Typography.numberSmall)
                .foregroundStyle(Palette.text3)
                .frame(minWidth: 10)
                .help(Text(verbatim: "Đặt nhanh Đồng hồ \(selected)"))
            ForEach(Self.quickMinutes, id: \.self) { minutes in
                chip("\(minutes)′") {
                    environment.send(.setTimer(selected, .countdown(duration: Double(minutes * 60))))
                }
            }
            chip("Tới giờ…") { askTargetTime() }
            chip("Đếm lên") { environment.send(.setTimer(selected, .countUp)) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: "Đặt nhanh Đồng hồ \(selected)"))
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(Typography.caption)
                .foregroundStyle(Palette.text2)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(Capsule().fill(Palette.bgRaised))
                .overlay(Capsule().strokeBorder(Palette.lineStrong, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    /// "Tới giờ…": gõ giờ trong ngày, ví dụ 10:30.
    private func askTargetTime() {
        let slot = selected
        let alert = NSAlert()
        alert.messageText = "Đếm ngược tới giờ"
        alert.informativeText = "Gõ giờ và phút trong ngày, ví dụ 10:30. Giờ đã qua thì đếm âm (quá giờ)."
        alert.addButton(withTitle: "Đặt")
        alert.addButton(withTitle: "Huỷ")
        let field = NSTextField(string: "")
        field.placeholderString = "10:30"
        field.frame = NSRect(x: 0, y: 0, width: 160, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn, let time = Self.clockTime(field.stringValue) else { return }
        environment.send(.setTimer(slot, .countdownTo(hour: time.hour, minute: time.minute)))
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
            return Status(value: "--:--", detail: "chưa đặt", lamp: .idle, valueColor: Palette.text3)
        }
        let value = timer.value(at: now)
        let text = DynamicText.duration(value, roundingUp: timer.countsDown)
        var detail: String
        switch timer.setup {
        case .countdown(let duration):
            detail = "đếm ngược \(DynamicText.duration(duration, roundingUp: true))"
        case .countdownTo(let hour, let minute):
            detail = String(format: "tới %02ld:%02ld", hour, minute)
        case .countUp:
            detail = "đếm lên"
        }
        if !timer.isRunning {
            detail += " · đang dừng"
        }
        let lamp: Lamp.Style = timer.isRunning ? .steady(Palette.ok) : .off
        guard timer.countsDown else {
            return Status(value: text, detail: detail, lamp: lamp, valueColor: Palette.text)
        }
        if value < 0 {
            return Status(value: text, detail: "quá giờ", lamp: .steady(Palette.danger), valueColor: Palette.danger)
        }
        if value < warnBelow {
            return Status(value: text, detail: "còn dưới 2 phút", lamp: .steady(Palette.late), valueColor: Palette.late)
        }
        return Status(value: text, detail: detail, lamp: lamp, valueColor: Palette.text)
    }
}
