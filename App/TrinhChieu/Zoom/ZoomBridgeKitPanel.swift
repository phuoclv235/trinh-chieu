import AppKit
import CoreModel
import SwiftUI
import UniformTypeIdentifiers

/// Dòng Cầu nối Zoom (TZ.16): trạng thái gói trên máy, nút "Cài Cầu nối Zoom" (tải từ kho riêng tư), "Chọn tệp gói…"
/// (ổ USB, NAS), tiến độ, Huỷ, ô mã truy cập kho. Dùng ở Cài đặt > Trực tiếp và trong lớp nổi Phòng Zoom (`compact`).
struct ZoomBridgeKitPanel: View {
    @Environment(AppEnvironment.self) private var environment
    var compact = false

    @State private var token = ""
    @State private var editsToken = false
    @State private var tokenNote: String?

    var body: some View {
        let kit = environment.zoomKit
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Cầu nối Zoom")
                        .font(compact ? Typography.caption.weight(.semibold) : Typography.body)
                        .foregroundStyle(compact ? Palette.text2 : Palette.text)
                    Text(verbatim: detail(kit))
                        .font(Typography.caption).foregroundStyle(Palette.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                pill(kit)
            }
            if kit.isBusy {
                progress(kit)
            } else {
                if let failure = kit.failure {
                    Text(verbatim: failure.message)
                        .font(Typography.caption).foregroundStyle(Palette.late)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !kit.hasToken || editsToken {
                    tokenField(kit)
                }
                actions(kit)
            }
        }
        .onAppear { kit.refresh() }
    }

    // MARK: Trạng thái

    private func detail(_ kit: ZoomBridgeKitInstaller) -> String {
        if kit.justInstalled, kit.status == .current {
            return UIText.s("Đã cài bản %@. Lần vào phòng tới dùng bản này.", "\(kit.expectedVersion)")
        }
        switch kit.status {
        case .missing:
            return String(
                localized:
                    "Lấy hình từng người lên Sân khấu và đưa tiếng Zoom qua Hệ thống. Tải một lần, khoảng 250 MB.")
        case .current:
            return UIText.s("Bản %@, khớp bản Hệ thống này.", "\(kit.expectedVersion)")
        case .legacy:
            return String(
                localized: "Bản dựng tay trước đây, chưa ghi phiên bản. Vẫn chạy được; nên cập nhật để chắc khớp.")
        case .outdated(let found):
            return UIText.s(
                "Bản %@ không khớp bản Hệ thống này (cần %@). Cầu nối chưa chạy được.", "\(found)",
                "\(kit.expectedVersion)")
        }
    }

    @ViewBuilder private func pill(_ kit: ZoomBridgeKitInstaller) -> some View {
        switch kit.status {
        case .current:
            HStack(spacing: 6) {
                Lamp(style: .steady(Palette.ok))
                Text("Đã cài").font(Typography.caption).foregroundStyle(Palette.text2)
            }
        case .legacy:
            Pill(text: String(localized: "Bản cũ"), foreground: Palette.text2, background: Palette.bgHover)
        case .missing:
            Pill(text: String(localized: "Chưa cài"), foreground: Palette.text3, background: Palette.bgHover)
        case .outdated:
            Pill(text: String(localized: "Cần cập nhật"), foreground: Palette.lateInk, background: Palette.late)
        }
    }

    // MARK: Tiến độ

    private func progress(_ kit: ZoomBridgeKitInstaller) -> some View {
        HStack(spacing: 10) {
            switch kit.phase {
            case .downloading(let received, let total) where total > 0:
                ProgressView(value: Double(min(received, total)), total: Double(total))
                    .progressViewStyle(.linear).tint(Palette.accent)
            default:
                ProgressView().progressViewStyle(.linear).tint(Palette.accent)
            }
            Text(verbatim: phaseText(kit.phase))
                .font(Typography.numberSmall).foregroundStyle(Palette.text2)
                .lineLimit(1).fixedSize()
            Button("Huỷ") { kit.cancel() }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(kit.phase == .installing)
        }
    }

    private func phaseText(_ phase: ZoomBridgeKitInstaller.Phase) -> String {
        switch phase {
        case .idle: return ""
        case .contacting: return String(localized: "Đang hỏi kho…")
        case .downloading(let received, let total) where total > 0:
            return UIText.s("Đang tải %@ / %@ MB", "\(megabytes(received))", "\(megabytes(total))")
        case .downloading(let received, _): return UIText.s("Đang tải %@ MB", "\(megabytes(received))")
        case .verifying: return String(localized: "Đang giải nén, kiểm chữ ký…")
        case .installing: return String(localized: "Đang đặt vào chỗ…")
        }
    }

    private func megabytes(_ bytes: Int64) -> Int {
        Int(bytes / 1_000_000)
    }

    // MARK: Mã truy cập kho

    private func tokenField(_ kit: ZoomBridgeKitInstaller) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: UIText.s("Mã truy cập kho %@", "\(kit.repository)"))
                .font(Typography.small).foregroundStyle(Palette.text2)
            HStack(spacing: 6) {
                SecureField(text: $token, prompt: Text(verbatim: "github_pat_…")) { EmptyView() }
                    .textFieldStyle(.roundedBorder)
                Button("Lưu") {
                    if kit.saveToken(token) {
                        token = ""
                        editsToken = false
                        tokenNote = nil
                    } else {
                        tokenNote = String(localized: "Keychain chưa cho lưu. Thử lại.")
                    }
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Text(
                verbatim: tokenNote
                    ?? String(localized: "Mã chỉ đọc, cất trong Keychain của máy và đi theo tệp cấu hình .tccfg.")
            )
            .font(Typography.small).foregroundStyle(tokenNote == nil ? Palette.text3 : Palette.late)
        }
    }

    // MARK: Nút

    private func actions(_ kit: ZoomBridgeKitInstaller) -> some View {
        let inMeeting = environment.zoomMeeting.currentRoom != nil
        let needs = kit.status != .current || kit.failure != nil
        return HStack(spacing: 8) {
            if kit.hasToken && !editsToken {
                Button("Đổi mã truy cập") { editsToken = true }
                    .buttonStyle(.link).font(Typography.small)
            }
            Spacer(minLength: 0)
            Button("Chọn tệp gói…") { pickFile(kit) }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(inMeeting)
            if needs || !compact {
                Button(kit.status == .missing ? "Cài Cầu nối Zoom" : "Cập nhật Cầu nối Zoom") {
                    kit.installFromRepository()
                }
                .buttonStyle(ControlButtonStyle(kind: needs ? .primary : .standard, small: true))
                .disabled(inMeeting || !kit.hasToken)
            }
        }
        .help(Text(verbatim: inMeeting ? String(localized: "Rời phòng Zoom rồi mới cài hoặc cập nhật Cầu nối") : ""))
    }

    private func pickFile(_ kit: ZoomBridgeKitInstaller) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = UIText.s("Chọn tệp ZoomBridgeKit-%@.zip (ổ USB, NAS)", "\(kit.expectedVersion)")
        panel.prompt = String(localized: "Cài gói này")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        kit.installFromFile(url)
    }
}
