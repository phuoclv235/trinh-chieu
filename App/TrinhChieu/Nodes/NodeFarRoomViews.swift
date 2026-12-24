import AppKit
import CoreModel
import LibraryStore
import NodeSync
import SwiftUI

/// Dòng "Trang chờ" trên thẻ máy con đường xa (TM.18, mẫu `settings-remote-watch`, `settings-remote-lost`): ảnh nhỏ, chờ
/// bao lâu, chọn ảnh khác. Chưa chọn thì phòng phụ dùng ảnh cấp sẵn, máy con tự vẽ.
struct NodeHoldingControl: View {
    let name: String
    let holding: NodeRow.Holding
    let isShowing: Bool
    let interactive: Bool
    let onChange: (NodeHoldingPage) -> Void
    @State private var picking = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            NodeHoldingThumbnail(holding: holding)
            if isShowing {
                showingText
            } else {
                Text(verbatim: NodeHostText.holdingBefore)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text2)
                    .fixedSize()
                secondsPicker
            }
            pickButton
            if holding.page.mediaID != nil {
                Button {
                    onChange(NodeHoldingPage(afterSeconds: holding.page.afterSeconds))
                } label: {
                    Text(verbatim: NodeHostText.holdingBuiltIn)
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(!interactive)
            }
        }
        .sheet(isPresented: $picking) {
            LookImagePickerSheet(
                title: UIText.s("Chọn ảnh Trang chờ cho %@", "\(name)"), initialTab: .background,
                note: "Máy con chép sẵn ảnh này. Ảnh thiếu hay hỏng thì hiện ảnh cấp sẵn."
            ) { info in
                // Đang "Không bao giờ" mà chọn ảnh là muốn hiện: về 30 giây.
                let seconds = holding.page.afterSeconds
                onChange(
                    NodeHoldingPage(
                        mediaID: info.id, afterSeconds: seconds > 0 ? seconds : NodeHoldingPage.defaultAfterSeconds))
            }
        }
    }

    private var showingText: some View {
        (Text(verbatim: NodeHostText.holdingShowing[0]).fontWeight(.semibold).foregroundColor(Palette.text)
            + Text(verbatim: NodeHostText.holdingShowing[1]))
            .font(Typography.caption)
            .foregroundStyle(Palette.text2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var secondsPicker: some View {
        Picker(
            selection: Binding(
                get: { holding.page.afterSeconds },
                set: { onChange(NodeHoldingPage(mediaID: holding.page.mediaID, afterSeconds: $0)) })
        ) {
            ForEach(NodeHostText.holdingChoices(including: holding.page.afterSeconds), id: \.self) { seconds in
                Text(verbatim: NodeHostText.holdingChoice(seconds)).tag(seconds)
            }
        } label: {
            Text(verbatim: NodeHostText.holdingLabel)
        }
        .labelsHidden()
        .controlSize(.small)
        .frame(width: 128)
        .disabled(!interactive)
        .accessibilityLabel(Text(verbatim: NodeHostText.holdingLabel))
    }

    private var pickButton: some View {
        Button {
            picking = true
        } label: {
            Text(verbatim: NodeHostText.holdingPick)
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .disabled(!interactive)
        .accessibilityLabel(Text(verbatim: UIText.s("Chọn ảnh Trang chờ cho %@", "\(name)")))
    }
}

/// Ảnh nhỏ của Trang chờ: tệp đã chọn, hay ảnh cấp sẵn (nền tối, một dòng chữ).
private struct NodeHoldingThumbnail: View {
    let holding: NodeRow.Holding
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        ZStack {
            if let mediaID = holding.page.mediaID, let info = environment.library?.media[mediaID] {
                MediaThumbnailView(info: info, isMissing: environment.content?.mediaURL(mediaID) == nil)
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0x1D / 255, green: 0x27 / 255, blue: 0x33 / 255),
                        Color(red: 0x0E / 255, green: 0x14 / 255, blue: 0x1B / 255),
                    ], startPoint: .topLeading, endPoint: .bottomTrailing)
                Text(verbatim: NodeHostText.holdingThumbnail)
                    .font(.system(size: 6, weight: .semibold))
                    .foregroundStyle(Palette.text2)
            }
        }
        .frame(width: 64, height: 36)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Palette.lineStrong))
        .help(Text(verbatim: help))
        .accessibilityHidden(true)
    }

    private var help: String {
        if holding.isMissing {
            return String(localized: "Ảnh đã chọn không còn trong thư viện; phòng phụ hiện ảnh cấp sẵn")
        }
        return holding.mediaName ?? String(localized: "Ảnh cấp sẵn: ") + NodeHoldingPage.builtInText
    }
}

/// Danh sách việc kèm giờ: "Gần đây" trên thẻ và khối "Nhật ký phòng phụ".
struct NodeJournalLines: View {
    let lines: [NodeJournalLine]

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(lines) { line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: line.time)
                        .monospacedDigit()
                        .foregroundStyle(Palette.text3)
                        .frame(width: 54, alignment: .leading)
                    Self.text(line)
                        .foregroundStyle(Palette.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(Typography.caption)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private static func text(_ line: NodeJournalLine) -> Text {
        var result = Text(verbatim: "")
        for part in line.parts {
            let piece = Text(verbatim: part.text)
            result = result + (part.isStrong ? piece.fontWeight(.semibold).foregroundColor(Palette.text) : piece)
        }
        return result
    }
}

/// Dòng "Gần đây" trên thẻ: tối đa 5 việc mới nhất, nút mở nhật ký cả buổi.
struct NodeRecentEvents: View {
    let lines: [NodeJournalLine]
    let openJournal: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if lines.isEmpty {
                Text(verbatim: NodeHostText.recentEmpty)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
            } else {
                NodeJournalLines(lines: lines)
            }
            Button(action: openJournal) {
                Text(verbatim: NodeHostText.journalOpen)
            }
            .buttonStyle(ControlButtonStyle(small: true))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Khối "Nhật ký phòng phụ" (mẫu `settings-remote-journal`): chọn buổi, chép cả buổi, các dòng và tóm tắt. Nhật ký đã nằm
/// trong bộ nhớ (``NodeFarRoomMonitor`` đọc, ghi tệp ở nền); tệp hỏng thì khối này trống, không ảnh hưởng gì khác.
struct NodeJournalSection: View {
    /// Mốc cuộn tới khối này trên trang Cài đặt.
    static let anchor = "nhat-ky-phong-phu"
    @Environment(AppEnvironment.self) private var environment
    /// Buổi đang chọn theo giờ bắt đầu; `nil` là buổi mới nhất.
    @State private var chosen: Date?
    /// Quá chừng này dòng thì danh sách cuộn riêng.
    private static let tallCount = 16

    private var services: [NodeServiceJournal] {
        Array(environment.nodes.farRoomJournal.services.reversed())
    }

    private var names: [NodeID: String] {
        Dictionary(environment.nodes.rows.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    var body: some View {
        let all = services
        let service = all.first { $0.startedAt == chosen } ?? all.first
        SectionHeader(title: "Nhật ký phòng phụ", systemImage: "list.bullet.rectangle") {
            Text(verbatim: NodeHostText.journalMeta)
        }
        SettingsGroup {
            if let service {
                serviceRow(all, service: service)
                lineList(service.lines(names: names))
            } else {
                Text(verbatim: NodeHostText.journalEmpty)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }
        }
        .id(Self.anchor)
    }

    private func serviceRow(_ items: [NodeServiceJournal], service: NodeServiceJournal) -> some View {
        SettingsRow(title: "Buổi nhóm", detail: NodeHostText.journalServiceHint) {
            Picker(selection: Binding(get: { service.startedAt }, set: { chosen = $0 })) {
                ForEach(items, id: \.startedAt) { item in
                    Text(verbatim: item.title()).tag(item.startedAt)
                }
            } label: {
                Text(verbatim: NodeHostText.journalServiceLabel)
            }
            .labelsHidden()
            .fixedSize()
            .accessibilityLabel(Text(verbatim: NodeHostText.journalServiceLabel))
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(service.text(names: names), forType: .string)
            } label: {
                Text(verbatim: NodeHostText.journalCopy)
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .help(Text("Chép cả buổi thành chữ để gửi đi"))
        }
    }

    @ViewBuilder private func lineList(_ lines: [NodeJournalLine]) -> some View {
        let list = NodeJournalLines(lines: lines)
            .textSelection(.enabled)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        if lines.count > Self.tallCount {
            ScrollView { list }.frame(height: 320)
        } else {
            list
        }
    }
}

/// Nút "Xem hướng dẫn dự phòng" trong hộp mất liên lạc: các bước rút gọn ngay tại chỗ.
struct NodeBackupGuideButton: View {
    @State private var isOpen = false

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            Text(verbatim: NodeHostText.backupGuideButton)
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: NodeHostText.backupGuideTitle)
                    .font(Typography.bodyStrong)
                    .foregroundStyle(Palette.text)
                ForEach(Array(NodeHostText.backupGuideSteps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(verbatim: "\(index + 1)").font(Typography.number).foregroundStyle(Palette.text3)
                        Text(verbatim: step)
                            .font(Typography.body)
                            .foregroundStyle(Palette.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(16)
            .frame(width: 380, alignment: .leading)
            .background(Palette.bgPanel)
        }
    }
}
