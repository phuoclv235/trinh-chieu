import AppKit
import CoreModel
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
    @AppStorage("live.mediaPanel") private var showsMediaPanel = true
    /// Khay Bảng bấm nhanh trên khay Media (Phuoc chốt 2027-01-02): nấc ô và trạng thái gập, dùng chung với khay.
    @AppStorage(QuickBoardShape.storageKey) private var quickShapeRaw = QuickBoardShape.wide.rawValue
    @AppStorage(QuickBoardStrip.foldedKey) private var isQuickFolded = false
    /// Chiều cao ô lúc bắt đầu kéo vạch dưới khay Bảng bấm nhanh.
    @State private var quickDragBase: CGFloat = 0
    /// Bảng Sân khấu Zoom ở vùng giữa (TZ.12, `⌥S`), đổi bằng ngăn kéo ``LiveCenterDrawer`` ở đáy vùng giữa.
    @AppStorage(LiveCenterPane.storageKey) private var showsStageBoard = false
    /// Khung Thư viện gập về thanh mỏng ở đáy cột trái (`⌥⌘B`, Phuoc 2026-12-20 "Cho phép toogle Khung Bài hát để có
    /// thể tập trung vào rundown", mẫu `design/input-sources-compact.html` phần 2 phương án A).
    @AppStorage(LibraryFoldBar.storageKey) private var isLibraryFolded = false
    @AppStorage("live.paneSizes") private var paneSizesRaw = ""
    /// Phần của khung Chương trình trong chiều cao cột trái (T1.25 mục 0 điểm 11): mặc định 60%, kéo vạch chia để đổi.
    @AppStorage("live.planSplit") private var planSplit = LivePaneSizes.planSplitDefault
    /// Tỉ lệ đang kéo, chưa lưu.
    @State private var livePlanSplit: CGFloat?
    /// Giá trị lúc bắt đầu kéo một vạch.
    @State private var dragBase: CGFloat = 0
    @State private var liveSizes: PaneSizes?
    @State private var isLEDExpanded = false
    /// Khung LED có đang phóng trước khi vào Chỉnh vị trí không: thoát chế độ thì trả lại như cũ.
    @State private var ledExpandedBeforePlacement: Bool?
    /// Tăng mỗi lần phần Chương trình đổi chiều cao, để danh sách cuộn mục đang chiếu vào giữa.
    @State private var planScrollToken = 0
    /// Khung Media đang nhận phím (`Tab`, bấm vào khung; ``LivePaneKey``). Mặc định khung Trang chiếu.
    @State private var mediaHasKeys = false

    private var mediaKeysActive: Bool {
        mediaHasKeys && showsMediaPanel && !showsStageBoard
    }

    var body: some View {
        GeometryReader { window in
            let bucket = LivePaneSizes.bucket(windowWidth: window.size.width)
            let sizes = liveSizes ?? storedSizes[bucket] ?? PaneSizes(bucket: bucket)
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
                        accessibilityLabel: "Chiều cao dải màn hình",
                        gutter: true)
                }
                HStack(spacing: 0) {
                    leftRail
                        .frame(width: sizes.left)
                    PaneDivider(
                        onDrag: { delta in
                            update(bucket) {
                                $0.left = LivePaneSizes.clamp(dragBase + delta, to: LivePaneSizes.railLeftRange)
                            }
                        },
                        onBegin: { dragBase = sizes.left }, onEnd: { commit(bucket) },
                        onReset: { reset(bucket) { $0.left = LivePaneSizes.railLeftDefault(bucket: bucket) } },
                        measure: String(format: String(localized: "Plan %lld pt"), Int(sizes.left)),
                        accessibilityLabel: "Service plan column width",
                        gutter: true)
                    center(sizes: sizes, bucket: bucket)
                }
                .frame(maxHeight: .infinity)
            }
            // Các khung là khay bo góc trên mặt bàn đen, cách nhau khe kéo được (mẫu `design/khong-vien/`, Phuoc duyệt
            // 2026-12-30). Thanh công cụ ở trên liền với mặt bàn (không khay): nút của nó đã cách đáy thanh 12, nên
            // khe trên chỉ còn 2.
            .padding([.horizontal, .bottom], LiveTray.gap)
            .padding(.top, 2)
            .background(Palette.bgDesk)
        }
        .background {
            LiveKeyMonitor(
                bindings: environment.settings.value.effectiveKeyBindings, mediaHasKeys: mediaKeysActive,
                paneKey: { handlePaneKey($0) },
                numberEntryActive: environment.slideNumberEntry.isActive,
                numberKey: { handleNumberKey($0) }
            ) { key in
                if key == .toggleMediaPanel {
                    showsMediaPanel.toggle()
                    return true
                }
                if key == .toggleLibrary {
                    isLibraryFolded.toggle()
                    return true
                }
                if key == .focusLibrarySearch {
                    // Phím / mở lại Thư viện đang gập rồi mới đưa con trỏ vào ô tìm.
                    if isLibraryFolded {
                        isLibraryFolded = false
                        Task { @MainActor in
                            // Chờ khung Thư viện dựng xong mới gửi, để ô tìm kịp nghe.
                            try? await Task.sleep(for: .milliseconds(50))
                            NotificationCenter.default.post(name: .focusLibrarySearch, object: nil)
                        }
                    } else {
                        NotificationCenter.default.post(name: .focusLibrarySearch, object: nil)
                    }
                    return true
                }
                if let handled = handleStageKey(key) {
                    return handled
                }
                return environment.perform(key)
            }
        }
        // Menu Sửa (đề xuất 57): tên việc `⌘Z` sẽ hoàn tác ở màn Trực tiếp.
        .focusedSceneValue(\.undoMenu, environment.liveUndoMenu)
        .onChange(of: environment.show?.state.live) { _, live in
            if let live {
                environment.lastLivePosition = live
            }
            environment.noteLiveChange()
        }
        // Mục media có lớp chiếu riêng lên lớp mà không đổi trang: ghi mục vừa bấm để Chương trình sáng đúng dòng.
        .onChange(of: environment.show?.state.layers) { _, _ in
            environment.noteLayerMediaChange()
        }
        // "Về đang chiếu" (⌃⌘L): đóng Bảng Sân khấu để thấy lưới trang, mở khung Media khi có media đang lên, cuộn
        // Chương trình tới mục đang chiếu.
        .onChange(of: environment.liveReveal) { _, request in
            guard request != nil else { return }
            LiveCenterPane.set(boardOpen: false)
            if request?.media != nil {
                showsMediaPanel = true
            }
            planScrollToken &+= 1
        }
        .onChange(of: showsBand) { _, shows in
            if !shows { isLEDExpanded = false }
        }
        // Chỉnh vị trí (TB.8) cần hàng điều khiển và hình xem trước đủ lớn: khung LED tự phóng chiếm cả dải, thoát thì
        // trả lại như cũ. Khung hẹp 414 điểm làm hàng điều khiển tràn đè ô Lớp (Phuoc 2026-12-28 "Giao diện bể").
        .onChange(of: environment.livePlacementEditor.isEditing) { _, editing in
            if editing {
                ledExpandedBeforePlacement = isLEDExpanded
                isLEDExpanded = true
            } else {
                if let before = ledExpandedBeforePlacement { isLEDExpanded = before }
                ledExpandedBeforePlacement = nil
            }
        }
        .onChange(of: showsMediaPanel) { _, shows in
            if !shows { mediaHasKeys = false }
        }
    }

    /// Phím của khung nhận phím. `Tab` chỉ đổi khung khi có cả hai khung; phím còn lại giao cho khung Media.
    private func handlePaneKey(_ key: LivePaneKey) -> Bool {
        switch key {
        case .switchPane:
            guard showsMediaPanel, !showsStageBoard else { return false }
            mediaHasKeys.toggle()
            return true
        case .leave:
            mediaHasKeys = false
            return true
        case .role, .move, .activate, .preview:
            guard mediaKeysActive else { return false }
            NotificationCenter.default.post(name: .mediaPaneKey, object: key)
            return true
        }
    }

    // MARK: - Cột và khung

    /// Cột trái: khung Chương trình to ở trên (mặc định 60% chiều cao), Thư viện thu lại bên dưới; vạch chia kéo được,
    /// Hệ thống nhớ tỉ lệ (`live.planSplit`, T1.25 mục 0 điểm 11). Thay cách "bấm phần nào phần đó cao lên" của T1.20.
    private var leftRail: some View {
        GeometryReader { proxy in
            if isLibraryFolded {
                VStack(spacing: 0) {
                    ServicePlanPanel(scrollToken: planScrollToken)
                        .frame(maxHeight: .infinity)
                        .railTray(fill: Palette.bgWindow)
                        .returnsToSlidesOnTap()
                    Color.clear.frame(height: PaneDivider.gutterThickness)
                    LibraryFoldBar { isLibraryFolded = false }
                        .railTray(fill: Palette.bgPanel, library: true)
                }
                .background(Palette.bgDesk)
            } else {
                splitRail(height: proxy.size.height)
            }
        }
        .onChange(of: isLibraryFolded) { planScrollToken &+= 1 }
    }

    private func splitRail(height: CGFloat) -> some View {
        let usable = max(0, height - PaneDivider.gutterThickness)
        let fraction = livePlanSplit ?? LivePaneSizes.clampPlanSplit(planSplit)
        let planHeight = (usable * fraction).rounded()
        return VStack(spacing: 0) {
            ServicePlanPanel(scrollToken: planScrollToken)
                .frame(height: planHeight)
                .railTray(fill: Palette.bgWindow)
                .returnsToSlidesOnTap()
            PaneDivider(
                horizontal: true,
                onDrag: { delta in
                    guard usable > 0 else { return }
                    livePlanSplit = LivePaneSizes.clampPlanSplit(dragBase / usable + delta / usable)
                },
                onBegin: { dragBase = planHeight },
                onEnd: {
                    if let livePlanSplit { planSplit = livePlanSplit }
                    livePlanSplit = nil
                    planScrollToken &+= 1
                },
                onReset: {
                    planSplit = LivePaneSizes.planSplitDefault
                    planScrollToken &+= 1
                },
                measure: String(format: "Chương trình %lld%%", Int((fraction * 100).rounded())),
                accessibilityLabel: "Chiều cao khung Chương trình",
                gutter: true)
            CompactLibrary(
                hidesMedia: showsMediaPanel, ownsFindShortcut: !showsMediaPanel || showsStageBoard,
                onFold: { isLibraryFolded = true }
            ) { row in
                if let item = environment.planItem(for: row) {
                    environment.appendToPlan(item)
                }
            }
            .frame(maxHeight: .infinity)
            .railTray(fill: Palette.bgPanel, library: true)
            .returnsToSlidesOnTap()
        }
        .background(Palette.bgDesk)
    }

    /// Chiều cao dải: đã kéo thì theo đó, chưa thì mặc định theo cỡ cửa sổ; phóng khung LED thì cao 60% cửa sổ.
    static func bandHeight(sizes: PaneSizes, window: CGSize, expanded: Bool) -> CGFloat {
        // Chiều cao đã nhớ từ bản cũ (thấp tới 230) cũng nâng lên mức thấp nhất mới.
        let normal = LivePaneSizes.clamp(
            sizes.band ?? LivePaneSizes.bandDefault(windowWidth: window.width), to: LivePaneSizes.bandRange)
        guard expanded else { return normal }
        return max(normal, (window.height * 0.6).rounded())
    }

    /// Phím của Bảng Sân khấu: `⌥S` luôn chạy; các phím khác chỉ khi Bảng đang mở (đóng thì phím đi tiếp như cũ).
    /// Ô gõ số trang: Bảng Sân khấu đang mở thì số `1` đến `4` là bố cục Sân khấu như cũ.
    private func handleNumberKey(_ key: SlideNumberKey) -> Bool {
        if key.isDigit, showsStageBoard { return false }
        return environment.handleSlideNumber(key)
    }

    private func handleStageKey(_ key: LiveKey) -> Bool? {
        let meeting = environment.zoomMeeting
        switch key {
        case .toggleStageBoard:
            LiveCenterPane.set(boardOpen: !showsStageBoard)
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

    /// Vùng giữa: Trang chiếu & Media, hoặc Bảng Zoom thay chỗ (Phuoc 2026-12-20). Thanh đổi hai ngăn nằm ở đáy khay
    /// khung giữa (khay Trang chiếu, hay khay Bảng Zoom); khay Media có thanh đáy riêng (Phuoc 2026-12-30, việc 15).
    /// Đổi ngăn chỉ mờ dần: Bảng trượt lên sẽ kéo theo thanh đáy của nó, nhìn như thanh nhảy. Khung cũ mờ đi trước rồi
    /// khung mới mới hiện (`centerSwap`), tổng khoảng 0,2 giây, để Media không chồng mờ lên Bảng Zoom.
    private func center(sizes: PaneSizes, bucket: String) -> some View {
        ZStack {
            if showsStageBoard {
                VStack(spacing: 0) {
                    StageBoard { LiveCenterPane.set(boardOpen: false) }
                    LiveCenterDrawer()
                }
                .liveTray()
                // Viền hồng màu lớp Zoom (mục 5 mẫu `design/ui-fix-0926.html`), bo theo góc khay.
                .overlay {
                    RoundedRectangle(cornerRadius: LiveTray.radius, style: .continuous).strokeBorder(
                        Palette.layerZoom.opacity(0.7), lineWidth: 1
                    )
                    .allowsHitTesting(false)
                }
                .transition(Self.centerSwap)
                .zIndex(1)
            } else {
                slidesAndMedia(sizes: sizes, bucket: bucket)
                    .transition(Self.centerSwap)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .animation(.easeInOut(duration: 0.18), value: showsStageBoard)
    }

    /// Đổi khung giữa: khung cũ mờ đi 0,08 giây, khung mới hiện sau đó trong 0,12 giây (không chồng hai khung mờ).
    private static var centerSwap: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.12).delay(0.08)),
            removal: .opacity.animation(.easeIn(duration: 0.08))
        )
    }

    /// Khay Trang chiếu: lưới trang, thanh đáy đổi ngăn ở dưới cùng.
    private func slidesTray() -> some View {
        VStack(spacing: 0) {
            SlideStage(onEdit: onEdit)
                .overlay { SlideNumberBadge() }
            LiveCenterDrawer()
        }
    }

    private func slidesAndMedia(sizes: PaneSizes, bucket: String) -> some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                let width = proxy.size.width
                if showsMediaPanel {
                    let slidesWidth = LivePaneSizes.slidesWidth(split: sizes.split, width: width)
                    HStack(spacing: 0) {
                        // Cắt phần thừa: hàng nút đầu khung lỡ rộng hơn khung cũng không vẽ lấn dưới khung Media
                        // (Phuoc 2026-12-28 "Giao diện bị cắt, bể, chồng lấn": "Về đang chiếu" mất phím ⌃⌘L).
                        slidesTray()
                            .frame(width: slidesWidth)
                            .liveTray()
                            .environment(\.paneHasKeys, !mediaKeysActive)
                            .simultaneousGesture(TapGesture().onEnded { mediaHasKeys = false })
                        PaneDivider(
                            onDrag: { delta in
                                update(bucket) { $0.split = LivePaneSizes.split(dragX: dragBase + delta, width: width) }
                            },
                            onBegin: { dragBase = slidesWidth }, onEnd: { commit(bucket) },
                            onReset: { reset(bucket) { $0.split = LivePaneSizes.splitDefault } },
                            measure: Self.splitMeasure(slidesWidth / max(width, 1)),
                            accessibilityLabel: "Slides and media panel widths",
                            gutter: true)
                        VStack(spacing: 0) {
                            quickTray
                            quickDivider
                            MediaPanel(hasKeys: mediaKeysActive) { showsMediaPanel = false }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .liveTray()
                                .simultaneousGesture(TapGesture().onEnded { mediaHasKeys = true })
                        }
                    }
                } else {
                    // Gập Media: khay Bảng bấm nhanh vẫn ở trên, chạy ngang trên lưới trang (giả định, coordinator ghi
                    // 2027-01-02), không để khoảng trống ở cột phải.
                    VStack(spacing: 0) {
                        quickTray
                        Color.clear.frame(height: LiveTray.gap)
                        HStack(spacing: 0) {
                            slidesTray()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .liveTray()
                            // Phuoc 2026-12-20 "Làm sao để bật lên khung Media nếu lỡ đóng": dải mỏng mở lại.
                            MediaFoldRail { showsMediaPanel = true }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Khay Bảng bấm nhanh

    private var quickShape: QuickBoardShape { QuickBoardShape(rawValue: quickShapeRaw) ?? .wide }

    /// Khay cao vừa một hàng ô theo nấc; gập thì còn đầu khay.
    private var quickTray: some View {
        QuickBoardStrip()
            .frame(height: QuickBoardStrip.trayHeight(shape: quickShape, folded: isQuickFolded))
            .liveTray()
    }

    /// Vạch giữa khay Bảng bấm nhanh và khay Media: kéo xuống thì ô cao lên theo nấc (2:1, 16:9, 4:3, 1:1), vẫn một
    /// hàng (giả định, coordinator ghi 2027-01-02); bấm đúp về 2:1. Khay gập thì chỉ là khe.
    @ViewBuilder private var quickDivider: some View {
        if isQuickFolded {
            Color.clear.frame(height: LiveTray.gap)
        } else {
            PaneDivider(
                horizontal: true,
                onDrag: { delta in
                    quickShapeRaw = QuickBoardShape.nearest(height: quickDragBase + delta).rawValue
                },
                onBegin: { quickDragBase = quickShape.height },
                onEnd: {},
                onReset: { quickShapeRaw = QuickBoardShape.wide.rawValue },
                measure: UIText.s("Ô %@", quickShape.ratioLabel),
                accessibilityLabel: "Chiều cao ô Bảng bấm nhanh",
                gutter: true)
        }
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
        var left = LivePaneSizes.railLeftDefault(bucket: "l")
        var split = LivePaneSizes.splitDefault
        var band: CGFloat?

        /// Mặc định theo cỡ cửa sổ: cột trái 348 ở 1920, 312 ở 1512, 280 ở 1280.
        init(bucket: String) {
            left = LivePaneSizes.railLeftDefault(bucket: bucket)
        }
    }

    private var storedSizes: [String: PaneSizes] {
        guard let data = paneSizesRaw.data(using: .utf8),
            let decoded = try? JSONDecoder().decode([String: PaneSizes].self, from: data)
        else { return [:] }
        return decoded
    }

    private func update(_ bucket: String, _ change: (inout PaneSizes) -> Void) {
        var sizes = liveSizes ?? storedSizes[bucket] ?? PaneSizes(bucket: bucket)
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

/// Khay của màn Trực tiếp (mẫu `design/khong-vien/`, Phuoc duyệt 2026-12-30): mỗi khung một khay bo 10 màu
/// `bgPanel`, khe đen `gap` giữa các khay bằng bề dày vạch kéo (`PaneDivider.gutterThickness`).
enum LiveTray {
    /// Bằng `PaneDivider.gutterThickness` (8). Ghi số thẳng: hằng của `PaneDivider` (kiểu View, main actor) không dùng
    /// được làm giá trị hằng của kiểu không cách ly (CI-59).
    static let gap: CGFloat = 8
    static let radius: CGFloat = 10
}

extension View {
    func liveTray() -> some View {
        background(Palette.bgPanel)
            .clipShape(RoundedRectangle(cornerRadius: LiveTray.radius, style: .continuous))
    }
}

/// Hai khay của cột trái Trực tiếp (Phuoc chọn A 2026-12-30, mẫu `design/plan-library-split.html`): Chương trình và
/// Thư viện mỗi khung một khay bo góc trên nền tối của cột, cách nhau khe kéo được. Viền khay Thư viện ngả tím
/// (`Palette.sourceLibraryLine`) ở mép trên để liếc là biết khung nào.
enum LeftRailTray {
    static let radius: CGFloat = LiveTray.radius
}

extension View {
    func railTray(fill: Color, library: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: LeftRailTray.radius, style: .continuous)
        let edge: AnyShapeStyle =
            library
            ? AnyShapeStyle(
                LinearGradient(
                    stops: [
                        .init(color: Palette.sourceLibraryLine, location: 0),
                        .init(color: Palette.line, location: 0.08),
                    ], startPoint: .top, endPoint: .bottom))
            : AnyShapeStyle(Palette.line)
        return background(fill)
            .clipShape(shape)
            .overlay { shape.strokeBorder(edge, lineWidth: 1).allowsHitTesting(false) }
    }
}
