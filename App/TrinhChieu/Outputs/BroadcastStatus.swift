import CoreModel
import Foundation
import RenderEngine

/// Tình trạng cửa sổ phát trên thanh công cụ (đèn "Phát", TZ.1).
enum BroadcastStatus: Equatable, Sendable {
    /// Tắt trong Cài đặt: không hiện đèn.
    case off
    /// Đang mở, đủ lớn.
    case live
    /// Cửa sổ nhỏ hơn 1280×720 điểm ảnh thật.
    case tooSmall(PixelSize)
    /// Cửa sổ không còn trên màn: Zoom có thể mất hình.
    case hidden
    /// Không mở được cửa sổ phát.
    case failed(String)

    init(_ health: BroadcastHealth) {
        switch health {
        case .live: self = .live
        case .tooSmall(let size): self = .tooSmall(size)
        case .hidden: self = .hidden
        }
    }

    /// Đèn có cần hiện không.
    var isVisible: Bool { self != .off }

    /// Có vấn đề (đèn màu muộn kèm chú giải).
    var hasProblem: Bool {
        switch self {
        case .off, .live: return false
        case .tooSmall, .hidden, .failed: return true
        }
    }

    /// Chú giải của đèn.
    var tooltip: String {
        switch self {
        case .off:
            return String(localized: "Broadcast window is off")
        case .live:
            return String(localized: "Broadcast window is open; Zoom can share it")
        case .tooSmall:
            return String(localized: "Broadcast window is smaller than 1280×720; text in Zoom will be blurry")
        case .hidden:
            return String(localized: "The broadcast window is not on screen; Zoom may lose the picture")
        case .failed(let reason):
            return String(format: String(localized: "Cannot open the broadcast window: %@"), reason)
        }
    }
}
