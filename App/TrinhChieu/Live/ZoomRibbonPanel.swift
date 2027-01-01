import CoreModel
import SwiftUI

/// Nút "Dải ⌃⌘U" ở hàng cuối ô Zoom, cạnh Lên LED và Màn nhắc (TB.6 PR 2; Phuoc 2026-12-20 "3 hàng, Dải Zoom xuống
/// hàng 3"): bật tắt dải người dự dưới màn LED. Chuột phải: ghim Bảng bấm nhanh. Chỉ hiện khi đã vào phòng bằng
/// Cầu nối.
struct ZoomRibbonButton: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let isLive = environment.isZoomRibbonLive
        Button {
            environment.toggleZoomRibbon()
        } label: {
            // Ô thẻ hẹp ở cửa sổ 1180: thiếu chỗ thì bỏ phím rồi chỉ còn biểu tượng.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) {
                    Text("Dải").lineLimit(1)
                    KeyCap(keys: "⌃⌘U", bare: true)
                }
                Text("Dải").lineLimit(1)
                Image(systemName: "rectangle.bottomthird.inset.filled").accessibilityLabel(Text("Dải Zoom"))
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ControlButtonStyle(kind: isLive ? .primary : .standard, small: true))
        .disabled(environment.show == nil || !environment.canShowZoomRibbon)
        .help(
            Text(
                verbatim: isLive
                    ? String(
                        localized:
                            "Gỡ Dải Zoom khỏi LED: hàng khung người dự nằm đè trên LED, chữ trang chiếu giữ nguyên (⌃⌘U)"
                    )
                    : String(
                        localized:
                            "Đưa Dải Zoom lên LED: hàng khung người dự nằm đè trên LED, chữ trang chiếu giữ nguyên (⌃⌘U)"
                    ))
        )
        .contextMenu {
            // Ô "Dải Zoom" trên Bảng bấm nhanh: bấm là lên, bấm lại là gỡ.
            Button {
                environment.toggleQuickPin(.zoomRibbon)
            } label: {
                Text(
                    verbatim: environment.isQuickPinned(.zoomRibbon)
                        ? String(localized: "Gỡ khỏi Bảng bấm nhanh") : String(localized: "Ghim vào Bảng bấm nhanh"))
            }
            .disabled(!environment.canEditQuickBoard)
        }
    }
}

/// Nút bánh răng ngay sau nút Dải: mở bảng kiểu Dải Zoom.
struct ZoomRibbonStyleButton: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showsPanel = false

    var body: some View {
        IconButton(
            systemImage: "gearshape", label: "Kiểu Dải Zoom: trôi hay tĩnh, tốc độ, cỡ khung", isOn: showsPanel,
            small: true
        ) {
            showsPanel.toggle()
        }
        .popover(isPresented: $showsPanel, arrowEdge: .bottom) {
            ZoomRibbonPanel()
                .environment(environment)
        }
    }
}

/// Bảng kiểu Dải Zoom: Chuyển động (Trôi, Tĩnh), Tốc độ trôi, Giây mỗi trang, Cỡ khung, Tràn xuống phần khuất, Ẩn người
/// tắt camera, Viền người nói. Chỗ và bề rộng dải chỉnh bằng Chỉnh vị trí ⌃⌘K (thanh "Nâng lên" bỏ 2026-12-31). Đổi
/// là có hiệu lực ngay trên LED và ô xem trước.
struct ZoomRibbonPanel: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let style = environment.zoomRibbonStyle
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Dải Zoom").font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Spacer(minLength: 8)
                Text(verbatim: summary(style)).font(Typography.caption).foregroundStyle(Palette.text2)
            }
            field(String(localized: "Chuyển động")) {
                SegmentRow(
                    options: ZoomRibbonMotion.allCases.map { ($0, $0.displayName) },
                    selection: binding(\.motion))
            }
            if style.motion == .drift {
                field(String(localized: "Tốc độ trôi")) {
                    SegmentRow(
                        options: ZoomRibbonSpeed.allCases.map { ($0, $0.displayName) },
                        selection: binding(\.speed))
                }
            } else {
                field(String(localized: "Mỗi trang")) {
                    HStack(spacing: 8) {
                        Slider(value: binding(\.pageSeconds), in: ZoomRibbonStyle.pageSecondsRange, step: 1)
                            .tint(Palette.accent)
                        Text(verbatim: UIText.s("%@ giây", "\(Int(style.pageSeconds.rounded()))"))
                            .font(Typography.number).foregroundStyle(Palette.text2)
                            .frame(width: 56, alignment: .trailing)
                    }
                }
            }
            field(String(localized: "Cỡ khung")) {
                HStack(spacing: 8) {
                    Slider(
                        value: Binding(
                            get: { environment.ribbonTileHeight }, set: { environment.ribbonTileHeight = $0 }),
                        in: ZoomRibbonStyle.tileHeightRange, step: 0.005
                    )
                    .tint(Palette.accent)
                    Text(verbatim: Self.percent(environment.ribbonTileHeight))
                        .font(Typography.number).foregroundStyle(Palette.text2)
                        .frame(width: 56, alignment: .trailing)
                }
            }
            toggle(
                String(localized: "Tràn xuống phần khuất"),
                Binding(get: { environment.ribbonBleeds }, set: { environment.ribbonBleeds = $0 }))
            toggle(String(localized: "Ẩn người tắt camera"), binding(\.hidesNoVideo))
            toggle(String(localized: "Viền cam cho người đang nói"), binding(\.emphasizesSpeaker))
            // Dải kéo tới bất kỳ chỗ nào, đổi rộng cao trên khung LED (Phuoc 2026-12-31), nhớ theo từng Cảnh.
            Text("Dời dải, đổi bề rộng: Chỉnh vị trí ⌃⌘K, kéo khối Dải Zoom trên khung LED.")
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer(minLength: 8)
                Button {
                    environment.updateZoomRibbonStyle(ZoomRibbonStyle())
                } label: {
                    Text("Về mặc định")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .disabled(style == ZoomRibbonStyle())
            }
        }
        .padding(16)
        .frame(width: 360)
        .background(Palette.bgPanel)
    }

    /// "6 người · đủ chỗ" hoặc "12 người · đang trôi".
    private func summary(_ style: ZoomRibbonStyle) -> String {
        let count = environment.zoomMeeting.ribbonTiles.count
        guard count > 0 else { return String(localized: "Chưa có ai") }
        let reel = ZoomRibbonReel(size: environment.zoomRibbon.size, style: style)
        if count <= reel.capacity { return UIText.s("%@ người · đủ chỗ", "\(count)") }
        return UIText.s("%@ người · ", "\(count)") + (style.motion == .drift ? "đang trôi" : "đổi trang")
    }

    static func percent(_ value: Double) -> String {
        let number = (value * 1000).rounded() / 10
        let text = number == number.rounded() ? String(Int(number)) : String(format: "%.1f", number)
        return text.replacingOccurrences(of: ".", with: ",") + "%"
    }

    private func binding<Value>(_ key: WritableKeyPath<ZoomRibbonStyle, Value>) -> Binding<Value> {
        Binding(
            get: { environment.zoomRibbonStyle[keyPath: key] },
            set: { value in
                var next = environment.zoomRibbonStyle
                next[keyPath: key] = value
                environment.updateZoomRibbonStyle(next)
            })
    }

    private func field(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: title).font(Typography.control).foregroundStyle(Palette.text2)
                .frame(width: 92, alignment: .leading)
            content()
        }
    }

    private func toggle(_ title: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(verbatim: title).font(Typography.control).foregroundStyle(Palette.text)
        }
        .toggleStyle(.switch).controlSize(.mini)
    }
}
