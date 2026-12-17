import CoreModel
import LocalWeb
import NodeSync
import SwiftUI

/// Cài đặt › Máy con (TM.5; mẫu `design/nodes.html`, Phuoc duyệt 2026-12-17): bật tắt Máy chủ, yêu cầu ghép kèm ô mã
/// 6 số, máy con đã ghép (vai từng màn, độ lệch, bản, media, phông, gỡ), chép cả thư viện. Mọi việc mạng chạy ở
/// ``NodeBridge``; thẻ này chỉ hiển thị và gọi lệnh. Mã thiết bị không bao giờ hiện ở đây.
struct NodesSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var removing: NodeRow?
    @State private var folded: Set<NodeID> = []
    @State private var renaming: NodeRow?
    @State private var newName = ""
    @State private var confirmNodeMode = false

    private var bridge: NodeBridge { environment.nodes }
    private var enabled: Bool { environment.settings.value.nodeHost.enabled }

    var body: some View {
        SettingsPage {
            if enabled, let notice {
                noticeBanner(notice)
            }
            SectionHeader(title: "Máy chủ")
            SettingsGroup {
                SettingsRow(
                    title: "Cho máy con nối vào",
                    detail:
                        "Máy Mac khác trong cùng mạng nội bộ chạy Hệ thống ở Chế độ máy con, nhận cảnh từ máy này và "
                        + "tự dựng hình ra màn của nó"
                ) {
                    Toggle(isOn: enabledBinding) { Text(verbatim: "Cho máy con nối vào") }
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                SettingsRow(
                    title: "Máy này là Máy chủ",
                    detail: "\(bridge.masterName) · chỉ nhận máy trong cùng mạng nội bộ", showsDivider: false
                ) {
                    HStack(spacing: 12) {
                        statusLabel
                        if let addressText {
                            Text(verbatim: addressText)
                                .font(Typography.number)
                                .foregroundStyle(Palette.text)
                                .textSelection(.enabled)
                        }
                    }
                }
                .opacity(enabled ? 1 : 0.5)
            }
            if enabled, !bridge.pending.isEmpty {
                SectionHeader(title: "Máy muốn ghép") { Text(verbatim: "yêu cầu tự huỷ sau 5 phút") }
                ForEach(bridge.pending) { request in
                    NodePairRequestView(request: request)
                }
            }
            SectionHeader(title: "Máy con đã ghép") { Text(verbatim: listMeta) }
            SettingsGroup {
                nodeList
            }
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.5)
            SectionHeader(title: "Khi có máy con")
            SettingsGroup {
                SettingsRow(
                    title: "Chép cả thư viện media sang máy con",
                    detail:
                        "Tắt: chỉ chép media của chương trình đang mở, Bảng bấm nhanh và thứ đang lên màn. Khi LIVE "
                        + "bật, mỗi lúc chỉ chép một tệp, chậm lại để không tranh với buổi nhóm"
                ) {
                    Toggle(isOn: wholeLibraryBinding) { Text(verbatim: "Chép cả thư viện media sang máy con") }
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.5)
                // TM.7: gửi cho máy con qua sự kiện `config`.
                SettingsRow(
                    title: "Khi máy chủ thoát",
                    detail: "Máy chủ sập hay rớt mạng thì máy con luôn giữ hình cuối"
                ) {
                    SegmentedChoice<Bool>(
                        options: [.init(value: false, title: "Giữ hình"), .init(value: true, title: "Về đen")],
                        selection: Binding(
                            get: { environment.settings.value.nodeHost.blackOnExit },
                            set: { bridge.setBlackOnExit($0, environment: environment) }),
                        accessibilityTitle: Text(verbatim: "Khi máy chủ thoát")
                    )
                    .frame(height: 24)
                }
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.5)
                SettingsRow(
                    title: "Tiếng trên máy con",
                    detail: "Tắt mặc định để tiếng không vọng giữa các phòng"
                ) {
                    SegmentedChoice<Bool>(
                        options: [.init(value: false, title: "Tắt"), .init(value: true, title: "Bật")],
                        selection: Binding(
                            get: { environment.settings.value.nodeHost.nodeAudio },
                            set: { bridge.setNodeAudio($0, environment: environment) }),
                        accessibilityTitle: Text(verbatim: "Tiếng trên máy con")
                    )
                    .frame(height: 24)
                }
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.5)
                // TM.6: đổi máy này thành máy con (mở lại ứng dụng).
                SettingsRow(
                    title: "Chế độ của máy này",
                    detail: "Đang dùng đầy đủ. Máy con không soạn, không điều khiển buổi nhóm",
                    showsDivider: false
                ) {
                    Button {
                        confirmNodeMode = true
                    } label: {
                        Text(verbatim: "Chuyển sang Chế độ máy con…")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                }
            }
        }
        .alert(Text(verbatim: NodeModeText.toNodeTitle), isPresented: $confirmNodeMode) {
            Button(role: .cancel) {
            } label: {
                Text(verbatim: "Huỷ")
            }
            Button {
                environment.settings.value.appMode = .node
                environment.settings.value.appModeChosen = true
                AppRelaunch.relaunch()
            } label: {
                Text(verbatim: "Thoát và mở lại")
            }
        } message: {
            Text(verbatim: NodeModeText.toNodeBody)
        }
        .alert(
            Text(verbatim: "Đổi tên máy con"),
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
            presenting: renaming
        ) { row in
            TextField(text: $newName) { Text(verbatim: "Tên máy con") }
            Button(role: .cancel) {
                renaming = nil
            } label: {
                Text(verbatim: "Huỷ")
            }
            Button {
                bridge.rename(row.id, to: newName)
                renaming = nil
            } label: {
                Text(verbatim: "Đổi tên")
            }
        } message: { row in
            Text(verbatim: "Tên mới chỉ đổi ở máy chủ này, thay cho “\(row.name)”.")
        }
        .alert(
            Text(verbatim: "Gỡ “\(removing?.name ?? "")”?"),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { row in
            Button("Huỷ", role: .cancel) { removing = nil }
            Button("Gỡ máy con", role: .destructive) {
                bridge.revoke(row.id)
                removing = nil
            }
        } message: { row in
            Text(verbatim: removeMessage(row))
        }
        .onAppear { bridge.loadStoredForDisplay() }
    }

    // MARK: - Máy chủ

    private var enabledBinding: Binding<Bool> {
        Binding(get: { enabled }, set: { bridge.setEnabled($0, environment: environment) })
    }

    private var wholeLibraryBinding: Binding<Bool> {
        Binding(
            get: { environment.settings.value.nodeHost.copyWholeLibrary },
            set: { bridge.setCopyWholeLibrary($0, environment: environment) })
    }

    private var hostStatus: LocalWebServer.Status { environment.webHost.status }

    private var addressText: String? {
        guard enabled, bridge.isRunning, case .listening(let port) = hostStatus,
            let host = JoinInfo.bestAddress(LocalAddresses.current())
        else {
            return nil
        }
        return "\(host):\(port)"
    }

    private var statusLabel: some View {
        let look = statusLook
        return HStack(spacing: 6) {
            Lamp(style: look.style)
            Text(verbatim: look.text).font(Typography.caption).foregroundStyle(look.tint)
        }
        .fixedSize()
    }

    private var statusLook: (style: Lamp.Style, text: String, tint: Color) {
        guard enabled else { return (.off, "Đang tắt", Palette.text2) }
        switch hostStatus {
        case .listening:
            if bridge.isRunning {
                return (.steady(Palette.ok), "Đang mở", Palette.text2)
            }
            return (.idle, "Đang mở…", Palette.text2)
        case .failed:
            return (.steady(Palette.late), "Không mở được", Palette.late)
        case .stopped:
            return (.idle, "Đang mở…", Palette.text2)
        }
    }

    private var notice: String? {
        if case .failed(let reason) = hostStatus {
            return "Không mở được cổng cho máy con: \(reason) Trình chiếu trên máy này vẫn chạy bình thường."
        }
        if bridge.archiveUnreadable {
            return "Không đọc được danh sách máy con đã ghép; các máy cần ghép lại."
        }
        return nil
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

    // MARK: - Máy con đã ghép

    private var listMeta: String {
        bridge.rows.isEmpty ? "tối đa \(NodeHub.maxNodes) máy" : NodeHostText.listMeta(rows: bridge.rows)
    }

    @ViewBuilder private var nodeList: some View {
        let rows = bridge.rows
        if rows.isEmpty {
            emptyState
        } else {
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    NodeBlock(
                        row: row, open: !folded.contains(row.id), interactive: bridge.isRunning,
                        toggle: {
                            if folded.contains(row.id) { folded.remove(row.id) } else { folded.insert(row.id) }
                        },
                        setRole: { display, target in bridge.setRole(target, node: row.id, display: display) },
                        testPatternOn: { display in bridge.isTestPatternOn(node: row.id, display: display) },
                        toggleTestPattern: { display in bridge.toggleTestPattern(node: row.id, display: display) },
                        rename: {
                            newName = row.name
                            renaming = row
                        },
                        remove: { removing = row })
                }
                HStack(spacing: 8) {
                    Image(systemName: "display.2").font(.system(size: 11)).foregroundStyle(Palette.text3)
                    Text(
                        verbatim:
                            "Ghép thêm máy: mở Hệ thống trên máy Mac kia, chọn Chế độ máy con. Yêu cầu ghép hiện ở đầu "
                            + "trang này."
                    )
                    .font(Typography.caption).foregroundStyle(Palette.text3)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "Chưa có máy con nào").font(Typography.bodyStrong).foregroundStyle(Palette.text)
            Text(
                verbatim:
                    "Máy con là một máy Mac khác trong cùng mạng, chiếu lại Đầu ra chính, Cửa sổ phát hoặc Màn hình "
                    + "nhắc ra màn cắm vào nó: tivi ở sảnh, máy chiếu phòng phụ, màn nhắc cuối hội trường."
            )
            .font(Typography.body).foregroundStyle(Palette.text2)
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                step(
                    1, "Mở Hệ thống trên máy Mac kia",
                    "Cùng bản \(NodeBridge.appVersion), cùng mạng nội bộ với máy này")
                step(
                    2, "Chọn Chế độ máy con",
                    "Ở màn chào, hoặc Cài đặt › Máy con trên máy đó. Mã 6 số hiện lên màn của nó")
                step(3, "Gõ mã ở đây", "Yêu cầu ghép hiện ngay ở đầu trang này")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func step(_ number: Int, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: "\(number)").font(Typography.number).foregroundStyle(Palette.text3)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(Typography.body.weight(.medium)).foregroundStyle(Palette.text)
                Text(verbatim: detail).font(Typography.caption).foregroundStyle(Palette.text3)
            }
        }
    }

    private func removeMessage(_ row: NodeRow) -> String {
        (row.lamp == .lost ? "" : "Máy con này đang nối. ")
            + "Gỡ thì nó thôi nhận cảnh ngay, màn của nó giữ hình cuối; muốn dùng lại phải ghép lại bằng mã mới."
    }
}

/// Một máy con: dòng đầu (đèn, tên, vai, độ lệch, bản, lần cuối thấy, Gỡ) và phần mở (lời báo, màn, media, phông).
private struct NodeBlock: View {
    let row: NodeRow
    let open: Bool
    let interactive: Bool
    let toggle: () -> Void
    let setRole: (String, OutputTarget?) -> Void
    let testPatternOn: (String) -> Bool
    let toggleTestPattern: (String) -> Void
    let rename: () -> Void
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head
            if open {
                VStack(alignment: .leading, spacing: 10) {
                    if let alert = row.alert {
                        alertView(alert)
                    }
                    if !row.displays.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(row.displays) { display in
                                displayRow(display)
                            }
                        }
                    }
                    facts
                }
                .padding(.leading, 44).padding(.trailing, 16).padding(.bottom, 12)
            }
        }
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var lampStyle: Lamp.Style {
        switch row.lamp {
        case .ok: .steady(Palette.ok)
        case .late: .steady(Palette.late)
        case .lost: .steady(Palette.danger)
        }
    }

    private func color(_ tone: NodeRow.Tone) -> Color {
        switch tone {
        case .normal: Palette.text2
        case .late: Palette.late
        case .danger: Palette.danger
        }
    }

    private var head: some View {
        HStack(spacing: 12) {
            Button(action: toggle) {
                Image(systemName: open ? "chevron.down" : "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.text3)
                    .frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "\(open ? "Thu gọn" : "Mở") \(row.name)"))
            Lamp(style: lampStyle)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(verbatim: row.name)
                        .font(Typography.body.weight(.medium)).foregroundStyle(Palette.text)
                        .lineLimit(1).truncationMode(.tail)
                        .help(Text(verbatim: row.name))
                    if interactive {
                        Button(action: rename) {
                            Image(systemName: "pencil")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Palette.text3)
                                .frame(width: 18, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(Text(verbatim: "Đổi tên"))
                        .accessibilityLabel(Text(verbatim: "Đổi tên \(row.name)"))
                    }
                }
                Text(verbatim: row.rolesText)
                    .font(Typography.caption).foregroundStyle(Palette.text3)
                    .lineLimit(1).truncationMode(.tail)
                    .help(Text(verbatim: row.rolesText))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: row.clockText)
                .font(Typography.caption).foregroundStyle(row.clockLate ? Palette.late : Palette.text2)
                .help(Text(verbatim: "Độ lệch đồng hồ so với máy chủ"))
            Text(verbatim: row.versionText)
                .font(Typography.caption).foregroundStyle(row.versionLate ? Palette.late : Palette.text2)
                .help(Text(verbatim: "Phiên bản Hệ thống trên máy con"))
            Text(verbatim: row.seenText)
                .font(Typography.caption).foregroundStyle(color(row.seenTone))
                .lineLimit(1)
                .frame(width: 150, alignment: .leading)
            Button("Gỡ", action: remove)
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(!interactive)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
    }

    private func alertParts(_ alert: NodeRow.Alert) -> (lead: String, text: String, tint: Color) {
        switch alert {
        case .lost(let lead, let text): return (lead, text, Palette.danger)
        case .version(let lead, let text): return (lead, text, Palette.late)
        }
    }

    private func alertView(_ alert: NodeRow.Alert) -> some View {
        let parts = alertParts(alert)
        let lead = parts.lead
        let text = parts.text
        let tint = parts.tint
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(tint).accessibilityHidden(true)
            (Text(verbatim: lead + " ").bold() + Text(verbatim: text))
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(tint, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private func displayRow(_ display: NodeRow.Display) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "display").foregroundStyle(Palette.text3).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: display.name).font(Typography.body).foregroundStyle(Palette.text)
                    .lineLimit(1).truncationMode(.tail).help(Text(verbatim: display.name))
                Text(verbatim: display.detail).font(Typography.caption).foregroundStyle(Palette.text3)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: display.size)
                .font(display.size.contains("×") ? Typography.number : Typography.caption)
                .foregroundStyle(Palette.text2)
                .frame(width: 110, alignment: .trailing)
            SegmentedChoice<OutputTarget?>(
                options: NodeHostText.roleChoices.map { .init(value: $0, title: NodeHostText.roleName($0)) },
                selection: Binding(get: { display.target }, set: { setRole(display.id, $0) }),
                accessibilityTitle: Text(verbatim: "\(row.name) · \(display.name) chiếu gì")
            )
            .frame(height: 24)
            .disabled(!interactive)
            // TM.7: ảnh thử trên đúng màn đó của máy con; tự tắt sau 30 giây.
            let patternOn = testPatternOn(display.id)
            Button {
                toggleTestPattern(display.id)
            } label: {
                Text(verbatim: "Ảnh thử")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .disabled(!interactive || display.gone || row.lamp == .lost || display.target == nil)
            .help(Text(verbatim: "Hiện ảnh thử trên màn này, bấm lần nữa để tắt"))
            .accessibilityValue(Text(verbatim: patternOn ? "Đang hiện" : "Đang tắt"))
        }
        .padding(.vertical, 6)
        .opacity(display.gone || display.held ? 0.6 : 1)
    }

    private var facts: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                label("Media")
                fact(row.media)
            }
            GridRow {
                label("Phông")
                fact(row.fonts)
            }
            if let inputs = row.inputs {
                GridRow {
                    label("Nguồn vào")
                    fact(inputs)
                }
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(verbatim: text).font(Typography.caption).foregroundStyle(Palette.text3)
            .gridColumnAlignment(.leading)
    }

    @ViewBuilder private func fact(_ fact: NodeRow.Fact) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            switch fact.kind {
            case .ok:
                Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.ok).accessibilityHidden(true)
            case .warn:
                Image(systemName: "exclamationmark.triangle").font(.system(size: 10))
                    .foregroundStyle(Palette.late).accessibilityHidden(true)
            case .progress:
                ProgressView(value: fact.fraction ?? 0)
                    .progressViewStyle(.linear)
                    .frame(width: 80)
                    .tint(Palette.accent)
            case .none:
                EmptyView()
            }
            Group {
                if fact.lead.isEmpty {
                    Text(verbatim: fact.text)
                } else {
                    Text(verbatim: fact.lead + " ").bold() + Text(verbatim: fact.text)
                }
            }
            .font(Typography.caption)
            .foregroundStyle(fact.kind == .none ? Palette.text3 : Palette.text2)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Một yêu cầu ghép: tên, bản, thời gian còn, ô mã 6 số, Từ chối, Ghép. Gõ đủ 6 số là ghép luôn.
private struct NodePairRequestView: View {
    @Environment(AppEnvironment.self) private var environment
    let request: NodePairingRequestInfo
    @State private var code = ""
    @FocusState private var focused: Bool

    private var bridge: NodeBridge { environment.nodes }
    private var note: NodeBridge.ApprovalNote? { bridge.approvalNotes[request.requestID] }

    var body: some View {
        SettingsGroup {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: "display.2").font(.system(size: 18)).foregroundStyle(Palette.text2)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: request.name).font(Typography.bodyStrong).foregroundStyle(Palette.text)
                            .lineLimit(1).truncationMode(.tail)
                        Text(verbatim: NodeHostText.pairingDetail(request))
                            .font(Typography.caption).foregroundStyle(Palette.text3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(verbatim: "còn \(NodeHostText.countdown(request.secondsLeft))")
                            .font(Typography.caption).foregroundStyle(Palette.text2)
                        ProgressView(
                            value: Double(max(request.secondsLeft, 0)),
                            total: NodeRegistry.Limits().requestLifetime
                        )
                        .progressViewStyle(.linear)
                        .frame(width: 80)
                    }
                }
                HStack(alignment: .bottom, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: "Mã 6 số").font(Typography.caption).foregroundStyle(Palette.text3)
                        TextField(text: codeBinding) { Text(verbatim: "Mã 6 số") }
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 22, weight: .semibold, design: .monospaced))
                            .frame(width: 160)
                            .focused($focused)
                            .onSubmit(submit)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6).strokeBorder(
                                    note?.isError == true ? Palette.danger : Color.clear, lineWidth: 1))
                        if let note, note.isError {
                            Label {
                                Text(verbatim: note.text)
                            } icon: {
                                Image(systemName: "exclamationmark.triangle")
                            }
                            .font(Typography.caption).foregroundStyle(Palette.danger)
                            .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text(verbatim: "Gõ mã đang hiện trên màn của máy con. Gõ đủ 6 số là ghép luôn.")
                                .font(Typography.caption).foregroundStyle(Palette.text3)
                        }
                    }
                    Spacer(minLength: 0)
                    Button("Từ chối") { bridge.deny(request.requestID) }
                        .buttonStyle(ControlButtonStyle())
                    Button("Ghép", action: submit)
                        .buttonStyle(ControlButtonStyle(kind: .primary))
                        .disabled(!NodeRegistry.isSixDigits(code))
                }
            }
            .padding(16)
        }
        .onAppear { focused = true }
    }

    private var codeBinding: Binding<String> {
        Binding(
            get: { code },
            set: { value in
                let digits = String(value.filter { ("0"..."9").contains($0) }.prefix(6))
                code = digits
                if NodeRegistry.isSixDigits(digits) {
                    submit()
                }
            })
    }

    private func submit() {
        guard NodeRegistry.isSixDigits(code) else { return }
        let typed = code
        code = ""
        bridge.approve(request.requestID, code: typed)
    }
}
