import CoreModel
import SwiftUI

/// Ô "Thêm trang web" cạnh "Thêm camera" (TH.1 PR 3, mẫu `design/web-source.html` mục 1).
struct AddWebPageCard: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        Button {
            environment.captureSources.webPages.editing = WebPageDraft()
        } label: {
            AddWebPageTile(isHovered: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(Text("Trò chơi đố vui, bảng điểm, đồng hồ, trang thông báo: trang chạy ngay trong Hệ thống"))
        .accessibilityLabel(Text("Thêm trang web"))
    }
}

private struct AddWebPageTile: View {
    let isHovered: Bool

    var body: some View {
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: "globe").font(.system(size: 16))
                    Text("Thêm trang web").font(Typography.caption).lineLimit(1)
                }
                .foregroundStyle(isHovered ? Palette.text : Palette.text2)
            }
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(
                        isHovered ? Palette.accentLine : Palette.lineStrong,
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
            .contentShape(Rectangle())
    }
}

/// Hộp "Thêm trang web" / "Thiết lập trang web" (mẫu mục 2): dán địa chỉ, bấm Thêm; phần ít dùng ở "Tuỳ chọn thêm".
struct WebPageSheet: View {
    @State var draft: WebPageDraft
    @Environment(AppEnvironment.self) private var environment
    @State private var showsMore = false
    @State private var customWidth = ""
    @State private var customHeight = ""
    @State private var usesCustomSize = false
    @FocusState private var addressFocused: Bool

    var body: some View {
        let problem = draft.addressProblem
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: draft.isNew ? String(localized: "Thêm trang web") : String(localized: "Thiết lập trang web"))
                .font(Typography.blockTitle).foregroundStyle(Palette.text)
            field("Địa chỉ") {
                TextField("https://kahoot.it", text: $draft.address).textFieldStyle(.roundedBorder)
                    .focused($addressFocused)
                    .accessibilityLabel(Text("Địa chỉ"))
                if let problem {
                    Text(verbatim: problem).font(.system(size: 11)).foregroundStyle(Palette.late)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            field("Tên") {
                TextField(String(localized: "Để trống thì lấy tên trang"), text: $draft.name)
                    .textFieldStyle(.roundedBorder).accessibilityLabel(Text("Tên"))
            }
            field("Cỡ khung") {
                SegmentedChoice(options: sizeOptions, selection: sizeBinding, accessibilityTitle: Text("Cỡ khung"))
                if usesCustomSize {
                    HStack(spacing: 6) {
                        TextField("1920", text: $customWidth).frame(width: 64)
                        Text(verbatim: "×").foregroundStyle(Palette.text3)
                        TextField("1080", text: $customHeight).frame(width: 64)
                        Text("điểm ảnh, mỗi cạnh 320 đến 3840").font(.system(size: 11)).foregroundStyle(Palette.text3)
                    }
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: customWidth) { _, _ in applyCustomSize() }
                    .onChange(of: customHeight) { _, _ in applyCustomSize() }
                }
            }
            field("Cỡ chữ trang") {
                HStack(spacing: 8) {
                    Button {
                        step(-0.25)
                    } label: {
                        Image(systemName: "minus")
                    }
                    .accessibilityLabel(Text("Chữ nhỏ hơn"))
                    Text(verbatim: "\(Int((draft.pageZoom * 100).rounded()))%")
                        .font(Typography.control.monospacedDigit()).frame(width: 48)
                    Button {
                        step(0.25)
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(Text("Chữ to hơn"))
                    Text("Chữ to hơn cho màn LED").font(.system(size: 11)).foregroundStyle(Palette.text3)
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
            toggle(
                $draft.keepAlive, "Luôn chạy sẵn",
                "Trang mở ngay khi Hệ thống mở, lên màn là có hình liền. Tốn thêm bộ nhớ.")
            toggle($draft.reloadOnAir, "Tải lại mỗi lần lên màn", "Dùng cho bảng điểm, trang cần số mới nhất.")
            toggle(
                $draft.playsSound, "Phát tiếng của trang",
                "Đi cùng đường với tiếng clip: hội trường và người dự Zoom đều nghe.")
            DisclosureGroup(isExpanded: $showsMore) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("CSS riêng để ẩn bớt phần của trang (tối đa 4.096 ký tự)").font(Typography.caption)
                        .foregroundStyle(Palette.text2)
                    TextEditor(text: $draft.customCSS).font(.system(size: 11, design: .monospaced))
                        .frame(height: 90)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.lineStrong))
                        .accessibilityLabel(Text("CSS riêng"))
                    Text("Nền trong suốt chưa dùng được: trang có phông xanh thì bật Khoá màu ở Chỉnh hình nguồn.")
                        .font(.system(size: 11)).foregroundStyle(Palette.text3)
                }
                .padding(.top, 6)
            } label: {
                Text("Tuỳ chọn thêm").font(Typography.control)
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Huỷ") { environment.captureSources.webPages.editing = nil }
                    .buttonStyle(ControlButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(draft.isNew ? String(localized: "Thêm trang web") : String(localized: "Lưu")) { save() }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.source() == nil)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear {
            addressFocused = true
            usesCustomSize = !draft.usesPresetViewport
            customWidth = "\(Int(draft.viewport.width))"
            customHeight = "\(Int(draft.viewport.height))"
        }
    }

    private enum SizeChoice: Hashable {
        case preset(Int)
        case custom
    }

    private var sizeOptions: [SegmentedChoice<SizeChoice>.Option] {
        [
            .init(value: .preset(0), title: "1280 × 720"), .init(value: .preset(1), title: "1920 × 1080"),
            .init(value: .preset(2), title: String(localized: "Dọc")),
            .init(value: .custom, title: String(localized: "Khác…")),
        ]
    }

    private var sizeBinding: Binding<SizeChoice> {
        Binding(
            get: {
                if usesCustomSize { return .custom }
                return WebPageRef.viewportChoices.firstIndex(of: draft.viewport).map { .preset($0) } ?? .custom
            },
            set: { choice in
                switch choice {
                case .preset(let index):
                    usesCustomSize = false
                    if WebPageRef.viewportChoices.indices.contains(index) {
                        draft.viewport = WebPageRef.viewportChoices[index]
                    }
                case .custom:
                    usesCustomSize = true
                    applyCustomSize()
                }
            })
    }

    private func applyCustomSize() {
        guard let width = Double(customWidth), let height = Double(customHeight) else { return }
        let side = WebPageRef.viewportSide
        draft.viewport = PixelSize(
            width: min(max(width.rounded(), side.lowerBound), side.upperBound),
            height: min(max(height.rounded(), side.lowerBound), side.upperBound))
    }

    private func step(_ delta: Double) {
        let range = WebPageRef.pageZoomRange
        draft.pageZoom = min(max(draft.pageZoom + delta, range.lowerBound), range.upperBound)
    }

    private func save() {
        guard let source = draft.source() else { return }
        environment.saveWebPage(source, isNew: draft.isNew)
    }

    private func field(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Typography.caption).foregroundStyle(Palette.text2)
            content()
        }
    }

    private func toggle(_ value: Binding<Bool>, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View
    {
        Toggle(isOn: value) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typography.control)
                Text(detail).font(.system(size: 11)).foregroundStyle(Palette.text3)
            }
        }
        .toggleStyle(.switch)
    }
}

extension CaptureSourceCard {
    /// Dòng trạng thái của thẻ Nguồn trang web (mẫu mục 1, 4): đang tải, đang chạy, lỗi, đang mở lại, chế độ chậm.
    static func webState(
        _ source: InputSource, status: WebPageSources.Status?, denied: Bool, liveLayer: LayerKind?, held: Bool,
        slow: Bool, heldLong: Bool = false
    ) -> CardState {
        let host: String
        if case .webPage(let page) = source.kind { host = page.host } else { host = "" }
        if denied {
            return CardState(
                text: String(localized: "Đã có 2 trang web đang chạy"), lamp: .steady(Palette.late), isWaiting: true,
                hint: String(localized: "Gỡ một trang khỏi màn hoặc tắt \"Luôn chạy sẵn\" để mở trang này"))
        }
        if held {
            return CardState(
                text: heldLong
                    ? String(localized: "Đang giữ hình quá 2 phút · bấm Thả hình khi xong")
                    : String(localized: "Đang giữ hình · LED đứng ở khung trước"),
                lamp: heldLong ? .breathing(Palette.freeze) : .steady(Palette.freeze), isWaiting: false)
        }
        switch status {
        case .loading?:
            return CardState(text: UIText.s("Đang tải · %@", "\(host)"), lamp: .steady(Palette.late), isWaiting: false)
        case .running?:
            let base = liveLayer.map { "\(onLayerText($0)) · \(host)" } ?? UIText.s("Đang chạy · %@", "\(host)")
            return CardState(
                text: slow ? UIText.s("%@ · chế độ chậm", "\(base)") : base, lamp: .breathing(Palette.accent),
                isWaiting: false,
                hint: slow ? String(localized: "Trang có chuyển động sẽ kém mượt. Trang tĩnh không ảnh hưởng.") : nil)
        case .failed(let message)?:
            return CardState(
                text: String(localized: "Chưa tải được trang · LED giữ hình cũ"), lamp: .steady(Palette.late),
                isWaiting: true, hint: message)
        case .crashed?:
            return CardState(
                text: String(localized: "Trang dừng nhiều lần · bấm Tải lại"), lamp: .steady(Palette.late),
                isWaiting: true)
        case .noParking?:
            return CardState(
                text: String(localized: "Chưa có chỗ đặt trang ngoài màn chiếu"), lamp: .steady(Palette.late),
                isWaiting: true,
                hint: String(localized: "Màn điều khiển bị các màn chiếu bao kín. Đổi sắp xếp màn ở Cài đặt macOS."))
        case nil:
            return CardState(
                text: UIText.s("Đang nghỉ · %@", "\(host)"), lamp: .steady(Palette.text3), isWaiting: false)
        }
    }
}
