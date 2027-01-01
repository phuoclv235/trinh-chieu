import CoreModel
import RenderEngine
import SwiftUI

/// Cài đặt › Màn hình nhắc: bảng chỉnh nhanh từng khối thông tin (bước A của phương án C, Phuoc chọn 2026-12-11,
/// mẫu `design/stage-settings.html` duyệt 2026-12-15). Bên trái bật tắt và kéo to nhỏ, bên phải là bản xem trước của
/// chính màn hình nhắc nên đổi gì thấy ngay. Áp cho mọi bố cục của màn nhắc, lưu theo máy.
struct StageSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var options = AppEnvironment.storedStageDisplay
    @State private var textScale = AppEnvironment.storedStageTextScale

    /// Bảy khối thông tin, dùng chung với bảng ⚙ ở ô Màn hình nhắc (``StageBlocksPanel``).
    static let blocks: [(block: StageDisplayOptions.Block, title: String, detail: String)] = [
        (.title, String(localized: "Tiêu đề"), String(localized: "Tên mục và nhãn đoạn")),
        (.clock, String(localized: "Giờ thật"), "HH:mm:ss"),
        (.countdown, String(localized: "Đếm ngược"), String(localized: "Menu Đồng hồ")),
        (.clip, String(localized: "Clip còn lại"), String(localized: "Tên clip và số giây còn lại")),
        (.current, String(localized: "Chữ trang"), String(localized: "Trang đang chiếu")),
        (.next, String(localized: "Trang kế"), String(localized: "Chữ trang sau")),
        (.notes, String(localized: "Ghi chú"), String(localized: "Ghi chú của trang")),
    ]

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    lookSection
                    blocksSection
                    moreSection
                    Button {
                        options = StageDisplayOptions()
                        textScale = 1
                        environment.setStageDisplay(options)
                        environment.setStageTextScale(1)
                    } label: {
                        Text("Về mặc định")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                }
                .padding(24)
            }
            .frame(width: 460)
            Rectangle().fill(Palette.line).frame(width: 1)
            preview
        }
        .frame(minHeight: 560, idealHeight: 660)
        .background(Palette.bgPanel)
        .onAppear { reloadStored() }
        // E8: nhập cấu hình khi thẻ đang mở thì đọc lại, lần chỉnh kế không ghi đè giá trị vừa nhập.
        .onChange(of: environment.settingsImportRevision) { _, _ in reloadStored() }
    }

    private func reloadStored() {
        options = AppEnvironment.storedStageDisplay
        textScale = AppEnvironment.storedStageTextScale
    }

    // MARK: - Các phần

    private var lookSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(
                title: "Bố cục", systemImage: "rectangle.3.group",
                detail: "Chọn được cả ở ô Màn hình nhắc trên màn Trực tiếp.")
            let current = environment.stageLookID
            let looks = environment.availableLooks(for: .stage)
            Picker(
                selection: Binding(
                    get: { current },
                    set: { environment.setOutputLook(.stage, lookID: $0) })
            ) {
                Text("Màn nhắc mặc định").tag(StageLayout.promptLookID)
                ForEach(looks, id: \.id) { look in
                    Text(verbatim: look.name).tag(look.id)
                }
            } label: {
                Text("Bố cục")
            }
            .labelsHidden()
            .frame(maxWidth: .infinity)
        }
    }

    private var blocksSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(
                title: "Khối thông tin", systemImage: "list.bullet.rectangle",
                detail: "Bật tắt, kéo to nhỏ. Áp cho mọi bố cục.")
            SettingsGroup {
                ForEach(Array(Self.blocks.enumerated()), id: \.offset) { index, item in
                    blockRow(item.block, title: item.title, detail: item.detail, last: index == Self.blocks.count - 1)
                }
            }
        }
    }

    private func blockRow(
        _ block: StageDisplayOptions.Block, title: String, detail: String, last: Bool
    ) -> some View {
        let visible = options.isVisible(block)
        let scale = block == .current ? textScale : options.scale(block)
        return HStack(spacing: 12) {
            Toggle(isOn: visibleBinding(block)) {
                Text(verbatim: UIText.s("Hiện %@", "\(title)"))
            }
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Text(verbatim: detail).font(Typography.caption).foregroundStyle(Palette.text3).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(visible ? 1 : 0.4)
            Slider(value: scaleBinding(block), in: StageDisplayOptions.scaleRange, step: 0.05)
                .tint(Palette.accent)
                .frame(width: 132)
                .disabled(!visible)
                .accessibilityLabel(Text(verbatim: UIText.s("Cỡ %@", "\(title)")))
            Text(verbatim: "\(Int((scale * 100).rounded()))%")
                .font(Typography.number)
                .foregroundStyle(Palette.text2)
                .frame(width: 44, alignment: .trailing)
                .opacity(visible ? 1 : 0.4)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            if !last {
                Hairline()
            }
        }
    }

    private var moreSection: some View {
        SettingsGroup {
            SettingsRow(title: "Hàng ô lớn", detail: String(localized: "Đếm ngược và clip còn lại")) {
                SegmentedChoice(
                    options: [.init(value: false, title: "Trên"), .init(value: true, title: "Dưới")],
                    selection: Binding(
                        get: { options.widgetsAtBottom },
                        set: { value in update { $0.widgetsAtBottom = value } }),
                    accessibilityTitle: Text("Vị trí hàng ô lớn")
                )
                .fixedSize()
            }
            SettingsRow(title: "Clip sắp hết", detail: String(localized: "Số giây còn lại chuyển vàng")) {
                HStack(spacing: 6) {
                    TextField(
                        "",
                        value: Binding(
                            get: { Int(options.effectiveClipWarning) },
                            set: { value in update { $0.clipWarning = Double(value) } }),
                        format: .number
                    )
                    .multilineTextAlignment(.trailing)
                    .font(Typography.number)
                    .frame(width: 56)
                    .accessibilityLabel(Text("Giây cảnh báo clip"))
                    Text("giây").font(Typography.caption).foregroundStyle(Palette.text3)
                }
            }
            // T1.19 PR 3b (Phuoc duyệt 2026-12-17, phương án B): mặc định tắt.
            SettingsRow(
                title: "Báo trước khi clip hết",
                detail: String(localized: "Trong những giây cảnh báo: “rồi giữ khung cuối”, “rồi → tên”")
            ) {
                Toggle(
                    isOn: Binding(
                        get: { options.clipEndNotice },
                        set: { value in update { $0.clipEndNotice = value } })
                ) {
                    Text("Báo trước khi clip hết")
                }
                .labelsHidden()
                .toggleStyle(.switch)
            }
            SettingsRow(
                title: "Phím tắt", detail: String(localized: "Chữ trang to nhỏ khi đang chiếu"), showsDivider: false
            ) {
                HStack(spacing: 4) {
                    KeyCap(keys: "⌃⌘+")
                    KeyCap(keys: "⌃⌘−")
                    KeyCap(keys: "⌃⌘0")
                }
            }
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Xem trước").font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Text("· giống hệt màn hình nhắc").font(Typography.caption).foregroundStyle(Palette.text2)
                Spacer()
            }
            if environment.engine != nil {
                OutputPreviewCard(role: .stage, inset: 0, showsHeader: false)
                    .aspectRatio(16 / 9, contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .fill(Color.black)
                    .aspectRatio(16 / 9, contentMode: .fit)
            }
            Text(
                verbatim:
                    String(
                        localized: """
                            Lưu theo máy này, không đổi tệp chương trình. Khi bảng này mở, ô Màn hình nhắc ở màn \
                            Trực tiếp \
                            tạm trống vì bản xem trước chỉ hiện ở một chỗ.
                            """)
            )
            .font(Typography.caption)
            .foregroundStyle(Palette.text3)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(Palette.bgWindow)
    }

    // MARK: - Ràng buộc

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
