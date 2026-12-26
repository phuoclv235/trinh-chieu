import CoreModel
import LibraryStore
import SwiftUI

/// Chữ của trình soạn Cảnh đầu ra cho phần Thêm vùng và Bộ lọc (TB.3 PR 3, mẫu `design/looks.html` trạng thái TB.3,
/// Phuoc duyệt theo khuyến nghị 2026-12-17: giữ tên "Vùng", một mục "Bộ lọc", chặn ở 16 vùng và 2 vùng làm mờ).
enum LookLayerText {
    /// Dòng loại dưới tên vùng: "Ảnh · logo.png", "Mảng màu", "Nguồn vào · Camera bục giảng", "Trang chiếu · chỉ có
    /// một"…
    static func kind(_ component: LookComponent, mediaName: String?, inputName: String?) -> String {
        switch component {
        case .image: return String(localized: "Ảnh · ") + (mediaName ?? String(localized: "thiếu tệp"))
        case .color: return String(localized: "Mảng màu")
        case .input:
            return String(localized: "Nguồn vào · ") + (inputName ?? String(localized: "chưa có trong danh sách nguồn"))
        case .background: return String(localized: "Nền theo trang · chỉ có một")
        case .slide: return String(localized: "Trang chiếu · chỉ có một")
        case .captions: return String(localized: "Phụ đề · chỉ có một")
        case .foreground: return String(localized: "Lớp phủ · chỉ có một")
        case .clip: return String(localized: "Clip/Ảnh · chỉ có một")
        }
    }

    /// Vai chỉ có một vùng, theo thứ tự trong menu Thêm vùng.
    static let singleRoles: [(component: LookComponent, title: String, detail: String)] = [
        (.slide, String(localized: "Trang chiếu"), String(localized: "chữ của trang")),
        (.captions, String(localized: "Phụ đề"), String(localized: "phụ đề phiên dịch")),
        (.background, String(localized: "Nền theo trang"), String(localized: "nền của trang đang chiếu")),
        (.clip, String(localized: "Clip/Ảnh"), String(localized: "chỗ của Clip/Ảnh khi chiếu")),
        (.foreground, String(localized: "Lớp phủ"), String(localized: "chỗ của Lớp phủ khi chiếu")),
    ]

    /// Dòng cuối menu Thêm vùng.
    static func capacity(_ count: Int) -> String {
        UIText.s(
            "Đang có %@ / %@ vùng. Vùng mới nằm trên cùng, trong vùng xem chính.", "\(count)",
            "\(LookEditing.maximumRegions)")
    }

    static let full =
        UIText.s(
            "Đã đủ %@ vùng. Xoá bớt một vùng để thêm vùng mới. Giới hạn này giữ cho màn LED 4K ",
            "\(LookEditing.maximumRegions)")
        + String(localized: "chạy đều khi Zoom đang mở.")

    /// Ghi chú khi đã đủ vùng làm mờ, nêu tên các vùng đang mờ.
    static func blurFull(_ names: [String]) -> String {
        UIText.s("Đã có %@ vùng đang làm mờ: ", "\(LookEditing.maximumBlurredRegions)")
            + names.joined(separator: String(localized: " và "))
            + String(
                localized: ". Tắt làm mờ ở một vùng để dùng cho vùng này. Giới hạn giữ cho màn LED 4K không rớt khung.")
    }

    static let textOnlyNote =
        String(
            localized:
                "Làm mờ và Lật ngang không áp cho Trang chiếu và Phụ đề, để chữ lên màn không bao giờ nhoè hay ngược vì lỡ tay."
        )
    static let previewNote = String(
        localized: "Kéo là thấy ngay trên khung vẽ. Hội chúng chỉ thấy khi bạn bấm “Áp dụng lên màn”.")

    /// Mã màu `#RRGGBB` của mảng màu.
    static func hex(_ color: RGBA) -> String {
        String(format: "#%02X%02X%02X", color.red, color.green, color.blue)
    }

    /// Đọc `#RRGGBB` hay `RRGGBB` (giữ độ trong cũ); sai dạng thì `nil`.
    static func color(fromHex text: String, alpha: UInt8) -> RGBA? {
        var digits = text.trimmingCharacters(in: .whitespaces).uppercased()
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        return RGBA(
            red: UInt8((value >> 16) & 0xFF), green: UInt8((value >> 8) & 0xFF), blue: UInt8(value & 0xFF),
            alpha: alpha)
    }
}

/// Bảng chọn ảnh cho vùng Ảnh: mở ở ngăn Lớp phủ (logo, khung trang trí PNG trong suốt), chuyển được sang Nền, Clip;
/// chỉ ảnh tĩnh. Bấm ảnh là chọn; `↩` chọn ảnh đầu.
struct LookImagePickerSheet: View {
    let title: String
    /// Ngăn mở sẵn và câu ở chân tấm (Trang chờ của phòng phụ, TM.18, mở ở ngăn Nền).
    var initialTab: MediaRoleTab = .overlay
    var note = String(localized: "Ảnh giữ tỉ lệ; nền trong suốt được giữ nguyên.")
    let onPick: (MediaAssetInfo) -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var tab: MediaRoleTab = .overlay

    static let tabs: [MediaRoleTab] = [.overlay, .background, .clip]

    var body: some View {
        let results = candidates
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.text)
            TextField(text: $query, prompt: Text("Tìm ảnh, gõ không dấu")) {
                Text("Tìm ảnh trong thư viện")
            }
            .textFieldStyle(.roundedBorder)
            .onSubmit {
                if let first = results.first { choose(first) }
            }
            Picker(selection: $tab) {
                ForEach(Self.tabs) { tab in
                    Text(verbatim: Self.tabName(tab)).tag(tab)
                }
            } label: {
                Text("Ngăn")
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(results, id: \.id) { info in
                        Button {
                            choose(info)
                        } label: {
                            VStack(spacing: 4) {
                                MediaThumbnailView(
                                    info: info, isMissing: environment.content?.mediaURL(info.id) == nil,
                                    checkerboard: tab == .overlay
                                )
                                .aspectRatio(16 / 9, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
                                Text(verbatim: info.originalName)
                                    .font(Typography.caption)
                                    .foregroundStyle(Palette.text2)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(Text(verbatim: info.originalName))
                    }
                }
            }
            .frame(minHeight: 240)
            if results.isEmpty {
                Text(
                    verbatim: query.isEmpty
                        ? String(localized: "Ngăn này chưa có ảnh.") : String(localized: "Không có ảnh khớp chữ tìm.")
                )
                .font(Typography.caption).foregroundStyle(Palette.text3)
            }
            HStack {
                Text(verbatim: note)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                Spacer()
                Button {
                    Task { @MainActor in
                        if let info = await environment.chooseAndImportImage(role: tab.role) { choose(info) }
                    }
                } label: {
                    Text("Nhập ảnh mới…")
                }
                .help(
                    Text(
                        verbatim: UIText.s(
                            "Chọn một ảnh trên máy, nhập vào ngăn %@ và dùng ngay", "\(Self.tabName(tab))")))
                Button("Huỷ") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 440)
        .onAppear { tab = initialTab }
    }

    static func tabName(_ tab: MediaRoleTab) -> String {
        switch tab {
        case .overlay: return String(localized: "Lớp phủ")
        case .background: return String(localized: "Nền")
        case .clip: return String(localized: "Clip/Ảnh")
        case .audio: return String(localized: "Âm thanh")
        }
    }

    private var candidates: [MediaAssetInfo] {
        let all = (environment.library?.media.values).map(Array.init) ?? []
        let thumbs = environment.mediaThumbnails
        let images = all.filter { $0.kind == .image }
        return MediaPanelRules.filter(images, tab: tab, hasAlpha: { thumbs.hasAlpha($0) }, query: query)
    }

    private func choose(_ info: MediaAssetInfo) {
        onPick(info)
        dismiss()
    }
}

/// Ô mã màu của mảng màu: `↩` hoặc rời ô thì áp; sai dạng thì trả về mã cũ.
struct LookHexField: View {
    let color: RGBA
    let enabled: Bool
    let commit: (RGBA) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(text: $text) {
            Text("Mã màu")
        }
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
        .font(Typography.number)
        .frame(width: 84)
        .disabled(!enabled)
        .focused($focused)
        .onSubmit(apply)
        .onAppear { text = LookLayerText.hex(color) }
        .onChange(of: color) { _, newValue in
            if !focused { text = LookLayerText.hex(newValue) }
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { apply() }
        }
    }

    private func apply() {
        guard let parsed = LookLayerText.color(fromHex: text, alpha: color.alpha), parsed != color else {
            text = LookLayerText.hex(color)
            return
        }
        commit(parsed)
    }
}
