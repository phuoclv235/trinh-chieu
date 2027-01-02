import AppKit
import ControlWeb
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreModel
import SwiftUI

/// Cài đặt > Từ xa (giai đoạn 5, X5; mẫu `design/settings-remote.html`, Phuoc duyệt 2026-12-16): bật tắt, địa chỉ,
/// thiết bị đã ghép (quyền, gỡ), hộp Ghép bằng mã QR, quyền mặc định. Mọi việc mạng chạy ở ``RemoteBridge``; thẻ này
/// chỉ hiển thị và gọi lệnh.
struct RemoteSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var showsPairing = false
    @State private var removing: RemoteDevice?
    @State private var toast: String?
    @State private var toastTask: Task<Void, Never>?

    private var bridge: RemoteBridge { environment.remoteWeb }
    private var enabled: Bool { environment.settings.value.remoteWeb.enabled }

    var body: some View {
        SettingsPage {
            if enabled, let notice = notice {
                noticeBanner(notice)
            }
            SectionHeader(
                title: "Điều khiển từ xa", systemImage: "iphone", detail: "Quét mã bằng điện thoại cùng mạng Wi-Fi.")
            SettingsGroup {
                SettingsRow(
                    title: "Cho điện thoại điều khiển",
                    detail:
                        String(
                            localized: """
                                Điện thoại, máy tính bảng trong cùng Wi-Fi mở trang điều khiển bằng trình duyệt, \
                                không cần \
                                cài ứng dụng
                                """)
                ) {
                    Toggle(isOn: enabledBinding) { Text("Cho điện thoại điều khiển") }
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                SettingsRow(title: "Địa chỉ", detail: networkText, showsDivider: false) {
                    HStack(spacing: 12) {
                        statusLabel
                        Text(verbatim: addressText)
                            .font(Typography.number)
                            .foregroundStyle(Palette.text)
                            .textSelection(.enabled)
                    }
                }
                .opacity(enabled ? 1 : 0.5)
            }
            footnote(
                systemImage: "lock",
                UIText.t(
                    String(
                        localized:
                            "Trang điều khiển không ra Internet. Mỗi điện thoại phải ghép bằng mã 6 số một lần; mã ghép không hiện "
                    )
                        + String(localized: "trên LED, màn hình nhắc hay hình gửi Zoom.")))
            SectionHeader(
                title: "Thiết bị đã ghép", systemImage: "person.crop.circle.badge.checkmark",
                detail: "Đổi quyền hoặc gỡ từng thiết bị.")
            SettingsGroup {
                deviceList
            }
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.5)
            SectionHeader(
                title: "Khi điều khiển từ xa", systemImage: "lock", detail: "Quyền mặc định và khi Hệ thống đang Khoá.")
            SettingsGroup {
                SettingsRow(
                    title: "Quyền mặc định của thiết bị mới",
                    detail: String(localized: "“Chỉ sang trang” hợp cho Mục sư, người dẫn chương trình")
                ) {
                    SegmentedChoice(
                        options: RemoteRole.choices(),
                        selection: defaultRoleBinding,
                        accessibilityTitle: Text("Quyền mặc định"))
                }
                SettingsRow(
                    title: "Khi Hệ thống đang Khoá",
                    detail: String(
                        localized: "Như bấm tay: chỉ sang trang, mọi việc khác bị chặn và điện thoại báo “Đang khoá”"),
                    showsDivider: false
                ) {
                    Pill(text: String(localized: "Theo Khoá"), foreground: Palette.text2, background: Palette.bgPressed)
                }
            }
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.5)
        }
        .overlay(alignment: .bottom) {
            if let toast {
                toastView(toast)
            }
        }
        .sheet(isPresented: $showsPairing, onDismiss: { bridge.endPairing() }) {
            RemotePairSheet { showsPairing = false }
                .environment(environment)
        }
        .alert(
            Text(verbatim: UIText.s("Gỡ “%@”?", removing?.name ?? "")),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { device in
            Button("Huỷ", role: .cancel) { removing = nil }
            Button("Gỡ thiết bị", role: .destructive) {
                bridge.revoke(device.id)
                removing = nil
            }
        } message: { device in
            Text(verbatim: removeMessage(device))
        }
        .onAppear { bridge.loadStoredDevicesForDisplay() }
        .onChange(of: bridge.justPaired) { _, device in
            guard let device else { return }
            showsPairing = false
            bridge.justPaired = nil
            show(RemoteSettingsText.paired(device))
        }
        .onDisappear { toastTask?.cancel() }
    }

    // MARK: - Bật tắt và địa chỉ

    private var enabledBinding: Binding<Bool> {
        Binding(get: { enabled }, set: { bridge.setEnabled($0, environment: environment) })
    }

    private var defaultRoleBinding: Binding<RemoteRole> {
        Binding(
            get: { environment.settings.value.remoteWeb.defaultRole },
            set: { environment.settings.value.remoteWeb.defaultRole = $0 })
    }

    private var hasNetwork: Bool { JoinInfoProbe.hasAddress(bridge.addresses) }

    private var addressText: String {
        guard enabled else { return String(localized: "Đang tắt") }
        guard let port = bridge.port, let text = RemoteSettingsText.address(addresses: bridge.addresses, port: port)
        else {
            return String(localized: "Chưa có địa chỉ")
        }
        return text
    }

    private var networkText: String {
        if enabled, bridge.isRunning, !hasNetwork {
            return String(localized: "Máy chưa nối Wi-Fi hay mạng dây nào")
        }
        return String(localized: "Chỉ nhận máy trong cùng mạng nội bộ với máy trình chiếu")
    }

    @ViewBuilder private var statusLabel: some View {
        let (style, text, tint): (Lamp.Style, String, Color) = {
            guard enabled else { return (.off, String(localized: "Đang tắt"), Palette.text2) }
            switch bridge.status {
            case .listening where !hasNetwork:
                return (.steady(Palette.late), String(localized: "Không có mạng"), Palette.late)
            case .listening: return (.steady(Palette.ok), String(localized: "Đang nghe"), Palette.text2)
            case .failed: return (.steady(Palette.late), String(localized: "Không mở được"), Palette.late)
            case .stopped: return (.idle, String(localized: "Đang mở…"), Palette.text2)
            }
        }()
        HStack(spacing: 6) {
            Lamp(style: style)
            Text(verbatim: text).font(Typography.caption).foregroundStyle(tint)
        }
        .fixedSize()
    }

    /// Lời báo trên đầu thẻ: chuyển cổng, không có mạng, không mở được.
    private var notice: String? {
        switch bridge.status {
        case .failed(let reason):
            return UIText.s("Không mở được điều khiển từ xa: %@ Trình chiếu vẫn chạy bình thường.", "\(reason)")
        case .listening(let port):
            if !hasNetwork {
                return String(
                    localized: """
                        Máy trình chiếu chưa nối mạng. Trình chiếu vẫn chạy bình thường; điện thoại sẽ tự nối lại khi \
                        có mạng.
                        """)
            }
            return RemoteSettingsText.portMoved(port: port, preferred: RemoteBridge.preferredPort)
        case .stopped:
            return nil
        }
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late).accessibilityHidden(true)
            Text(verbatim: text).font(Typography.control).foregroundStyle(Palette.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.late, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private func footnote(systemImage: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: systemImage).font(.system(size: 11)).foregroundStyle(Palette.text3)
            Text(verbatim: text).font(Typography.caption).foregroundStyle(Palette.text3)
        }
        .padding(.horizontal, 2)
        .padding(.top, -12)
    }

    // MARK: - Thiết bị

    @ViewBuilder private var deviceList: some View {
        let devices = bridge.devices
        if devices.isEmpty {
            EmptyStateView(
                systemImage: "iphone", title: "Chưa ghép thiết bị nào",
                message: "Bấm “Ghép thiết bị”, rồi quét mã QR bằng camera điện thoại."
            )
            .frame(maxWidth: .infinity)
            deviceFooter(text: UIText.s("Tối đa %@ thiết bị", "\(PairingRegistry.Limits().maxDevices)"))
        } else {
            TimelineView(DiagnosticSwitches.periodic(by: 30)) { context in
                VStack(spacing: 0) {
                    ForEach(devices) { device in
                        deviceRow(device, now: context.date)
                    }
                }
            }
            let online = devices.filter { bridge.connected.contains($0.id) }.count
            deviceFooter(text: RemoteSettingsText.footer(count: devices.count, connected: online))
        }
    }

    private func deviceRow(_ device: RemoteDevice, now: Date) -> some View {
        let online = bridge.connected.contains(device.id)
        // Hai dòng: tên và lúc nối gần nhất ở trên, quyền và nút Gỡ ở dưới. Một dòng thì cột này chỉ còn chỗ cho "May…".
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Lamp(style: online ? .steady(Palette.ok) : .idle)
                Text(verbatim: device.name)
                    .font(Typography.body.weight(.medium))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1).truncationMode(.tail)
                    .help(Text(verbatim: device.name))
                Spacer(minLength: 8)
                Text(verbatim: RemoteSettingsText.lastSeen(device.lastSeen, connected: online, now: now))
                    .font(Typography.caption).foregroundStyle(Palette.text2)
                    .lineLimit(1)
                    .fixedSize()
            }
            HStack(spacing: 8) {
                SegmentedChoice(
                    options: RemoteRole.choices(short: true),
                    selection: Binding(get: { device.role }, set: { bridge.setRole($0, for: device.id) }),
                    accessibilityTitle: Text(verbatim: UIText.s("Quyền của %@", "\(device.name)"))
                )
                Spacer(minLength: 8)
                Button("Gỡ") { removing = device }
                    .buttonStyle(ControlButtonStyle(small: true))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func deviceFooter(text: String) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: text).font(Typography.caption).foregroundStyle(Palette.text3)
            Spacer()
            Button {
                showsPairing = true
            } label: {
                Label("Ghép thiết bị", systemImage: "qrcode")
            }
            .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
            .disabled(!bridge.isRunning || bridge.devices.count >= PairingRegistry.Limits().maxDevices)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func removeMessage(_ device: RemoteDevice) -> String {
        let online = bridge.connected.contains(device.id)
        return (online ? String(localized: "Thiết bị này đang nối. ") : "")
            + String(localized: "Gỡ thì nó mất quyền điều khiển ngay và phải ghép lại bằng mã mới.")
    }

    // MARK: - Lời báo

    private func show(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            toast = nil
        }
    }

    private func toastView(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark").foregroundStyle(Palette.ok)
            Text(verbatim: text).font(Typography.body).foregroundStyle(Palette.text)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgOverlay))
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgRaised))
        .padding(.bottom, 16)
        .accessibilityElement(children: .combine)
    }
}

/// Máy có địa chỉ IPv4 nội bộ dùng được (để báo "Không có mạng").
enum JoinInfoProbe {
    static func hasAddress(_ addresses: [String]) -> Bool {
        RemoteSettingsText.address(addresses: addresses, port: RemoteBridge.preferredPort) != nil
    }
}

/// Hộp Ghép thiết bị: mã QR (Core Image), địa chỉ, mã 6 số, đếm ngược tới lúc mã đổi, quyền của thiết bị này.
struct RemotePairSheet: View {
    @Environment(AppEnvironment.self) private var environment
    var close: () -> Void

    private var bridge: RemoteBridge { environment.remoteWeb }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Ghép thiết bị").font(Typography.blockTitle).foregroundStyle(Palette.text)
            HStack(alignment: .center, spacing: 20) {
                QRCodeView(text: joinURL?.absoluteString)
                    .frame(width: 168, height: 168)
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: instruction)
                        .font(Typography.body).foregroundStyle(Palette.text2)
                        .fixedSize(horizontal: false, vertical: true)
                    if let pairing = bridge.pairing {
                        Text(verbatim: RemoteSettingsText.code(pairing.code))
                            .font(.system(size: 34, weight: .semibold, design: .monospaced))
                            .tracking(4)
                            .foregroundStyle(Palette.text)
                            .textSelection(.enabled)
                            .accessibilityLabel(
                                Text(
                                    verbatim: UIText.s(
                                        "Mã ghép %@", pairing.code.map(String.init).joined(separator: " "))))
                        TimelineView(DiagnosticSwitches.periodic(by: 1)) { context in
                            let remaining = pairing.expiresAt.timeIntervalSince(context.date)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: UIText.s("Mã đổi sau %@", "\(RemoteSettingsText.countdown(remaining))"))
                                    .font(Typography.caption).foregroundStyle(Palette.text3)
                                    .monospacedDigit()
                                ProgressBar(
                                    value: RemoteSettingsText.progress(
                                        remaining: remaining, lifetime: RemoteBridge.codeLifetime))
                            }
                        }
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Text("Quyền của thiết bị này").font(Typography.body).foregroundStyle(Palette.text2)
                Spacer()
                SegmentedChoice(
                    options: RemoteRole.choices(),
                    selection: Binding(get: { bridge.pairingRole }, set: { bridge.setPairingRole($0) }),
                    accessibilityTitle: Text("Quyền"))
            }
            .padding(.top, 8)
            .overlay(alignment: .top) { Hairline() }
            HStack {
                Spacer()
                Button("Đóng", action: close)
                    .buttonStyle(ControlButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 460)
        .background(Palette.bgOverlay)
        .onAppear { bridge.beginPairing(role: environment.settings.value.remoteWeb.defaultRole) }
        .onDisappear { bridge.endPairing() }
    }

    private var address: String? {
        bridge.port.flatMap { RemoteSettingsText.address(addresses: bridge.addresses, port: $0) }
    }

    private var joinURL: URL? {
        guard let port = bridge.port, let pairing = bridge.pairing else { return nil }
        return RemoteSettingsText.joinURL(addresses: bridge.addresses, port: port, code: pairing.code)
    }

    private var instruction: String {
        guard let address else {
            return String(
                localized: "Máy trình chiếu chưa có địa chỉ trong mạng nội bộ. Nối Wi-Fi hay mạng dây rồi thử lại.")
        }
        return UIText.s("Quét mã QR bằng camera điện thoại, hoặc mở %@ rồi nhập mã:", "\(address)")
    }
}

/// Thanh tiến độ 3 px dưới đếm ngược.
private struct ProgressBar: View {
    var value: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.bgPressed)
                Capsule().fill(Palette.accent).frame(width: proxy.size.width * value)
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

/// Mã QR trên nền trắng (mẫu: ô 168 px, lề 10). Dựng ảnh ở nền, không chặn luồng chính; chưa có chữ thì để trống.
struct QRCodeView: View {
    var text: String?
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Color.white)
            if let image {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .padding(10)
                    .accessibilityLabel(Text("Mã QR để ghép"))
            }
        }
        .task(id: text) {
            guard let text else {
                image = nil
                return
            }
            image = await Task.detached(priority: .userInitiated) { QRCodeRenderer.image(for: text) }.value
        }
    }
}

/// Dựng mã QR bằng `CIQRCodeGenerator` (mức sửa lỗi M). Không ném lỗi: hỏng thì `nil`.
enum QRCodeRenderer {
    nonisolated static func image(for text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let context = CIContext(options: [.useSoftwareRenderer: false])
        return context.createCGImage(scaled, from: scaled.extent)
    }
}

extension RemoteRole {
    /// Các lựa chọn quyền cho điều khiển phân đoạn.
    static func choices(short: Bool = false) -> [SegmentedChoice<RemoteRole>.Option] {
        allCases.map { SegmentedChoice<RemoteRole>.Option(value: $0, title: RemoteSettingsText.role($0, short: short)) }
    }
}
