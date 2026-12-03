import AppKit
import IOSurface
import SwiftUI

/// Hình Zoom "Nhận về" ở ô Zoom: lấy thẳng khung mới nhất của luồng bắt hình đang chạy (dùng chung, không chụp thêm),
/// gắn bề mặt IOSurface của khung vào một lớp Core Animation 15 lần mỗi giây. Không sao chép điểm ảnh trên CPU.
///
/// Chưa có khung (nguồn vừa bật) thì lớp trống; nguồn mất hình thì giữ khung cuối như đầu ra.
struct ZoomLiveView: NSViewRepresentable {
    /// Bề mặt của khung mới nhất; `nil` khi chưa có khung.
    let surface: @MainActor () -> IOSurface?

    func makeNSView(context: Context) -> ZoomLiveLayerView {
        let view = ZoomLiveLayerView()
        view.surface = surface
        return view
    }

    func updateNSView(_ view: ZoomLiveLayerView, context: Context) {
        view.surface = surface
    }

    static func dismantleNSView(_ view: ZoomLiveLayerView, coordinator: ()) {
        view.stop()
    }
}

/// Lớp hiện bề mặt Zoom; hẹn giờ chỉ chạy khi view nằm trong cửa sổ.
final class ZoomLiveLayerView: NSView {
    /// Nhịp làm mới: 15 khung mỗi giây đủ để theo dõi, nhẹ cho luồng chính.
    static let refreshInterval: TimeInterval = 1.0 / 15

    var surface: (@MainActor () -> IOSurface?)?
    private var timer: Timer?
    private weak var shownSurface: IOSurface?
    private var shownSeed: UInt32 = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.contentsGravity = .resizeAspect
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) {
        nil
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stop()
        } else {
            start()
        }
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func refresh() {
        guard let next = surface?() else { return }
        let seed = next.seed
        // Cùng bề mặt, cùng lượt ghi: không gán lại cho đỡ việc của Core Animation.
        if next === shownSurface, seed == shownSeed { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if next === shownSurface {
            // Cùng bề mặt nhưng đã có khung mới: gỡ rồi gắn lại để lớp đọc nội dung mới.
            layer?.contents = nil
        }
        layer?.contents = next
        CATransaction.commit()
        shownSurface = next
        shownSeed = seed
    }
}
