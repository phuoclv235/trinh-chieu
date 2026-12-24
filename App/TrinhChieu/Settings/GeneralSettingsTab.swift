import SwiftUI

/// Cài đặt › Chung (TQ.1, mẫu `design/ui-language.html` phương án A): Ngôn ngữ giao diện của máy này.
///
/// Đổi lựa chọn chỉ ghi lại; giao diện đổi khi mở lại app. "Mở lại ngay" tắt khi đang chiếu hay đang ghi hình, để không
/// ai lỡ tay làm tắt Màn LED giữa buổi nhóm.
struct GeneralSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var chosen = InterfaceLanguage.stored()

    private var isBusy: Bool { environment.isShowingOnProgram || environment.recording.isActive }

    var body: some View {
        SettingsPage {
            SectionHeader(
                title: "Ngôn ngữ giao diện", systemImage: "globe",
                detail: "Chữ trên menu, nút, Cài đặt và thông báo của máy này.")
            SettingsGroup {
                SettingsRow(
                    title: "Ngôn ngữ giao diện",
                    detail: String(
                        localized: "Áp dụng khi mở lại app. Không đổi lời bài hát, Kinh Thánh hay chữ trên LED."),
                    showsDivider: needsRelaunch
                ) {
                    Picker(selection: $chosen) {
                        ForEach(InterfaceLanguage.allCases) { language in
                            Text(verbatim: language.title).tag(language)
                        }
                    } label: {
                        Text("Ngôn ngữ giao diện")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .onChange(of: chosen) { _, language in InterfaceLanguage.store(language) }
                }
                if needsRelaunch {
                    SettingsRow(
                        title: "Mở lại để áp dụng",
                        detail: isBusy
                            ? String(localized: "Đổi xong buổi nhóm, khi không còn chiếu hay ghi hình.")
                            : String(localized: "Hệ thống ghi thư viện rồi mở lại."),
                        showsDivider: false
                    ) {
                        Button {
                            AppRelaunch.relaunch()
                        } label: {
                            Text("Mở lại ngay")
                        }
                        .disabled(isBusy)
                    }
                }
            }
        }
    }

    /// Lựa chọn khác ngôn ngữ đang hiện ở lần chạy này.
    private var needsRelaunch: Bool {
        let target: InterfaceLanguage =
            chosen == .system
            ? (Locale.preferredLanguages.first?.hasPrefix("en") == true ? .english : .vietnamese) : chosen
        return target != InterfaceLanguage.current
    }
}
