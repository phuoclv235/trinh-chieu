import AgentLink
import CoreModel
import SwiftUI

/// Chỗ đặt thẻ xin kết nối: góc trên bên phải của cửa sổ chính. Thẻ nổi, không chặn phím trình chiếu.
struct AgentApprovalOverlay: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Phần cửa sổ chính bị tràn qua mép phải (màn Trực tiếp rộng hơn cửa sổ ở bề rộng nhỏ nhất).
    @State private var overflow: CGFloat = 0

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let client = environment.agentLink.pendingClient {
                AgentApprovalCard(client: client)
                    .id(client.name)
                    .padding(.top, 60)
                    .padding(.trailing, 24 + overflow)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        // Khung đo phủ kín cửa sổ: không được nhận chuột (lỗi 0.9.50, vùng dưới thanh công cụ không bấm được).
        .background(WindowOverflowReader { overflow = $0 }.allowsHitTesting(false))
        .animation(Motion.standard(reduceMotion: reduceMotion), value: environment.agentLink.pendingClient?.name)
    }
}

/// Thẻ "… muốn kết nối" ở góc trên bên phải màn điều khiển (TY.1 PR 3, mẫu `design/settings-claude.html` tình huống
/// "Thẻ cho phép"). Không chặn màn điều khiển: người trực vẫn bấm phím trình chiếu bình thường; chưa trả lời thì Claude
/// nhận lời "Đang chờ bạn bấm Cho phép".
struct AgentApprovalCard: View {
    @Environment(AppEnvironment.self) private var environment
    let client: AgentClientInfo
    @State private var always = false

    private var groups: Set<AgentToolGroup> { environment.settings.value.agentLink.groups }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "person")
                    .font(Typography.body)
                    .foregroundStyle(Palette.accent)
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Palette.accentSoft))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: UIText.s("%@ muốn kết nối", "\(AgentLinkText.clientTitle(client.name))"))
                        .font(Typography.bodyStrong).foregroundStyle(Palette.text)
                        .lineLimit(2).truncationMode(.middle)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(verbatim: origin)
                        .font(Typography.caption).foregroundStyle(Palette.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(AgentToolGroup.allCases, id: \.self) { group in
                    line(group)
                }
            }
            .padding(.leading, 4)
            Toggle(isOn: $always) {
                Text("Luôn cho phép khách này trên máy này")
                    .font(Typography.caption).foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(.checkbox)
            HStack(spacing: 8) {
                Spacer()
                // Nút giữ nguyên cỡ, chữ của thẻ mới xuống dòng.
                Button("Từ chối") { environment.agentLink.respond(allow: false, always: false) }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .fixedSize()
                Button("Cho phép") { environment.agentLink.respond(allow: true, always: always) }
                    .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                    .fixedSize()
            }
        }
        .padding(16)
        .frame(width: 360, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.bgOverlay))
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.bgRaised))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Claude muốn kết nối"))
    }

    private var origin: String {
        if let version = client.version {
            return UIText.s("Khách tự khai tên “%@”, bản %@. Chạy trên chính máy này.", "\(client.name)", "\(version)")
        }
        return UIText.s("Khách tự khai tên “%@”. Chạy trên chính máy này.", "\(client.name)")
    }

    private func line(_ group: AgentToolGroup) -> some View {
        let on = group == .read || groups.contains(group)
        let title: String =
            on
            ? (group == .compose ? AgentLinkText.groupTitle(group) + " (có ⌘Z)" : AgentLinkText.groupTitle(group))
            : UIText.s("Không %@ (chưa bật quyền)", "\(AgentLinkText.groupTitle(group).lowercased())")
        return HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: on ? "checkmark" : "minus")
                .font(Typography.small)
                .foregroundStyle(on ? Palette.ok : Palette.text3)
                .frame(width: 12)
                .accessibilityHidden(true)
            Text(verbatim: title).font(Typography.caption).foregroundStyle(on ? Palette.text2 : Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
