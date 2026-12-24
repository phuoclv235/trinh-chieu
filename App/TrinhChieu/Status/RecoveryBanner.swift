import CoreModel
import SwiftUI

/// Lần mở này đã khôi phục buổi nhóm hay vào chế độ an toàn (TR.2).
struct RecoveryNotice: Equatable {
    enum Kind: Equatable {
        case restored(hasAudio: Bool, droppedCount: Int)
        case safeMode
    }

    var kind: Kind
    var savedAt: Date?
    /// Ảnh chụp để khôi phục khi người trực bấm ở chế độ an toàn.
    var snapshot: ShowSnapshot?
}

/// Dải báo sau khi khôi phục (TR.2 mục 3), cùng kiểu thanh cảnh báo.
struct RecoveryBanner: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if let notice = environment.recovery {
            HStack(spacing: 12) {
                Image(systemName: notice.kind == .safeMode ? "lifepreserver" : "arrow.counterclockwise.circle")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.warn)
                    .accessibilityHidden(true)
                Text(verbatim: message(notice))
                    .font(Typography.control)
                    .foregroundStyle(Palette.text)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                switch notice.kind {
                case .restored(let hasAudio, _):
                    if hasAudio {
                        Button("Resume the music") { environment.resumeRecoveredAudio() }
                            .buttonStyle(ControlButtonStyle(small: true))
                    }
                    Button("Discard, start empty") { environment.discardRecovery() }
                        .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                case .safeMode:
                    if notice.snapshot != nil {
                        Button("Restore the service") { Task { await environment.restoreFromSafeMode() } }
                            .buttonStyle(ControlButtonStyle(small: true))
                    }
                }
                IconButton(systemImage: "xmark", label: "Hide warning", small: true) {
                    environment.recovery = nil
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .padding(.vertical, 4)
            .frame(minHeight: 38)
            .background(Palette.warnSoft)
            .overlay(alignment: .bottom) { Hairline() }
            .accessibilityElement(children: .contain)
        }
    }

    private func message(_ notice: RecoveryNotice) -> String {
        // Màn chắn mở lại Hệ thống sau khi sập (TR.3 mục 1.6).
        let relaunched = CurtainClient.relaunchedByCurtain ? String(localized: " Hệ thống đã tự mở lại.") : ""
        return baseMessage(notice) + relaunched
    }

    private func baseMessage(_ notice: RecoveryNotice) -> String {
        let time = notice.savedAt.map { $0.formatted(date: .omitted, time: .shortened) } ?? ""
        switch notice.kind {
        case .safeMode:
            return String(localized: "The system opened in safe mode after quitting unexpectedly twice.")
        case .restored(_, let dropped):
            var text = String(
                format: String(localized: "The system restored the service after quitting unexpectedly at %@."), time)
            if dropped > 0 {
                text += " " + String(format: String(localized: "%lld items no longer exist."), dropped)
            }
            return text
        }
    }
}
