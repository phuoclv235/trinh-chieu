import AppKit
import CoreModel
import LiveCaption
import LocalWeb
import SwiftUI

/// Nút "Điện thoại" ở khối Phiên dịch (TP.7 PR 2, mẫu `design/translation.js`: hàng "Phụ đề lên", nút rộng có số người
/// đang xem): bật tắt trang phụ đề trên điện thoại.
struct PhoneCaptionToggle: View {
    @Environment(AppEnvironment.self) private var environment
    var compact: Bool

    var body: some View {
        let bridge = environment.captionWeb
        let isOn = bridge.isEnabled
        Button {
            bridge.setEnabled(!isOn, environment: environment)
        } label: {
            let lamp: Lamp.Style = isOn ? .steady(bridge.port == nil ? Palette.late : Palette.ok) : .idle
            if compact {
                // Ô thu gọn hẹp: hết chỗ thì đổi sang biểu tượng, không cắt chữ (ảnh 1920 của PR 650).
                DestinationLabel(
                    title: String(localized: "Điện thoại"), systemImage: "iphone", lamp: lamp,
                    trailing: isOn && bridge.viewers > 0 ? "\(bridge.viewers)" : nil
                )
                .frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 6) {
                    Lamp(style: lamp)
                    Text("Điện thoại").lineLimit(1)
                    if isOn {
                        Text(verbatim: UIText.s("%@ người", "\(bridge.viewers)"))
                            .font(Typography.numberSmall)
                            .foregroundStyle(Palette.text3)
                    }
                }
            }
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .help(Text("Trang phụ đề cho người dự đọc trên điện thoại, trong Wi-Fi của Hội Thánh"))
        .accessibilityValue(
            Text(
                verbatim: isOn ? UIText.s("Đang bật, %@ người xem", "\(bridge.viewers)") : String(localized: "Đang tắt")
            ))
    }
}

/// Địa chỉ, mã QR và công tắc "Thẻ mã QR trên đầu ra" khi trang phụ đề đang bật.
struct PhoneCaptionDetails: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let bridge = environment.captionWeb
        if bridge.isEnabled {
            HStack(alignment: .top, spacing: 10) {
                QRCodeView(text: bridge.url?.absoluteString)
                    .frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: bridge.url?.absoluteString ?? Self.waitingText(bridge.status))
                        .font(Typography.numberSmall)
                        .foregroundStyle(bridge.url == nil ? Palette.text3 : Palette.text)
                        .textSelection(.enabled)
                        .lineLimit(2)
                    Text("Người dự quét mã, chọn Tiếng Việt, English hoặc Lời gốc.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text3)
                        .fixedSize(horizontal: false, vertical: true)
                    Toggle(
                        isOn: Binding(
                            get: { bridge.isCardShowing(environment) },
                            set: { bridge.setCardVisible($0, environment: environment) })
                    ) {
                        Label {
                            Text("Thẻ mã QR trên đầu ra")
                        } icon: {
                            Image(systemName: "qrcode")
                        }
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .disabled(bridge.url == nil)
                    .help(Text("Đưa thẻ mã QR lên Lớp phủ của đầu ra chính, góc trên phải"))
                }
            }
        }
    }

    static func waitingText(_ status: LocalWebServer.Status) -> String {
        switch status {
        case .failed: String(localized: "Không mở được cổng. Trình chiếu vẫn chạy bình thường.")
        case .listening: String(localized: "Chưa có mạng Wi-Fi.")
        case .stopped: String(localized: "Đang mở trang…")
        }
    }
}

/// Nút "CC Zoom" (TP.6): phụ đề trong nút CC của chính Zoom. Bấm khi chưa có mã thì hỏi mã API của cuộc họp; đang bật
/// thì tắt và xoá mã khỏi bộ nhớ.
struct ZoomCCToggle: View {
    @Environment(AppEnvironment.self) private var environment
    var compact: Bool

    var body: some View {
        let bridge = environment.zoomCaptions
        Button {
            if bridge.isOn {
                bridge.clear()
            } else {
                bridge.askEndpoint(environment: environment)
            }
        } label: {
            if compact {
                DestinationLabel(title: "CC Zoom", systemImage: "captions.bubble", lamp: Self.lamp(bridge))
                    .frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 6) {
                    Lamp(style: Self.lamp(bridge))
                    Text(verbatim: "CC Zoom").lineLimit(1)
                }
            }
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .help(
            Text(
                verbatim: bridge.isOn
                    ? String(localized: "Tắt phụ đề trong nút CC của Zoom")
                    : String(localized: "Dán mã API phụ đề của cuộc họp Zoom"))
        )
        .accessibilityValue(Text(verbatim: bridge.statusText))
    }

    static func lamp(_ bridge: ZoomCaptionBridge) -> Lamp.Style {
        guard bridge.isOn else { return .idle }
        switch bridge.status {
        case .stopped: return .steady(Palette.danger)
        case .retrying: return .steady(Palette.late)
        case .idle, .sending: return .steady(Palette.ok)
        }
    }
}

/// Dòng trạng thái của phụ đề CC Zoom khi đang bật.
struct ZoomCCDetails: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let bridge = environment.zoomCaptions
        if bridge.isOn {
            Text(verbatim: "CC Zoom: \(bridge.statusText)")
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                .lineLimit(2)
        }
    }
}
