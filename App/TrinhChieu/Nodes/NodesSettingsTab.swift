import CoreModel
import LocalWeb
import NodeSync
import SwiftUI

/// Cài đặt › Máy con (TM.5; mẫu `design/nodes.html`, Phuoc duyệt 2026-12-17): bật tắt Máy chủ, yêu cầu ghép kèm ô mã
/// 6 số, máy con đã ghép (vai từng màn, độ lệch, bản, media, phông, gỡ), chép cả thư viện. Mọi việc mạng chạy ở
/// ``NodeBridge``; thẻ này chỉ hiển thị và gọi lệnh. Mã thiết bị không bao giờ hiện ở đây.
struct NodesSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow
    @State private var removing: NodeRow?
    @State private var folded: Set<NodeID> = []
    @State private var renaming: NodeRow?
    @State private var newName = ""
    @State private var confirmNodeMode = false
    /// Khối "Nhật ký phòng phụ" (TM.18) hiện sau lần bấm đầu; mỗi lần bấm thì cuộn tới nó.
    @State private var journalRequest = 0

    private var bridge: NodeBridge { environment.nodes }
    private var enabled: Bool { environment.settings.value.nodeHost.enabled }

    var body: some View {
        ScrollViewReader { proxy in
            page
                .onChange(of: journalRequest) {
                    // Khối vừa thêm cần một nhịp để có chỗ trên trang.
                    Task {
                        try? await Task.sleep(for: .milliseconds(80))
                        withAnimation { proxy.scrollTo(NodeJournalSection.anchor, anchor: .center) }
                    }
                }
        }
    }

    private var page: some View {
        SettingsPage {
            if enabled, let notice {
                noticeBanner(notice)
            }
            SectionHeader(
                title: "Máy chủ", systemImage: "server.rack",
                detail: "Máy này gửi Cảnh cho các máy con trong mạng nội bộ.")
            SettingsGroup {
                SettingsRow(
                    title: "Cho máy con nối vào",
                    detail:
                        String(
                            localized: """
                                Máy Mac khác trong cùng mạng nội bộ chạy Hệ thống ở Chế độ máy con, nhận cảnh từ máy \
                                này và \
                                tự dựng hình ra màn của nó
                                """)
                ) {
                    Toggle(isOn: enabledBinding) { Text("Cho máy con nối vào") }
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                SettingsRow(
                    title: "Máy này là Máy chủ",
                    detail: UIText.s("%@ · chỉ nhận máy trong cùng mạng nội bộ", "\(bridge.masterName)")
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
                NodeRemoteAccessRow()
                    .disabled(!enabled)
                    .opacity(enabled ? 1 : 0.5)
            }
            if enabled, !bridge.pending.isEmpty {
                SectionHeader(title: "Máy muốn ghép", systemImage: "plus.circle") {
                    Text("yêu cầu tự huỷ sau 5 phút")
                }
                ForEach(bridge.pending) { request in
                    NodePairRequestView(request: request)
                }
            }
            NodeProgramAudioSection()
            SectionHeader(
                title: "Máy con đã ghép", systemImage: "desktopcomputer",
                detail: "Máy mất liên lạc tự nối lại khi có mạng."
            ) { Text(verbatim: listMeta) }
            SettingsGroup {
                nodeList
            }
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.5)
            if journalRequest > 0 {
                NodeJournalSection()
            }
            SectionHeader(title: "Khi có máy con", systemImage: "gearshape")
            SettingsGroup {
                SettingsRow(
                    title: "Chép cả thư viện media sang máy con",
                    detail:
                        String(
                            localized: """
                                Tắt: chỉ chép media của chương trình đang mở, Bảng bấm nhanh và thứ đang lên màn. \
                                Khi LIVE \
                                bật, mỗi lúc chỉ chép một tệp, chậm lại để không tranh với buổi nhóm
                                """)
                ) {
                    Toggle(isOn: wholeLibraryBinding) { Text("Chép cả thư viện media sang máy con") }
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.5)
                // TM.7: gửi cho máy con qua sự kiện `config`.
                SettingsRow(
                    title: "Khi máy chủ thoát",
                    detail: String(localized: "Máy chủ sập hay rớt mạng thì máy con luôn giữ hình cuối")
                ) {
                    SegmentedChoice<Bool>(
                        options: [.init(value: false, title: "Giữ hình"), .init(value: true, title: "Về đen")],
                        selection: Binding(
                            get: { environment.settings.value.nodeHost.blackOnExit },
                            set: { bridge.setBlackOnExit($0, environment: environment) }),
                        accessibilityTitle: Text("Khi máy chủ thoát")
                    )
                    .frame(height: 24)
                }
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.5)
                SettingsRow(
                    title: "Tiếng cho máy con mới ghép",
                    detail: NodeHostText.newNodeAudioHint
                ) {
                    // TM.14m: chỉ cho máy ghép sau này; máy đã ghép chọn ở dòng "Tiếng" của nó.
                    SegmentedChoice<NodeAudioSource>(
                        options: NodeAudioSource.allCases.map {
                            SegmentedChoice<NodeAudioSource>.Option(
                                value: $0, title: NodeHostText.audioSourceShort($0))
                        },
                        selection: Binding(
                            get: { environment.settings.value.nodeHost.audioSource },
                            set: { bridge.setAudioSource($0, environment: environment) }),
                        accessibilityTitle: Text(verbatim: NodeHostText.newNodeAudioField)
                    )
                    .frame(height: 24)
                }
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.5)
                // TM.9: chuyển tiếp Nguồn vào (mẫu `settings-inputs`); mặc định Bật.
                SettingsRow(
                    title: "Zoom và camera trên máy con",
                    detail: NodeHostText.relayInputsHint
                ) {
                    SegmentedChoice<Bool>(
                        options: [.init(value: false, title: "Tắt"), .init(value: true, title: "Bật")],
                        selection: Binding(
                            get: { environment.settings.value.nodeHost.relayInputs },
                            set: { bridge.setRelayInputs($0, environment: environment) }),
                        accessibilityTitle: Text(verbatim: NodeHostText.relayInputsField)
                    )
                    .frame(height: 24)
                }
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.5)
                if enabled, environment.settings.value.nodeHost.relayInputs,
                    let notice = NodeHostText.inputBudgetNotice(held: bridge.heldInputNames)
                {
                    inputBudgetNotice(lead: notice.lead, text: notice.text)
                }
                // TM.7b: "Đổi đồng khung" (mẫu `settings-sync`), công tắc chung, mặc định Tắt.
                SettingsRow(
                    title: "Đổi đồng khung",
                    detail: NodeHostText.frameSyncHint
                ) {
                    SegmentedChoice<Bool>(
                        options: [.init(value: false, title: "Tắt"), .init(value: true, title: "Bật")],
                        selection: Binding(
                            get: { environment.settings.value.nodeHost.frameSync },
                            set: { bridge.setFrameSync($0, environment: environment) }),
                        accessibilityTitle: Text(verbatim: NodeHostText.frameSyncField)
                    )
                    .frame(height: 24)
                }
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.5)
                // TM.6: đổi máy này thành máy con (mở lại ứng dụng).
                SettingsRow(
                    title: "Chế độ của máy này",
                    detail: String(localized: "Đang dùng đầy đủ. Máy con không soạn, không điều khiển buổi nhóm"),
                    showsDivider: false
                ) {
                    Button {
                        confirmNodeMode = true
                    } label: {
                        Text("Chuyển sang Chế độ máy con…")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                }
            }
        }
        .alert(Text(verbatim: NodeModeText.toNodeTitle), isPresented: $confirmNodeMode) {
            Button(role: .cancel) {
            } label: {
                Text("Huỷ")
            }
            Button {
                environment.settings.value.appMode = .node
                environment.settings.value.appModeChosen = true
                AppRelaunch.relaunch()
            } label: {
                Text("Thoát và mở lại")
            }
        } message: {
            Text(verbatim: NodeModeText.toNodeBody)
        }
        .alert(
            Text("Đổi tên máy con"),
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
            presenting: renaming
        ) { row in
            TextField(text: $newName) { Text("Tên máy con") }
            Button(role: .cancel) {
                renaming = nil
            } label: {
                Text("Huỷ")
            }
            Button {
                bridge.rename(row.id, to: newName)
                renaming = nil
            } label: {
                Text("Đổi tên")
            }
        } message: { row in
            Text(verbatim: UIText.s("Tên mới chỉ đổi ở máy chủ này, thay cho “%@”.", "\(row.name)"))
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
        .onAppear {
            bridge.loadStoredForDisplay(environment)
            bridge.thumbnailsWanted = true
        }
        .onDisappear { bridge.thumbnailsWanted = false }
    }

    // MARK: - Cảnh đầu ra riêng (TM.8)

    /// Danh sách Cảnh, Cảnh của máy chủ, trần kênh riêng, ảnh nhỏ cho ô màn của máy con.
    /// Dòng cảnh báo quá 4 nguồn trong nhóm "Khi có máy con" (mẫu `settings-inputs-over`).
    private func inputBudgetNotice(lead: String, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 11)).foregroundStyle(Palette.late)
                .accessibilityHidden(true)
            (Text(verbatim: lead + " ").bold() + Text(verbatim: text))
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(Palette.late.opacity(0.08))
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private var lookContext: NodeLookContext {
        NodeLookContext(
            looks: { target in
                environment.availableLooks(for: target).map {
                    NodeLookContext.Item(id: $0.id, name: $0.name, aspect: NodeHostText.aspect($0.canvasSize))
                }
            },
            hostLook: { target in
                let id = environment.currentLookID(for: target)
                return environment.availableLooks(for: target, includingRemoved: true).first { $0.id == id }?.name
            },
            knownName: { bridge.knownLookName($0) },
            usage: NodeHostText.lookUsage(used: bridge.usedPrivateChannels.count),
            canUse: { bridge.canUse($0) },
            thumbnail: { bridge.thumbnails[$0] },
            edit: { look in
                if let look {
                    UserDefaults.standard.set(look.uuidString, forKey: OutputLookEditorWindow.selectionKey)
                }
                openWindow(id: OutputLookEditorWindow.windowID)
            })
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
        guard enabled else { return (.off, String(localized: "Đang tắt"), Palette.text2) }
        switch hostStatus {
        case .listening:
            if bridge.isRunning {
                return (.steady(Palette.ok), String(localized: "Đang mở"), Palette.text2)
            }
            return (.idle, String(localized: "Đang mở…"), Palette.text2)
        case .failed:
            return (.steady(Palette.late), String(localized: "Không mở được"), Palette.late)
        case .stopped:
            return (.idle, String(localized: "Đang mở…"), Palette.text2)
        }
    }

    private var notice: String? {
        if case .failed(let reason) = hostStatus {
            return UIText.s(
                "Không mở được cổng cho máy con: %@ Trình chiếu trên máy này vẫn chạy bình thường.", "\(reason)")
        }
        if bridge.archiveUnavailable {
            return String(
                localized:
                    "Chưa đọc được danh sách máy con đã ghép (Keychain chưa trả lời, có thể macOS đang hỏi quyền). Hệ thống đang đọc lại; các máy con chờ nối lại, không cần ghép lại."
            )
        }
        if bridge.archiveUnreadable {
            return String(localized: "Không đọc được danh sách máy con đã ghép; các máy cần ghép lại.")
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
        bridge.rows.isEmpty
            ? UIText.s("tối đa %@ máy", "\(NodeHub.maxNodes)") : NodeHostText.listMeta(rows: bridge.rows)
    }

    @ViewBuilder private var nodeList: some View {
        let rows = bridge.rows
        if rows.isEmpty {
            emptyState
        } else {
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    NodeBlock(
                        row: row, isStandby: environment.settings.value.nodeHost.standby.node == row.id,
                        standbyAlerts: bridge.standby.facts.map { StandbyText.cardAlert($0) != nil } ?? false,
                        open: !folded.contains(row.id), interactive: bridge.isRunning,
                        toggle: {
                            if folded.contains(row.id) { folded.remove(row.id) } else { folded.insert(row.id) }
                        },
                        setRole: { display, target in bridge.setRole(target, node: row.id, display: display) },
                        setLook: { display, target, look in
                            bridge.setLook(look, target: target, node: row.id, display: display)
                        },
                        looks: lookContext,
                        testPatternOn: { display in bridge.isTestPatternOn(node: row.id, display: display) },
                        toggleTestPattern: { display in bridge.toggleTestPattern(node: row.id, display: display) },
                        setAudio: { bridge.setAudioSource($0, node: row.id, environment: environment) },
                        setPlayout: { bridge.setPlayout($0, node: row.id, environment: environment) },
                        setHolding: { bridge.setHolding($0, node: row.id, environment: environment) },
                        holdingForced: bridge.isHoldingForced,
                        setPictureRate: { bridge.setPictureRate($0, node: row.id, environment: environment) },
                        openJournal: { journalRequest += 1 },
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
                            String(
                                localized: """
                                    Ghép thêm máy: mở Hệ thống trên máy Mac kia, chọn Chế độ máy con. Yêu cầu ghép \
                                    hiện ở đầu \
                                    trang này.
                                    """)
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
            Text("Chưa có máy con nào").font(Typography.bodyStrong).foregroundStyle(Palette.text)
            Text(
                verbatim:
                    String(
                        localized: """
                            Máy con là một máy Mac khác trong cùng mạng, chiếu lại Đầu ra chính, Cửa sổ phát hoặc \
                            Màn hình \
                            nhắc ra màn cắm vào nó: tivi ở sảnh, máy chiếu phòng phụ, màn nhắc cuối hội trường.
                            """)
            )
            .font(Typography.body).foregroundStyle(Palette.text2)
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                step(
                    1, String(localized: "Mở Hệ thống trên máy Mac kia"),
                    UIText.s("Cùng bản %@, cùng mạng nội bộ với máy này", "\(NodeBridge.appVersion)"))
                step(
                    2, String(localized: "Chọn Chế độ máy con"),
                    String(localized: "Ở màn chào, hoặc Cài đặt › Máy con trên máy đó. Mã 6 số hiện lên màn của nó"))
                step(3, String(localized: "Gõ mã ở đây"), String(localized: "Yêu cầu ghép hiện ngay ở đầu trang này"))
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
            + String(
                localized:
                    "Gỡ thì nó thôi nhận cảnh ngay, màn của nó giữ hình cuối; muốn dùng lại phải ghép lại bằng mã mới.")
    }
}

/// Một máy con: dòng đầu (đèn, tên, vai, độ lệch, bản, lần cuối thấy, Gỡ) và phần mở (lời báo, màn, media, phông).
private struct NodeBlock: View {
    let row: NodeRow
    /// Đang là máy dự phòng (TM.11).
    let isStandby: Bool
    /// Khối máy dự phòng đã có dải báo riêng: không lặp dải của máy con.
    let standbyAlerts: Bool
    let open: Bool
    let interactive: Bool
    let toggle: () -> Void
    let setRole: (String, OutputTarget?) -> Void
    let setLook: (String, OutputTarget, UUID?) -> Void
    let looks: NodeLookContext
    let testPatternOn: (String) -> Bool
    let toggleTestPattern: (String) -> Void
    let setAudio: (NodeAudioSource) -> Void
    let setPlayout: (NodePlayoutSetting) -> Void
    let setHolding: (NodeHoldingPage) -> Void
    let holdingForced: Bool
    let setPictureRate: (NodeFarRateSetting) -> Void
    let openJournal: () -> Void
    let rename: () -> Void
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            head
            if open {
                VStack(alignment: .leading, spacing: 10) {
                    if let alert = row.alert, !(isStandby && standbyAlerts) {
                        alertView(alert)
                    }
                    StandbySection(node: row.id, name: row.name, interactive: interactive)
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
            .buttonStyle(.hoverPlain)
            .accessibilityLabel(Text(verbatim: "\(open ? "Thu gọn" : "Mở") \(row.name)"))
            Lamp(style: lampStyle)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(verbatim: row.name)
                        .font(Typography.body.weight(.medium)).foregroundStyle(Palette.text)
                        .lineLimit(1).truncationMode(.tail)
                        .help(Text(verbatim: row.name))
                    if row.isFar {
                        NodeFarLabel().padding(.leading, 4)
                    }
                    if isStandby { StandbyBadge() }
                    if interactive {
                        Button(action: rename) {
                            Image(systemName: "pencil")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Palette.text3)
                                .frame(width: 18, height: 18)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.hoverPlain)
                        .help(Text("Đổi tên"))
                        .accessibilityLabel(Text(verbatim: UIText.s("Đổi tên %@", "\(row.name)")))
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
                .help(Text("Độ lệch đồng hồ so với máy chủ"))
            Text(verbatim: row.versionText)
                .font(Typography.caption).foregroundStyle(row.versionLate ? Palette.late : Palette.text2)
                .help(Text("Phiên bản Hệ thống trên máy con"))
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
            if row.farRoom?.showsBackupGuide == true {
                NodeBackupGuideButton()
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(tint, lineWidth: 1))
        .accessibilityElement(children: row.farRoom?.showsBackupGuide == true ? .contain : .combine)
    }

    /// Một màn (mẫu `settings-look`): ảnh nhỏ vẽ đúng cảnh màn đó đang chiếu, tên và cỡ; hàng trên chọn vai và Ảnh thử,
    /// hàng dưới chọn Cảnh đầu ra và Sửa Cảnh…; Cảnh riêng đã bị xoá thì lời báo kèm Chọn Cảnh khác.
    private func displayRow(_ display: NodeRow.Display) -> some View {
        let off = display.target == nil
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                thumbnail(display)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: display.name).font(Typography.body).foregroundStyle(Palette.text)
                        .lineLimit(1).truncationMode(.tail).help(Text(verbatim: display.name))
                    Text(verbatim: "\(display.detail) · \(display.size)").font(Typography.caption)
                        .monospacedDigit()
                        .foregroundStyle(Palette.text3)
                        .lineLimit(1).truncationMode(.tail)
                        .help(Text(verbatim: "\(display.detail) · \(display.size)"))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .trailing, spacing: 6) {
                    HStack(spacing: 8) {
                        SegmentedChoice<OutputTarget?>(
                            options: NodeHostText.roleChoices.map {
                                .init(value: $0, title: NodeHostText.roleName($0))
                            },
                            selection: Binding(get: { display.target }, set: { setRole(display.id, $0) }),
                            accessibilityTitle: Text(
                                verbatim: UIText.s("%@ · %@ chiếu gì", "\(row.name)", "\(display.name)"))
                        )
                        .frame(height: 24)
                        .disabled(!interactive)
                        // TM.7: ảnh thử trên đúng màn đó của máy con; tự tắt sau 30 giây.
                        let patternOn = testPatternOn(display.id)
                        Button {
                            toggleTestPattern(display.id)
                        } label: {
                            Text("Ảnh thử")
                        }
                        .buttonStyle(ControlButtonStyle(small: true))
                        .disabled(!interactive || display.gone || row.lamp == .lost || off)
                        .help(Text("Hiện ảnh thử trên màn này, bấm lần nữa để tắt"))
                        .accessibilityValue(
                            Text(verbatim: patternOn ? String(localized: "Đang hiện") : String(localized: "Đang tắt")))
                    }
                    HStack(spacing: 8) {
                        Text(verbatim: NodeHostText.lookField).font(Typography.caption).foregroundStyle(Palette.text3)
                            .accessibilityHidden(true)
                        lookPicker(display)
                        Button {
                            looks.edit(display.look)
                        } label: {
                            Text("Sửa Cảnh…")
                        }
                        .buttonStyle(ControlButtonStyle(small: true))
                        .disabled(!interactive || off || display.look == nil || display.lookMissing)
                        .help(Text("Mở trình soạn Cảnh đầu ra"))
                    }
                }
            }
            if display.lookMissing, let target = display.target {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 11))
                        .foregroundStyle(Palette.late).accessibilityHidden(true)
                    Text(verbatim: NodeHostText.lookMissingNotice).font(Typography.caption)
                        .foregroundStyle(Palette.text2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Menu {
                        lookMenu(display, target: target)
                    } label: {
                        Text("Chọn Cảnh khác")
                            .font(Typography.control)
                            .foregroundStyle(Palette.text)
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
                            .overlay {
                                RoundedRectangle(cornerRadius: Metrics.radius)
                                    .strokeBorder(Palette.lineStrong, lineWidth: 1)
                            }
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.hoverPlain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(!interactive)
                }
                .padding(.top, 6)
                .overlay(alignment: .top) { Hairline() }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 8)
        .opacity(display.gone || display.held ? 0.6 : 1)
    }

    @ViewBuilder private func thumbnail(_ display: NodeRow.Display) -> some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        Group {
            if let channel = display.channel, let image = looks.thumbnail(channel) {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                    .background(Color.black)
            } else if display.target == nil {
                Text("Không dùng").font(Typography.small).foregroundStyle(Palette.text3)
            } else {
                Image(systemName: "display").font(.system(size: 16)).foregroundStyle(Palette.text3)
            }
        }
        .frame(width: 96, height: 54)
        .background(shape.fill(Palette.bgRaised))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Palette.line))
        .accessibilityHidden(true)
    }

    /// Ô chọn "Cảnh đầu ra" (mẫu `settings-look-menu`).
    private func lookPicker(_ display: NodeRow.Display) -> some View {
        let name = display.lookName ?? display.look.flatMap(looks.knownName)
        let label = NodeHostText.lookLabel(look: display.look, name: name, missing: display.lookMissing)
        let tip = NodeHostText.lookTip(look: display.look, name: name, missing: display.lookMissing)
        return Menu {
            if let target = display.target {
                lookMenu(display, target: target)
            }
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: display.target == nil ? NodeHostText.lookFollowHost : label)
                    .strikethrough(display.lookMissing)
                    .foregroundStyle(display.look == nil || display.target == nil ? Palette.text2 : Palette.text)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.text3)
            }
            .font(Typography.control)
            .padding(.horizontal, 8)
            .frame(width: 220, height: 24)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
            .overlay {
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(display.lookMissing ? Palette.late : Palette.lineStrong, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.hoverPlain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(!interactive || display.target == nil)
        .help(Text(verbatim: tip))
        .accessibilityLabel(Text(verbatim: UIText.s("Cảnh đầu ra của %@: %@", "\(display.name)", "\(label)")))
    }

    /// Các mục của danh sách Cảnh: Theo máy chủ (kèm Cảnh máy chủ đang dùng), Cảnh đã lưu (kèm tỉ lệ khung; Cảnh mới
    /// khoá khi đã đủ 4 Cảnh riêng), Tạo Cảnh mới…, chân "Đang dùng n / 4 Cảnh riêng trên mọi máy con".
    @ViewBuilder private func lookMenu(_ display: NodeRow.Display, target: OutputTarget) -> some View {
        let host = looks.hostLook(target).map { " · " + $0 } ?? ""
        Toggle(
            isOn: Binding(
                get: { display.look == nil },
                set: { if $0 { setLook(display.id, target, nil) } })
        ) {
            Text(verbatim: NodeHostText.lookFollowHost + host)
        }
        Divider()
        Section {
            ForEach(looks.looks(target)) { item in
                Toggle(
                    isOn: Binding(
                        get: { display.look == item.id && !display.lookMissing },
                        set: { if $0 { setLook(display.id, target, item.id) } })
                ) {
                    Text(verbatim: "\(item.name) · \(item.aspect)")
                }
                .disabled(!looks.canUse(NodeChannel(target: target, look: item.id)))
            }
        } header: {
            Text(verbatim: NodeHostText.lookSavedHeader)
        }
        Divider()
        Button {
            looks.edit(nil)
        } label: {
            Text("Tạo Cảnh mới…")
        }
        Divider()
        Text(verbatim: looks.usage)
    }

    private var facts: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
            // TM.18m: phòng phụ đang phát gì.
            if let playing = row.farRoom?.playing {
                GridRow {
                    label(NodeHostText.playingField)
                    fact(playing)
                }
            }
            // TM.14m: đường xa và tiếng đứng đầu.
            if let network = row.network {
                GridRow {
                    label(String(localized: "Mạng"))
                    fact(network)
                }
            }
            farPictureRows
            GridRow(alignment: .center) {
                label(String(localized: "Tiếng"))
                audioControl
            }
            if let farRoom = row.farRoom {
                GridRow(alignment: .center) {
                    label(NodeHostText.holdingField)
                    NodeHoldingControl(
                        name: row.name, holding: farRoom.holding, isShowing: farRoom.isHolding,
                        interactive: interactive && !holdingForced, onChange: setHolding)
                }
            }
            GridRow {
                label("Media")
                fact(row.media)
            }
            GridRow {
                label(String(localized: "Phông"))
                fact(row.fonts)
            }
            if let inputs = row.inputs {
                GridRow {
                    label(String(localized: "Nguồn vào"))
                    fact(inputs)
                }
            }
            // TM.12: camera cắm ở máy con (mẫu `settings-node-camera`).
            if let camera = row.camera {
                GridRow {
                    label("Camera")
                    fact(camera)
                }
            }
            if let farRoom = row.farRoom {
                GridRow {
                    label(NodeHostText.recentField)
                    NodeRecentEvents(lines: farRoom.recent, openJournal: openJournal)
                }
            }
        }
    }

    /// "Độ trễ phát" (TM.16) và "Hình gửi đi" (TM.17) của máy con đường xa.
    @ViewBuilder private var farPictureRows: some View {
        if let playout = row.playout {
            GridRow(alignment: .center) {
                label(String(localized: "Độ trễ phát"))
                NodePlayoutControl(name: row.name, playout: playout, onChange: setPlayout)
                    .disabled(!interactive)
            }
        }
        if let picture = row.picture {
            GridRow(alignment: .center) {
                label(NodeHostText.pictureField)
                NodePictureRateControl(name: row.name, picture: picture, onChange: setPictureRate)
                    .disabled(!interactive || NodeHostSettings.farRateTestCeiling != nil)
            }
        }
    }

    /// Dòng "Tiếng" (TM.15): ba lựa chọn riêng của máy này và đang ra sao.
    private var audioControl: some View {
        HStack(alignment: .center, spacing: 8) {
            SegmentedChoice<NodeAudioSource>(
                options: NodeAudioSource.allCases.map {
                    SegmentedChoice<NodeAudioSource>.Option(value: $0, title: NodeHostText.audioSourceShort($0))
                },
                selection: Binding(get: { row.audio.source }, set: { setAudio($0) }),
                accessibilityTitle: Text(verbatim: UIText.s("Tiếng của %@", "\(row.name)")),
                small: true
            )
            .disabled(!interactive)
            if let note = row.audio.note {
                Text(verbatim: note)
                    .font(Typography.caption)
                    .foregroundStyle(row.audio.isWaiting ? Palette.late : Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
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
            case .sending:
                // TM.12: camera máy con đang gửi về (chấm đỏ như dải "Đang gửi camera" ở máy con).
                Circle().fill(Palette.rec).frame(width: 7, height: 7).accessibilityHidden(true)
            case .idle:
                Image(systemName: "video").font(.system(size: 10))
                    .foregroundStyle(Palette.text3).accessibilityHidden(true)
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
            .foregroundStyle(fact.kind == .none || fact.kind == .idle ? Palette.text3 : Palette.text2)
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
                        Text(verbatim: UIText.s("còn %@", "\(NodeHostText.countdown(request.secondsLeft))"))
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
                        Text("Mã 6 số").font(Typography.caption).foregroundStyle(Palette.text3)
                        TextField(text: codeBinding) { Text("Mã 6 số") }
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
                            Text("Gõ mã đang hiện trên màn của máy con. Gõ đủ 6 số là ghép luôn.")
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

/// Những gì ô "Cảnh đầu ra" của một màn máy con cần từ môi trường (TM.8): danh sách Cảnh theo vai gốc, Cảnh máy chủ
/// đang dùng, tên đã biết của Cảnh vừa xoá, trần kênh riêng, ảnh nhỏ của kênh, mở trình soạn Cảnh.
struct NodeLookContext {
    struct Item: Identifiable {
        let id: UUID
        let name: String
        let aspect: String
    }

    let looks: (OutputTarget) -> [Item]
    let hostLook: (OutputTarget) -> String?
    let knownName: (UUID) -> String?
    let usage: String
    let canUse: (NodeChannel) -> Bool
    let thumbnail: (NodeChannel) -> CGImage?
    let edit: (UUID?) -> Void
}
