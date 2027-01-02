import CoreModel
import Foundation

/// Chữ phím của các dòng lệnh Bảng lệnh đọc từ bảng phím đang dùng (giai đoạn 5, K3b), để đổi phím ở Cài đặt > Phím
/// tắt thì Bảng lệnh hiện đúng phím mới. Phím menu cố định (`⌘R`, `⌘L`, `⌘.`) giữ chữ viết sẵn của lệnh.
public enum PaletteShortcuts {
    /// Hành động gán được phím của một lệnh; `nil` khi lệnh chỉ có phím menu hay không có phím.
    public static func action(of command: PaletteCommand) -> ControlAction? {
        switch command.id {
        case .clearAll: return .clearAll
        case .clearText: return .clearLayer(.slide)
        case .clearBackground: return .clearLayer(.background)
        case .toggleZoomSource: return .toggleZoomSource
        case .toggleBackgroundVideoPause: return .toggleLayerMediaPause(.background)
        case .toggleClipVideoPause: return .toggleLayerMediaPause(.clip)
        case .toggleOverlayVideoPause: return .toggleLayerMediaPause(.overlay)
        case .toggleProgramAudio: return .toggleProgramAudio
        case .addMediaCue: return .addMediaCue
        case .toggleZoomBackdrop: return .toggleZoomBackdrop
        case .runMacro: return command.macroID.map { .runMacro($0) }
        default: return nil
        }
    }

    /// Điền chữ phím theo `bindings`. Lệnh có hành động gán được: phím đầu trong bảng, không còn phím thì không hiện.
    /// Riêng Thao tác nhanh chưa có phím riêng thì giữ chữ ứng dụng đưa vào (phím ô Bảng bấm nhanh đang ghim nó).
    public static func resolve(_ commands: [PaletteCommand], bindings: [ControlBinding]) -> [PaletteCommand] {
        commands.map { command in
            guard let action = action(of: command) else {
                return command
            }
            var resolved = command
            let label = KeyBindingResolver.label(for: action, in: bindings)
            if command.id == .runMacro {
                resolved.shortcut = label ?? command.shortcut
            } else {
                resolved.shortcut = label
            }
            return resolved
        }
    }
}
