import CoreModel
import SwiftUI

/// Nút phòng ở đầu ô Zoom (TZ.8 đợt 1a, mẫu `design/zoom-stage.html` trạng thái "rooms", "quick"): tên phòng đang
/// vào, bấm mở lớp nổi Phòng Zoom.
struct ZoomRoomButton: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var isOpen = false

    var body: some View {
        let meeting = environment.zoomMeeting
        Button {
            isOpen.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: title(meeting)).lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Palette.text3)
            }
            .frame(maxWidth: 150, alignment: .leading)
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .help(Text("Chọn phòng, vào hoặc rời phòng Zoom"))
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            ZoomRoomsPopover(close: { isOpen = false })
                .environment(environment)
        }
    }

    private func title(_ meeting: ZoomMeetingController) -> String {
        if let room = meeting.currentRoom { return room.name }
        return meeting.hasCredentials ? String(localized: "Chọn phòng") : String(localized: "Thiết lập")
    }
}

/// Lớp nổi Phòng Zoom: phòng đã lưu (Vào, Rời), phòng tạm (dán cả lời mời), trạng thái Cầu nối. Chưa có khoá ứng
/// dụng Zoom thì hiện ô dán Client ID, Client Secret.
struct ZoomRoomsPopover: View {
    @Environment(AppEnvironment.self) private var environment
    let close: () -> Void

    @State private var inviteText = ""
    @State private var passcode = ""
    @State private var saveName = ""
    @State private var savesRoom = false
    @State private var clientID = ""
    @State private var clientSecret = ""
    @State private var note: String?
    @State private var confirmsLeave = false
    /// G16: phòng đang chờ hỏi lại trước khi xoá.
    @State private var removingRoom: ZoomRoom?

    private static let credentialsHint =
        String(
            localized: """
                Dán Client ID và Client Secret của ứng dụng Meeting SDK trên Zoom Marketplace. \
                Hệ thống cất vào Keychain của máy này, không ghi ra tệp.
                """)

    var body: some View {
        let meeting = environment.zoomMeeting
        VStack(alignment: .leading, spacing: 0) {
            if meeting.hasCredentials {
                savedRooms(meeting)
                Hairline()
                temporaryRoom(meeting)
                Hairline()
                bridges(meeting)
            } else {
                credentials(meeting)
            }
        }
        .frame(width: 420)
        .background(Palette.bgOverlay)
    }

    // MARK: Phòng đã lưu

    @ViewBuilder private func savedRooms(_ meeting: ZoomMeetingController) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Phòng đã lưu").font(Typography.caption.weight(.semibold)).foregroundStyle(Palette.text2)
            if meeting.book.rooms.isEmpty {
                Text("Chưa lưu phòng nào")
                    .font(Typography.caption).foregroundStyle(Palette.text3)
            }
            // G11: đang ở phòng tạm (không lưu) thì vẫn có hàng của nó, có nút Rời phòng; trước đây không còn nút Rời
            // ở đâu mà mọi nút Vào bị khoá.
            if let current = meeting.currentRoom,
                !meeting.book.recent.contains(where: { $0.meetingNumber == current.meetingNumber })
            {
                roomRow(current, meeting: meeting)
            }
            ForEach(meeting.book.recent) { room in
                roomRow(room, meeting: meeting)
            }
            if confirmsLeave {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        verbatim:
                            "Hình Zoom đang trên LED. Rời phòng thì LED giữ khung cuối 5 giây rồi về lớp dưới."
                    )
                    .font(Typography.caption).foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Spacer()
                        Button("Ở lại") { confirmsLeave = false }.buttonStyle(ControlButtonStyle(small: true))
                        Button("Rời phòng") {
                            confirmsLeave = false
                            meeting.leave()
                        }
                        .buttonStyle(ControlButtonStyle(kind: .danger, small: true))
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
            }
        }
        .padding(14)
    }

    @ViewBuilder private func roomRow(_ room: ZoomRoom, meeting: ZoomMeetingController) -> some View {
        if removingRoom?.id == room.id {
            removeConfirmRow(room, meeting: meeting)
        } else {
            plainRoomRow(room, meeting: meeting)
        }
    }

    /// Hỏi lại ngay trong hàng của phòng vừa bấm thùng rác (không dùng dải `confirmingDelete` ở đáy: lớp nổi có ba
    /// mục, dải đáy đè lên mục Cầu nối Zoom, xa nút vừa bấm). Không bấm gì sau ``ConfirmDeleteBar/timeout`` thì
    /// thôi, như mọi chỗ hỏi xoá khác.
    private func removeConfirmRow(_ room: ZoomRoom, meeting: ZoomMeetingController) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: UIText.s("Xoá phòng “%@”?", room.name))
                .font(Typography.controlStrong).foregroundStyle(Palette.text)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            Button {
                removingRoom = nil
            } label: {
                Text("Giữ lại")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .focusable(false)
            Button {
                removingRoom = nil
                meeting.remove(room.id)
            } label: {
                Text("Xoá")
            }
            .buttonStyle(ControlButtonStyle(kind: .danger, small: true))
            .focusable(false)
            .help(Text("Mã phòng và mật khẩu đã cất của phòng này mất khỏi máy. Không hoàn tác được."))
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .frame(minHeight: 40)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
        .task(id: room.id) {
            try? await Task.sleep(for: ConfirmDeleteBar.timeout)
            guard !Task.isCancelled, removingRoom?.id == room.id else { return }
            removingRoom = nil
        }
    }

    private func plainRoomRow(_ room: ZoomRoom, meeting: ZoomMeetingController) -> some View {
        let isCurrent = meeting.currentRoom?.meetingNumber == room.meetingNumber && meeting.currentRoom != nil
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: room.name).font(Typography.body).foregroundStyle(Palette.text).lineLimit(1)
                HStack(spacing: 8) {
                    Text(verbatim: room.formattedNumber).font(Typography.numberSmall).foregroundStyle(Palette.text2)
                    if room.hasPasscode {
                        Text("mật khẩu đã cất").font(Typography.small).foregroundStyle(Palette.text3)
                    }
                }
            }
            Spacer(minLength: 8)
            if isCurrent {
                Button("Rời phòng") { leave(meeting) }.buttonStyle(ControlButtonStyle(small: true))
            } else {
                Button("Vào") {
                    meeting.join(room)
                    close()
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(meeting.currentRoom != nil)
                .help(Text(verbatim: meeting.currentRoom != nil ? "Rời phòng đang vào trước" : "Vào phòng này"))
            }
            // Phuoc 01/01/2027: xoá phòng đã lưu phải thấy được, không chỉ giấu trong chuột phải. Hỏi lại qua
            // `removeConfirmRow` ngay trong hàng. Phòng đang vào và phòng tạm (chưa lưu) không có nút.
            if !isCurrent, meeting.book[room.id] != nil {
                IconButton(systemImage: "trash", label: "Xoá phòng này", small: true) { removingRoom = room }
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(isCurrent ? Palette.accentSoft : .clear))
        .contextMenu {
            Button("Xoá phòng này") { removingRoom = room }.disabled(isCurrent)
        }
    }

    private func leave(_ meeting: ZoomMeetingController) {
        if environment.isZoomSourceLive {
            confirmsLeave = true
        } else {
            meeting.leave()
        }
    }

    // MARK: Phòng tạm

    @ViewBuilder private func temporaryRoom(_ meeting: ZoomMeetingController) -> some View {
        let invite = ZoomInvite.parse(inviteText)
        VStack(alignment: .leading, spacing: 8) {
            Text("Phòng tạm").font(Typography.caption.weight(.semibold)).foregroundStyle(Palette.text2)
            if let invite, !inviteText.isEmpty, inviteText.count > 14 {
                Text(verbatim: readout(invite))
                    .font(Typography.caption).foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .bottom, spacing: 6) {
                labeled(String(localized: "Số phòng hoặc lời mời")) {
                    TextField(text: $inviteText, prompt: Text("Dán cả lời mời Zoom")) { EmptyView() }
                }
                labeled(String(localized: "Mật khẩu")) {
                    SecureField(text: $passcode, prompt: Text(verbatim: invite?.passcode != nil ? "đã có" : "")) {
                        EmptyView()
                    }
                }
                .frame(width: 120)
                Button("Vào") { joinTemporary(meeting) }
                    .buttonStyle(ControlButtonStyle(kind: invite == nil ? .standard : .primary, small: true))
                    .disabled(invite == nil || meeting.currentRoom != nil)
                    .keyboardShortcut(.defaultAction)
            }
            HStack(spacing: 6) {
                Toggle(isOn: $savesRoom) { Text("Lưu vào danh sách với tên") }
                    .toggleStyle(.checkbox).font(Typography.caption)
                TextField(text: $saveName, prompt: Text("Tên gợi nhớ")) { EmptyView() }
                    .disabled(!savesRoom)
            }
            if let note {
                Text(verbatim: note).font(Typography.caption).foregroundStyle(Palette.late)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(14)
    }

    private func readout(_ invite: ZoomInvite) -> String {
        var text = UIText.s("Đã đọc: số phòng %@", "\(ZoomRoom.formatted(invite.meetingNumber))")
        if let code = invite.passcode {
            text += UIText.s(", mật khẩu %@ ký tự", "\(code.count)")
        } else if invite.passcodeOnlyInLink {
            text += String(localized: ". Đường dẫn có mật khẩu mã hoá, hãy gõ mật khẩu")
        }
        return text + "."
    }

    private func joinTemporary(_ meeting: ZoomMeetingController) {
        let name = savesRoom ? saveName : nil
        if meeting.joinTemporary(text: inviteText, passcode: passcode, saveAs: name) == nil {
            note = String(localized: "Hệ thống chưa đọc được số phòng. Số phòng Zoom có 9 đến 11 chữ số.")
            return
        }
        inviteText = ""
        passcode = ""
        saveName = ""
        savesRoom = false
        note = nil
        close()
    }

    // MARK: Cầu nối

    @ViewBuilder private func bridges(_ meeting: ZoomMeetingController) -> some View {
        HStack(spacing: 8) {
            Lamp(style: lamp(meeting.status))
            Text("Chính · Oneway Studio").font(Typography.caption).foregroundStyle(Palette.text)
            Spacer()
            Text(verbatim: ZoomStatusText.short(meeting.status)).font(Typography.small).foregroundStyle(Palette.text3)
                .lineLimit(1)
        }
        .padding(14)
        Hairline()
        ZoomAccountRow(account: meeting.account, meeting: meeting).padding(14)
        if showsKitPanel(meeting) {
            Hairline()
            ZoomBridgeKitPanel(compact: true).padding(14)
        }
    }

    /// Hiện dòng cài Cầu nối khi gói thiếu, lệch bản, đang cài, vừa lỗi, hoặc Cầu nối vừa báo thiếu gói (TZ.16).
    private func showsKitPanel(_ meeting: ZoomMeetingController) -> Bool {
        let kit = environment.zoomKit
        if kit.status != .current || kit.isBusy || kit.failure != nil || kit.justInstalled { return true }
        return meeting.status == .failed(.bridgeMissing) || meeting.status == .failed(.bridgeOutdated)
    }

    private func lamp(_ status: ZoomSessionStatus) -> Lamp.Style {
        switch status {
        case .receiving: return .steady(Palette.ok)
        case .idle, .notConfigured: return .idle
        case .failed, .sdkOutdated, .meetingEnded: return .steady(Palette.danger)
        default: return .steady(Palette.late)
        }
    }

    // MARK: Khoá ứng dụng Zoom

    @ViewBuilder private func credentials(_ meeting: ZoomMeetingController) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Thiết lập Zoom").font(Typography.bodyStrong).foregroundStyle(Palette.text)
            Text(verbatim: Self.credentialsHint)
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
            labeled("Client ID") { TextField(text: $clientID) { EmptyView() } }
            labeled("Client Secret") { SecureField(text: $clientSecret) { EmptyView() } }
            HStack {
                if let note {
                    Text(verbatim: note).font(Typography.caption).foregroundStyle(Palette.late)
                }
                Spacer()
                Button("Lưu") {
                    if meeting.saveCredentials(clientID: clientID, clientSecret: clientSecret) {
                        clientID = ""
                        clientSecret = ""
                        note = nil
                    } else {
                        note = String(localized: "Keychain chưa cho lưu. Thử lại.")
                    }
                }
                .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                .disabled(clientID.isEmpty || clientSecret.isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(14)
    }

    private func labeled<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: label).font(Typography.small).foregroundStyle(Palette.text2)
            content()
        }
    }
}

/// Dòng Tài khoản Zoom trong lớp nổi Phòng Zoom (TZ.17): đăng nhập một lần để Oneway Studio tự vào phòng như người
/// trong tài khoản (qua phòng chờ, tự có quyền nhận hình theo cài đặt phòng), không cần chủ phòng bấm.
struct ZoomAccountRow: View {
    let account: ZoomAccount
    let meeting: ZoomMeetingController

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Lamp(style: account.phase == .signedIn ? .steady(Palette.ok) : .idle)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tài khoản Zoom").font(Typography.caption).foregroundStyle(Palette.text)
                    Text(verbatim: summary).font(Typography.small).foregroundStyle(Palette.text3)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                actions
            }
            if let notice = account.notice {
                Text(verbatim: notice).font(Typography.small).foregroundStyle(Palette.late)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var summary: String {
        switch account.phase {
        case .signingIn:
            return String(localized: "Đang chờ bạn đăng nhập trong trình duyệt…")
        case .signedOut:
            return String(localized: "Chưa đăng nhập: Oneway Studio vào như khách, có thể phải chờ chủ phòng cho vào.")
        case .signedIn:
            let who = account.profile?.label ?? String(localized: "Đã đăng nhập")
            if meeting.accountRejected { return UIText.s("%@ · Zoom từ chối, lần này vào như khách", "\(who)") }
            if meeting.joinedAsAccount { return UIText.s("%@ · đã vào bằng tài khoản", "\(who)") }
            return UIText.s("%@ · tự vào thẳng phòng", "\(who)")
        }
    }

    @ViewBuilder private var actions: some View {
        switch account.phase {
        case .signingIn:
            HStack(spacing: 6) {
                Button("Mở lại trang") { account.signIn() }.buttonStyle(ControlButtonStyle(small: true))
                Button("Huỷ") { account.cancelSignIn() }.buttonStyle(ControlButtonStyle(small: true))
            }
        case .signedOut:
            Button("Đăng nhập Zoom") { account.signIn() }
                .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                .help(Text("Mở trang đăng nhập Zoom trong trình duyệt. Chỉ cần làm một lần trên máy này."))
        case .signedIn:
            Button("Đăng xuất") { account.signOut() }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text("Quên tài khoản Zoom trên máy này. Lần sau Oneway Studio vào như khách."))
        }
    }
}

/// Câu ngắn cho trạng thái phòng Zoom, dùng ở ô Zoom và lớp nổi Phòng Zoom.
enum ZoomStatusText {
    static func short(_ status: ZoomSessionStatus) -> String {
        switch status {
        case .notConfigured: return String(localized: "Chưa thiết lập")
        case .idle: return String(localized: "Chưa vào phòng")
        case .joining: return String(localized: "Đang vào phòng")
        case .waitingRoom: return String(localized: "Đang ở phòng chờ")
        case .needsRecordingPermission: return String(localized: "Chờ quyền nhận hình")
        case .receiving: return String(localized: "Đang nhận hình")
        case .permissionRevoked: return String(localized: "Bị thu quyền nhận hình")
        case .reconnecting(let attempt): return UIText.s("Đang nối lại (lần %@)", "\(attempt)")
        case .meetingEnded: return String(localized: "Phòng đã kết thúc")
        case .sdkOutdated: return String(localized: "Zoom SDK cần cập nhật")
        case .failed(.bridgeMissing): return String(localized: "Chưa cài Cầu nối")
        case .failed(.bridgeOutdated): return String(localized: "Cầu nối cần cập nhật")
        case .failed: return String(localized: "Lỗi, xem ô Zoom")
        }
    }

    /// Câu dài hơn cho khung ô Zoom khi chưa có hình (dùng ``ZoomSessionStatus/message`` của lõi).
    static func detail(_ status: ZoomSessionStatus, breakout: ZoomBreakoutPresence = .none) -> String {
        // Ở phòng phụ (thử thật 2/1/2027): nói rõ thay vì "chưa có ai bật camera" hay "đang nối lại".
        if let message = breakout.message {
            switch status {
            // Thử thật 2/1/2027: lúc đổi phòng SDK báo "đang vào" thoáng qua, chen "Đang vào phòng Zoom…" giữa hai câu.
            case .receiving, .needsRecordingPermission, .reconnecting, .joining: return message
            default: break
            }
        }
        if status == .receiving { return "Đã vào phòng, chưa có ai bật camera." }
        if status == .idle { return "Chọn phòng đã lưu hoặc dán lời mời Zoom." }
        return status.message ?? short(status)
    }
}
