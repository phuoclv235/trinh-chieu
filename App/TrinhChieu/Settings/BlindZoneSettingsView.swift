import CoreModel
import SwiftUI

/// Cài đặt > Đầu ra > Phần khuất của màn (TB.4, mẫu `design/settings-outputs.html`): chiều cao màn và phần khuất phía
/// dưới, nhập theo mét, cho đầu ra chính và cửa sổ phát. Cảnh đầu ra dàn chữ, nguồn vào, phụ đề trong phần trên; chỉ
/// nền kéo xuống phần khuất.
struct BlindZoneSettingsView: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: "Phần khuất của màn", systemImage: "eye.slash",
                detail: "Phần dưới màn bị bục, người đứng che. Chữ, người, phụ đề nằm trên phần này; chỉ nền kéo xuống."
            )
            ForEach(AppEnvironment.blindZoneTargets, id: \.self) { target in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(verbatim: Self.title(for: target))
                            .font(Typography.caption).foregroundStyle(Palette.text2)
                        Spacer()
                        Text(verbatim: Self.sizeText(canvas(for: target)))
                            .font(Typography.number).foregroundStyle(Palette.text3)
                    }
                    SettingsGroup {
                        SettingsRow(title: "Chiều cao màn", detail: Self.heightDetail(for: target)) {
                            MetreField(
                                value: environment.blindZone(for: target).screenHeight, allowsZero: false,
                                commit: update(target) { $0.screenHeight = $1 })
                        }
                        SettingsRow(
                            title: "Phần khuất phía dưới", detail: pixelDetail(for: target), showsDivider: false
                        ) {
                            MetreField(
                                value: environment.blindZone(for: target).hiddenHeight,
                                commit: update(target) { $0.hiddenHeight = $1 })
                        }
                    }
                }
            }
        }
    }

    /// Ghi một số mét vào cài đặt phần khuất của `target`.
    private func update(
        _ target: OutputTarget, _ change: @escaping (inout BlindZoneSettings, Double) -> Void
    ) -> (Double) -> Void {
        { value in
            var zone = environment.blindZone(for: target)
            change(&zone, value)
            environment.setBlindZone(target, zone)
        }
    }

    static func title(for target: OutputTarget) -> String {
        target == .broadcast ? String(localized: "Cửa sổ phát") : String(localized: "Đầu ra chính · màn LED")
    }

    static func heightDetail(for target: OutputTarget) -> String {
        target == .broadcast
            ? String(localized: "Giữ 3 m nếu không dùng; chỉ để tính tỉ lệ.")
            : String(localized: "Chiều cao thật của màn tại hội trường.")
    }

    /// Khung vẽ để quy ra điểm ảnh: cửa sổ phát theo cỡ hình đã chọn, đầu ra chính theo khung vẽ đang dùng.
    private func canvas(for target: OutputTarget) -> PixelSize {
        if target == .broadcast {
            return environment.settings.value.broadcastWindow.pixelSize
        }
        return environment.outputCanvas(for: target) ?? .fullHD
    }

    /// "360 điểm ảnh ở 3840 × 2160": phần khuất quy ra điểm ảnh của khung vẽ.
    private func pixelDetail(for target: OutputTarget) -> String {
        let canvas = canvas(for: target)
        let view = environment.viewingArea(for: target).rect(in: canvas)
        let hidden = Int((canvas.height - view.height).rounded())
        var text = UIText.s("%@ điểm ảnh ở ", "\(hidden)") + Self.sizeText(canvas)
        let zone = environment.blindZone(for: target)
        if zone.hiddenHeight > zone.screenHeight * ViewingArea.maximumBottomInset {
            text += String(localized: " (tối đa nửa màn)")
        }
        return text
    }

    static func sizeText(_ size: PixelSize) -> String {
        "\(Int(size.width.rounded())) × \(Int(size.height.rounded()))"
    }
}

/// Ô số mét, nhận dấu phẩy hoặc dấu chấm thập phân. `Enter` hoặc rời ô thì áp; chữ không phải số hay số âm thì trả về
/// giá trị cũ.
private struct MetreField: View {
    let value: Double
    var allowsZero = true
    let commit: (Double) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            TextField(text: $text) {
                Text(verbatim: "m")
            }
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .font(Typography.number)
            .multilineTextAlignment(.trailing)
            .frame(width: 72)
            .focused($focused)
            .onSubmit(apply)
            .onAppear { text = Self.format(value) }
            .onChange(of: value) { _, newValue in
                if !focused { text = Self.format(newValue) }
            }
            .onChange(of: focused) { _, isFocused in
                if !isFocused { apply() }
            }
            Text(verbatim: "m").font(Typography.caption).foregroundStyle(Palette.text3)
        }
    }

    private func apply() {
        let normalized = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let number = Double(normalized), number.isFinite, number >= 0, number <= 100, allowsZero || number > 0
        else {
            text = Self.format(value)
            return
        }
        if number != value {
            commit(number)
        }
        text = Self.format(number)
    }

    /// Số mét kiểu Việt: dấu phẩy thập phân, bỏ số 0 thừa ("3", "0,5", "2,75").
    static func format(_ value: Double) -> String {
        guard value.isFinite else { return "" }
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text.replacingOccurrences(of: ".", with: ",")
    }
}
