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
            SectionHeader(
                title: "Lời nhắn hội chúng", systemImage: "text.bubble",
                detail: "Câu hỏi, cảm tạ, nan đề cầu nguyện từ điện thoại người dự.")
            SettingsGroup {
                SettingsRow(
                    title: "Nhận lời nhắn",
                    detail:
                        "Lời nhắn vào khối Lời nhắn hội chúng ở màn Trực tiếp (dưới Phiên dịch); người trực mở, đóng nhận ở đó. Không lời nhắn nào tự lên LED.",
                    showsDivider: true
                ) {
                    Toggle(isOn: binding(\.messagesEnabled)) { Text(verbatim: "Nhận lời nhắn") }
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                SettingsRow(
                    title: "Giới hạn mỗi người",
                    detail: "Chống gửi dồn: cách nhau ít nhất 10 giây, tối đa 3 lời nhắn mỗi 5 phút.",
                    showsDivider: false
                ) {
                    Text(verbatim: "15 mỗi buổi").font(Typography.caption).foregroundStyle(Palette.text2)
                }
            }
            .disabled(!bridge.settings.enabled)
            .opacity(bridge.settings.enabled ? 1 : 0.5)
            Text(
                verbatim:
                    "Lời nhắn đi qua Wi-Fi nội bộ không mã hoá và chỉ giữ trong bộ nhớ: đóng app là mất. Mã buổi đổi mỗi lần mở nhận, nằm sẵn trong mã QR."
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
