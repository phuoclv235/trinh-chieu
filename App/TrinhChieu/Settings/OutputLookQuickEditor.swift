import CoreModel
import LibraryStore
import SwiftUI

/// Sửa nhanh bố cục đang áp cho đầu ra chính (bản tối giản trước trình soạn kéo thả TB.2, cho sự kiện 2026-12-03):
/// bố cục dựng sẵn thì nhân bản; bố cục tự tạo thì đổi tên, gõ X, Y, Rộng, Cao từng vùng theo điểm ảnh, ẩn hiện,
/// rồi "Lưu và áp dụng" (ghi thư viện, gửi lại `setLook` để đầu ra dựng theo bố cục mới).
/// Mọi phép tính qua `LookEditing` của lõi (làm tròn, cỡ tối thiểu, kẹp trong khung vẽ).
struct OutputLookQuickEditor: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var draft: OutputLook?
    @State private var dirty = false

    /// Khung vẽ khi nhân bản mà chưa gắn màn: màn LED 4K của hội trường.
    private static let ledCanvas = PixelSize(width: 3840, height: 2160)

    var body: some View {
        let lookID = environment.currentLookID(for: .program)
        VStack(alignment: .leading, spacing: 10) {
            if let draft {
                header(draft)
                Divider()
                HStack(spacing: 8) {
                    Text("Vùng (trên cùng ở đầu)").frame(width: 180, alignment: .leading)
                    ForEach(["X", "Y", String(localized: "Rộng"), "Cao"], id: \.self) { title in
                        Text(verbatim: title).frame(width: 64, alignment: .trailing)
                    }
                    Text("Hiện")
                }
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                ForEach(Array(draft.regions.reversed())) { region in
                    row(region, in: draft)
                }
                issues(draft)
            }
        }
        .padding(14)
        .onAppear { load(lookID) }
        .onChange(of: lookID) { _, id in load(id) }
    }

    // MARK: - Phần

    @ViewBuilder private func header(_ look: OutputLook) -> some View {
        HStack(spacing: 8) {
            if look.builtIn {
                Text(verbatim: look.name).font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Text("Bố cục dựng sẵn chỉ xem. Nhân bản để chỉnh.")
                    .font(Typography.caption).foregroundStyle(Palette.text2)
            } else {
                TextField(
                    text: Binding(
                        get: { draft?.name ?? "" },
                        set: { name in
                            draft?.name = name
                            dirty = true
                        })
                ) {
                    Text("Tên bố cục")
                }
                .textFieldStyle(.roundedBorder)
                .frame(width: 240)
                Text(verbatim: "\(Int(look.canvasSize.width.rounded())) × \(Int(look.canvasSize.height.rounded())) px")
                    .font(Typography.number).foregroundStyle(Palette.text3)
            }
            Spacer()
            Button {
                duplicate(look)
            } label: {
                Text("Nhân bản")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .disabled(environment.library == nil || dirty)
            if !look.builtIn {
                Button {
                    load(look.id)
                } label: {
                    Text("Bỏ thay đổi")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(!dirty)
                Button {
                    saveAndApply()
                } label: {
                    Text("Lưu và áp dụng")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!dirty)
            }
        }
    }

    private func row(_ region: LookRegion, in look: OutputLook) -> some View {
        let area = environment.viewingArea(for: .program)
        let frame = look.pixelFrame(of: region.id, area: area) ?? PixelRect(x: 0, y: 0, width: 0, height: 0)
        let editable = !look.builtIn && !region.locked
        return HStack(spacing: 8) {
            Text(verbatim: Self.title(of: region))
                .font(Typography.body)
                .foregroundStyle(region.visible ? Palette.text : Palette.text3)
                .lineLimit(1)
                .frame(width: 180, alignment: .leading)
            PixelField(value: frame.x, enabled: editable) { value in
                update(region.id, from: frame) { $0.x = value }
            }
            PixelField(value: frame.y, enabled: editable) { value in
                update(region.id, from: frame) { $0.y = value }
            }
            PixelField(value: frame.width, enabled: editable) { value in
                update(region.id, from: frame) { $0.width = value }
            }
            PixelField(value: frame.height, enabled: editable) { value in
                update(region.id, from: frame) { $0.height = value }
            }
            Toggle(
                isOn: Binding(
                    get: { region.visible },
                    set: { visible in
                        draft?.setVisible(visible, of: region.id)
                        dirty = true
                    })
            ) {
                Text("Hiện")
            }
            .labelsHidden()
            .disabled(look.builtIn)
        }
    }

    @ViewBuilder private func issues(_ look: OutputLook) -> some View {
        let warnings = LookEditing.check(look).filter { $0.severity == .warning }
        ForEach(warnings) { issue in
            Text(verbatim: Self.message(for: issue.kind))
                .font(Typography.caption)
                .foregroundStyle(Palette.warn)
        }
    }

    // MARK: - Việc

    /// Đổi một cạnh của khung vùng `regionID` rồi ghi vào bản nháp (lõi làm tròn, kẹp trong khung vẽ).
    private func update(_ regionID: UUID, from frame: PixelRect, _ change: (inout PixelRect) -> Void) {
        var updated = frame
        change(&updated)
        draft?.setPixelFrame(updated, of: regionID, area: environment.viewingArea(for: .program))
        dirty = true
    }

    private func load(_ id: UUID) {
        draft = environment.availableLooks(for: .program).first { $0.id == id }
        dirty = false
    }

    private func duplicate(_ look: OutputLook) {
        guard let library = environment.library else { return }
        var copy = look.duplicated(name: look.name + String(localized: " (bản sao)"))
        copy.setCanvasSize(environment.outputCanvas(for: .program) ?? Self.ledCanvas)
        library.save(copy)
        // Áp bản sao lên màn: cùng bố cục nên hình không đổi, và trình sửa chuyển sang bản sao.
        environment.setOutputLook(.program, lookID: copy.id)
    }

    private func saveAndApply() {
        guard let draft, !draft.builtIn, let library = environment.library else { return }
        library.save(draft)
        environment.setOutputLook(.program, lookID: draft.id)
        load(draft.id)
    }

    // MARK: - Chữ

    static func title(of region: LookRegion) -> String {
        if let name = region.name, !name.isEmpty { return name }
        switch region.component {
        case .background: return String(localized: "Nền")
        case .slide: return String(localized: "Trang chiếu")
        case .captions: return String(localized: "Phụ đề")
        case .foreground: return String(localized: "Lớp phủ")
        case .clip: return String(localized: "Clip/Ảnh")
        case .input(let source):
            if source == .zoomWindow { return String(localized: "Nguồn Zoom") }
            if source == .mainCamera { return String(localized: "Camera chính") }
            return source.isCamera ? "Camera" : UIText.s("Nguồn vào %@", "\(source.rawValue)")
        case .image: return String(localized: "Ảnh")
        case .color: return String(localized: "Mảng màu")
        }
    }

    static func message(for kind: LookIssue.Kind) -> String {
        switch kind {
        case .captionsOverSlide: return String(localized: "Phụ đề đang đè lên chữ bài.")
        case .noSlide: return String(localized: "Bố cục không có vùng trang chiếu.")
        case .coveredRegion: return String(localized: "Có vùng bị vùng khác che gần hết.")
        case .tooManyBlurs: return String(localized: "Quá nhiều vùng làm mờ.")
        case .missingMedia: return String(localized: "Ảnh của một lớp không còn trong thư viện.")
        case .personOverSlide:
            return
                String(
                    localized:
                        "Người có thể che chữ của trang. Hợp với trang có chữ dồn trái, ảnh, video; bài hát, câu Kinh Thánh dài nên dùng “Người cạnh chữ”."
                )
        case .outsideSafeArea, .hiddenSlide, .invisibleLayer: return String(localized: "Bố cục cần xem lại.")
        }
    }
}

/// Ô số điểm ảnh: `Enter` hoặc rời ô thì áp; chữ không phải số thì trả về giá trị cũ.
private struct PixelField: View {
    let value: Double
    let enabled: Bool
    let commit: (Double) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(text: $text) {
            Text(verbatim: "px")
        }
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
        .font(Typography.number)
        .multilineTextAlignment(.trailing)
        .frame(width: 64)
        .disabled(!enabled)
        .focused($focused)
        .onSubmit(apply)
        .onAppear { text = Self.format(value) }
        .onChange(of: value) { _, newValue in
            if !focused { text = Self.format(newValue) }
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { apply() }
        }
    }

    private func apply() {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let number = Int(trimmed), Double(number) != value.rounded() else {
            text = Self.format(value)
            return
        }
        commit(Double(number))
    }

    private static func format(_ value: Double) -> String {
        value.isFinite ? String(Int(value.rounded())) : ""
    }
}
