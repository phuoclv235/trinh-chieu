import CoreModel
import IOSurface
import SwiftUI
import VietText

/// Bảng Sân khấu Zoom (TZ.12 đợt 2, mẫu `design/zoom-stage.html`): mở ở vùng giữa bằng `⌥S`. Khung Sân khấu đúng như
/// LED (bấm khung: tiêu điểm, bấm lại: về Lưới; chuột phải: ẩn, đổi tên hiện; kéo thả: đổi chỗ), bốn bố cục, Tự theo
/// người nói, Ẩn người tắt camera, Khoá, trang, cột Người dự, hàng Bố cục đã lưu.
struct StageBoard: View {
    let onClose: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var query = ""
    @State private var renaming: StageTileID?
    @State private var renameText = ""
    @State private var isSaving = false
    @State private var saveName = ""
    @State private var showsMotion = false
    /// G16: bố cục đang chờ hỏi lại trước khi xoá.
    @State private var removingPreset: StagePreset?

    /// Bốn bố cục của Bảng theo phím `1` đến `4`.
    static let layouts: [(kind: StageLayoutKind, title: String)] = [
        (.grid, String(localized: "Lưới")), (.spotlightStrip, String(localized: "Tiêu điểm")),
        (.sideBySide, String(localized: "Cạnh nhau")),
        (.shareWithSpeaker, String(localized: "Chia sẻ kèm người nói")),
    ]

    var body: some View {
        let meeting = environment.zoomMeeting
        VStack(spacing: 0) {
            header(meeting)
            Hairline()
            if meeting.currentRoom == nil {
                emptyState
            } else {
                tools(meeting)
                HStack(spacing: 0) {
                    // Thanh báo nổi trên khung, không đẩy bố cục: hiện, ẩn lúc đang bấm không làm nút dưới tay nhảy chỗ.
                    canvas(meeting)
                        .overlay(alignment: .top) { notice(meeting).background(Palette.bgPanel) }
                    Hairline(vertical: true)
                    StageBoardRail(query: $query, onRename: beginRename)
                        .frame(width: 280)
                }
                .frame(maxHeight: .infinity)
                Hairline()
                presetRow(meeting)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.bgPanel)
        .alert(
            Text("Đổi tên hiện"),
            isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
        ) {
            TextField(text: $renameText) { Text("Tên hiện trên LED") }
            Button {
                if let id = renaming { meeting.performStage(.rename(id, renameText)) }
                renaming = nil
            } label: {
                Text("Đổi tên")
            }
            Button(role: .cancel) {
                renaming = nil
            } label: {
                Text("Huỷ")
            }
        } message: {
            Text(verbatim: Self.renameHint)
        }
    }

    static let renameHint =
        String(localized: "Để trống là dùng lại tên trong Zoom. Tên được nhớ cho lần vào phòng sau và lưu cùng bố cục.")
    static let saveHint =
        String(
            localized:
                "Lưu bố cục, thứ tự, người ẩn, tiêu điểm và tên hiện theo tên người dự. Gọi lại một chạm bằng ⌥1 đến ⌥9."
        )
    static let emptyHint =
        String(
            localized:
                "Vào phòng ở ô Zoom phía trên. Bố cục đã lưu được gọi lại theo tên người dự, kể cả người vào phòng sau."
        )

    private func beginRename(_ id: StageTileID) {
        renameText = environment.zoomMeeting.board.state.displayName(of: id)
        renaming = id
    }

    // MARK: Đầu bảng

    private func header(_ meeting: ZoomMeetingController) -> some View {
        let isLive = environment.show?.state.pinnedInput?.id == .zoomFeed(.stage)
        let locked = meeting.board.state.isLocked
        return HStack(spacing: 10) {
            Text("Sân khấu Zoom").font(Typography.blockTitle).foregroundStyle(Palette.text)
            if let room = meeting.currentRoom {
                let title = room.name.isEmpty ? room.formattedNumber : room.name
                Text(verbatim: UIText.s("%@ · %@ người dự", "\(title)", "\(meeting.guests.count)"))
                    .font(Typography.caption).foregroundStyle(Palette.text3).lineLimit(1)
            }
            Spacer(minLength: 8)
            if isLive {
                Pill(text: String(localized: "Đang trên LED"), foreground: Palette.onAccent, background: Palette.accent)
            } else {
                Pill(text: String(localized: "Chưa lên màn"), foreground: Palette.text2, background: Palette.bgRaised)
            }
            Button {
                meeting.performStage(locked ? .unlock : .lock)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: locked ? "lock.fill" : "lock.open")
                    Text(verbatim: locked ? String(localized: "Đang khoá") : String(localized: "Khoá"))
                    KeyCap(keys: "⌥L", bare: true)
                }
            }
            .buttonStyle(ControlButtonStyle(kind: locked ? .primary : .standard, small: true))
            .help(Text("Khoá: người vào, ra phòng không làm xô bố cục đang lên LED (⌥L)"))
            .disabled(meeting.currentRoom == nil)
            IconButton(
                systemImage: "xmark", label: "Đóng Bảng Sân khấu", shortcutHint: "⌥S", small: true, action: onClose)
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
    }

    private func tools(_ meeting: ZoomMeetingController) -> some View {
        let state = meeting.board.state
        return HStack(spacing: 14) {
            SegmentedChoice(
                options: Self.layouts.map { .init(value: $0.kind, title: $0.title) },
                selection: Binding(get: { state.layout }, set: { meeting.performStage(.setLayout($0)) }),
                accessibilityTitle: Text("Bố cục Sân khấu")
            )
            .frame(height: 26)
            .help(Text("Phím 1 đến 4"))
            Toggle(
                isOn: Binding(get: { state.followsSpeaker }, set: { meeting.performStage(.setFollowsSpeaker($0)) })
            ) {
                Text("Tự theo người nói").font(Typography.control)
            }
            .toggleStyle(.switch).controlSize(.mini)
            Text("Người tắt camera").font(Typography.control).foregroundStyle(Palette.text2)
            SegmentedChoice(
                options: NoVideoPlacement.allCases.map { .init(value: $0, title: $0.title) },
                selection: Binding(
                    get: { NoVideoPlacement(state) },
                    set: { placement in
                        meeting.performStage(.setHidesNoVideo(placement == .hidden))
                        if placement != .hidden {
                            meeting.performStage(.setRowsNoVideo(placement == .row))
                        }
                    }),
                accessibilityTitle: Text("Người tắt camera")
            )
            .frame(height: 26)
            .help(Text("Hàng dưới: lưới chỉ còn người có hình, người tắt camera thành thẻ tên ở mép dưới"))
            Spacer(minLength: 0)
            Button {
                showsMotion.toggle()
            } label: {
                Label {
                    Text("Chuyển động")
                } icon: {
                    Image(systemName: "wind")
                }
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .help(Text("Tốc độ, kiểu chuyển, khe giữa ô và bo góc của Sân khấu"))
            .popover(isPresented: $showsMotion, arrowEdge: .bottom) {
                StageMotionPanel(meeting: meeting)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
    }

    @ViewBuilder
    private func notice(_ meeting: ZoomMeetingController) -> some View {
        let waiting = meeting.board.waiting.count
        if case .reconnecting(let attempt) = meeting.status {
            noticeBar(
                systemImage: "exclamationmark.triangle.fill", tint: Palette.late,
                text: UIText.s(
                    """
                    Cầu nối Chính mất kết nối. LED giữ khung cuối, đang nối lại lần %@. Phần còn lại vẫn chạy.
                    """, "\(attempt)"))
        } else if meeting.board.state.isLocked, waiting > 0 {
            HStack(spacing: 8) {
                noticeBar(
                    systemImage: "lock.fill", tint: Palette.freeze,
                    text: UIText.s(
                        "Sân khấu đang khoá. %@ người mới vào chưa lên LED; ai rời phòng vẫn giữ chỗ trống.",
                        "\(waiting)"))
                Button {
                    meeting.performStage(.unlock)
                } label: {
                    Text("Mở khoá")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .padding(.trailing, 14)
            }
        }
    }

    private func noticeBar(systemImage: String, tint: Color, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).foregroundStyle(tint)
            Text(verbatim: text).font(Typography.caption).foregroundStyle(Palette.text).lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(tint.opacity(0.1))
    }

    // MARK: Khung Sân khấu

    private func canvas(_ meeting: ZoomMeetingController) -> some View {
        let board = meeting.board
        let pageInfo = board.frame.layout == .spotlightStrip ? board.frame.stripPage : board.frame.gridPage
        return VStack(spacing: 8) {
            StageBoardCanvas(onRename: beginRename)
                .aspectRatio(CGFloat(ZoomStageSource.width) / CGFloat(ZoomStageSource.height), contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            HStack(spacing: 10) {
                if pageInfo.count > 1 {
                    HStack(spacing: 6) {
                        IconButton(systemImage: "chevron.left", label: "Trang trước", shortcutHint: "⌥←", small: true) {
                            meeting.performStage(.stepPage(-1))
                        }
                        .disabled(pageInfo.index <= 0)
                        Text(verbatim: "Trang \(pageInfo.index + 1) / \(pageInfo.count)")
                            .font(Typography.number).foregroundStyle(Palette.text2)
                        IconButton(systemImage: "chevron.right", label: "Trang sau", shortcutHint: "⌥→", small: true) {
                            meeting.performStage(.stepPage(1))
                        }
                        .disabled(pageInfo.index >= pageInfo.count - 1)
                    }
                }
                Text("Bấm khung: tiêu điểm · bấm lại: về Lưới · chuột phải: ẩn, đổi tên · kéo: đổi chỗ")
                    .font(Typography.small).foregroundStyle(Palette.text3).lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Bố cục đã lưu

    private func presetRow(_ meeting: ZoomMeetingController) -> some View {
        let presets = Array((environment.library?.stagePresets.presets ?? []).prefix(9))
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Text("Bố cục đã lưu").font(Typography.caption).foregroundStyle(Palette.text3)
                ForEach(Array(presets.enumerated()), id: \.element.id) { index, preset in
                    Button {
                        meeting.performStage(.apply(preset))
                    } label: {
                        HStack(spacing: 5) {
                            Text(verbatim: preset.name).lineLimit(1)
                            KeyCap(keys: "⌥\(index + 1)", bare: true)
                        }
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .contextMenu {
                        Button(role: .destructive) {
                            removingPreset = preset
                        } label: {
                            Text("Xoá bố cục này")
                        }
                    }
                }
                Button {
                    saveName = ""
                    isSaving = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                        Text("Lưu bố cục")
                    }
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .disabled(environment.library == nil)
                .popover(isPresented: $isSaving, arrowEdge: .top) {
                    saveForm(meeting)
                }
            }
            .padding(.horizontal, 14)
            .wheelScrollsHorizontally()
        }
        .frame(height: 44)
        .confirmingDelete(
            $removingPreset, title: { UIText.s("Xoá bố cục “%@”?", "\($0.name)") },
            message: String(localized: "Sân khấu đang chiếu không đổi. Không hoàn tác được."),
            perform: { environment.library?.removeStagePreset($0.id) })
    }

    private func saveForm(_ meeting: ZoomMeetingController) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Lưu bố cục sân khấu").font(Typography.bodyStrong).foregroundStyle(Palette.text)
            Text(verbatim: Self.saveHint)
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
            TextField(text: $saveName) { Text("Tên bố cục, ví dụ Mục sư An tiêu điểm") }
                .textFieldStyle(.roundedBorder)
                .onSubmit { save(meeting) }
            HStack {
                Spacer()
                Button {
                    isSaving = false
                } label: {
                    Text("Huỷ")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                Button {
                    save(meeting)
                } label: {
                    Text("Lưu")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    private func save(_ meeting: ZoomMeetingController) {
        guard let library = environment.library else { return }
        library.saveStagePreset(meeting.stagePreset(named: saveName))
        isSaving = false
    }

    private var emptyState: some View {
        EmptyStateView(
            systemImage: "person.3",
            title: "Chưa vào phòng Zoom",
            message: LocalizedStringKey(Self.emptyHint)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Khung Sân khấu

/// Hình `zoom-stage` thật (xem trước = LED) và lớp bấm theo ô đích của từng người: bấm, chuột phải, kéo thả. Phần khuất
/// 1/6 dưới có vạch chéo.
private struct StageBoardCanvas: View {
    let onRename: (StageTileID) -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var dropTarget: StageTileID?

    var body: some View {
        let meeting = environment.zoomMeeting
        let stage = environment.zoomStage
        let board = meeting.board
        GeometryReader { proxy in
            let scale = proxy.size.width / CGFloat(ZoomStageSource.width)
            ZStack(alignment: .topLeading) {
                Palette.bgStage
                ZoomLiveView { stage.latestSurface() }
                hiddenBand(area: board.frame.area, scale: scale, size: proxy.size)
                ForEach(Array(board.frame.targets.enumerated()), id: \.element.id) { _, target in
                    tile(target, meeting: meeting, scale: scale)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
        }
    }

    /// Phần mặt dựng ngoài chỗ xếp người (ngoài khối Zoom trên LED, hoặc phần khối tràn xuống phần khuất): phủ tối.
    private func hiddenBand(area: PixelRect, scale: CGFloat, size: CGSize) -> some View {
        let shown = CGRect(
            x: area.x * scale, y: area.y * scale, width: area.width * scale, height: area.height * scale)
        let below = max(0, size.height - shown.maxY)
        return ZStack(alignment: .topLeading) {
            Path { path in
                path.addRect(CGRect(origin: .zero, size: size))
                path.addRect(shown)
            }
            .fill(Palette.bgWindow.opacity(0.55), style: FillStyle(eoFill: true))
            if below >= 18 {
                Text("Ngoài khối Zoom trên LED")
                    .font(Typography.small).foregroundStyle(Palette.text3)
                    .frame(width: size.width, height: below)
                    .offset(y: shown.maxY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func tile(_ target: StageTarget, meeting: ZoomMeetingController, scale: CGFloat) -> some View {
        let rect = target.rect
        let state = meeting.board.state
        let position = meeting.board.onStage.firstIndex(of: target.id).map { $0 + 1 }
        let isShare: Bool = {
            if case .share = target.id { return true }
            return false
        }()
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 4)
                .strokeBorder(dropTarget == target.id ? Palette.accent : Color.clear, lineWidth: 2)
                .contentShape(Rectangle())
            if let position, !isShare {
                Text(verbatim: "\(position)")
                    .font(Typography.numberSmall).foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .background(RoundedRectangle(cornerRadius: 3).fill(.black.opacity(0.55)))
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: rect.width * scale, height: rect.height * scale)
        // Đặt bằng căn lề, không dùng `offset`: `offset` chỉ dời hình vẽ, khung bố cục vẫn ở góc trên trái nên vùng kéo,
        // vùng thả lệch khỏi ô (thử phòng thật 2026-12-10: chỉ kéo được ô 1, thả không khớp).
        .alignmentGuide(.leading) { _ in -rect.x * scale }
        .alignmentGuide(.top) { _ in -rect.y * scale }
        .help(Text(verbatim: state.displayName(of: target.id)))
        .onTapGesture { meeting.performStage(.tap(target.id)) }
        .contextMenu { StageTileMenu(id: target.id, onRename: onRename) }
        .draggable(ZoomFeedHub.key(for: target.id))
        .dropDestination(for: String.self) { items, _ in
            guard let key = items.first, let moved = ZoomFeedHub.target(fromKey: key), moved != target.id else {
                return false
            }
            meeting.performStage(.moveOnto(moved, target.id))
            return true
        } isTargeted: { inside in
            dropTarget = inside ? target.id : (dropTarget == target.id ? nil : dropTarget)
        }
    }
}

/// Menu chuột phải của một người (khung hay dòng trong cột Người dự).
private struct StageTileMenu: View {
    let id: StageTileID
    let onRename: (StageTileID) -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let meeting = environment.zoomMeeting
        let state = meeting.board.state
        let isHidden = state.hidden.contains(id)
        let others = state.spotlit.filter { $0 != id }
        Button {
            meeting.performStage(.tap(id))
        } label: {
            Text("Tiêu điểm")
        }
        Button {
            meeting.performStage(.toggleSpotlight(id))
        } label: {
            Text(verbatim: state.spotlit.contains(id) ? "Bỏ khỏi tiêu điểm" : "Thêm vào tiêu điểm")
        }
        if let first = others.first, !state.spotlit.contains(id) {
            Button {
                meeting.performStage(.toggleSpotlight(id))
                meeting.performStage(.setLayout(.sideBySide))
            } label: {
                Text(verbatim: UIText.s("Cạnh nhau với %@", "\(state.displayName(of: first))"))
            }
        }
        if case .participant(let user) = id, meeting.roomSpotlightAvailable {
            Divider()
            Section(String(localized: "Phòng Zoom")) {
                let isRoomSpot = meeting.roomSpotlight.contains(user)
                Button {
                    meeting.tapRoomSpotlight(id, additive: false)
                } label: {
                    Text("Tiêu điểm cho cả phòng Zoom")
                }
                .disabled(isRoomSpot || meeting.personSpotlightBlocker(for: id) != nil)
                Button {
                    meeting.tapRoomSpotlight(id, additive: true)
                } label: {
                    Text(verbatim: UIText.s("Thêm vào tiêu điểm phòng (%@/9)", "\(meeting.roomSpotlight.count)"))
                }
                .disabled(isRoomSpot || meeting.personSpotlightBlocker(for: id, additive: true) != nil)
                Button {
                    meeting.removeRoomSpotlight(id)
                } label: {
                    Text("Bỏ tiêu điểm phòng")
                }
                .disabled(!isRoomSpot || meeting.roomSpotlightBlocker != nil)
            }
        }
        Divider()
        Button {
            meeting.performStage(.setHidden(id, !isHidden))
        } label: {
            Text(
                verbatim: isHidden ? String(localized: "Hiện lại trên sân khấu") : String(localized: "Ẩn khỏi sân khấu")
            )
        }
        if case .participant = id {
            Button {
                onRename(id)
            } label: {
                Text("Đổi tên hiện…")
            }
            if let name = state.members[id]?.name, state.displayNames[name] != nil {
                Button {
                    meeting.performStage(.rename(id, nil))
                } label: {
                    Text("Dùng lại tên trong Zoom")
                }
            }
        }
        Divider()
        Button {
        } label: {
            Text("Tắt tiếng người này (đợt 3)")
        }
        .disabled(true)
    }
}

// MARK: - Cột Người dự

/// Cột Người dự: tìm theo tên, nhóm Trên sân khấu, Đang ẩn, Mới vào chờ mở khoá; mỗi dòng có Tiêu điểm và Ẩn hiện.
private struct StageBoardRail: View {
    @Binding var query: String
    let onRename: (StageTileID) -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let board = environment.zoomMeeting.board
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Người dự").font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Text(verbatim: "\(board.state.order.count)").font(Typography.number).foregroundStyle(Palette.text3)
                Spacer()
            }
            .help(Text("Không tính các người dự Oneway Studio của Hệ thống"))
            RoomSpotlightBand()
            TextField(text: $query) { Text("Tìm tên") }
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    group(String(localized: "Trên sân khấu"), ids: board.onStage)
                    group(String(localized: "Đang ẩn"), ids: board.hidden)
                    group(String(localized: "Mới vào, chờ mở khoá"), ids: board.waiting)
                }
            }
        }
        .padding(12)
        .background(Palette.bgWindow)
    }

    @ViewBuilder
    private func group(_ title: String, ids: [StageTileID]) -> some View {
        let state = environment.zoomMeeting.board.state
        let needle = VietText.fold(query)
        let shown = needle.isEmpty ? ids : ids.filter { VietText.fold(state.displayName(of: $0)).contains(needle) }
        if !shown.isEmpty {
            HStack {
                Text(verbatim: title).font(Typography.small).foregroundStyle(Palette.text3)
                Text(verbatim: "\(shown.count)").font(Typography.numberSmall).foregroundStyle(Palette.text3)
            }
            .padding(.top, 8)
            ForEach(shown, id: \.self) { id in
                StageBoardRow(id: id, onRename: onRename)
            }
        }
    }
}

private struct StageBoardRow: View {
    let id: StageTileID
    let onRename: (StageTileID) -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        let meeting = environment.zoomMeeting
        let state = meeting.board.state
        let name = state.displayName(of: id)
        let member = state.members[id]
        let isHidden = state.hidden.contains(id)
        let isSpot = state.spotlit.contains(id)
        HStack(spacing: 8) {
            Text(verbatim: StageBoardRow.initials(name))
                .font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.text)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Palette.bgPressed))
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name).font(Typography.control).foregroundStyle(Palette.text).lineLimit(1)
                Text(verbatim: subtitle(state: state, member: member, name: name))
                    .font(Typography.small)
                    .foregroundStyle(state.speaker == id ? Palette.ok : Palette.text3)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            // Tiêu điểm phòng Zoom (TZ.20) đứng trước ngôi sao của LED; màn chia sẻ không đặt được, giữ chỗ cho thẳng cột.
            // Cầu nối cũ không biết lệnh: ẩn hẳn, dòng giữ như trước.
            if meeting.roomSpotlightAvailable {
                if case .participant = id {
                    RoomSpotlightButton(id: id)
                } else {
                    Color.clear.frame(width: Metrics.controlHeightSmall, height: Metrics.controlHeightSmall)
                }
            }
            IconButton(systemImage: isSpot ? "star.fill" : "star", label: "Tiêu điểm", isOn: isSpot, small: true) {
                meeting.performStage(.toggleSpotlight(id))
            }
            IconButton(
                systemImage: isHidden ? "eye.slash" : "eye",
                label: LocalizedStringKey(
                    isHidden ? String(localized: "Hiện lại") : String(localized: "Ẩn khỏi sân khấu")),
                small: true
            ) {
                meeting.performStage(.setHidden(id, !isHidden))
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .opacity(isHidden ? 0.6 : 1)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(isHovered ? Palette.bgHover : .clear))
        .onHover { isHovered = $0 }
        .contextMenu { StageTileMenu(id: id, onRename: onRename) }
    }

    private func subtitle(state: StageState, member: StageMember?, name: String) -> String {
        if state.speaker == id { return "đang nói" }
        if case .share = id { return String(localized: "màn chia sẻ") }
        if member?.hasLeft == true { return "đã rời phòng, giữ chỗ" }
        if member?.hasVideo == false { return "tắt camera" }
        if let original = member?.name, original != name { return "trong Zoom: \(original)" }
        return "Zoom"
    }

    /// Chữ đầu của tên (bỏ danh xưng "Mục sư", "Anh", "Chị"…), tối đa hai chữ.
    static func initials(_ name: String) -> String {
        // giữ tiếng Việt: danh xưng để tách tên người dự, là dữ liệu
        let titles: Set<String> = ["mục", "sư", "pastor", "cô", "anh", "chị", "em", "thầy", "ông", "bà", "gia", "đình"]
        let words = name.split(separator: " ").map(String.init)
        let kept = words.filter { !titles.contains($0.lowercased()) }
        let source = kept.isEmpty ? words : kept
        return source.suffix(2).compactMap { $0.first.map { String($0).uppercased() } }.joined()
    }
}

/// Bảng nhỏ "Chuyển động" của Bảng Sân khấu: tốc độ, kiểu chuyển, khe giữa ô, bo góc. Đổi là áp ngay lên LED và
/// được lưu cùng bố cục khi bấm Lưu bố cục.
struct StageMotionPanel: View {
    let meeting: ZoomMeetingController

    var body: some View {
        let motion = meeting.stageMotion
        VStack(alignment: .leading, spacing: 12) {
            Text("Chuyển động Sân khấu").font(Typography.bodyStrong).foregroundStyle(Palette.text)
            row(String(localized: "Kiểu"), Self.options(StageMotionStyle.allCases, \.title), \.style, motion)
            row(String(localized: "Tốc độ"), Self.options(StageMotion.paces, \.title), \.pace, motion)
                .disabled(motion.style == .cut)
                .opacity(motion.style == .cut ? 0.5 : 1)
            row(String(localized: "Khe giữa ô"), Self.options(StageGap.allCases, \.title), \.gap, motion)
            row(String(localized: "Bo góc"), Self.options(StageCorner.allCases, \.title), \.corner, motion)
            HStack {
                Text("Lưu bố cục thì giữ cả chuyển động này.")
                    .font(Typography.caption).foregroundStyle(Palette.text3)
                Spacer(minLength: 8)
                Button {
                    meeting.setStageMotion(.standard)
                } label: {
                    Text("Về mặc định")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .disabled(motion == .standard)
            }
        }
        .padding(16)
        .frame(width: 380)
        .background(Palette.bgPanel)
    }

    private static func options<Value: Hashable>(
        _ values: [Value], _ title: KeyPath<Value, String>
    ) -> [SegmentedChoice<Value>.Option] {
        values.map { SegmentedChoice<Value>.Option(value: $0, title: $0[keyPath: title]) }
    }

    private func row<Value: Hashable>(
        _ title: String, _ options: [SegmentedChoice<Value>.Option], _ key: WritableKeyPath<StageMotion, Value>,
        _ motion: StageMotion
    ) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: title).font(Typography.control).foregroundStyle(Palette.text2)
                .frame(width: 80, alignment: .leading)
            SegmentedChoice(
                options: options,
                selection: Binding(
                    get: { motion[keyPath: key] },
                    set: { value in
                        var next = meeting.stageMotion
                        next[keyPath: key] = value
                        meeting.setStageMotion(next)
                    }),
                accessibilityTitle: Text(verbatim: title)
            )
            .frame(height: 26)
        }
    }
}

/// Người tắt camera ở Lưới (Phuoc 2026-12-11): mặc định thành hàng thẻ tên ở dưới; vẫn chọn được Lưới đủ mọi người.
private enum NoVideoPlacement: CaseIterable, Hashable {
    case row
    case grid
    case hidden

    init(_ state: StageState) {
        if state.hidesNoVideo {
            self = .hidden
        } else {
            self = state.rowsNoVideo ? .row : .grid
        }
    }

    var title: String {
        switch self {
        case .row: String(localized: "Hàng dưới")
        case .grid: String(localized: "Trong lưới")
        case .hidden: String(localized: "Ẩn")
        }
    }
}
