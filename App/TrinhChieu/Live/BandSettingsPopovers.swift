import CoreModel
import RenderEngine
import SwiftUI

/// Nút ⚙ cuối tiêu đề ô Màn hình nhắc (Phuoc 2026-12-20 "Bổ sung nút setting cho các lớp thông tin", mẫu
/// `design/top-band-layout.html` B): bảng nổi bật tắt, chỉnh cỡ bảy khối thông tin trên màn nhắc, cùng dữ liệu với
/// Cài đặt › Màn hình nhắc (``StageSettingsTab``), áp cho mọi bố cục, lưu theo máy.
struct StageBlocksButton: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showsPanel = false

    var body: some View {
        IconButton(
            systemImage: "gearshape", label: "Khối thông tin trên màn nhắc: bật tắt, cỡ chữ", isOn: showsPanel,
            small: true
        ) {
            showsPanel.toggle()
        }
        .popover(isPresented: $showsPanel, arrowEdge: .bottom) {
            StageBlocksPanel { showsPanel = false }
                .environment(environment)
        }
    }
}

/// Bảng nổi của ``StageBlocksButton``: mỗi khối một công tắc và thanh cỡ, rồi Báo trước khi clip hết, Về mặc định, mở
/// Cài đặt › Màn hình nhắc. Đổi là màn nhắc và ô xem trước đổi ngay.
struct StageBlocksPanel: View {
    let close: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue
    @State private var options = AppEnvironment.storedStageDisplay
    @State private var textScale = AppEnvironment.storedStageTextScale

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Khối thông tin trên màn nhắc").font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Spacer(minLength: 8)
                Text("Áp cho mọi bố cục").font(Typography.caption).foregroundStyle(Palette.text3)
            }
            VStack(spacing: 2) {
                ForEach(Array(StageSettingsTab.blocks.enumerated()), id: \.offset) { _, item in
                    blockRow(item.block, title: item.title)
                }
            }
            Hairline()
            HStack(spacing: 8) {
                Toggle(
                    isOn: Binding(
                        get: { options.clipEndNotice },
                        set: { value in update { $0.clipEndNotice = value } })
                ) {
                    Text("Báo trước khi clip hết")
                }
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                Text("Báo trước khi clip hết").font(Typography.control).foregroundStyle(Palette.text)
                Spacer(minLength: 4)
                Text(verbatim: UIText.s("%@ giây", "\(Int(options.effectiveClipWarning))"))
                    .font(Typography.caption).foregroundStyle(Palette.text3)
            }
            HStack(spacing: 8) {
                Button {
                    options = StageDisplayOptions()
                    textScale = 1
                    environment.setStageDisplay(options)
                    environment.setStageTextScale(1)
                } label: {
                    Text("Về mặc định")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                Spacer(minLength: 8)
                Button {
                    close()
                    settingsTab = SettingsTab.stage.rawValue
                    openSettings()
                } label: {
                    Text("Mở Cài đặt › Màn nhắc…")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            }
        }
        .padding(14)
        .frame(width: 320)
        .background(Palette.bgPanel)
        .onAppear {
            options = AppEnvironment.storedStageDisplay
            textScale = AppEnvironment.storedStageTextScale
        }
    }

    private func blockRow(_ block: StageDisplayOptions.Block, title: String) -> some View {
        let visible = options.isVisible(block)
        let scale = block == .current ? textScale : options.scale(block)
        return HStack(spacing: 8) {
            Toggle(isOn: visibleBinding(block)) {
                Text(verbatim: UIText.s("Hiện %@", "\(title)"))
            }
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            Text(verbatim: title)
                .font(Typography.control)
                .foregroundStyle(visible ? Palette.text : Palette.text3)
                .lineLimit(1)
                .frame(width: 84, alignment: .leading)
            Slider(value: scaleBinding(block), in: StageDisplayOptions.scaleRange, step: 0.05)
                .controlSize(.mini)
                .disabled(!visible)
                .accessibilityLabel(Text(verbatim: UIText.s("Cỡ %@", "\(title)")))
            Text(verbatim: "\(Int((scale * 100).rounded()))%")
                .font(Typography.numberSmall)
                .foregroundStyle(Palette.text2)
                .frame(width: 38, alignment: .trailing)
                .opacity(visible ? 1 : 0.4)
        }
        .frame(height: 24)
    }

    private func update(_ change: (inout StageDisplayOptions) -> Void) {
        change(&options)
        environment.setStageDisplay(options)
    }

    private func visibleBinding(_ block: StageDisplayOptions.Block) -> Binding<Bool> {
        Binding(
            get: { options.isVisible(block) },
            set: { visible in
                update { value in
                    if visible {
                        value.hidden.remove(block)
                    } else {
                        value.hidden.insert(block)
                    }
                }
            })
    }

    private func scaleBinding(_ block: StageDisplayOptions.Block) -> Binding<Double> {
        if block == .current {
            return Binding(
                get: { textScale },
                set: { value in
                    textScale = value
                    environment.setStageTextScale(value)
                })
        }
        return Binding(
            get: { options.scale(block) },
            set: { value in update { $0.scales[block] = (value * 20).rounded() / 20 } })
    }
}

/// Nút ⚙ cuối tiêu đề khung Đầu ra chính (Phuoc 2026-12-20 "Thêm nút setting màn LED"): bảng nổi "Màn LED".
struct LEDOutputSettingsButton: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showsPanel = false

    var body: some View {
        IconButton(
            systemImage: "gearshape", label: "Màn LED: Live, vạch phần khuất, ảnh thử", isOn: showsPanel, small: true
        ) {
            showsPanel.toggle()
        }
        .popover(isPresented: $showsPanel, arrowEdge: .bottom) {
            LEDOutputPanel { showsPanel = false }
                .environment(environment)
        }
    }
}

/// Bảng "Màn LED": màn đang gắn, Live (gắn màn LED hay chỉ xem trước), để màn đen khi Live tắt, vạch phần khuất,
/// ảnh thử; gán màn và kéo góc mở Cài đặt › Đầu ra (bảng đầy đủ ở đó). Bấm đúp khung màn nhắc để đổi chỗ hai khung.
struct LEDOutputPanel: View {
    let close: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue
    @AppStorage(BlindZoneGuide.storageKey) private var showsBlindZoneGuide = true

    var body: some View {
        let pattern = environment.outputs.testPatterns[.program]
        VStack(alignment: .leading, spacing: 10) {
            Text("Màn LED").font(Typography.bodyStrong).foregroundStyle(Palette.text)
            row(String(localized: "Màn gắn")) {
                Text(verbatim: displayText)
                    .font(Typography.control).foregroundStyle(Palette.text2)
                    .lineLimit(1).truncationMode(.middle)
            }
            row("Live", detail: String(localized: "Gắn màn LED; tắt là chỉ xem trước")) {
                Toggle(
                    isOn: Binding(
                        get: { environment.isMainOutputLive }, set: { environment.setMainOutputLive($0) })
                ) {
                    Text(verbatim: "Live")
                }
                .labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
            row(String(localized: "Khi Live tắt"), detail: String(localized: "Để màn LED đen thay vì nhả màn")) {
                Toggle(
                    isOn: Binding(
                        get: { environment.settings.value.holdBlackWhenLiveOff },
                        set: { environment.setBlackWhenLiveOff($0) })
                ) {
                    Text("Để màn LED đen")
                }
                .labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
            row(String(localized: "Vạch phần khuất"), detail: String(localized: "Phần dưới LED dễ bị che")) {
                Toggle(isOn: $showsBlindZoneGuide) {
                    Text("Hiện vạch phần khuất")
                }
                .labelsHidden().toggleStyle(.switch).controlSize(.mini)
            }
            row(String(localized: "Ảnh thử")) {
                Menu {
                    Button {
                        environment.requestTestPattern(nil, for: .program)
                    } label: {
                        Text("Tắt")
                    }
                    Divider()
                    ForEach(TestPattern.allCases, id: \.self) { item in
                        Button {
                            environment.requestTestPattern(item, for: .program)
                        } label: {
                            if item == pattern {
                                Label(item.title, systemImage: "checkmark")
                            } else {
                                Text(verbatim: item.title)
                            }
                        }
                    }
                } label: {
                    Text(verbatim: pattern?.title ?? String(localized: "Tắt")).lineLimit(1)
                }
                .menuStyle(.button)
                .buttonStyle(ControlButtonStyle(kind: pattern == nil ? .standard : .danger, small: true))
                .fixedSize()
            }
            Text("Bấm đúp khung màn nhắc để đổi chỗ với khung LED.")
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
            Hairline()
            Button {
                close()
                settingsTab = SettingsTab.outputs.rawValue
                openSettings()
            } label: {
                Text("Mở Cài đặt › Đầu ra… (gán màn, kéo góc)")
            }
            .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
        }
        .padding(14)
        .frame(width: 300)
        .background(Palette.bgPanel)
    }

    private var displayText: String {
        if let display = environment.outputs.attached[.program] {
            return "\(display.name) · \(display.pixelWidth)×\(display.pixelHeight)"
        }
        if let display = environment.outputs.heldDisplay {
            return UIText.s("%@ · chưa gắn", "\(display.name)")
        }
        return String(localized: "Chưa có màn")
    }

    private func row<Content: View>(
        _ title: String, detail: String? = nil, @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title).font(Typography.control).foregroundStyle(Palette.text)
                if let detail {
                    Text(verbatim: detail).font(Typography.caption).foregroundStyle(Palette.text3).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            content()
        }
    }
}
