import Foundation
import SwiftUI

/// Chế độ Trực tiếp: ba cột theo mẫu `design/live.html`. Trái: chương trình buổi nhóm và thư viện thu gọn; giữa:
/// dải lớp, rồi khung Trang chiếu và khung Media cạnh nhau (T1.17 bố trí A); phải: xem trước, luồng tín hiệu, đồng
/// hồ. Ba vạch co giãn (mép hai cột bên, giữa hai khung), nhớ theo cỡ cửa sổ. Phím điều khiển nghe cho cả cửa sổ.
struct LiveWorkspace: View {
    let showsRightRail: Bool
    /// Mở chế độ Soạn thảo với một bộ trình chiếu.
    let onEdit: (UUID) -> Void
    @Environment(AppEnvironment.self) private var environment
    @AppStorage("live.mediaPanel") private var showsMediaPanel = true
    @AppStorage("live.paneSizes") private var paneSizesRaw = ""
    /// Giá trị lúc bắt đầu kéo một vạch.
    @State private var dragBase: CGFloat = 0
    @State private var liveSizes: PaneSizes?

    var body: some View {
        GeometryReader { window in
            let bucket = LivePaneSizes.bucket(windowWidth: window.size.width)
            let sizes = liveSizes ?? storedSizes[bucket] ?? PaneSizes()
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
                if showsRightRail {
                    PaneDivider(
                        onDrag: { delta in
                            update(bucket) {
                                $0.right = LivePaneSizes.clamp(dragBase - delta, to: LivePaneSizes.railRightRange)
                            }
                        },
                        onBegin: { dragBase = sizes.right }, onEnd: { commit(bucket) },
                        onReset: { reset(bucket) { $0.right = LivePaneSizes.railRightDefault } },
                        measure: String(format: String(localized: "Outputs %lld pt"), Int(sizes.right)),
                        accessibilityLabel: "Outputs column width")
                    LiveRightRail()
                        .frame(width: sizes.right)
                        .background(Palette.bgPanel)
                        .transition(.move(edge: .trailing))
                }
            }
        }
        .background {
            LiveKeyMonitor { key in
                if key == .toggleMediaPanel {
                    showsMediaPanel.toggle()
                    return true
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
    }

    // MARK: - Cột và khung

    private var leftRail: some View {
        GeometryReader { proxy in
            // Chương trình và thư viện chia cột theo tỉ lệ 1,2 : 1 như mẫu.
            let planHeight = (proxy.size.height * 1.2 / 2.2).rounded()
            VStack(spacing: 0) {
                ServicePlanPanel()
                    .frame(height: planHeight)
                Hairline()
                CompactLibrary(hidesMedia: showsMediaPanel) { row in
                    if let item = environment.planItem(for: row) {
                        environment.appendToPlan(item)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func center(sizes: PaneSizes, bucket: String) -> some View {
        VStack(spacing: 0) {
            LayerBar()
            Hairline()
            GeometryReader { proxy in
                let width = proxy.size.width
                if showsMediaPanel {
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

    /// Bề rộng ba vạch của một nhóm cỡ cửa sổ.
    struct PaneSizes: Codable, Equatable {
        var left = LivePaneSizes.railLeftDefault
        var right = LivePaneSizes.railRightDefault
        var split = LivePaneSizes.splitDefault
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
