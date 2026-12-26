import AppKit
import CoreModel
import Foundation
import SwiftUI
import os

private let numberLog = Logger(.live, "SlideNumber")

/// Phím gõ số của ô "Tới trang" (``SlideNumberEntry``).
enum SlideNumberKey: Equatable, Sendable {
    case digit(Int)
    case commit
    case cancel
    case deleteLast

    /// Mã phím hàng số trên (0 đến 9) và bàn phím số.
    private static let digitCodes: [UInt16: Int] = [
        29: 0, 18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9,
        82: 0, 83: 1, 84: 2, 85: 3, 86: 4, 87: 5, 88: 6, 89: 7, 91: 8, 92: 9,
    ]

    /// Phím của ô gõ số; chỉ phím trơn (không `⌘ ⌥ ⌃ ⇧`). `↩`, `Esc`, `⌫` chỉ thuộc ô khi ô đang mở.
    static func key(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, entryActive: Bool) -> SlideNumberKey? {
        guard modifiers.intersection([.command, .option, .control, .shift]).isEmpty else { return nil }
        if let digit = digitCodes[keyCode] { return .digit(digit) }
        guard entryActive else { return nil }
        switch keyCode {
        case KeyCode.returnKey, 76: return .commit
        case KeyCode.escape: return .cancel
        case KeyCode.backspace, KeyCode.forwardDelete: return .deleteLast
        default: return nil
        }
    }

    var isDigit: Bool {
        if case .digit = self { return true }
        return false
    }
}

/// Gõ số trang rồi `↩` (Phuoc 2026-12-23 "Cho bấm số rồi enter mới nhảy") và phím theo đoạn `C`, `V`, `P`, `B`, `I`,
/// `E` (Phuoc chọn cùng ngày). Trang đích luôn tính trên lưới đang xem (số trên thẻ), lên màn qua `goLive` như bấm
/// thẻ nên Khoá, Đóng băng, Tập dượt áp y như bấm tay.
extension AppEnvironment {
    /// Giây câu báo dưới ô gõ số còn hiện.
    static let slideNumberNoticeSeconds: Double = 1.6

    /// Xử lý một phím của ô gõ số; `true` khi phím thuộc ô.
    func handleSlideNumber(_ key: SlideNumberKey) -> Bool {
        guard show != nil, !isCommandPalettePresented else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        switch key {
        case .digit(let digit):
            guard sequence(for: browsedSource) != nil else { return false }
            slideNumberNotice = nil
            guard slideNumberEntry.type(digit, at: now) else {
                // Số 0 đứng đầu: không mở ô, vẫn nhận phím cho khỏi kêu.
                return true
            }
            scheduleSlideNumberExpiry()
            return true
        case .commit:
            let count = sequence(for: browsedSource)?.slides.count ?? 0
            switch slideNumberEntry.commit(slideCount: count, at: now) {
            case .go(let index):
                if !goToBrowsedSlide(index) {
                    showSlideNumberNotice(UIText.s("Không lên được trang %@", "\(index + 1)"))
                }
            case .outOfRange(let number):
                showSlideNumberNotice(UIText.s("Không có trang %@ · bài có %@ trang", "\(number)", "\(count)"))
            case .empty:
                return false
            }
            return true
        case .cancel:
            slideNumberEntry.clear()
            return true
        case .deleteLast:
            slideNumberEntry.deleteLast(at: now)
            if slideNumberEntry.isActive { scheduleSlideNumberExpiry() }
            return true
        }
    }

    /// Tới lần kế tiếp của đoạn `kind` trong bài đang xem (``SlideSequence/groupJumpTarget(_:from:)``).
    func goToGroup(_ kind: GroupLabelKind) -> Bool {
        guard let source = browsedSource, let sequence = sequence(for: source) else { return false }
        let live = show?.state.live
        let current = live?.source == source ? live?.slideIndex : nil
        guard let target = sequence.groupJumpTarget(kind, from: current) else {
            showSlideNumberNotice(UIText.s("Bài này không có %@", "\(Self.groupName(kind))"))
            return false
        }
        slideNumberEntry.clear()
        return send(.goLive(source, slideIndex: target)) == .applied
    }

    static func groupName(_ kind: GroupLabelKind) -> String {
        switch kind {
        case .verse: return String(localized: "câu")
        case .chorus: return String(localized: "Điệp khúc")
        case .prechorus: return String(localized: "Tiền điệp khúc")
        case .bridge: return String(localized: "Cầu nối")
        case .tag: return String(localized: "đoạn lặp")
        case .intro: return String(localized: "Dạo đầu")
        case .ending: return String(localized: "Kết")
        case .custom: return String(localized: "đoạn này")
        }
    }

    /// Đưa trang `index` của lưới đang xem lên màn. Trang tắt: không.
    private func goToBrowsedSlide(_ index: Int) -> Bool {
        guard let source = browsedSource, let sequence = sequence(for: source),
            sequence.slides.indices.contains(index), sequence.slides[index].slide.enabled
        else { return false }
        let result = send(.goLive(source, slideIndex: index))
        if result != .applied {
            numberLog.info(
                "Gõ số trang \(index + 1, privacy: .public) bị bỏ qua: \(String(describing: result), privacy: .public)")
        }
        return result == .applied
    }

    private func scheduleSlideNumberExpiry() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(SlideNumberEntry.idleTimeout))
            guard let self else { return }
            if self.slideNumberEntry.isExpired(at: ProcessInfo.processInfo.systemUptime) {
                self.slideNumberEntry.clear()
            }
        }
    }

    private func showSlideNumberNotice(_ text: String) {
        slideNumberNotice = text
        // G36: so theo lần báo, không theo chữ: câu báo lặp lại thì hẹn tắt của lần trước không tắt sớm lần sau.
        slideNumberNoticeToken &+= 1
        let token = slideNumberNoticeToken
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.slideNumberNoticeSeconds))
            if self?.slideNumberNoticeToken == token { self?.slideNumberNotice = nil }
        }
    }
}

/// Ô "Tới trang 23" nổi giữa lưới trang (mẫu "Phím bấm nhanh chiếu slide", phương án B, Phuoc duyệt 2026-12-23).
struct SlideNumberBadge: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let entry = environment.slideNumberEntry
        let count = environment.sequence(for: environment.browsedSource)?.slides.count ?? 0
        Group {
            if entry.isActive, let number = entry.number {
                let missing = number > count
                VStack(spacing: 6) {
                    HStack(spacing: 12) {
                        Text("Tới trang").font(Typography.body).foregroundStyle(Palette.text2)
                        Text(verbatim: entry.digits)
                            .font(.system(size: 24, weight: .semibold).monospacedDigit())
                            .foregroundStyle(missing ? Palette.danger : Palette.text)
                        Text(verbatim: "/ \(count)").font(Typography.number).foregroundStyle(Palette.text3)
                        KeyCap(keys: "↩")
                        Text("lên màn").font(Typography.caption).foregroundStyle(Palette.text3)
                        KeyCap(keys: "esc")
                    }
                    if missing {
                        Text(verbatim: UIText.s("Không có trang %@", "\(number)")).font(Typography.caption)
                            .foregroundStyle(Palette.danger)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Palette.bgOverlay, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.lineStrong, lineWidth: 1) }
                .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text(verbatim: UIText.s("Tới trang %@, bấm Return để lên màn", "\(number)")))
            } else if let notice = environment.slideNumberNotice {
                Text(verbatim: notice)
                    .font(Typography.body)
                    .foregroundStyle(Palette.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Palette.bgOverlay, in: RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.lineStrong, lineWidth: 1) }
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.12), value: entry)
        .animation(.easeOut(duration: 0.12), value: environment.slideNumberNotice)
    }
}
