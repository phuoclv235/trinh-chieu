import AudienceWeb
import CoreModel
import SwiftUI

/// Cài đặt › Tương tác (TI.1 PR 3, mẫu `design/audience-control.html`): bật trang hội chúng, chọn người dự thấy gì, mã
/// QR và địa chỉ, số người đang xem, "Chiếu mã QR" lên Lớp phủ của Màn LED.
struct AudienceSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let bridge = environment.audienceWeb
        SettingsPage {
            churchNameSection(bridge)
            SectionHeader(
                title: "Trang hội chúng", systemImage: "person.3",
                detail: "Cho người dự theo dõi trên điện thoại, trong Wi-Fi của Hội Thánh.")
            SettingsGroup {
                SettingsRow(
                    title: "Cho người dự theo dõi trên điện thoại",
                    detail:
                        String(
                            localized:
                                "Người dự quét mã QR trong Wi-Fi của Hội Thánh để đọc lời bài hát, câu Kinh Thánh đang chiếu. Trang chỉ đọc; Tập dượt thì trang trống."
                        ),
                    showsDivider: bridge.settings.enabled
                ) {
                    Toggle(isOn: binding(\.enabled)) { Text("Bật trang hội chúng") }
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                if bridge.settings.enabled {
                    SettingsRow(title: "Địa chỉ", detail: statusText(bridge), showsDivider: false) {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .trailing, spacing: 8) {
                                Text(verbatim: bridge.url?.absoluteString ?? String(localized: "Đang mở…"))
                                    .font(Typography.body.monospacedDigit())
                                    .foregroundStyle(Palette.text)
                                    .textSelection(.enabled)
                                Toggle(
                                    isOn: Binding(
                                        get: { bridge.isCardShowing(environment) },
                                        set: { bridge.setCardVisible($0, environment: environment) })
                                ) {
                                    Text("Chiếu mã QR lên Màn LED")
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
                row(String(localized: "Lời bài hát"), detail: nil, \.showSongs)
                row(String(localized: "Câu Kinh Thánh"), detail: nil, \.showScripture)
                row(
                    String(localized: "Trang khác (thông báo…)"),
                    detail: String(localized: "Mặc định tắt: trang thông báo có thể có thông tin nội bộ."),
                    \.showOtherSlides)
                row(
                    String(localized: "Thứ tự chương trình"),
                    detail: String(localized: "Tên các mục, không có ghi chú của người trực."), \.showProgram)
                SettingsRow(
                    title: "Số người xem tối đa", detail: String(localized: "Thêm người khi đã đủ thì trang báo bận."),
                    showsDivider: false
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
                        String(
                            localized:
                                "Lời nhắn vào khối Lời nhắn hội chúng ở màn Trực tiếp (dưới Phiên dịch); người trực mở, đóng nhận ở đó. Không lời nhắn nào tự lên LED."
                        ),
                    showsDivider: true
                ) {
                    Toggle(isOn: binding(\.messagesEnabled)) { Text("Nhận lời nhắn") }
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                SettingsRow(
                    title: "Giới hạn mỗi người",
                    detail: String(
                        localized: "Chống gửi dồn: cách nhau ít nhất 10 giây, tối đa 3 lời nhắn mỗi 5 phút."),
                    showsDivider: false
                ) {
                    Text("15 mỗi buổi").font(Typography.caption).foregroundStyle(Palette.text2)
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

    // MARK: - Tên Hội Thánh (TP.7)

    /// Ô "Tên Hội Thánh" (mẫu `design/settings-church-name.html` phương án A, Phuoc chọn 2026-12-23): một tên cho đầu
    /// trang phụ đề trên điện thoại và trang hội chúng; đếm ký tự, quá 48 thì vàng chanh kèm gợi ý rút gọn.
    @ViewBuilder private func churchNameSection(_ bridge: AudienceBridge) -> some View {
        let name = bridge.settings.churchName
        let count = name.count
        let over = count > AudienceSettings.churchNameSuggested
        SectionHeader(
            title: "Tên hiển thị trên trang điện thoại", systemImage: "building.columns",
            detail: "Dùng chung cho trang phụ đề và trang hội chúng.")
        SettingsGroup {
            SettingsRow(
                title: "Tên Hội Thánh",
                detail: String(
                    localized: "Hiện ở đầu trang phụ đề và trang hội chúng. Để trống thì chỉ hiện tên buổi nhóm."),
                showsDivider: true
            ) {
                HStack(spacing: 8) {
                    TextField(
                        text: Binding(
                            get: { bridge.settings.churchName },
                            set: { value in
                                bridge.update(
                                    { $0.churchName = AudienceSettings.clampChurchName(value) },
                                    environment: environment)
                            })
                    ) {
                        Text("Ví dụ: Hội Thánh Tin Lành Đồi Xanh")
                    }
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 280)
                    .accessibilityLabel(Text("Tên Hội Thánh"))
                    Text(verbatim: "\(count)/\(AudienceSettings.churchNameSuggested)")
                        .font(Typography.number)
                        .foregroundStyle(over ? Palette.late : Palette.text3)
                        .frame(width: 44, alignment: .trailing)
                }
            }
            SettingsRow(title: "Trên điện thoại", detail: nil, showsDivider: false) {
                HStack(spacing: 8) {
                    phoneHead(
                        String(localized: "Trang hội chúng"), name: bridge.settings.displayChurchName,
                        sub: String(localized: "Mục đang chiếu"))
                    phoneHead(
                        String(localized: "Phụ đề"), name: bridge.settings.displayChurchName,
                        sub: environment.activePlan?.title ?? String(localized: "Tên chương trình"))
                }
            }
        }
        Text(
            verbatim: over
                ? String(
                    localized:
                        "Tên dài hơn 48 ký tự sẽ bị cắt bớt trên điện thoại nhỏ. Bạn có thể bỏ bớt phần tên chung của hệ phái."
                )
                : String(localized: "Chỉ lưu trên máy này, không gửi đi đâu ngoài mạng Wi-Fi của Hội Thánh.")
        )
        .font(Typography.caption)
        .foregroundStyle(over ? Palette.late : Palette.text3)
    }

    /// Đầu trang điện thoại thu nhỏ: có tên thì tên đậm, tên buổi nhóm nhỏ bên dưới; không có thì chỉ tên buổi nhóm.
    private func phoneHead(_ label: String, name: String?, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: label).font(Typography.small).foregroundStyle(Palette.text3)
            Text(verbatim: name ?? sub)
                .font(Typography.controlStrong)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(.tail)
            if name != nil {
                Text(verbatim: sub).font(Typography.small).foregroundStyle(Palette.text3).lineLimit(1)
            }
        }
        .padding(8)
        .frame(width: 150, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgStage))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
    }

    private func statusText(_ bridge: AudienceBridge) -> String {
        switch bridge.status {
        case .failed(let reason): return UIText.s("Không mở được trang: %@", "\(reason)")
        case .listening:
            return bridge.viewers == 1 ? "1 người đang xem" : UIText.s("%@ người đang xem", "\(bridge.viewers)")
        default: return String(localized: "Đang mở máy chủ…")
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
