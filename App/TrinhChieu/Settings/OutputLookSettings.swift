import CoreModel
import SwiftUI

/// Cài đặt > Đầu ra > Cảnh đầu ra (TB.1): chọn bố cục và khung vẽ của đầu ra chính. Điều khiển tạm theo mẫu
/// `design/settings-outputs.html` (`#look-title`); trình soạn kéo thả là TB.2.
struct OutputLookSettings: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: "Cảnh đầu ra", systemImage: "rectangle.on.rectangle",
                detail: "Mỗi màn hiện những thành phần nào, đặt ở đâu: trang chiếu, nền, nguồn Zoom, phụ đề.")
            SettingsGroup {
                SettingsRow(
                    title: "Main output",
                    detail: String(localized: "Changing the look while showing dissolves to the new layout.")
                ) {
                    Picker(selection: lookBinding) {
                        ForEach(environment.availableLooks(for: .program)) { look in
                            Text(verbatim: look.name).tag(look.id)
                        }
                    } label: {
                        Text("Main output")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                    .disabled(environment.show == nil)
                }
                SettingsRow(title: "Canvas", detail: canvasDetail) {
                    CanvasSizeField(target: .program)
                }
                SettingsRow(
                    title: "Scene editor",
                    detail: String(localized: "Drag regions on the LED canvas, create and duplicate scenes.")
                ) {
                    Button {
                        openWindow(id: OutputLookEditorWindow.windowID)
                    } label: {
                        Text(verbatim: "Mở trình soạn cảnh…")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .disabled(environment.show == nil)
                }
                if environment.show != nil {
                    // Bảng vùng X, Y, Rộng, Cao ít dùng và rộng: gập để khối vừa một cột (mẫu `settings-pages.html`).
                    SettingsDisclosure(title: "Nâng cao: bảng vùng X, Y, Rộng, Cao") {
                        OutputLookQuickEditor()
                    }
                }
            }
        }
    }

    private var lookBinding: Binding<UUID> {
        Binding(
            get: { environment.currentLookID(for: .program) },
            set: { environment.setOutputLook(.program, lookID: $0) }
        )
    }

    private var canvasDetail: String {
        guard environment.customCanvas(for: .program) == nil else {
            return String(localized: "Typed by you. Clear it to follow the attached screen again.")
        }
        return String(localized: "Follows the attached screen. For an irregular LED screen, type its real pixel size.")
    }
}

/// Hai ô số rộng × cao (điểm ảnh). Để trống là theo màn đang gắn; `Enter` hoặc rời ô thì áp.
private struct CanvasSizeField: View {
    let target: OutputTarget
    @Environment(AppEnvironment.self) private var environment
    @State private var width = ""
    @State private var height = ""
    @FocusState private var focus: Side?

    private enum Side: Hashable {
        case width
        case height
    }

    var body: some View {
        HStack(spacing: 6) {
            field($width, side: .width, placeholder: placeholder?.width)
            Text(verbatim: "×").font(Typography.caption).foregroundStyle(Palette.text3)
            field($height, side: .height, placeholder: placeholder?.height)
            Text(verbatim: "px").font(Typography.caption).foregroundStyle(Palette.text3)
            if environment.customCanvas(for: target) != nil {
                Button {
                    environment.setOutputCanvas(target, nil)
                    load()
                } label: {
                    Text("Follow screen")
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
        }
        .onAppear(perform: load)
        .onChange(of: focus) { _, side in
            if side == nil { commit() }
        }
    }

    private func field(_ text: Binding<String>, side: Side, placeholder: Double?) -> some View {
        TextField(text: text, prompt: placeholder.map { Text(verbatim: Self.format($0)) }) {
            Text("Canvas")
        }
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
        .font(Typography.number)
        .multilineTextAlignment(.trailing)
        .frame(width: 72)
        .focused($focus, equals: side)
        .onSubmit(commit)
    }

    /// Cỡ của màn đang gắn, hiện mờ khi ô trống.
    private var placeholder: PixelSize? {
        guard environment.customCanvas(for: target) == nil else { return nil }
        return environment.outputCanvas(for: target)
    }

    private func load() {
        let custom = environment.customCanvas(for: target)
        width = custom.map { Self.format($0.width) } ?? ""
        height = custom.map { Self.format($0.height) } ?? ""
    }

    /// Hai ô trống: theo màn. Đủ hai số hợp lệ: áp. Còn lại: trả ô về giá trị đang dùng.
    private func commit() {
        let trimmedWidth = width.trimmingCharacters(in: .whitespaces)
        let trimmedHeight = height.trimmingCharacters(in: .whitespaces)
        if trimmedWidth.isEmpty && trimmedHeight.isEmpty {
            environment.setOutputCanvas(target, nil)
        } else if let pixelWidth = Int(trimmedWidth), let pixelHeight = Int(trimmedHeight) {
            environment.setOutputCanvas(target, PixelSize(width: Double(pixelWidth), height: Double(pixelHeight)))
        }
        load()
    }

    private static func format(_ value: Double) -> String {
        String(Int(value.rounded()))
    }
}
