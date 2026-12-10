import SwiftUI

/// Cài đặt > Phiên dịch > Nguồn tiếng (mẫu `design/settings-translation.html`): thiết bị và kênh phiên dịch nghe.
/// Đổi khi đang dịch thì gắn lại ngay, không cần Tắt Bật.
struct InterpretationSettingsTab: View {
    @Environment(InterpretationController.self) private var controller
    @State private var devices: [AudioInputDevice] = []

    var body: some View {
        SettingsPage {
            SectionHeader(title: "Nguồn tiếng")
            SettingsGroup {
                SettingsRow(
                    title: "Thiết bị",
                    detail: "Nên lấy lời nói khô từ bàn trộn; rút ra thì tạm nghe mặc định, cắm lại tự nghe lại"
                ) {
                    Picker(selection: deviceSelection) {
                        Text(verbatim: defaultTitle).tag(String?.none)
                        if let missing = missingDevice {
                            Text(verbatim: "\(missing) (đang không cắm)").tag(String?.some(missing))
                        }
                        ForEach(devices) { device in
                            Text(verbatim: device.name).tag(String?.some(device.uniqueID))
                        }
                    } label: {
                        Text(verbatim: "Thiết bị")
                    }
                    .labelsHidden()
                    .frame(width: 280)
                }
                SettingsRow(
                    title: "Kênh",
                    detail: "Thiết bị nhiều kênh: chọn kênh mang bus \"Lời nói\" (ví dụ Wing USB 3).",
                    showsDivider: false
                ) {
                    Picker(selection: channelSelection) {
                        ForEach(0..<channelCount, id: \.self) { index in
                            Text(verbatim: channelTitle(index)).tag(index)
                        }
                    } label: {
                        Text(verbatim: "Kênh")
                    }
                    .labelsHidden()
                    .frame(width: 280)
                }
            }
            Text(verbatim: controller.status)
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
        }
        .onAppear { devices = AudioDevices.inputs() }
    }

    private var deviceSelection: Binding<String?> {
        Binding(
            get: { controller.inputDeviceUID },
            set: { uid in
                controller.inputDeviceUID = uid
                devices = AudioDevices.inputs()
                if controller.inputChannel >= channelCount { controller.inputChannel = 0 }
            }
        )
    }

    private var channelSelection: Binding<Int> {
        Binding(get: { min(controller.inputChannel, channelCount - 1) }, set: { controller.inputChannel = $0 })
    }

    /// Thiết bị đang chọn (hoặc thiết bị mặc định khi theo hệ thống).
    private var selectedDevice: AudioInputDevice? {
        if let uid = controller.inputDeviceUID {
            return devices.first { $0.uniqueID == uid }
        }
        guard let id = AudioDevices.defaultInputID(), let uid = AudioDevices.uniqueID(of: id) else { return nil }
        return devices.first { $0.uniqueID == uid }
    }

    private var defaultTitle: String {
        guard let id = AudioDevices.defaultInputID(), let name = AudioDevices.name(of: id) else {
            return "Theo hệ thống"
        }
        return "Theo hệ thống (\(name))"
    }

    /// Thiết bị đang rút vẫn giữ kênh đã chọn trong danh sách để không mất lựa chọn.
    private var channelCount: Int {
        max(selectedDevice?.channelCount ?? 0, controller.inputChannel + 1, 1)
    }

    private func channelTitle(_ index: Int) -> String {
        guard let device = selectedDevice, index < device.channelCount else { return "Kênh \(index + 1)" }
        return device.channelTitle(index)
    }

    /// Thiết bị đã chọn nhưng đang không cắm.
    private var missingDevice: String? {
        guard let uid = controller.inputDeviceUID else { return nil }
        return devices.contains { $0.uniqueID == uid } ? nil : uid
    }
}
