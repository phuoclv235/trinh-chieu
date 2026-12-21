import AudienceWeb
import SwiftUI

/// Cài đặt › Tương tác (TI.1 PR 3, mẫu `design/audience-control.html`): bật trang hội chúng, chọn người dự thấy gì, mã
/// QR và địa chỉ, số người đang xem, "Chiếu mã QR" lên Lớp phủ của Màn LED.
struct AudienceSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let bridge = environment.audienceWeb
        SettingsPage {
            SectionHeader(
                title: "Trang hội chúng", systemImage: "person.3",
                detail: "Cho người dự theo dõi trên điện thoại, trong Wi-Fi của Hội Thánh.")
            SettingsGroup {
                SettingsRow(
                    title: "Cho người dự theo dõi trên điện thoại",
                    detail:
                        "Người dự quét mã QR trong Wi-Fi của Hội Thánh để đọc lời bài hát, câu Kinh Thánh đang chiếu. Trang chỉ đọc; Tập dượt thì trang trống.",
                    showsDivider: bridge.settings.enabled
                ) {
                    Toggle(isOn: binding(\.enabled)) { Text(verbatim: "Bật trang hội chúng") }
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                if bridge.settings.enabled {
                    SettingsRow(title: "Địa chỉ", detail: statusText(bridge), showsDivider: false) {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .trailing, spacing: 8) {
                                Text(verbatim: bridge.url?.absoluteString ?? "Đang mở…")
                                    .font(Typography.body.monospacedDigit())
                                    .foregroundStyle(Palette.text)
                                    .textSelection(.enabled)
                                Toggle(
                                    isOn: Binding(
                                        get: { bridge.isCardShowing(environment) },
                                        set: { bridge.setCardVisible($0, environment: environment) })
                                ) {
                                    Text(verbatim: "Chiếu mã QR lên Màn LED")
                                }
                                .toggleStyle(.switch)
                                .controlSize(.small)
                                .disabled(bridge.url == nil)
                            }
                            QRCodeView(text: bridge.url?.absoluteString)
                                .frame(width: 112, height: 112)
                        }
                    }
                }
            }
            SectionHeader(
                title: "Người dự thấy gì", systemImage: "eye", detail: "Chọn nội dung hiện trên trang hội chúng.")
            SettingsGroup {
                row("Lời bài hát", detail: nil, \.showSongs)
                row("Câu Kinh Thánh", detail: nil, \.showScripture)
                row(
                    "Trang khác (thông báo…)", detail: "Mặc định tắt: trang thông báo có thể có thông tin nội bộ.",
                    \.showOtherSlides)
                row("Thứ tự chương trình", detail: "Tên các mục, không có ghi chú của người trực.", \.showProgram)
                SettingsRow(
                    title: "Số người xem tối đa", detail: "Thêm người khi đã đủ thì trang báo bận.", showsDivider: false
                ) {
                    Stepper(
                        value: Binding(
                            get: { bridge.settings.maxViewers },
                            set: { value in bridge.update({ $0.maxViewers = value }, environment: environment) }),
                        in: AudienceSettings.viewerRange, step: 50
                    ) {
                        Text(verbatim: "\(bridge.settings.maxViewers)").font(Typography.number)
                    }
                    .fixedSize()
                }
            }
            Text(
                verbatim:
                    "Lời nhắn hội chúng (câu hỏi, nan đề) chưa mở ở bản này. Không lời nào từ điện thoại tự lên Màn LED."
            )
            .font(Typography.caption)
            .foregroundStyle(Palette.text3)
        }
    }

    private func statusText(_ bridge: AudienceBridge) -> String {
        switch bridge.status {
        case .failed(let reason): return "Không mở được trang: \(reason)"
        case .listening: return bridge.viewers == 1 ? "1 người đang xem" : "\(bridge.viewers) người đang xem"
        default: return "Đang mở máy chủ…"
        }
    }

    private func row(_ title: String, detail: String?, _ path: WritableKeyPath<AudienceSettings, Bool>) -> some View {
        SettingsRow(title: LocalizedStringKey(title), detail: detail) {
            Toggle(isOn: binding(path)) { Text(verbatim: title) }
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }

    private func binding(_ path: WritableKeyPath<AudienceSettings, Bool>) -> Binding<Bool> {
        let bridge = environment.audienceWeb
        return Binding(
            get: { bridge.settings[keyPath: path] },
            set: { value in bridge.update({ $0[keyPath: path] = value }, environment: environment) })
    }
}
