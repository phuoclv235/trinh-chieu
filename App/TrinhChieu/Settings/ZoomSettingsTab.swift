import SwiftUI

/// Cài đặt › Zoom (Phuoc chọn A 2026-12-21, mẫu `design/settings-pages.html`): gom mọi cài đặt Zoom về một trang:
/// Cầu nối, Cảnh khi bật Zoom, làm mờ nền, phát cho Zoom và camera ảo. Cặp kênh tiếng Zoom vẫn ở trang Âm thanh.
struct ZoomSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.zoom.rawValue

    var body: some View {
        SettingsPage {
            SectionHeader(
                title: "Cầu nối Zoom", systemImage: "video",
                detail: "Oneway Studio vào phòng Zoom để nhận và gửi hình, tiếng.")
            SettingsGroup {
                ZoomBridgeKitPanel().padding(16)
            }
            SectionHeader(
                title: "Khi bật Zoom", systemImage: "dot.radiowaves.left.and.right",
                detail: "Bấm F4 hoặc hàng Zoom thì Màn LED tự đổi theo.")
            SettingsGroup {
                // Phuoc 2026-12-16 chọn A: bật Zoom (F4, hàng Zoom, hành động) thì Màn LED đổi Cảnh, tắt thì trả về.
                SettingsRow(
                    title: "Cảnh Màn LED khi bật Zoom",
                    detail: String(
                        localized: "Bật Zoom thì Màn LED đổi sang Cảnh này, tắt Zoom thì trả về Cảnh trước đó.")
                ) {
                    Picker(
                        selection: Binding(
                            get: { environment.settings.value.zoomLookID },
                            set: { environment.setZoomLook($0) })
                    ) {
                        Text("Không đổi Cảnh").tag(UUID?.none)
                        Divider()
                        ForEach(environment.availableLooks(for: .program), id: \.id) { look in
                            Text(verbatim: look.name).tag(UUID?.some(look.id))
                        }
                    } label: {
                        Text("Cảnh Màn LED khi bật Zoom")
                    }
                    .labelsHidden()
                    .frame(width: SettingsMetrics.controlWidth)
                }
                // Phuoc 2026-12-16: "Khi chuyển Zoom thì tự động blur và tối nền đang chiếu để làm BG cho màn Zoom".
                SettingsRow(
                    title: "Làm mờ, tối nền khi bật Zoom",
                    detail: String(
                        localized: "Zoom trên Màn LED thì Nền và Trang chiếu mờ, tối đi làm phông; tắt Zoom là rõ lại.")
                ) {
                    Toggle(
                        isOn: Binding(
                            get: { environment.settings.value.zoomBackdrop },
                            set: { environment.setZoomBackdrop($0) })
                    ) {
                        Text("Làm mờ, tối nền khi bật Zoom")
                    }
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                // TZ.19 (Phuoc 2026-12-23, mẫu `design/send-inputs.html`): cùng công tắc với nút "Nguồn vào LED" ở ô Zoom.
                SettingsRow(
                    title: "Gửi cả nguồn vào lên Zoom",
                    detail:
                        String(
                            localized:
                                "Nguồn đang trên Màn LED (chụp cửa sổ, màn hình, camera) cũng lên hình gửi Zoom. Hình Zoom và cửa sổ phần mềm họp không bao giờ gửi lại."
                        ),
                    showsDivider: false
                ) {
                    Toggle(
                        isOn: Binding(
                            get: { environment.settings.value.broadcastSendInputs },
                            set: { environment.setBroadcastSendInputs($0) })
                    ) {
                        Text("Gửi cả nguồn vào lên Zoom")
                    }
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
            }
            BroadcastSettings().settingsSection()
            SectionHeader(
                title: "Tiếng Zoom", systemImage: "speaker.wave.2",
                detail: "Cặp kênh tiếng gửi lên và tiếng Zoom về nằm ở trang Âm thanh, cạnh tiếng media.")
            SettingsGroup {
                SettingsRow(title: "Tiếng gửi lên Zoom, tiếng Zoom về", showsDivider: false) {
                    Button {
                        settingsTab = SettingsTab.audio.rawValue
                    } label: {
                        Text("Mở Âm thanh")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                }
            }
        }
    }
}
