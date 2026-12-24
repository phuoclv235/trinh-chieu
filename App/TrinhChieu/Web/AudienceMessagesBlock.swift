import AudienceWeb
import CoreModel
import SwiftUI

/// Khối "Lời nhắn hội chúng" ngay dưới khối Phiên dịch ở dải màn hình màn Trực tiếp (TI.1 PR 4, mẫu M3
/// `design/audience-control.html`, Phuoc duyệt 2026-12-17). Chỉ hiện khi trang hội chúng bật và Cài đặt › Tương tác
/// bật "Nhận lời nhắn".
///
/// Không có nút "đưa lên LED": nan đề có thể riêng tư, người trực Chép rồi tự dán vào một trang. Lời nhắn mới chỉ tăng
/// số chờ và có vạch trái, không âm báo, không hộp bật lên (không làm phiền khi đang chiếu). Lời nhắn chỉ ở bộ nhớ.
struct AudienceMessagesBlock: View {
    @Environment(AppEnvironment.self) private var environment
    @AppStorage("live.audienceMessagesFolded") private var folded = false
    @State private var filter: AudienceMessage.Kind?
    @State private var selection: UUID?
    @State private var confirmMute: UUID?
    @State private var confirmClear = false

    var body: some View {
        let bridge = environment.audienceWeb
        if bridge.settings.enabled, bridge.settings.messagesEnabled {
            VStack(alignment: .leading, spacing: 8) {
                header(bridge)
                if !folded {
                    content(bridge)
                }
            }
            .confirmationDialog(
                Text("Chặn người gửi này tới hết buổi?"),
                isPresented: Binding(get: { confirmMute != nil }, set: { if !$0 { confirmMute = nil } })
            ) {
                Button(role: .destructive) {
                    if let id = confirmMute { bridge.muteSender(of: id) }
                    confirmMute = nil
                    selection = nil
                } label: {
                    Text("Chặn người gửi")
                }
                Button(role: .cancel) {
                    confirmMute = nil
                } label: {
                    Text("Giữ lại")
                }
            } message: {
                Text(
                    verbatim:
                        "Hệ thống bỏ các lời nhắn đang chờ của người này và không nhận thêm từ điện thoại đó cho tới khi đóng nhận. Người gửi chỉ thấy như đã gửi."
                )
            }
            .confirmationDialog(Text("Xoá hết lời nhắn?"), isPresented: $confirmClear) {
                Button(role: .destructive) {
                    bridge.clearMessages()
                    selection = nil
                } label: {
                    Text("Xoá hết")
                }
                Button(role: .cancel) {
                } label: {
                    Text("Giữ lại")
                }
            } message: {
                Text("Lời nhắn chỉ có ở bộ nhớ: xoá rồi không lấy lại được.")
            }
        }
    }

    private func header(_ bridge: AudienceBridge) -> some View {
        HStack(spacing: 8) {
            Button {
                folded.toggle()
            } label: {
                Image(systemName: folded ? "chevron.right" : "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.text3)
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(Text(verbatim: folded ? String(localized: "Mở rộng") : String(localized: "Thu gọn")))
            Lamp(style: bridge.receivingMessages ? .steady(Palette.ok) : .off)
            Text("Lời nhắn hội chúng").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.text2)
                .lineLimit(1)
            Spacer(minLength: 4)
            if bridge.waitingMessages > 0 {
                Text(verbatim: UIText.s("%@ đang chờ", "\(bridge.waitingMessages)"))
                    .font(Typography.number)
                    .foregroundStyle(Palette.text2)
                    .lineLimit(1)
            }
            Toggle(
                isOn: Binding(
                    get: { bridge.receivingMessages },
                    set: { bridge.setReceivingMessages($0, environment: environment) })
            ) {
                Text("Nhận lời nhắn")
            }
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .help(Text("Nhận lời nhắn: mỗi lần mở là một mã buổi mới trong mã QR"))
        }
    }

    @ViewBuilder
    private func content(_ bridge: AudienceBridge) -> some View {
        Text(
            verbatim: bridge.receivingMessages
                ? UIText.s("Đang nhận · %@ người đang xem", "\(bridge.viewers)")
                : String(localized: "Đã đóng nhận · trang theo dõi vẫn chạy")
        )
        .font(Typography.caption)
        .foregroundStyle(Palette.text3)
        let all = bridge.messages
        if all.isEmpty {
            VStack(spacing: 4) {
                Text("Chưa có lời nhắn").font(Typography.bodyStrong).foregroundStyle(Palette.text2)
                Text("Người dự gửi từ trang theo dõi trên điện thoại. Không lời nhắn nào tự lên màn LED.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        } else {
            filters(all)
            let shown = filter.map { kind in all.filter { $0.kind == kind } } ?? all
            VStack(spacing: 6) {
                ForEach(shown) { message in
                    row(message, bridge: bridge)
                }
            }
            HStack(spacing: 8) {
                Text("Mới nhất ở trên · mất khi đóng app")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    confirmClear = true
                } label: {
                    Text("Xoá hết…")
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
        }
    }

    private func filters(_ all: [AudienceMessage]) -> some View {
        HStack(spacing: 4) {
            chip(title: UIText.s("Tất cả %@", "\(all.count)"), kind: nil)
            ForEach(AudienceMessage.Kind.allCases, id: \.self) { kind in
                let count = all.filter { $0.kind == kind }.count
                if count > 0 {
                    chip(title: "\(Self.title(kind)) \(count)", kind: kind)
                }
            }
        }
    }

    private func chip(title: String, kind: AudienceMessage.Kind?) -> some View {
        let on = filter == kind
        return Button {
            filter = kind
        } label: {
            Text(verbatim: title)
                .font(Typography.caption)
                .foregroundStyle(on ? Palette.text : Palette.text2)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 11).fill(on ? Palette.bgPressed : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(Palette.lineStrong, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func row(_ message: AudienceMessage, bridge: AudienceBridge) -> some View {
        let selected = selection == message.id
        let waiting = message.status == .waiting
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(verbatim: Self.title(message.kind)).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.text2)
                Text(verbatim: message.name ?? String(localized: "Ẩn danh")).font(Typography.caption).foregroundStyle(
                    Palette.text3
                )
                .lineLimit(1)
                Spacer(minLength: 4)
                Text(message.receivedAt, format: .dateTime.hour().minute())
                    .font(Typography.number)
                    .foregroundStyle(Palette.text3)
            }
            // `verbatim`: chữ người dự gõ không bao giờ được hiểu là Markdown hay khoá dịch.
            Text(verbatim: message.text)
                .font(Typography.control)
                .foregroundStyle(waiting ? Palette.text : Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            if selected {
                HStack(spacing: 4) {
                    Button {
                        bridge.copyMessage(message.id)
                    } label: {
                        Text("Chép")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    Button {
                        bridge.setMessageStatus(.read, id: message.id)
                    } label: {
                        Text("Đã đọc")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .disabled(!waiting)
                    Button {
                        bridge.setMessageStatus(.hidden, id: message.id)
                        selection = nil
                    } label: {
                        Text("Ẩn")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    Spacer(minLength: 4)
                    IconButton(systemImage: "nosign", label: "Chặn người gửi này", small: true) {
                        confirmMute = message.id
                    }
                    .help(Text("Chặn người gửi này tới hết buổi"))
                }
                .padding(.top, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Metrics.radius).fill(waiting ? Palette.bgRaised : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .stroke(selected ? Palette.text2 : Palette.line, lineWidth: 1)
        )
        .overlay(alignment: .leading) {
            if waiting {
                Rectangle().fill(Palette.text2).frame(width: 2).padding(.vertical, 1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            selection = selected ? nil : message.id
        }
    }

    static func title(_ kind: AudienceMessage.Kind) -> String {
        switch kind {
        case .question: String(localized: "Câu hỏi")
        case .thanks: String(localized: "Cảm tạ")
        case .prayer: String(localized: "Cầu nguyện")
        }
    }
}
