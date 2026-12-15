import AppKit
import Foundation
import SwiftUI

/// Chế độ Trực tiếp (T1.20 phương án B): dải màn hình trên cùng (``LiveMonitorBand``: khung LED, Lớp, Cảnh, Màn hình
/// nhắc, Zoom, Phiên dịch), mép dưới kéo được; bên dưới ba cột Chương trình và Thư viện | Trang chiếu | Media. Hai vạch
/// co giãn dọc (mép cột trái, giữa hai khung) và một vạch ngang (chiều cao dải), nhớ theo cỡ cửa sổ. Phím điều khiển
/// nghe cho cả cửa sổ.
struct LiveWorkspace: View {
    let showsBand: Bool
    /// Mở chế độ Soạn thảo với một bộ trình chiếu.
    let onEdit: (UUID) -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("live.mediaPanel") private var showsMediaPanel = true
    /// Bảng Sân khấu Zoom ở vùng giữa (TZ.12, `⌥S`).
    @AppStorage("live.stageBoard") private var showsStageBoard = false
    @AppStorage("live.paneSizes") private var paneSizesRaw = ""
    /// Phần cột trái đang được dùng (cao 68%): `plan` hoặc `library`. Mặc định Chương trình (Phuoc 2026-12-03).
    @AppStorage("live.leftFocus") private var leftFocusRaw = LeftFocus.plan.rawValue
    /// Giá trị lúc bắt đầu kéo một vạch.
    @State private var dragBase: CGFloat = 0
    @State private var liveSizes: PaneSizes?
    @State private var isLEDExpanded = false
    /// Tăng mỗi lần phần Chương trình đổi chiều cao, để danh sách cuộn mục đang chiếu vào giữa.
    @State private var planScrollToken = 0

    enum LeftFocus: String {
        case plan
        case library
    }

    var body: some View {
        GeometryReader { window in
            let bucket = LivePaneSizes.bucket(windowWidth: window.size.width)
            let sizes = liveSizes ?? storedSizes[bucket] ?? PaneSizes()
            let isWide = window.size.width >= LivePaneSizes.bandWideWidth
            let bandHeight = Self.bandHeight(sizes: sizes, window: window.size, expanded: isLEDExpanded)
            VStack(spacing: 0) {
                if showsBand {
                    LiveMonitorBand(height: bandHeight, isWide: isWide, isLEDExpanded: $isLEDExpanded)
                        .transition(.move(edge: .top).combined(with: .opacity))
                    PaneDivider(
                        horizontal: true,
                        onDrag: { delta in
                            update(bucket) {
                                $0.band = LivePaneSizes.clamp(dragBase + delta, to: LivePaneSizes.bandRange)
                            }
                        },
                        onBegin: {
                            isLEDExpanded = false
                            dragBase = Self.bandHeight(sizes: sizes, window: window.size, expanded: false)
                        },
                        onEnd: { commit(bucket) },
                        onReset: { reset(bucket) { $0.band = nil } },
                        measure: String(format: "Dải màn hình %lld điểm", Int(bandHeight)),
                        accessibilityLabel: "Chiều cao dải màn hình")
                }
                HStack(spacing: 0) {
                    leftRail
                        .frame(width: sizes.left)
                        .background(Palette.bgPanel)
                    PaneDivider(
                        onDrag: { delta in
                            update(bucket) {
                                $0.left = LivePaneSizes.clamp(dragBase + delta, to: LivePaneSizes.railLeftRange)
                            }
                        },
                        onBegin: { dragBase = sizes.left }, onEnd: { commit(bucket) },
                        onReset: { reset(bucket) { $0.left = LivePaneSizes.railLeftDefault } },
                        measure: String(format: String(localized: "Plan %lld pt"), Int(sizes.left)),
                        accessibilityLabel: "Service plan column width")
                    center(sizes: sizes, bucket: bucket)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .background {
            LiveKeyMonitor { key in
                if key == .toggleMediaPanel {
                    showsMediaPanel.toggle()
                    return true
                }
                if key == .focusLibrarySearch {
                    NotificationCenter.default.post(name: .focusLibrarySearch, object: nil)
                    return true
                }
                if let handled = handleStageKey(key) {
                    return handled
                }
                return environment.perform(key)
            }
        }
        .onChange(of: environment.show?.state.live) { _, live in
            if let live {
                environment.lastLivePosition = live
            }
            environment.noteLiveChange()
        }
        .onChange(of: showsBand) { _, shows in
            if !shows { isLEDExpanded = false }
        }
    }

    // MARK: - Cột và khung

    /// Cột trái: phần đang được dùng (bấm chuột hoặc tiêu điểm bàn phím vào nó) chiếm 68% chiều cao, phần kia 32%.
    private var leftRail: some View {
        GeometryReader { proxy in
            let focus = LeftFocus(rawValue: leftFocusRaw) ?? .plan
            let usable = max(0, proxy.size.height - 1)
            let planHeight = (usable * (focus == .plan ? 0.68 : 0.32)).rounded()
            VStack(spacing: 0) {
                ServicePlanPanel(scrollToken: planScrollToken)
                    .frame(height: planHeight)
                    .background(Palette.bgWindow)
                    .background(FocusReporter { setLeftFocus(.plan) })
                Hairline()
                CompactLibrary(hidesMedia: showsMediaPanel) { row in
                    if let item = environment.planItem(for: row) {
                        environment.appendToPlan(item)
                    }
                }
                .frame(maxHeight: .infinity)
                .background(FocusReporter { setLeftFocus(.library) })
            }
        }
    }

    /// Chiều cao dải: đã kéo thì theo đó, chưa thì mặc định theo cỡ cửa sổ; phóng khung LED thì cao 60% cửa sổ.
    static func bandHeight(sizes: PaneSizes, window: CGSize, expanded: Bool) -> CGFloat {
        // Chiều cao đã nhớ từ bản cũ (thấp tới 230) cũng nâng lên mức thấp nhất mới.
        let normal = LivePaneSizes.clamp(
            sizes.band ?? LivePaneSizes.bandDefault(windowWidth: window.width), to: LivePaneSizes.bandRange)
        guard expanded else { return normal }
        return max(normal, (window.height * 0.6).rounded())
    }

    private func setLeftFocus(_ focus: LeftFocus) {
        guard leftFocusRaw != focus.rawValue else { return }
        withAnimation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.18)) {
            leftFocusRaw = focus.rawValue
        }
        // Sau khi đổi chiều cao: đưa mục đang chiếu vào giữa vùng nhìn.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            planScrollToken &+= 1
        }
    }

    /// Phím của Bảng Sân khấu: `⌥S` luôn chạy; các phím khác chỉ khi Bảng đang mở (đóng thì phím đi tiếp như cũ).
    private func handleStageKey(_ key: LiveKey) -> Bool? {
        let meeting = environment.zoomMeeting
        switch key {
        case .toggleStageBoard:
            showsStageBoard.toggle()
            return true
        case .stageLayout(let index):
            guard showsStageBoard, StageBoard.layouts.indices.contains(index) else { return false }
            meeting.performStage(.setLayout(StageBoard.layouts[index].kind))
            return true
        case .stageLock:
            guard showsStageBoard else { return false }
            meeting.performStage(meeting.board.state.isLocked ? .unlock : .lock)
            return true
        case .stagePreset(let index):
            guard showsStageBoard, let presets = environment.library?.stagePresets.presets,
                presets.indices.contains(index)
            else { return false }
            meeting.performStage(.apply(presets[index]))
            return true
        case .stagePage(let step):
            guard showsStageBoard else { return false }
            meeting.performStage(.stepPage(step))
            return true
        default:
            return nil
        }
    }

    private func center(sizes: PaneSizes, bucket: String) -> some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                let width = proxy.size.width
                if showsStageBoard {
                    StageBoard { showsStageBoard = false }
                } else if showsMediaPanel {
                    let slidesWidth = LivePaneSizes.slidesWidth(split: sizes.split, width: width)
                    HStack(spacing: 0) {
                        SlideStage(onEdit: onEdit)
                            .frame(width: slidesWidth)
                        PaneDivider(
                            onDrag: { delta in
                                update(bucket) { $0.split = LivePaneSizes.split(dragX: dragBase + delta, width: width) }
                            },
                            onBegin: { dragBase = slidesWidth }, onEnd: { commit(bucket) },
                            onReset: { reset(bucket) { $0.split = LivePaneSizes.splitDefault } },
                            measure: Self.splitMeasure(slidesWidth / max(width, 1)),
                            accessibilityLabel: "Slides and media panel widths")
                        MediaPanel { showsMediaPanel = false }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else {
                    SlideStage(onEdit: onEdit)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// "Trang chiếu 58% · Media 42%".
    static func splitMeasure(_ fraction: CGFloat) -> String {
        let slides = Int((fraction * 100).rounded())
        return String(format: String(localized: "Slides %lld%% · Media %lld%%"), slides, 100 - slides)
    }

    // MARK: - Nhớ bề rộng

    /// Vị trí ba vạch của một nhóm cỡ cửa sổ. `band` là chiều cao dải màn hình, `nil` theo mặc định của cỡ cửa sổ.
    /// Tệp cài đặt cũ có `right` (bề rộng cột phải đã bỏ ở T1.20): khoá thừa được bỏ qua, không lỗi.
    struct PaneSizes: Codable, Equatable {
        var left = LivePaneSizes.railLeftDefault
        var split = LivePaneSizes.splitDefault
        var band: CGFloat?
    }

    private var storedSizes: [String: PaneSizes] {
        guard let data = paneSizesRaw.data(using: .utf8),
            let decoded = try? JSONDecoder().decode([String: PaneSizes].self, from: data)
        else { return [:] }
        return decoded
    }

    private func update(_ bucket: String, _ change: (inout PaneSizes) -> Void) {
        var sizes = liveSizes ?? storedSizes[bucket] ?? PaneSizes()
        change(&sizes)
        liveSizes = sizes
    }

    private func commit(_ bucket: String) {
        guard let sizes = liveSizes else { return }
        var all = storedSizes
        all[bucket] = sizes
        if let data = try? JSONEncoder().encode(all), let text = String(data: data, encoding: .utf8) {
            paneSizesRaw = text
        }
        liveSizes = nil
    }

    private func reset(_ bucket: String, _ change: (inout PaneSizes) -> Void) {
        update(bucket, change)
        commit(bucket)
    }
}

/// Báo khi người dùng bấm chuột vào vùng này hoặc khi tiêu điểm bàn phím vào một ô trong vùng (T1.20 mục 3.3: cột trái
/// bấm phần nào phần đó cao lên). Nghe sự kiện của cửa sổ nhưng không giữ lại: sự kiện vẫn đi tiếp như bình thường.
private struct FocusReporter: NSViewRepresentable {
    let onFocus: () -> Void

    func makeNSView(context: Context) -> ReporterView {
        ReporterView()
    }

    func updateNSView(_ view: ReporterView, context: Context) {
        view.onFocus = onFocus
    }

    static func dismantleNSView(_ view: ReporterView, coordinator: ()) {
        view.stopMonitoring()
    }

    final class ReporterView: NSView {
        var onFocus: (() -> Void)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) {
                [weak self] event in
                let isKey = event.type == .keyDown
                let location = event.locationInWindow
                let windowNumber = event.windowNumber
                MainActor.assumeIsolated {
                    self?.inspect(isKey: isKey, location: location, windowNumber: windowNumber)
                }
                return event
            }
        }

        func stopMonitoring() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
            monitor = nil
        }

        private func inspect(isKey: Bool, location: NSPoint, windowNumber: Int) {
            guard let window, window.windowNumber == windowNumber else { return }
            let area = convert(bounds, to: nil)
            if !isKey {
                if area.contains(location) { onFocus?() }
                return
            }
            // Tiêu điểm bàn phím (ô tìm, danh sách) nằm trong vùng này: tính theo tâm của ô đang nhận phím.
            guard let responder = window.firstResponder as? NSView, responder.window === window else { return }
            let frame = responder.convert(responder.bounds, to: nil)
            if area.contains(CGPoint(x: frame.midX, y: frame.midY)) { onFocus?() }
        }
    }
}
