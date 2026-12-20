import CoreModel
import SwiftUI

/// Hàng "Dải Zoom" ở ô Zoom (TB.6 PR 2, mẫu `design/zoom-ribbon.html` cột phải): nút "Dải lên LED ⌃⌘U" bật tắt dải
/// dưới màn LED, nút bánh răng mở bảng kiểu dải. Chỉ hiện khi đã vào phòng bằng Cầu nối.
struct ZoomRibbonRow: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showsPanel = false

    var body: some View {
        let isLive = environment.isZoomRibbonLive
        HStack(spacing: 6) {
            Button {
                environment.toggleZoomRibbon()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "rectangle.split.3x1").font(.system(size: 10))
                    Text(verbatim: isLive ? "Gỡ Dải Zoom" : "Dải lên LED").lineLimit(1)
                    KeyCap(keys: "⌃⌘U", bare: true)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(ControlButtonStyle(kind: isLive ? .primary : .standard, small: true))
            .disabled(environment.show == nil || !environment.canShowZoomRibbon)
            .help(Text(verbatim: "Hàng khung người dự Zoom dưới màn LED, chữ trang chiếu dời lên trên (⌃⌘U)"))
            .contextMenu {
                // Ô "Dải Zoom" trên Bảng bấm nhanh: bấm là lên, bấm lại là gỡ.
                Button {
                    environment.toggleQuickPin(.zoomRibbon)
                } label: {
                    Text(
                        verbatim: environment.isQuickPinned(.zoomRibbon)
                            ? "Gỡ khỏi Bảng bấm nhanh" : "Ghim vào Bảng bấm nhanh")
                }
                .disabled(!environment.canEditQuickBoard)
            }
            Button {
                showsPanel.toggle()
            } label: {
                Image(systemName: "gearshape").font(.system(size: 11))
            }
            .buttonStyle(ControlButtonStyle(kind: showsPanel ? .primary : .standard, small: true))
            .help(Text(verbatim: "Kiểu Dải Zoom: trôi hay tĩnh, tốc độ, cỡ khung"))
            .accessibilityLabel(Text(verbatim: "Kiểu Dải Zoom"))
            .popover(isPresented: $showsPanel, arrowEdge: .bottom) {
                ZoomRibbonPanel()
                    .environment(environment)
            }
        }
        .frame(maxWidth: 290, alignment: .leading)
        .frame(height: 24)
    }
}

/// Bảng kiểu Dải Zoom: Chuyển động (Trôi, Tĩnh), Tốc độ trôi, Giây mỗi trang, Cỡ khung, Tràn xuống phần khuất, Ẩn người
/// tắt camera, Viền người nói. Đổi là có hiệu lực ngay trên LED và ô xem trước.
struct ZoomRibbonPanel: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let style = environment.zoomRibbonStyle
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(verbatim: "Dải Zoom dưới LED").font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Spacer(minLength: 8)
                Text(verbatim: summary(style)).font(Typography.caption).foregroundStyle(Palette.text2)
            }
            field("Chuyển động") {
                SegmentRow(
                    options: ZoomRibbonMotion.allCases.map { ($0, $0.displayName) },
                    selection: binding(\.motion))
            }
            if style.motion == .drift {
                field("Tốc độ trôi") {
                    SegmentRow(
                        options: ZoomRibbonSpeed.allCases.map { ($0, $0.displayName) },
                        selection: binding(\.speed))
                }
            } else {
                field("Mỗi trang") {
                    HStack(spacing: 8) {
                        Slider(value: binding(\.pageSeconds), in: ZoomRibbonStyle.pageSecondsRange, step: 1)
                        Text(verbatim: "\(Int(style.pageSeconds.rounded())) giây")
                            .font(Typography.number).foregroundStyle(Palette.text2)
                            .frame(width: 56, alignment: .trailing)
                    }
                }
            }
            field("Cỡ khung") {
                HStack(spacing: 8) {
                    Slider(value: binding(\.tileHeight), in: ZoomRibbonStyle.tileHeightRange, step: 0.005)
                    Text(verbatim: Self.percent(style.tileHeight))
                        .font(Typography.number).foregroundStyle(Palette.text2)
                        .frame(width: 56, alignment: .trailing)
                }
            }
            Text(verbatim: "Chiều cao khung theo chiều cao màn LED. Dải đủ chỗ thì đứng yên giữa, kể cả khi chọn Trôi.")
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
            toggle("Tràn xuống phần khuất", binding(\.entersBlindZone))
            toggle("Ẩn người tắt camera", binding(\.hidesNoVideo))
            toggle("Viền cam cho người đang nói", binding(\.emphasizesSpeaker))
            HStack {
                Text(verbatim: "Hình gửi lên Zoom không có dải.")
                    .font(Typography.caption).foregroundStyle(Palette.text3)
                Spacer(minLength: 8)
                Button {
                    environment.updateZoomRibbonStyle(ZoomRibbonStyle())
                } label: {
                    Text(verbatim: "Về mặc định")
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
        guard count > 0 else { return "Chưa có ai" }
        let reel = ZoomRibbonReel(size: environment.zoomRibbon.size, style: style)
        if count <= reel.capacity { return "\(count) người · đủ chỗ" }
        return "\(count) người · " + (style.motion == .drift ? "đang trôi" : "đổi trang")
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
