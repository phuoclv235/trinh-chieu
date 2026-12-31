import AgentLink
import AppKit
import CoreModel
import SwiftUI

/// Cài đặt › Claude (TY.1 PR 3; mẫu `design/settings-claude.html` phương án A "Thang quyền", Phuoc duyệt 2026-12-23):
/// công tắc Kết nối, thang bốn bậc quyền có vạch "Hội chúng thấy" giữa Xem trước và Lên Màn LED, khách đã cho phép, cài
/// vào Claude Desktop và Claude Code, hoạt động gần đây. Việc ổ cắm, cho phép khách chạy ở ``AgentLinkService``.
struct AgentSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment
    /// Đang hỏi "Cho Claude đổi Màn LED?" sau khi gạt công tắc bậc 4.
    @State private var askingLive = false
    @State private var installMessage: (ok: Bool, text: String)?
    @State private var installing = false
    @State private var copied = false

    private var service: AgentLinkService { environment.agentLink }
    private var settings: AgentLinkSettings { environment.settings.value.agentLink }

    var body: some View {
        SettingsPage {
            if let problem = service.problem {
                AgentNotice(systemImage: "exclamationmark.triangle", text: problem, tint: Palette.late)
            }
            SectionHeader(
                title: "Kết nối", systemImage: "lock",
                detail: "Tắt thì không có gì để nối tới: Claude Desktop báo “Hệ thống chưa bật Kết nối Claude”.")
            SettingsGroup { connectionRows }
            SectionHeader(
                title: "Quyền của Claude", systemImage: "slider.horizontal.3",
                detail:
                    "Mỗi bậc thêm một việc. Phía trên vạch chỉ người trực thấy; phía dưới vạch là thứ hội chúng thấy."
            ) {
                Text("Khoá chặn mọi bậc trừ Đọc")
            }
            SettingsGroup {
                AgentPermissionLadder(
                    groups: settings.groups, askingLive: askingLive,
                    set: { group, on in setGroup(group, on) },
                    confirmLive: { allow in
                        askingLive = false
                        if allow { service.update { $0.groups.insert(.live) } }
                    })
            }
            .opacity(settings.enabled ? 1 : 0.5)
            footnote(
                systemImage: "lock",
                environment.show?.state.isLocked == true
                    ? String(localized: "Đang Khoá: Claude chỉ đọc được, mọi việc khác báo “Đang Khoá”.")
                    : String(localized: "Khi bạn Khoá trình chiếu, Claude chỉ đọc được, mọi việc khác báo “Đang Khoá”.")
            )
            SectionHeader(
                title: "Khách đã cho phép", systemImage: "person",
                detail: "Lần đầu một khách nối, màn điều khiển hỏi bạn. Tên do khách tự khai.")
            SettingsGroup { guestRows }
                .opacity(settings.enabled ? 1 : 0.5)
            SectionHeader(
                title: "Cài vào Claude", systemImage: "square.and.arrow.down",
                detail: "Một lần cho mỗi máy. Hệ thống giữ bản .bak của tệp cấu hình cũ.")
            SettingsGroup { installRows }
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "Hoạt động gần đây", systemImage: "clock",
                    detail: "Việc Claude vừa làm. Thay đổi trong thư viện hoàn tác bằng ⌘Z ở màn chính."
                ) {
                    Text(
                        verbatim: UIText.s(
                            "%@ dòng cuối, không lưu lời bài hay câu tìm", "\(AgentLimits.activityCapacity)"))
                }
                SettingsGroup { activityRows }
                    .opacity(settings.enabled ? 1 : 0.5)
            }
            .settingsWide()
        }
    }

    // MARK: - Kết nối

    @ViewBuilder private var connectionRows: some View {
        SettingsRow(
            title: "Cho Claude kết nối",
            detail: String(localized: "Mặc định tắt. Tắt khi đang nối thì Claude bị ngắt ngay.")
        ) {
            Toggle(
                isOn: Binding(
                    get: { settings.enabled },
                    set: { value in
                        if !value { askingLive = false }
                        service.update { $0.enabled = value }
                    })
            ) {
                Text("Cho Claude kết nối")
            }
            .labelsHidden()
            .toggleStyle(.switch)
        }
        SettingsRow(
            title: "Phạm vi",
            detail: String(localized: "Ổ cắm riêng trong thư mục của bạn. Không mở cổng mạng, máy khác không nối được.")
        ) {
            Text("Chỉ máy này").font(Typography.caption).foregroundStyle(Palette.text3)
        }
        SettingsRow(
            title: "Mã kết nối", detail: String(localized: "Tự đổi mỗi lần bật. Đổi mã thì khách phải nối lại."),
            showsDivider: false
        ) {
            Button("Đổi mã") { service.regenerateToken() }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(!service.isRunning)
        }
    }

    private func setGroup(_ group: AgentToolGroup, _ on: Bool) {
        if group == .live {
            if on {
                askingLive = true
            } else {
                askingLive = false
                service.update { $0.groups.remove(.live) }
            }
            return
        }
        service.update { settings in
            if on { settings.groups.insert(group) } else { settings.groups.remove(group) }
        }
    }

    // MARK: - Khách

    @ViewBuilder private var guestRows: some View {
        let guests = service.knownGuests
        if guests.isEmpty {
            Text(
                verbatim: settings.enabled
                    ? String(
                        localized:
                            "Chưa có khách nào. Hỏi Claude Desktop một câu về thư viện, thẻ cho phép sẽ hiện ở màn điều khiển."
                    )
                    : String(
                        localized:
                            "Chưa có khách nào. Bật “Cho Claude kết nối” rồi hỏi Claude Desktop một câu về thư viện.")
            )
            .font(Typography.caption).foregroundStyle(Palette.text3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 14)
        } else {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                VStack(spacing: 0) {
                    ForEach(Array(guests.enumerated()), id: \.element.id) { index, guest in
                        guestRow(guest, now: context.date, last: index == guests.count - 1)
                    }
                }
            }
        }
    }

    private func guestRow(_ guest: AgentLinkService.Guest, now: Date, last: Bool) -> some View {
        var parts = [guest.name + (guest.version.map { " " + $0 } ?? "")]
        if guest.lastSeen != .distantPast {
            parts.append(
                now.timeIntervalSince(guest.lastSeen) < 60
                    ? String(localized: "vừa dùng")
                    : UIText.s("lần cuối %@", "\(guest.lastSeen.formatted(date: .omitted, time: .shortened))"))
        }
        parts.append(service.standing(of: guest.name))
        return SettingsRow(
            // Tên do khách tự khai: hiện nguyên văn, không tra bảng dịch, không đọc Markdown nên không thành liên kết (E23).
            title: "", verbatimTitle: AgentLinkText.clientTitle(guest.name), detail: parts.joined(separator: " · "),
            showsDivider: !last
        ) {
            Button("Gỡ") { service.forget(guest.name) }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .help(Text("Bỏ cho phép. Lần nối sau Hệ thống hỏi lại."))
        }
    }

    // MARK: - Cài vào Claude

    @ViewBuilder private var installRows: some View {
        SettingsRow(
            title: "Claude Desktop",
            detail: String(localized: "Thêm mục “trinhchieu” vào cấu hình, rồi mở lại Claude Desktop.")
        ) {
            Button {
                installing = true
                Task {
                    let result = await AgentLinkService.installClaudeDesktop()
                    installMessage = (result.ok, result.message)
                    installing = false
                }
            } label: {
                Text("Thêm vào Claude Desktop")
            }
            .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
            .disabled(installing)
        }
        if let installMessage {
            Text(verbatim: installMessage.text)
                .font(Typography.caption)
                .foregroundStyle(installMessage.ok ? Palette.text2 : Palette.late)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.bottom, 8)
        }
        SettingsRow(title: "Claude Code", detail: String(localized: "Dán lệnh này vào Terminal.")) {
            Button(copied ? String(localized: "Đã chép") : String(localized: "Chép lệnh")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(AgentLinkService.claudeCodeCommand, forType: .string)
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    copied = false
                }
            }
            .buttonStyle(ControlButtonStyle(small: true))
        }
        ScrollView(.horizontal, showsIndicators: false) {
            Text(verbatim: AgentLinkService.claudeCodeCommand)
                .font(Typography.number)
                .foregroundStyle(Palette.text2)
                .textSelection(.enabled)
                .fixedSize()
                .padding(.horizontal, 12).padding(.vertical, 8)
                .wheelScrollsHorizontally()
        }
        .background(RoundedRectangle(cornerRadius: 6).fill(Palette.bgWindow))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.line))
        .padding(.horizontal, 12).padding(.bottom, 12)
        .accessibilityLabel(Text("Lệnh cài cho Claude Code"))
    }

    // MARK: - Hoạt động

    @ViewBuilder private var activityRows: some View {
        let entries = Array(service.activity.entries.suffix(30).reversed())
        if entries.isEmpty {
            Text("Chưa có hoạt động.")
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 14)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                    activityRow(entry, last: index == entries.count - 1)
                }
            }
        }
    }

    private func activityRow(_ entry: AgentActivityEntry, last: Bool) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: entry.time.formatted(date: .omitted, time: .shortened))
                .font(Typography.number).foregroundStyle(Palette.text3)
                .frame(width: 52, alignment: .leading)
            Text(verbatim: AgentLinkText.clientTitle(entry.client))
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .lineLimit(1)
                .frame(width: 130, alignment: .leading)
            Text(verbatim: entry.summary)
                .font(Typography.caption).foregroundStyle(Palette.text)
                .lineLimit(1).truncationMode(.tail)
                .help(Text(verbatim: entry.summary))
                .frame(maxWidth: .infinity, alignment: .leading)
            AgentResultPill(result: entry.result)
        }
        .padding(.horizontal, 16)
        .frame(height: 36)
        .overlay(alignment: .bottom) {
            if !last { Hairline() }
        }
    }

    private func footnote(systemImage: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: systemImage).font(Typography.small).foregroundStyle(Palette.text3)
                .accessibilityHidden(true)
            Text(verbatim: text).font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Thang bốn bậc quyền (điểm nhấn của mẫu A): Đọc luôn bật, Soạn, Xem trước, vạch "HỘI CHÚNG THẤY", Lên Màn LED. Vạch
/// chuyển cam khi bậc 4 bật hay đang hỏi.
struct AgentPermissionLadder: View {
    let groups: Set<AgentToolGroup>
    let askingLive: Bool
    let set: (AgentToolGroup, Bool) -> Void
    let confirmLive: (Bool) -> Void

    private var liveHot: Bool { groups.contains(.live) || askingLive }

    var body: some View {
        VStack(spacing: 0) {
            step(1, .read, detail: String(localized: "Tìm bài, đọc lời, Kinh Thánh, chương trình, đang chiếu gì."))
            step(
                2, .compose,
                detail: String(
                    localized:
                        "Tạo chương trình mới, thêm, dời mục, tạo bài mới. Không xoá, không sửa bài đã có. Có ⌘Z."))
            step(3, .preview, detail: String(localized: "Đổi Xem trước. Màn LED không đổi."))
            AudienceBoundary(hot: liveHot)
            step(
                4, .live,
                detail: String(localized: "Lên màn trang đang xem trước, sang trang, lùi trang. Không có Xoá lớp."))
            if askingLive {
                askLive
            }
        }
    }

    private func step(_ number: Int, _ group: AgentToolGroup, detail: String) -> some View {
        let on = group == .read || groups.contains(group) || (group == .live && askingLive)
        let hot = group == .live && on
        return HStack(alignment: .center, spacing: 12) {
            Text(verbatim: "\(number)")
                .font(Typography.small.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(on ? (hot ? Palette.onAccent : Palette.accent) : Palette.text3)
                .frame(width: 22, height: 22)
                .background(Circle().fill(hot ? Palette.accent : (on ? Palette.accentSoft : Color.clear)))
                .overlay(Circle().strokeBorder(on ? Color.clear : Palette.lineStrong))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: AgentLinkText.groupTitle(group)).font(Typography.body).foregroundStyle(Palette.text)
                Text(verbatim: detail).font(Typography.caption).foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if group == .read {
                Text("Luôn bật").font(Typography.caption).foregroundStyle(Palette.text3)
            } else {
                Toggle(isOn: Binding(get: { on }, set: { set(group, $0) })) {
                    Text(verbatim: AgentLinkText.groupTitle(group))
                }
                .labelsHidden()
                .toggleStyle(.switch)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            if group == .read || group == .compose { Hairline() }
        }
        .accessibilityElement(children: .contain)
    }

    private var askLive: some View {
        VStack(alignment: .leading, spacing: 10) {
            (Text("Cho Claude đổi Màn LED? ").fontWeight(.semibold).foregroundStyle(Palette.text)
                + Text(
                    verbatim:
                        "Claude sẽ lên màn, sang trang khi bạn nhờ. Lời bài lấy từ web có thể chứa câu như lệnh, nên chỉ bật khi bạn ngồi cạnh máy. Khoá vẫn chặn; tắt lại bất cứ lúc nào."
                ).foregroundStyle(Palette.text2))
                .font(Typography.caption)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer()
                Button("Để tắt") { confirmLive(false) }
                    .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                    .keyboardShortcut(.cancelAction)
                Button("Cho phép lên Màn LED") { confirmLive(true) }
                    .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Palette.accentSoft))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.accentLine))
        .padding(.horizontal, 12).padding(.bottom, 12)
    }
}

/// Vạch "HỘI CHÚNG THẤY": nền kẻ chéo mảnh, chữ in hoa nhỏ. Xám khi bậc 4 tắt, cam khi bật.
struct AudienceBoundary: View {
    let hot: Bool

    var body: some View {
        let tint = hot ? Palette.accent : Palette.text3
        HStack(spacing: 8) {
            Image(systemName: "person.3").font(Typography.small).accessibilityHidden(true)
            Text("HỘI CHÚNG THẤY").font(Typography.small.weight(.semibold)).tracking(0.8)
            Spacer(minLength: 8)
            Text("Màn LED, màn nhắc, hình gửi Zoom").font(Typography.small)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 16)
        .frame(height: 28)
        .background {
            Canvas { context, size in
                var path = Path()
                var x: CGFloat = -size.height
                while x < size.width {
                    path.move(to: CGPoint(x: x, y: size.height))
                    path.addLine(to: CGPoint(x: x + size.height, y: 0))
                    x += 8
                }
                context.stroke(path, with: .color(tint.opacity(hot ? 0.22 : 0.12)), lineWidth: 1)
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(tint.opacity(hot ? 0.7 : 0.35)).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(tint.opacity(hot ? 0.7 : 0.35)).frame(height: 1) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Ranh giới: dưới vạch là thứ hội chúng thấy"))
    }
}

/// Nhãn kết quả một dòng hoạt động: xanh "Đã làm", vàng "Chưa có quyền", "Không làm", đỏ "Lỗi"; luôn có chữ.
struct AgentResultPill: View {
    let result: AgentActivityEntry.Result

    var body: some View {
        let tint: Color =
            switch result {
            case .done: Palette.ok
            case .refused, .ignored: Palette.late
            case .failed: Palette.danger
            }
        Text(verbatim: AgentLinkText.resultLabel(result))
            .font(Typography.small)
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill(tint.opacity(0.12)))
            .fixedSize()
    }
}

/// Dòng báo đầu trang (lỗi mở ổ cắm).
struct AgentNotice: View {
    let systemImage: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: systemImage).foregroundStyle(tint).accessibilityHidden(true)
            Text(verbatim: text).font(Typography.caption).foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(tint.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(tint.opacity(0.4)))
    }
}
