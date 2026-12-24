import CoreModel
import Foundation

/// Đếm ngược trên LED (TB.5 PR 2): đưa khối của một khe Đồng hồ lên LED, gỡ xuống, sửa Kiểu đếm ngược. Kiểu lưu ở cài
/// đặt máy (``AppSettings/countdown``, đi theo `.tccfg`) và chép vào thiết lập của lõi điều phối mỗi lần đổi, nên LED,
/// ô xem trước và Cửa sổ phát đổi ngay.
extension AppEnvironment {
    /// Khe Đồng hồ đang chọn ở nút Đồng hồ: `⌃⌘D` và ⌘K dùng khe này. Nhớ theo máy.
    static let selectedTimerSlotKey = "timers.selected"

    static var selectedTimerSlot: Int {
        get {
            let value = UserDefaults.standard.integer(forKey: selectedTimerSlotKey)
            return TimerState.slots.contains(value) ? value : TimerState.slots.lowerBound
        }
        set {
            guard TimerState.slots.contains(newValue) else { return }
            UserDefaults.standard.set(newValue, forKey: selectedTimerSlotKey)
        }
    }

    /// Khe đang có khối trên LED, hoặc `nil`.
    var ledCountdownSlot: Int? { show?.state.ledCountdown?.slot }

    /// Đưa khối của `slot` lên LED (`nil`: gỡ khối đang lên). Khe chưa đặt đồng hồ thì lõi bỏ qua.
    @discardableResult
    func setLedCountdown(slot: Int?) -> Bool {
        send(.setLedCountdown(slot: slot, style: nil)) == .applied
    }

    /// `⌃⌘D`: khối đang lên thì gỡ; chưa thì đưa khe đang chọn lên, khe đó chưa đặt thì khe đang chạy, rồi khe đầu đã
    /// đặt.
    @discardableResult
    func toggleLedCountdown() -> Bool {
        guard let show else { return false }
        if show.state.ledCountdown != nil {
            return setLedCountdown(slot: nil)
        }
        let timers = show.state.timers
        let selected = Self.selectedTimerSlot
        let slot =
            timers[selected] != nil
            ? selected
            : TimerState.slots.first { timers[$0]?.isRunning == true } ?? TimerState.slots.first { timers[$0] != nil }
        guard let slot else { return false }
        return setLedCountdown(slot: slot)
    }

    /// Kiểu đang dùng cho khe `slot`.
    func countdownStyle(forSlot slot: Int) -> CountdownStyle {
        settings.value.countdown.style(forSlot: slot)
    }

    /// Sửa một kiểu (chưa có thì thêm). Có hiệu lực ngay trên LED khi khối đang dùng kiểu đó.
    func updateCountdownStyle(_ style: CountdownStyle) {
        settings.value.countdown.update(style)
        countdownSettingsDidChange()
    }

    /// Chọn kiểu cho khe; khối của khe đó đang lên thì đổi theo ngay.
    func setCountdownStyle(_ id: UUID, forSlot slot: Int) {
        settings.value.countdown.setStyle(id, forSlot: slot)
        countdownSettingsDidChange()
        if let live = show?.state.ledCountdown, live.slot == slot, live.styleID != id {
            send(.setLedCountdown(slot: slot, style: id))
        }
    }

    /// Nhân bản kiểu `id` thành kiểu mới và chọn nó cho khe `slot`.
    @discardableResult
    func duplicateCountdownStyle(_ id: UUID, forSlot slot: Int) -> CountdownStyle? {
        let count = settings.value.countdown.styles.count
        guard let copy = settings.value.countdown.duplicate(id, name: UIText.s("Kiểu %@", "\(count + 1)")) else {
            return nil
        }
        setCountdownStyle(copy.id, forSlot: slot)
        return copy
    }

    /// Xoá kiểu tự thêm; khe dùng kiểu đó quay về kiểu đầu.
    func removeCountdownStyle(_ id: UUID) {
        guard settings.value.countdown.remove(id) else { return }
        countdownSettingsDidChange()
        if let live = show?.state.ledCountdown, live.styleID == id {
            send(.setLedCountdown(slot: live.slot, style: nil))
        }
    }

    /// Đếm ngược của Vòng trước giờ nhóm (TB.5 PR 3): Đồng hồ khe 1 (khe đếm ngược của màn hình nhắc) đếm tới `start`,
    /// kiểu Góc. Góc khác góc phải trên thì dùng một kiểu "Góc" riêng neo đúng góc đó (tạo một lần, sửa được).
    func loopLedCountdown(until start: Date, corner: PreServiceLoop.Corner) -> PreServiceLoop.LedCountdown {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: start)
        let anchor = PreServiceLoop.anchor(for: corner)
        var styleID = CountdownStyle.corner.id
        if settings.value.countdown.style(styleID)?.anchor != anchor {
            styleID = UUID(hashing: "countdown-style:loop:\(corner.rawValue)")
            if settings.value.countdown.style(styleID) == nil {
                var style = settings.value.countdown.style(CountdownStyle.corner.id) ?? .corner
                style.id = styleID
                style.name = UIText.s("Góc vòng (%@)", "\(Self.cornerName(corner))")
                style.anchor = anchor
                if !settings.value.countdown.update(style) { styleID = CountdownStyle.corner.id }
                countdownSettingsDidChange()
            }
        }
        return PreServiceLoop.LedCountdown(
            slot: StageLayout.countdownSlot, hour: parts.hour ?? 0, minute: parts.minute ?? 0, style: styleID)
    }

    private static func cornerName(_ corner: PreServiceLoop.Corner) -> String {
        switch corner {
        case .topLeading: String(localized: "trái trên")
        case .topTrailing: String(localized: "phải trên")
        case .bottomLeading: String(localized: "trái dưới")
        case .bottomTrailing: String(localized: "phải dưới")
        }
    }

    private func countdownSettingsDidChange() {
        show?.updateSettings(showSettings)
        show?.tick()
    }
}
