import Foundation

// Morph lớp trên LED (Phuoc chọn A 2026-12-28): lớp đổi vị trí, kích thước (Chỉnh vị trí, đổi Cảnh) thì trượt và co giãn
// từ chỗ cũ sang chỗ mới, ease in-out, thay vì nhảy hay mờ chéo tại chỗ. Kéo chuột trong Chỉnh vị trí thì lớp bám tay.
// Phần thuần logic ở đây để test trên Linux; bộ trộn (`LayerSlot`, `LayerCompositor`) chỉ hỏi khung lúc vẽ.

/// Nhịp morph (Cài đặt › Trực tiếp). Mặc định Vừa 0,6 giây.
public enum LayerMorphPace: String, Sendable, Hashable, Codable, CaseIterable {
    case off
    case fast
    case medium
    case slow

    /// Thời lượng morph (giây); Tắt là 0 (nhảy thẳng như trước).
    public var duration: Double {
        switch self {
        case .off: return 0
        case .fast: return 0.35
        case .medium: return 0.6
        case .slow: return 1.0
        }
    }
}

/// Cách morph của một cảnh (``RenderScene/morph``). `nil` trong cảnh: không morph (bộ vẽ cũ, màn hình nhắc).
public struct LayerMorph: Sendable, Equatable, Codable {
    /// Thời lượng morph khi lớp đổi chỗ (giây).
    public var duration: Double
    /// Đang kéo trong Chỉnh vị trí: lớp bám tay (``followDuration``, chậm dần ở cuối), không chờ ``duration``.
    public var followsHand: Bool

    public init(duration: Double, followsHand: Bool = false) {
        self.duration = duration
        self.followsHand = followsHand
    }

    public init(pace: LayerMorphPace, followsHand: Bool = false) {
        self.init(duration: pace.duration, followsHand: followsHand)
    }

    /// Thời gian bám tay khi kéo: đủ ngắn để thấy dính tay (dưới 0,1 giây), đủ dài để lấp khoảng giữa hai sự kiện chuột
    /// và các nhịp dựng cảnh chậm, nên khối không giật theo từng bước.
    public static let followDuration: Double = 0.09

    /// Đường cong của lượt morph.
    public enum Curve: Sendable, Equatable {
        /// Ease in-out bậc ba: lượt đổi chỗ thường.
        case easeInOut
        /// Chậm dần (bậc hai): bám tay khi kéo, đi ngay với tốc độ cao nhất, không trễ ở đầu.
        case easeOut

        public func value(_ progress: Double) -> Double {
            guard progress.isFinite else { return 1 }
            let x = min(max(progress, 0), 1)
            switch self {
            case .easeInOut:
                return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
            case .easeOut:
                return 1 - (1 - x) * (1 - x)
            }
        }
    }

    /// Thời lượng và đường cong thực dùng; `nil` khi không morph (Tắt, số hỏng).
    public var motion: (duration: Double, curve: Curve)? {
        if followsHand { return (Self.followDuration, .easeOut) }
        guard duration > 0, duration.isFinite else { return nil }
        return (min(duration, 3), .easeInOut)
    }

    /// `true` khi lớp `new` chỉ khác `old` về chỗ và cỡ: cùng số mục, từng mục cùng loại và cùng nội dung (bỏ qua
    /// khung, vùng cắt nguồn vào, cỡ chữ), cùng hiệu ứng (bỏ qua vùng cắt, bo góc), không có chuyển động riêng, và vùng
    /// bao đổi. Chữ đổi (phụ đề dài ra), trang khác, nguồn khác: không morph, theo quy tắc cũ.
    public static func isMorphable(from old: RenderLayer, to new: RenderLayer) -> Bool {
        guard old.kind == new.kind, old.motion == nil, new.motion == nil, old.items.count == new.items.count,
            !new.items.isEmpty,
            let before = LayerMotionPose.bounds(of: old.items), let after = LayerMotionPose.bounds(of: new.items),
            !before.isClose(to: after), before.width > 0, before.height > 0, after.width > 0, after.height > 0
        else {
            return false
        }
        guard sameEffects(old.effects, new.effects) else { return false }
        return zip(old.items, new.items).allSatisfy(sameContent)
    }

    private static func sameEffects(_ a: LayerEffects?, _ b: LayerEffects?) -> Bool {
        var a = a ?? LayerEffects()
        var b = b ?? LayerEffects()
        a.clip = nil
        b.clip = nil
        a.cornerRadius = 0
        b.cornerRadius = 0
        a.shadow = nil
        b.shadow = nil
        a.border = nil
        b.border = nil
        return a == b
    }

    private static func sameContent(_ a: RenderItem, _ b: RenderItem) -> Bool {
        switch (a, b) {
        case (.color(let x, _), .color(let y, _)):
            return x == y
        case (.image(let x, _, _), .image(let y, _, _)):
            return x == y
        case (.video(let x, _, _), .video(let y, _, _)):
            return x == y
        case (.text(let x, _), .text(let y, _)):
            return x.string == y.string
        case (.input(let x, _, _), .input(let y, _, _)):
            return x.id == y.id
        default:
            return false
        }
    }

    /// Khung của vùng `rect` (thuộc nội dung có vùng bao `content`) khi cả lớp đang ở `current`: dời và co giãn theo
    /// hai chiều riêng. Vùng bao trống thì giữ nguyên.
    public static func map(_ rect: PixelRect, from content: PixelRect, to current: PixelRect) -> PixelRect {
        guard content.width > 0, content.height > 0 else { return rect }
        let sx = current.width / content.width
        let sy = current.height / content.height
        return PixelRect(
            x: current.x + (rect.x - content.x) * sx,
            y: current.y + (rect.y - content.y) * sy,
            width: rect.width * sx,
            height: rect.height * sy)
    }
}

/// Một lượt morph đang chạy của một lớp: vùng bao đi từ `from` tới `to` trong `duration` giây từ `start`.
public struct LayerMorphTrack: Sendable, Equatable {
    public private(set) var from: PixelRect
    public private(set) var to: PixelRect
    public private(set) var start: Double
    public private(set) var duration: Double
    public private(set) var curve: LayerMorph.Curve

    /// Lượt morph từ `from` sang `to` theo `morph`; `nil` khi không morph (Tắt, hai vùng trùng, số hỏng).
    public init?(from: PixelRect, to: PixelRect, at time: Double, morph: LayerMorph?) {
        guard let motion = morph?.motion, time.isFinite, from.isFinite, to.isFinite, !from.isClose(to: to) else {
            return nil
        }
        self.from = from
        self.to = to
        start = time
        duration = motion.duration
        curve = motion.curve
    }

    /// Vùng bao ở thời điểm `time`.
    public func rect(at time: Double) -> PixelRect {
        let t = curve.value((time - start) / duration)
        return from.interpolated(to: to, t: t)
    }

    public func isDone(at time: Double) -> Bool { !(time < start + duration) }

    /// Đích đổi giữa chừng: đi tiếp từ chỗ đang đứng ở `time` sang `to`, theo `morph` mới (kéo tay thì bám tay).
    /// Trả `nil` khi không còn gì để đi.
    public func retargeted(to target: PixelRect, at time: Double, morph: LayerMorph?) -> LayerMorphTrack? {
        LayerMorphTrack(from: rect(at: time), to: target, at: time, morph: morph ?? LayerMorph(duration: duration))
    }
}

extension PixelRect {
    /// Nội suy tuyến tính sang `other` (`t` 0...1).
    public func interpolated(to other: PixelRect, t: Double) -> PixelRect {
        PixelRect(
            x: x + (other.x - x) * t,
            y: y + (other.y - y) * t,
            width: width + (other.width - width) * t,
            height: height + (other.height - height) * t)
    }

    var isFinite: Bool { x.isFinite && y.isFinite && width.isFinite && height.isFinite }
}
