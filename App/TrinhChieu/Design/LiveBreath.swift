import AppKit
import SwiftUI

/// Hình thu nhỏ đang lên màn "thở" như nút trang đang chiếu ở lưới Slides (Phuoc 2026-12-30 "Bỏ cái thẻ trên lớp
/// clip, trên lớp nền... dùng hiệu ứng thở giống như là ở bên slide"): lớp phủ cam chuyển sắc mờ rõ 0,35 ↔ 1 và quầng
/// cam lan 6 ↔ 18 px, nhịp ``Motion/breath``. Cùng thông số với `SlideCardView.updateBreathing` ở `SlideGrid.swift`.
///
/// Chạy bằng Core Animation (như ``Lamp``): SwiftUI không vẽ lại mỗi khung, màn điều khiển gần như không tốn CPU.
/// `still` (media đang Tạm dừng) hoặc Giảm chuyển động: phủ và quầng đứng yên.
extension View {
    func liveBreathing(_ active: Bool, still: Bool = false, cornerRadius: CGFloat = Metrics.radius) -> some View {
        modifier(LiveBreathModifier(active: active, still: still, cornerRadius: cornerRadius))
    }
}

private struct LiveBreathModifier: ViewModifier {
    var active: Bool
    var still: Bool
    var cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Chỗ dư quanh hình cho quầng lan ra (quầng lớn nhất 18 px).
    private static let glowMargin: CGFloat = 24

    func body(content: Content) -> some View {
        let animates = !still && !reduceMotion
        content
            .background {
                if active {
                    LiveBreathRepresentable(
                        part: .glow, animates: animates, cornerRadius: cornerRadius, inset: Self.glowMargin
                    )
                    .padding(-Self.glowMargin)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .overlay {
                if active {
                    LiveBreathRepresentable(part: .tint, animates: animates, cornerRadius: cornerRadius, inset: 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

private struct LiveBreathRepresentable: NSViewRepresentable {
    var part: LiveBreathView.Part
    var animates: Bool
    var cornerRadius: CGFloat
    var inset: CGFloat

    func makeNSView(context: Context) -> LiveBreathView {
        LiveBreathView(part: part)
    }

    func updateNSView(_ view: LiveBreathView, context: Context) {
        view.configure(animates: animates, cornerRadius: cornerRadius, inset: inset)
    }
}

final class LiveBreathView: NSView {
    enum Part {
        /// Lớp phủ cam chuyển sắc trên hình.
        case tint
        /// Quầng cam sau hình (bóng của một tấm cùng cỡ hình, hình che phần trong).
        case glow
    }

    private let part: Part
    private let gradient = CAGradientLayer()
    private let plate = CALayer()
    private var animates = true
    private var cornerRadius: CGFloat = Metrics.radius
    private var inset: CGFloat = 0
    private static let breathKey = "breath"

    init(part: Part) {
        self.part = part
        super.init(frame: .zero)
        wantsLayer = true
        switch part {
        case .tint:
            gradient.colors = [
                NSColor(srgbRed: 0.99, green: 0.66, blue: 0.45, alpha: 0.30).cgColor,
                NSColor(srgbRed: 0.80, green: 0.36, blue: 0.14, alpha: 0.42).cgColor,
            ]
            gradient.startPoint = CGPoint(x: 0, y: 1)
            gradient.endPoint = CGPoint(x: 1, y: 0)
            gradient.masksToBounds = true
            layer?.addSublayer(gradient)
        case .glow:
            plate.shadowColor = NSColor(Palette.accent).cgColor
            plate.shadowOffset = .zero
            layer?.addSublayer(plate)
        }
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(animates: Bool, cornerRadius: CGFloat, inset: CGFloat) {
        let changed = animates != self.animates || cornerRadius != self.cornerRadius || inset != self.inset
        self.animates = animates
        self.cornerRadius = cornerRadius
        self.inset = inset
        if changed {
            needsLayout = true
            restartBreathing()
        }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        switch part {
        case .tint:
            gradient.frame = bounds
            gradient.cornerRadius = cornerRadius
        case .glow:
            plate.frame = bounds.insetBy(dx: inset, dy: inset)
            plate.shadowPath = CGPath(
                roundedRect: plate.bounds, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
        }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Hoạt cảnh Core Animation bị gỡ khi lớp rời cửa sổ (đổi ngăn, cuộn): gắn lại lúc hiện ra.
        if window != nil {
            restartBreathing()
        }
    }

    private func restartBreathing() {
        gradient.removeAnimation(forKey: Self.breathKey)
        plate.removeAnimation(forKey: Self.breathKey)
        switch part {
        case .tint:
            gradient.opacity = animates ? 1 : 0.8
            guard animates else { return }
            gradient.add(Self.breath(keyPath: "opacity", low: 0.35, high: 1), forKey: Self.breathKey)
        case .glow:
            plate.shadowOpacity = animates ? 0.6 : 0.4
            plate.shadowRadius = 13
            guard animates else { return }
            let glow = CAAnimationGroup()
            glow.animations = [
                Self.breath(keyPath: "shadowOpacity", low: 0.15, high: 0.6),
                Self.breath(keyPath: "shadowRadius", low: 6, high: 18),
            ]
            glow.duration = Motion.breath
            glow.repeatCount = .infinity
            plate.add(glow, forKey: Self.breathKey)
        }
    }

    private static func breath(keyPath: String, low: Double, high: Double) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = [low, high, low]
        animation.keyTimes = [0, 0.5, 1]
        animation.duration = Motion.breath
        animation.repeatCount = .infinity
        animation.timingFunctions = [
            CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .easeInEaseOut),
        ]
        return animation
    }
}
