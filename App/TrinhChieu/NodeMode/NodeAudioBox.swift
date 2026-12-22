import NodeSync
import SwiftUI

/// Mục "Tiếng của máy này" ở cửa sổ máy con (TM.15 PR 3; mẫu `node-window-audio`, `node-window-audio-wait`): đang phát hay
/// đang chờ, thanh mức, thiết bị phát, "Thử loa". Chỉ hiện khi máy chủ đặt máy này nhận tiếng chương trình.
struct NodeAudioBox: View {
    let controller: NodeModeController
    /// Thiết bị ra đang cắm, đọc ngoài luồng chính; `nil` khi chưa đọc xong.
    @State private var outputs: [AudioOutputDevice]?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: NodeModeText.audioTitle)
                .font(Typography.bodyStrong)
                .foregroundStyle(Palette.text)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 0) {
                statusRow
                Hairline()
                deviceRow
            }
            .background(Palette.bgPanel)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radiusLarge))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.lineStrong))
        }
        .task { await watchOutputs() }
    }

    private var statusRow: some View {
        let status = controller.audioStatus
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: NodeModeText.audioField)
                    .font(Typography.control.weight(.semibold))
                    .foregroundStyle(Palette.text)
                Text(verbatim: status.text)
                    .font(Typography.caption)
                    .monospacedDigit()
                    .foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            NodeAudioLevelBars(meter: status.isPlaying ? controller.audioMeter : nil)
            Pill(
                text: status.pill, foreground: status.isPlaying ? Palette.ok : Palette.text2,
                background: status.isPlaying ? Palette.ok.opacity(0.14) : Palette.bgRaised)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var deviceRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: NodeModeText.audioDeviceField)
                    .font(Typography.control.weight(.medium))
                    .foregroundStyle(Palette.text)
                Text(verbatim: controller.audioTestFailed ? NodeModeText.audioTestFailed : NodeModeText.audioDeviceHint)
                    .font(Typography.caption)
                    .foregroundStyle(controller.audioTestFailed ? Palette.danger : Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            devicePicker
            Button {
                controller.testAudioDevice()
            } label: {
                Text(verbatim: NodeModeText.audioTestButton)
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .disabled(controller.testingAudio)
            .help(Text(verbatim: NodeModeText.audioTestHelp))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var devicePicker: some View {
        let devices = outputs ?? []
        let current = controller.audioDeviceUID
        return Picker(
            selection: Binding(get: { controller.audioDeviceUID }, set: { controller.setAudioDevice($0) })
        ) {
            Text(verbatim: NodeModeText.audioDefaultDevice).tag(String?.none)
            if let current, !devices.contains(where: { $0.uniqueID == current }) {
                Text(verbatim: outputs == nil ? "Thiết bị đã chọn" : "Thiết bị đã chọn (đang không cắm)")
                    .tag(String?.some(current))
            }
            ForEach(devices) { device in
                Text(verbatim: device.name).tag(String?.some(device.uniqueID))
            }
        } label: {
            Text(verbatim: NodeModeText.audioDeviceLabel)
        }
        .labelsHidden()
        .frame(width: 210)
        .accessibilityLabel(Text(verbatim: NodeModeText.audioDeviceLabel))
    }

    private func watchOutputs() async {
        while !Task.isCancelled {
            let list = await Task.detached(priority: .utility) { AudioDevices.outputs() }.value
            if list != outputs { outputs = list }
            try? await Task.sleep(for: .seconds(3))
        }
    }
}
