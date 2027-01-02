import CoreModel
import Foundation
import SwiftUI

/// Yêu cầu mở bảng "Lưu đang chiếu thành Thao tác nhanh" (TD.10, Phuoc chọn 2A 2027-01-01).
struct MacroCaptureRequest: Identifiable, Equatable {
    let id = UUID()
    /// Ô sẽ ghim (vị trí tuyệt đối trên Bảng bấm nhanh, từ ô "+"); `nil` là cuối trang đang mở.
    var pinAt: Int?
    /// Mở từ hộp Quản lý Thao tác nhanh: không ghim sẵn.
    var pinsByDefault = true
}

extension AppEnvironment {
    /// Ô "+" › Lưu đang chiếu thành ô…, `⌃⌥⌘S`, `⌘K`.
    func openMacroCapture(pinAt index: Int? = nil) {
        guard library != nil else { return }
        macroCapture = MacroCaptureRequest(pinAt: index)
    }

    /// Đọc đang chiếu. Chưa mở thư viện hay chưa có bộ điều khiển: `nil`.
    func currentMacroCapture() -> MacroCapture? {
        guard let show, let content else { return nil }
        return MacroCapture.capture(state: show.state, provider: content)
    }

    /// Tên gợi ý: tên bài đang chiếu (không có thì "Đang chiếu") kèm giờ, không trùng.
    func capturedMacroName(now: Date = Date()) -> String {
        var base = String(localized: "Đang chiếu")
        if let capture = currentMacroCapture(),
            let step = capture.entries.first(where: { $0.part == .slide })?.steps.first,
            case .showSlide(let document, _, _) = step,
            let title = library?.presentations[document]?.title, !title.isEmpty
        {
            base = title
        }
        let time = MacroCapture.timeLabel(now)
        return Self.uniqueMacroName("\(base) · \(time)", existing: library?.macros.values.map(\.name) ?? [])
    }

    /// Lưu thành Thao tác nhanh mới rồi ghim. Việc này chỉ thêm, không sửa cái có sẵn, nên vẫn làm được khi đang Khoá
    /// (coordinator chốt 2027-01-01, dễ đổi); ghim theo luật của Bảng bấm nhanh. Trả mã Thao tác nhanh mới.
    @discardableResult
    func saveCapturedMacro(
        name: String, steps: [SlideAction], pinAt index: Int?, pin: Bool, kind: QuickKind? = nil
    ) -> UUID? {
        guard let library, !steps.isEmpty else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let wanted = trimmed.isEmpty ? capturedMacroName() : String(trimmed.prefix(80))
        let macro = Macro(
            name: Self.uniqueMacroName(wanted, existing: library.macros.values.map(\.name)), steps: steps)
        library.save(macro)
        guard pin, canEditQuickBoard else { return macro.id }
        if let index {
            pinQuickTarget(.macro(macro.id), at: index, kind: kind)
        } else {
            toggleQuickPin(.macro(macro.id), kind: kind)
        }
        return macro.id
    }
}

/// Bảng "Lưu đang chiếu thành Thao tác nhanh" (TD.10, mẫu `design/macro-slide-capture.html` phương án 2A): tên gợi ý,
/// danh sách những gì đang lên (tích sẵn trừ Zoom và lời nhắn màn nhắc), thứ không lưu được hiện mờ kèm lý do, "Xoá
/// lớp đang trống" bật sẵn; `↩` lưu và ghim.
struct MacroCaptureSheet: View {
    let request: MacroCaptureRequest
    /// Gọi sau khi lưu, với mã Thao tác nhanh mới (hộp quản lý chọn nó).
    var onSaved: (UUID) -> Void = { _ in }
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var capture: MacroCapture?
    @State private var parts: Set<MacroCapture.Part> = []
    @State private var clearEmpty = true
    @State private var pin = true
    /// Loại ô khi ghim: mặc định Gói (đặc tả ô Gói 2027-01-02), vì lưu đang chiếu là lưu cả màn hình.
    @State private var kind = QuickKind.package
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Lưu đang chiếu thành Thao tác nhanh")
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
            VStack(alignment: .leading, spacing: 4) {
                Text("Tên").font(Typography.caption).foregroundStyle(Palette.text2)
                TextField(text: $name) { Text("Tên Thao tác nhanh") }
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(save)
            }
            if let capture, !capture.isEmpty {
                Text("Lấy gì · bỏ tích thứ không muốn lặp lại")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text2)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(capture.entries) { entry in
                        row(entry)
                    }
                    ForEach(capture.unavailable, id: \.self) { item in
                        unavailableRow(item)
                    }
                }
                if pin {
                    HStack(spacing: 8) {
                        Text("Loại ô").font(Typography.small).foregroundStyle(Palette.text2)
                        QuickKindChoice(selection: $kind)
                            .frame(width: 180)
                    }
                }
                if !capture.emptyParts.isEmpty, !(pin && kind == .package) {
                    Toggle(isOn: $clearEmpty) {
                        Text(
                            verbatim: UIText.s(
                                "Xoá lớp đang trống khi bấm (%@), để ra đúng như lúc lưu",
                                "\(capture.emptyParts.map(Self.partName).joined(separator: ", "))"))
                    }
                    .toggleStyle(.checkbox)
                    .font(Typography.small)
                }
            } else {
                Text("Chưa có gì đang chiếu để lưu.")
                    .font(Typography.body)
                    .foregroundStyle(Palette.text3)
            }
            HStack(spacing: 8) {
                Toggle(isOn: $pin) { Text(verbatim: pinLabel) }
                    .toggleStyle(.checkbox)
                    .font(Typography.small)
                    .disabled(!environment.canEditQuickBoard)
                Spacer(minLength: 0)
                Button {
                    dismiss()
                } label: {
                    Text("Huỷ")
                }
                .keyboardShortcut(.cancelAction)
                Button(action: save) {
                    pin ? Text("Lưu và ghim") : Text("Lưu")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(steps.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(Palette.bgOverlay)
        .onAppear {
            let current = environment.currentMacroCapture()
            capture = current
            parts = current?.defaultParts ?? []
            pin = request.pinsByDefault && environment.canEditQuickBoard
            name = environment.capturedMacroName()
        }
    }

    private var steps: [SlideAction] {
        // Gói tự dọn lớp không dùng và dừng nhạc khi bấm, không cần bước xoá lớp trống.
        capture?.steps(including: parts, clearEmpty: clearEmpty && !(pin && kind == .package)) ?? []
    }

    private var pinLabel: String {
        guard let index = request.pinAt else { return String(localized: "Ghim vào Bảng bấm nhanh") }
        return UIText.s(
            "Ghim vào ô ⌃%@ · trang %@", "\(index % QuickBoard.pageSize + 1)", "\(index / QuickBoard.pageSize + 1)")
    }

    private func row(_ entry: MacroCapture.Entry) -> some View {
        let line = entry.steps.first.map { SlideActionText.line($0, environment: environment) }
        return Toggle(
            isOn: Binding(
                get: { parts.contains(entry.part) },
                set: { on in
                    if on { parts.insert(entry.part) } else { parts.remove(entry.part) }
                })
        ) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: Self.partName(entry.part))
                    .font(Typography.small)
                    .foregroundStyle(Palette.text3)
                    .frame(width: 74, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: line?.text ?? "")
                        .font(Typography.small)
                        .foregroundStyle(Palette.text)
                        .lineLimit(2)
                    if let hint = Self.hint(entry.part) {
                        Text(verbatim: hint).font(Typography.caption).foregroundStyle(Palette.text3)
                    }
                }
            }
        }
        .toggleStyle(.checkbox)
    }

    private func unavailableRow(_ item: MacroCapture.Unavailable) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "minus.square").font(.system(size: 11)).foregroundStyle(Palette.textDisabled)
            Text(verbatim: Self.unavailableText(item))
                .font(Typography.small)
                .foregroundStyle(Palette.text3)
        }
    }

    private func save() {
        guard !steps.isEmpty else { return }
        if let id = environment.saveCapturedMacro(name: name, steps: steps, pinAt: request.pinAt, pin: pin, kind: kind)
        {
            onSaved(id)
        }
        dismiss()
    }

    static func partName(_ part: MacroCapture.Part) -> String {
        switch part {
        case .look(let target): UIText.s("Cảnh %@", "\(SlideActionText.outputName(target))")
        case .slide: String(localized: "Trang")
        case .background: String(localized: "Nền")
        case .clip: String(localized: "Clip")
        case .overlay: String(localized: "Lớp phủ")
        case .audio: String(localized: "Âm thanh")
        case .zoom: "Zoom"
        case .stageMessage: String(localized: "Màn nhắc")
        }
    }

    static func hint(_ part: MacroCapture.Part) -> String? {
        switch part {
        case .zoom: String(localized: "Tắt sẵn: nguồn trực tiếp, lúc bấm lại chưa chắc còn")
        case .stageMessage: String(localized: "Tắt sẵn: lời nhắn thường chỉ dùng một lần")
        default: nil
        }
    }

    static func unavailableText(_ item: MacroCapture.Unavailable) -> String {
        switch item {
        case .liveNotInLibrary:
            String(
                localized: "Trang đang chiếu không lưu được: chưa là trang trong Thư viện (Kinh Thánh gõ tay, media)")
        case .runningTimers: String(localized: "Đồng hồ không lưu: giờ đang chạy không lặp lại được")
        }
    }
}
