import CoreModel
import SwiftUI

/// Thẻ thuộc tính của cửa sổ Sửa mẫu (mẫu `design/theme-edit.html`, trạng thái `edit`, `edit-bg`, `edit-paging`).
enum ThemeEditorTab: String, CaseIterable, Sendable {
    case text
    case background
    case paging

    var title: String {
        switch self {
        case .text: return String(localized: "Chữ")
        case .background: return String(localized: "Nền")
        case .paging: return "Chia trang"
        }
    }
}

/// Cột phải của cửa sổ Sửa mẫu: hàng thẻ Chữ, Nền, Chia trang và các trường của thẻ đang mở. Mọi thay đổi đi qua
/// `edit` (một bước hoàn tác; sửa liền nhau trên cùng trường gộp một bước).
struct ThemeEditorInspector: View {
    let theme: Theme
    @Binding var tab: ThemeEditorTab
    @Binding var slot: ThemeSlotKind
    let edit: (_ name: String, _ key: String?, _ change: @escaping (inout Theme) -> Void) -> Void

    var body: some View {
        VStack(spacing: 0) {
            tabs
            ScrollView {
                Group {
                    switch tab {
                    case .text: ThemeTextFields(theme: theme, slot: $slot, edit: edit)
                    case .background: ThemeBackgroundFields(theme: theme, edit: edit)
                    case .paging: ThemePagingFields(theme: theme, edit: edit)
                    }
                }
                .padding(InspectorMetrics.bodyInsets)
            }
        }
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(ThemeEditorTab.allCases, id: \.self) { item in
                let selected = item == tab
                Button {
                    tab = item
                } label: {
                    Text(verbatim: item.title)
                        .font(selected ? Typography.controlStrong : Typography.control)
                        .foregroundStyle(selected ? Palette.text : Palette.text2)
                        .padding(.horizontal, 9)
                        .frame(maxHeight: .infinity)
                        .overlay(alignment: .bottom) {
                            if selected { Rectangle().fill(Palette.accent).frame(height: 2) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .frame(height: 40)
        .overlay(alignment: .bottom) { Hairline() }
    }
}

// MARK: - Thẻ Chữ

private struct ThemeTextFields: View {
    let theme: Theme
    @Binding var slot: ThemeSlotKind
    let edit: (_ name: String, _ key: String?, _ change: @escaping (inout Theme) -> Void) -> Void

    private var style: TextStyle { theme.slots[slot].style }
    private var frame: PixelRect { theme.slots[slot].frame }
    private static let locale = Locale(identifier: "vi_VN")

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            InspectorField("Ô mẫu đang sửa") {
                SegmentedChoice(
                    options: [
                        .init(value: ThemeSlotKind.body, title: "Lời"),
                        .init(value: ThemeSlotKind.title, title: "Tiêu đề"),
                        .init(value: ThemeSlotKind.reference, title: "Địa chỉ câu"),
                    ],
                    selection: $slot, accessibilityTitle: Text("Ô mẫu đang sửa"))
            }
            InspectorField("Phông chữ") {
                Picker(selection: value(\.fontFamily, key: "fontFamily")) {
                    Text("Hệ thống").tag("system")
                    ForEach(FontFamilies.all, id: \.self) { family in
                        Text(verbatim: family).tag(family)
                    }
                } label: {
                    Text("Phông chữ")
                }
                .labelsHidden()
            }
            HStack(alignment: .top, spacing: 8) {
                InspectorField("Độ đậm") {
                    Picker(selection: value(\.fontWeight, key: "fontWeight")) {
                        ForEach(FontWeights.all, id: \.value) { weight in
                            Text(weight.title).tag(weight.value)
                        }
                    } label: {
                        Text("Độ đậm")
                    }
                    .labelsHidden()
                }
                InspectorField("Cỡ chữ") {
                    NumberField(
                        title: "Cỡ chữ", unit: "pt", value: value(\.fontSize, key: "fontSize"), range: 8...400)
                }
            }
            HStack(alignment: .top, spacing: 8) {
                InspectorField("Căn ngang") {
                    IconChoice<CoreModel.TextAlignment>(
                        options: [
                            .init(value: .left, systemImage: "text.alignleft", label: "Căn trái"),
                            .init(value: .center, systemImage: "text.aligncenter", label: "Căn giữa"),
                            .init(value: .right, systemImage: "text.alignright", label: "Căn phải"),
                        ],
                        selection: value(\.alignment, key: "alignment"),
                        accessibilityTitle: Text("Căn ngang"))
                }
                InspectorField("Căn dọc") {
                    IconChoice<CoreModel.VerticalAlignment>(
                        options: [
                            .init(value: .top, systemImage: "align.vertical.top", label: "Căn trên"),
                            .init(value: .middle, systemImage: "align.vertical.center", label: "Căn giữa"),
                            .init(value: .bottom, systemImage: "align.vertical.bottom", label: "Căn dưới"),
                        ],
                        selection: value(\.verticalAlignment, key: "verticalAlignment"),
                        accessibilityTitle: Text("Căn dọc"))
                }
            }
            InspectorField("Màu chữ") {
                ColorField(title: "Màu chữ", color: value(\.color, key: "color"))
            }
            InspectorSlider(
                title: "Khoảng dòng", reset: nil, value: value(\.lineHeight, key: "lineHeight"), range: 0.8...2.4,
                step: 0.05, format: { $0.formatted(.number.precision(.fractionLength(2)).locale(Self.locale)) })
            InspectorGroup(spacing: 0) {
                SwitchRow(
                    title: "Chữ hoa", reset: nil,
                    isOn: toggle(\.transform, key: "transform", off: .none, on: .uppercase))
                SwitchRow(
                    title: "Viền chữ", reset: nil,
                    isOn: toggle(\.stroke, key: "stroke", off: .none, on: TextStroke(color: .black, width: 4)))
                SwitchRow(
                    title: "Bóng chữ", reset: nil,
                    isOn: toggle(
                        \.shadow, key: "shadow", off: .none,
                        on: TextShadow(
                            color: RGBA(red: 0, green: 0, blue: 0, alpha: 170), radius: 8,
                            offset: PixelPoint(x: 0, y: 3))))
                SwitchRow(
                    title: "Hộp nền sau chữ", reset: nil,
                    isOn: toggle(
                        \.box, key: "box", off: .none,
                        on: TextBox(
                            color: RGBA(red: 0, green: 0, blue: 0, alpha: 150),
                            padding: CoreModel.EdgeInsets(top: 12, right: 24, bottom: 12, left: 24), cornerRadius: 8)))
                SwitchRow(
                    title: "Co chữ cho vừa ô", reset: nil,
                    isOn: toggle(\.autoFit, key: "autoFit", off: .none, on: AutoFit(mode: .shrink, minScale: 0.5)))
            }
            motionFields
            InspectorGroup {
                Text("Vị trí và cỡ ô").font(Typography.caption).foregroundStyle(Palette.text2)
                HStack(alignment: .top, spacing: 8) {
                    frameField("X", \.x, range: -4000...8000)
                    frameField("Y", \.y, range: -4000...8000)
                }
                HStack(alignment: .top, spacing: 8) {
                    frameField(String(localized: "Rộng"), \.width, range: 1...8000)
                    frameField("Cao", \.height, range: 1...8000)
                }
                Text(
                    verbatim:
                        "Kéo ô trên khung vẽ hoặc gõ số. Tránh đặt chữ vào phần dưới cùng màn LED, chỗ dễ bị khuất."
                )
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// "Hiệu ứng chữ" và "Nhịp" (TE.1, mẫu `design/text-motion.html`): cả mẫu, không theo ô. "Mờ chéo" là không có
    /// hiệu ứng riêng, chữ đổi cùng nền theo kiểu chuyển trang.
    private var motionFields: some View {
        let motion = theme.textMotion
        return InspectorGroup {
            InspectorField("Hiệu ứng chữ") {
                Picker(
                    selection: Binding<TextMotion.Kind?>(
                        get: { motion?.kind },
                        set: { kind in
                            edit("Đổi hiệu ứng chữ", "textMotion") { theme in
                                theme.textMotion = kind.map { TextMotion(kind: $0, pace: motion?.pace ?? .normal) }
                            }
                        })
                ) {
                    Text("Mờ chéo").tag(TextMotion.Kind?.none)
                    ForEach(TextMotion.Kind.allCases, id: \.self) { kind in
                        Text(verbatim: kind.title).tag(TextMotion.Kind?.some(kind))
                    }
                } label: {
                    Text("Hiệu ứng chữ")
                }
                .labelsHidden()
            }
            if let motion {
                InspectorField("Nhịp") {
                    SegmentedChoice(
                        options: TextMotion.Pace.allCases.map { .init(value: $0, title: $0.title) },
                        selection: Binding(
                            get: { motion.pace },
                            set: { pace in
                                edit("Đổi nhịp hiệu ứng chữ", "textMotion") { theme in
                                    theme.textMotion = TextMotion(kind: motion.kind, pace: pace)
                                }
                            }),
                        accessibilityTitle: Text("Nhịp"))
                }
            }
            Text(
                verbatim: motion == nil
                    ? String(
                        localized:
                            "Chữ đổi cùng nền theo kiểu chuyển trang. Chọn một hiệu ứng để lời hiện theo từng dòng.")
                    : String(
                        localized:
                            "Hiệu ứng chữ thay Mờ chéo cho riêng lớp chữ; nền vẫn theo kiểu chuyển trang. Bấm nhanh liền nhau thì chữ hiện ngay."
                    )
            )
            .font(Typography.caption)
            .foregroundStyle(Palette.text3)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func value<Value: Equatable>(_ path: WritableKeyPath<TextStyle, Value>, key: String) -> Binding<Value> {
        let slot = slot
        return Binding(
            get: { style[keyPath: path] },
            set: { newValue in
                edit("Đổi kiểu chữ của mẫu", "\(slot.rawValue).\(key)") { theme in
                    theme.slots[slot].style[keyPath: path] = newValue
                }
            })
    }

    private func toggle<Value: Equatable>(
        _ path: WritableKeyPath<TextStyle, Value>, key: String, off: Value, on: Value
    ) -> Binding<Bool> {
        let field = value(path, key: key)
        return Binding(get: { field.wrappedValue != off }, set: { field.wrappedValue = $0 ? on : off })
    }

    private func frameField(
        _ title: String, _ path: WritableKeyPath<PixelRect, Double>, range: ClosedRange<Double>
    ) -> some View {
        let slot = slot
        return InspectorField(LocalizedStringKey(title)) {
            NumberField(
                title: LocalizedStringKey(title), unit: "px",
                value: Binding(
                    get: { frame[keyPath: path] },
                    set: { newValue in
                        edit("Dời ô mẫu", "\(slot.rawValue).frame") { theme in
                            theme.slots[slot].frame[keyPath: path] = newValue.rounded()
                        }
                    }),
                range: range)
        }
    }
}

// MARK: - Thẻ Nền

private struct ThemeBackgroundFields: View {
    let theme: Theme
    let edit: (_ name: String, _ key: String?, _ change: @escaping (inout Theme) -> Void) -> Void
    @Environment(AppEnvironment.self) private var environment

    private var background: SlideBackground { theme.background }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            InspectorField("Kiểu nền") {
                SegmentedChoice(
                    options: [
                        .init(value: BackgroundKind.color, title: "Màu"),
                        .init(value: BackgroundKind.media, title: "Ảnh, video"),
                        .init(value: BackgroundKind.none, title: "Trong suốt"),
                    ],
                    selection: kind, accessibilityTitle: Text("Kiểu nền"))
            }
            switch background.kind {
            case .none:
                Text(
                    verbatim:
                        String(
                            localized: """
                                Chữ của mẫu đè lên nền đang chạy ở lớp Nền (video, ảnh) mà không che nó. Đây là cách \
                                dùng \
                                thường ngày ở buổi nhóm.
                                """)
                )
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
            case .color:
                InspectorField("Màu") {
                    ColorField(
                        title: "Màu",
                        color: Binding(
                            get: { background.color ?? .black },
                            set: { color in change("color") { $0.color = color } }))
                }
            case .media:
                mediaFields
            }
        }
    }

    @ViewBuilder private var mediaFields: some View {
        let items = environment.libraryMedia(.image) + environment.libraryMedia(.video)
        let current = background.mediaID.flatMap { environment.library?.media[$0] }
        InspectorField("Media") {
            Menu {
                if items.isEmpty {
                    Text("Thư viện Media đang trống")
                }
                ForEach(items, id: \.id) { info in
                    Button {
                        change("media") { $0.mediaID = info.id }
                    } label: {
                        Label(info.originalName, systemImage: info.kind == .video ? "film" : "photo")
                    }
                }
            } label: {
                Text(verbatim: current?.originalName ?? String(localized: "Chọn từ Media…")).lineLimit(1)
            }
            .menuStyle(.button)
            .menuHover()
        }
        if current?.kind == .video {
            InspectorGroup(spacing: 0) {
                SwitchRow(
                    title: "Lặp lại", reset: nil,
                    isOn: Binding(
                        get: { background.loop ?? true }, set: { loop in change("loop") { $0.loop = loop } }))
                SwitchRow(
                    title: "Tắt tiếng", reset: nil,
                    isOn: Binding(
                        get: { background.muted ?? false }, set: { muted in change("muted") { $0.muted = muted } }))
            }
        }
    }

    private var kind: Binding<BackgroundKind> {
        Binding(
            get: { background.kind },
            set: { kind in
                edit("Đổi nền của mẫu", nil) { theme in
                    switch kind {
                    case .none: theme.background = .none
                    case .color: theme.background = .color(theme.background.color ?? .black)
                    case .media:
                        var media = theme.background
                        media.kind = .media
                        if media.loop == nil { media.loop = true }
                        if media.muted == nil { media.muted = true }
                        theme.background = media
                    }
                }
            })
    }

    private func change(_ key: String, _ apply: @escaping (inout SlideBackground) -> Void) {
        edit("Đổi nền của mẫu", "background.\(key)") { apply(&$0.background) }
    }
}

// MARK: - Thẻ Chia trang

private struct ThemePagingFields: View {
    let theme: Theme
    let edit: (_ name: String, _ key: String?, _ change: @escaping (inout Theme) -> Void) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Bài hát").font(Typography.bodyStrong).foregroundStyle(Palette.text)
            InspectorField("Số dòng tối đa mỗi trang") {
                NumberField(
                    title: "Số dòng tối đa mỗi trang", unit: String(localized: "dòng"),
                    value: Binding(
                        get: { Double(theme.lyrics.maxLinesPerSlide) },
                        set: { value in
                            edit("Đổi cách chia trang", "lyrics.maxLines") {
                                $0.lyrics.maxLinesPerSlide = Int(value.rounded())
                            }
                        }),
                    range: 1...12)
            }
            Text(
                verbatim:
                    "Bấm \"Chia trang gọn\" trong bài để chia lại 2 dòng mỗi trang, không quá số này. Bài đã chia tay giữ nguyên."
            )
            .font(Typography.caption)
            .foregroundStyle(Palette.text3)
            .fixedSize(horizontal: false, vertical: true)
            Hairline()
            Text("Kinh Thánh").font(Typography.bodyStrong).foregroundStyle(Palette.text)
            InspectorField("Số ký tự tối đa mỗi trang") {
                NumberField(
                    title: "Số ký tự tối đa mỗi trang", unit: nil,
                    value: Binding(
                        get: { Double(theme.scripture.maxCharactersPerSlide) },
                        set: { value in
                            edit("Đổi cách chia trang", "scripture.maxCharacters") {
                                $0.scripture.maxCharactersPerSlide = Int(value.rounded())
                            }
                        }),
                    range: 40...2000)
            }
            InspectorGroup(spacing: 0) {
                SwitchRow(
                    title: "Hiện địa chỉ câu", reset: nil,
                    isOn: Binding(
                        get: { theme.scripture.showReference },
                        set: { isOn in edit("Đổi cách chia trang", nil) { $0.scripture.showReference = isOn } }))
            }
            InspectorField("Số câu") {
                SegmentedChoice(
                    options: [
                        .init(value: VerseNumberStyle.superscript, title: "Chỉ số nhỏ phía trên"),
                        .init(value: VerseNumberStyle.none, title: "Ẩn"),
                    ],
                    selection: Binding(
                        get: { theme.scripture.verseNumbers },
                        set: { style in edit("Đổi cách chia trang", nil) { $0.scripture.verseNumbers = style } }),
                    accessibilityTitle: Text("Số câu"))
            }
        }
    }
}
