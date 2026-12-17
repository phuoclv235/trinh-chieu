import AppKit
import CoreModel
import LibraryStore
import SwiftUI

/// Cửa sổ "Cảnh đầu ra" (TB.2 bản tối giản cho sự kiện 2026-12-03, theo mẫu `design/looks.html`): cột trái là danh
/// sách cảnh (tạo mới, nhân bản, đổi tên, xoá), giữa là khung vẽ thu nhỏ của đầu ra chính để kéo dời và kéo tám tay
/// nắm đổi cỡ từng vùng, phải là thuộc tính vùng đang chọn (ô số, ẩn hiện).
///
/// Bản nháp (TB.2 PR 2 theo kế hoạch `plans/giai-doan-1b/TB.2-T1.14-phan-con-lai.md`, Q2 phương án A): cảnh đang lên
/// ít nhất một đầu ra thì mọi chỉnh sửa nằm ở bản nháp, đầu ra không đổi cho tới khi bấm "Áp dụng lên màn" (`⌘↩`);
/// cảnh không lên màn thì tự lưu như trước. Hoàn tác, làm lại (`⌘Z`, `⇧⌘Z`) một bước mỗi lần thả tay. Đóng cửa sổ thì
/// bản nháp giữ trong bộ nhớ (`AppEnvironment.lookEditorDraft`), mở lại là còn.
struct OutputLookEditorWindow: View {
    static let windowID = "output-looks"
    /// Cảnh đang mở trong trình soạn (UUID dạng chuỗi), chung với dải Cảnh: "Sửa trong trình soạn cảnh" đặt khoá này
    /// rồi mở cửa sổ. Trình soạn chỉ soạn, không đổi cảnh trên LED (Phuoc 2026-12-03, sau thử #122).
    static let selectionKey = "lookEditor.selectedLook"

    @Environment(AppEnvironment.self) private var environment
    @State private var look: OutputLook?
    /// Bản soạn có hoàn tác của cảnh đang mở; `look` là bản đang hiện (kể cả lúc đang kéo, chưa thả tay).
    @State private var editor: DocumentEditor<OutputLook>?
    /// Bản thư viện của cảnh đang mở: khác bản soạn là có bản nháp.
    @State private var saved: OutputLook?
    /// Độ sâu chồng hoàn tác lúc lưu hoặc áp dụng gần nhất, để đếm "n thay đổi".
    @State private var savedDepth = 0
    /// Việc đang chờ bạn quyết vì cảnh đang mở còn bản nháp.
    @State private var pendingAction: PendingAction?
    /// Dòng báo sau lần Áp dụng (đang đóng băng).
    @State private var applyNote: String?
    @AppStorage(OutputLookEditorWindow.selectionKey) private var requestedID = ""
    @State private var selectedRegionID: UUID?
    @State private var confirmDelete = false
    /// Lỗi của lần xoá gần nhất; hiện thay dòng hướng dẫn ở đầu khung vẽ.
    @State private var deleteError: String?
    /// Đầu ra đang soạn (thẻ LED, Cửa sổ phát); máy nhớ.
    @AppStorage("lookEditor.target") private var targetRaw = OutputTarget.program.rawValue

    /// Khung vẽ khi chưa gắn màn: màn LED 4K của hội trường.
    static let ledCanvas = PixelSize(width: 3840, height: 2160)

    var body: some View {
        let onAirID = environment.currentLookID(for: target)
        HStack(spacing: 0) {
            lookList(onAirID: onAirID)
                .frame(width: 252)
            Divider()
            VStack(spacing: 0) {
                header
                Divider()
                if let look {
                    if hasDraft || applyNote != nil {
                        draftBar(look)
                        Divider()
                    }
                    LookCanvas(
                        look: look, area: area, hiddenLabel: hiddenLabel, selection: $selectedRegionID
                    ) { updated in
                        commit(updated)
                    } preview: { updated in
                        self.look = updated
                    }
                    .onDeleteCommand { deleteSelectedRegion() }
                    .onExitCommand { selectedRegionID = nil }
                    .padding(24)
                } else {
                    Spacer()
                }
            }
            .frame(maxWidth: .infinity)
            .background(Palette.bgStage)
            Divider()
            inspector
                .frame(width: 288)
        }
        .frame(minWidth: 1180, minHeight: 640)
        .background(Palette.bgWindow)
        .disabled(environment.show == nil)
        .onAppear { load(UUID(uuidString: requestedID) ?? onAirID) }
        .onChange(of: requestedID) { _, raw in
            if let id = UUID(uuidString: raw), look?.id != id { perform(.select(id)) }
        }
        .onChange(of: targetRaw) { _, _ in
            perform(.select(environment.currentLookID(for: target)))
        }
        .onChange(of: environment.show?.state.isFrozen) { _, frozen in
            // Bỏ đóng băng: đưa bản đã áp dụng lên màn.
            if frozen == false, applyNote != nil { pushToOutputs() }
        }
        .confirmationDialog(
            Text(verbatim: "Cảnh \"\(look?.name ?? "")\" còn \(changeCount) thay đổi chưa lên màn"),
            isPresented: Binding(get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } })
        ) {
            Button {
                applyDraft()
                runPending()
            } label: {
                Text(verbatim: "Áp dụng lên màn rồi tiếp")
            }
            Button(role: .destructive) {
                discardDraft()
                runPending()
            } label: {
                Text(verbatim: "Bỏ thay đổi")
            }
            Button(role: .cancel) {
                pendingAction = nil
            } label: {
                Text(verbatim: "Ở lại cảnh này")
            }
        }
        .confirmationDialog(
            Text(verbatim: "Xoá cảnh \"\(look?.name ?? "")\"?"), isPresented: $confirmDelete
        ) {
            Button(role: .destructive) {
                deleteCurrent()
            } label: {
                Text(verbatim: "Chuyển vào thùng rác")
            }
            Button(role: .cancel) {
            } label: {
                Text(verbatim: "Giữ lại")
            }
        } message: {
            Text(
                verbatim: "Cảnh vào thùng rác của thư viện, lấy lại được. "
                    + "Màn LED chuyển về \"Toàn màn\" nếu đang dùng cảnh này.")
        }
    }

    // MARK: - Cột trái

    private func lookList(onAirID: UUID) -> some View {
        let looks = environment.availableLooks(for: target)
        return VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    sectionTitle("Dựng sẵn")
                    ForEach(looks.filter(\.builtIn)) { item in
                        lookRow(item, onAir: item.id == onAirID)
                    }
                    sectionTitle("Của Hội Thánh")
                    ForEach(looks.filter { !$0.builtIn }) { item in
                        lookRow(item, onAir: item.id == onAirID)
                    }
                }
                .padding(8)
            }
            Divider()
            HStack(spacing: 6) {
                Button {
                    perform(.create)
                } label: {
                    Text(verbatim: "Cảnh mới")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                Button {
                    if let look { duplicate(look) }
                } label: {
                    Text(verbatim: "Nhân bản")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .keyboardShortcut("d", modifiers: .command)
                Spacer()
                Button {
                    confirmDelete = true
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .disabled(look?.builtIn ?? true)
                .help(Text(verbatim: "Xoá cảnh"))
            }
            .padding(8)
        }
        .background(Palette.bgPanel)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(verbatim: title)
            .font(Typography.caption)
            .foregroundStyle(Palette.text3)
            .padding(.horizontal, 8)
            .padding(.top, 10)
            .padding(.bottom, 4)
    }

    private func lookRow(_ item: OutputLook, onAir: Bool) -> some View {
        Button {
            select(item.id)
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(onAir ? Palette.accent : Color.clear)
                    .frame(width: 6, height: 6)
                Text(verbatim: item.name)
                    .font(Typography.body)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .fill(item.id == look?.id ? Palette.accentSoft : Color.clear))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Thanh trên khung vẽ

    private var header: some View {
        HStack(spacing: 10) {
            Text(verbatim: "Cảnh đầu ra").font(Typography.columnTitle).foregroundStyle(Palette.text)
            targetPicker
            if let look {
                Text(verbatim: "\(Int(look.canvasSize.width.rounded())) × \(Int(look.canvasSize.height.rounded()))")
                    .font(Typography.number).foregroundStyle(Palette.text3)
                if look.builtIn {
                    Text(verbatim: "Bố cục dựng sẵn chỉ xem. Nhân bản để chỉnh.")
                        .font(Typography.caption).foregroundStyle(Palette.text2)
                    Button {
                        duplicate(look)
                    } label: {
                        Text(verbatim: "Nhân bản")
                    }
                    .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                } else if let deleteError {
                    Text(verbatim: deleteError)
                        .font(Typography.caption).foregroundStyle(Palette.warn)
                        .lineLimit(1)
                } else {
                    Text(verbatim: "Kéo để dời, kéo tay nắm để đổi cỡ, ⇧ giữ tỉ lệ, phím mũi tên dời 1 điểm ảnh.")
                        .font(Typography.caption).foregroundStyle(Palette.text3)
                        .lineLimit(1)
                }
            }
            Spacer()
            undoButtons
            if let look {
                if environment.currentLookID(for: target) == look.id {
                    Text(verbatim: "Đang lên " + Self.targetName(target))
                        .font(Typography.caption).foregroundStyle(Palette.accent)
                } else {
                    // Soạn không đổi LED; muốn chiếu cảnh này thì bấm hẳn nút này (hoặc dùng dải Cảnh).
                    Button {
                        if hasDraft { saveDocument() }
                        environment.setOutputLook(target, lookID: look.id)
                    } label: {
                        Text(verbatim: "Lên " + Self.targetName(target))
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .help(Text(verbatim: "Chiếu cảnh này lên " + Self.targetName(target) + " ngay"))
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .background(Palette.bgPanel)
    }

    // MARK: - Cột phải

    private var inspector: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let look {
                    if !look.builtIn {
                        Text(verbatim: "Tên cảnh").font(Typography.caption).foregroundStyle(Palette.text3)
                        LookNameField(name: look.name) { name in
                            var updated = look
                            updated.name = name
                            commit(updated)
                        }
                    }
                    Text(verbatim: "Vùng (trên cùng ở đầu)").font(Typography.caption).foregroundStyle(Palette.text3)
                    ForEach(Array(look.regions.reversed())) { region in
                        regionRow(region, in: look)
                    }
                    if !look.builtIn {
                        addRegionMenu(look)
                    }
                    if let id = selectedRegionID, let region = look.regions.first(where: { $0.id == id }) {
                        regionActions(region, in: look)
                    }
                    if let id = selectedRegionID, let region = look.regions.first(where: { $0.id == id }),
                        region.component.allowsBleed
                    {
                        bleedToggle(region, in: look)
                    }
                    if let id = selectedRegionID, let region = look.regions.first(where: { $0.id == id }),
                        region.component == .slide
                    {
                        bandToggle(region, in: look)
                    }
                    if let id = selectedRegionID, let region = look.regions.first(where: { $0.id == id }),
                        case .input(let source) = region.component, source.isCamera
                    {
                        cutoutToggle(region, camera: source, in: look)
                    }
                    if let id = selectedRegionID, let frame = look.pixelFrame(of: id, area: area) {
                        Divider()
                        frameFields(frame, regionID: id, in: look)
                            // Đổi vùng: dựng lại ô số, để ô đang gõ không giữ số vùng cũ rồi ghi nhầm.
                            .id(id)
                        if let region = look.regions.first(where: { $0.id == id }) {
                            alignButtons(region, in: look)
                            fitPicker(region, in: look)
                        }
                    }
                    if let id = selectedRegionID, let region = look.regions.first(where: { $0.id == id }) {
                        Divider()
                        LookEffectsPanel(
                            filters: region.filters, editable: !look.builtIn && !region.locked,
                            canBlur: look.canBlur(id)
                        ) { filters, committed in
                            var updated = look
                            updated.setFilters(filters, of: id)
                            if committed {
                                commit(updated)
                            } else {
                                self.look = updated
                            }
                        }
                    }
                    Divider()
                    blindZoneToggle(look)
                    ForEach(LookEditing.check(look).filter { $0.severity == .warning }) { issue in
                        Text(verbatim: OutputLookQuickEditor.message(for: issue.kind))
                            .font(Typography.caption).foregroundStyle(Palette.warn)
                        if issue.kind == .captionsOverSlide, !look.builtIn {
                            Button {
                                var updated = look
                                updated.moveCaptionsBelowSlide(area: area)
                                commit(updated)
                            } label: {
                                Text(verbatim: "Dời phụ đề xuống dưới chữ")
                            }
                            .buttonStyle(ControlButtonStyle(small: true))
                        }
                    }
                    if look.usesBlindZone && Self.showsText(look) {
                        Text(verbatim: "Chữ có thể bị che ở phần khuất.")
                            .font(Typography.caption).foregroundStyle(Palette.warn)
                    }
                }
            }
            .padding(14)
        }
        .background(Palette.bgPanel)
    }

    private func regionRow(_ region: LookRegion, in look: OutputLook) -> some View {
        HStack(spacing: 8) {
            Toggle(
                isOn: Binding(
                    get: { region.visible },
                    set: { visible in
                        var updated = look
                        updated.setVisible(visible, of: region.id)
                        commit(updated)
                    })
            ) {
                Text(verbatim: "Hiện")
            }
            .labelsHidden()
            .toggleStyle(.checkbox)
            .disabled(look.builtIn)
            Button {
                selectedRegionID = region.id
            } label: {
                Text(verbatim: OutputLookQuickEditor.title(of: region))
                    .font(Typography.body)
                    .foregroundStyle(region.visible ? Palette.text : Palette.text3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)
                    .frame(height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: Metrics.radius)
                            .fill(region.id == selectedRegionID ? Palette.accentSoft : Color.clear)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                var updated = look
                updated.setLocked(!region.locked, of: region.id)
                commit(updated)
            } label: {
                Image(systemName: region.locked ? "lock.fill" : "lock.open")
                    .foregroundStyle(region.locked ? Palette.text : Palette.text3)
            }
            .buttonStyle(.plain)
            .disabled(look.builtIn)
            .help(Text(verbatim: region.locked ? "Mở khoá chỗ" : "Khoá chỗ: không kéo, không đổi cỡ"))
        }
    }

    /// Thêm vùng Clip hoặc Lớp phủ để bố cục chỗ media của hai lớp này hiện ra (vai đã có vùng thì ẩn); "Nguồn vào"
    /// có Camera chính và từng camera của máy (TV.2 PR 2, mẫu `looks.html` `cam-add`).
    private func addRegionMenu(_ look: OutputLook) -> some View {
        let options: [(LookComponent, String)] = [(.clip, "Vùng Clip"), (.foreground, "Vùng Lớp phủ")]
        let missing = options.filter { look.region(for: $0.0) == nil }
        let cameras = environment.captureSources.list.cameras
        return Menu {
            ForEach(missing, id: \.1) { option in
                Button {
                    add(option.0, to: look)
                } label: {
                    Text(verbatim: option.1)
                }
            }
            Section {
                Button {
                    add(.input(.mainCamera), to: look)
                } label: {
                    Label("Camera chính", systemImage: "video")
                }
                ForEach(cameras) { camera in
                    Button {
                        add(.input(camera.id), to: look)
                    } label: {
                        Text(verbatim: camera.name.isEmpty ? "Camera" : camera.name)
                    }
                }
                if cameras.isEmpty {
                    Text(verbatim: "Chưa có camera. Thêm ở khung Media › Nguồn vào")
                }
            } header: {
                Text(verbatim: "Nguồn vào")
            }
        } label: {
            Text(verbatim: "Thêm vùng")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .font(Typography.control)
    }

    private func add(_ component: LookComponent, to look: OutputLook) {
        var updated = look
        let aspect: Double? = if case .input = component { 16.0 / 9.0 } else { nil }
        if let id = updated.addRegion(component, aspect: aspect) {
            commit(updated)
            selectedRegionID = id
        }
    }

    /// "Chữ dàn theo vùng" (TV.2): chỉ lấy chữ của trang, dàn lại cho vừa vùng; dùng cho dải chữ dưới hình camera.
    private func bandToggle(_ region: LookRegion, in look: OutputLook) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(
                isOn: Binding(
                    get: { region.textLayout == .band },
                    set: { on in
                        var updated = look
                        if let index = updated.regions.firstIndex(where: { $0.id == region.id }) {
                            updated.regions[index].textLayout = on ? .band : nil
                        }
                        commit(updated)
                    })
            ) {
                Text(verbatim: "Chữ dàn theo vùng").font(Typography.body).foregroundStyle(Palette.text)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(look.builtIn || region.locked)
            Text(
                verbatim:
                    "Lấy chữ của trang, dàn lại vừa vùng này (dải chữ dưới hình camera). Tắt: thu nhỏ cả trang vào vùng."
            )
            .font(Typography.caption).foregroundStyle(Palette.text3)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "Tách nền người" (TV.5, mẫu `looks.html` trạng thái `cutout`): vùng camera chỉ giữ người, nền trang vẽ bên dưới.
    /// Dòng trạng thái nói camera của vùng có cho phép không, hay máy đang bận.
    private func cutoutToggle(_ region: LookRegion, camera: InputSourceID, in look: OutputLook) -> some View {
        let sources = environment.captureSources
        let resolved = camera == .mainCamera ? sources.list.mainCameraID : camera
        let source = resolved.flatMap { sources.list[$0] }
        let notice = resolved.flatMap { sources.cutoutNotices[$0] }
        return VStack(alignment: .leading, spacing: 4) {
            Toggle(
                isOn: Binding(
                    get: { region.cutout != nil },
                    set: { on in
                        var updated = look
                        if let index = updated.regions.firstIndex(where: { $0.id == region.id }) {
                            updated.regions[index].cutout = on ? .person : nil
                        }
                        commit(updated)
                    })
            ) {
                HStack(spacing: 6) {
                    Text(verbatim: "Tách nền người").font(Typography.body).foregroundStyle(Palette.text)
                    Pill(text: "Thử nghiệm", foreground: Palette.text2, background: Palette.bgHover)
                }
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(look.builtIn || region.locked)
            .accessibilityLabel(Text(verbatim: "Tách nền người"))
            Text(
                verbatim: region.cutout != nil
                    ? "Chỉ giữ người, bỏ phông phía sau. Chỉ có tác dụng với camera đã bật Tách nền; máy bận thì tự về nguyên khung."
                    : "Bật để bỏ phông sau người, đặt người lên nền trang và chữ. Cần bật Tách nền ở camera trước."
            )
            .font(Typography.caption).foregroundStyle(Palette.text3)
            .fixedSize(horizontal: false, vertical: true)
            if region.cutout != nil {
                cutoutStatus(source: source, notice: notice)
            }
        }
    }

    @ViewBuilder private func cutoutStatus(source: InputSource?, notice: CutoutNotice?) -> some View {
        if let source, !source.allowsCutout {
            statusLine(
                "\(source.name.isEmpty ? "Camera" : source.name) chưa bật Tách nền",
                detail:
                    "Vùng đang hiện nguyên khung camera. Bật ở khung Media › Nguồn vào › chuột phải camera › Thiết lập.",
                color: Palette.late)
        } else if let notice, notice != .lowered {
            statusLine(
                notice == .suspended ? "Tách nền đã tắt cho buổi này" : "Tách nền tạm tắt vì máy bận",
                detail: notice.text, color: Palette.late)
        } else if let source {
            statusLine(
                "Đang tách nền · mức \(notice == .lowered || source.cutoutQuality == .fast ? "Nhẹ" : "Cân bằng")",
                detail: "Nền trang vẫn vẽ bên dưới người. Bản xem trước, hình gửi Zoom và bản ghi giống nhau.",
                color: Palette.ok)
        }
    }

    private func statusLine(_ title: String, detail: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7).padding(.top, 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(Typography.caption.weight(.semibold)).foregroundStyle(Palette.text)
                Text(verbatim: detail).font(Typography.caption).foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Nhân bản, đưa lên, đưa xuống, xoá vùng đang chọn. Nhân bản nền: video dùng chung một lần giải mã, đặt ngay
    /// trên vùng gốc, để thu nhỏ bản sao và làm tối vùng gốc phía dưới.
    private func regionActions(_ region: LookRegion, in look: OutputLook) -> some View {
        let editable = !look.builtIn && !region.locked
        let index = look.regions.firstIndex { $0.id == region.id } ?? 0
        return HStack(spacing: 6) {
            Button {
                var updated = look
                if let copy = updated.duplicateRegion(region.id) {
                    commit(updated)
                    selectedRegionID = copy
                }
            } label: {
                Text(verbatim: "Nhân bản vùng")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .disabled(look.builtIn || !region.component.allowsCopies)
            .help(Text(verbatim: "Bản sao cùng nguồn, nằm ngay trên vùng này"))
            Button {
                var updated = look
                updated.bringForward(region.id)
                commit(updated)
            } label: {
                Image(systemName: "arrow.up")
            }
            .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            .disabled(!editable || index >= look.regions.count - 1)
            .help(Text(verbatim: "Đưa lên trên"))
            Button {
                var updated = look
                updated.sendBackward(region.id)
                commit(updated)
            } label: {
                Image(systemName: "arrow.down")
            }
            .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            .disabled(!editable || index == 0)
            .help(Text(verbatim: "Đưa xuống dưới"))
            Spacer()
            Button {
                var updated = look
                updated.removeRegion(region.id)
                selectedRegionID = nil
                commit(updated)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            .disabled(!editable)
            .help(Text(verbatim: "Xoá vùng"))
        }
    }

    private func frameFields(_ frame: PixelRect, regionID: UUID, in look: OutputLook) -> some View {
        let editable = !look.builtIn && look.regions.first { $0.id == regionID }?.locked != true
        let fields: [(String, Double, (inout PixelRect, Double) -> Void)] = [
            ("X", frame.x, { $0.x = $1 }), ("Y", frame.y, { $0.y = $1 }),
            ("Rộng", frame.width, { $0.width = $1 }), ("Cao", frame.height, { $0.height = $1 }),
        ]
        return Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
            ForEach(fields, id: \.0) { field in
                GridRow {
                    Text(verbatim: field.0).font(Typography.caption).foregroundStyle(Palette.text2)
                    LookPixelField(value: field.1, enabled: editable) { value in
                        var updated = look
                        var rect = frame
                        field.2(&rect, value)
                        updated.setPixelFrame(rect, of: regionID, area: area)
                        commit(updated)
                    }
                }
            }
        }
    }

    // MARK: - Đầu ra, căn, cách đặt (TB.2 PR 6)

    private var target: OutputTarget {
        let chosen = OutputTarget(rawValue: targetRaw) ?? .program
        return chosen == .stage ? .program : chosen
    }

    static func targetName(_ target: OutputTarget) -> String {
        switch target {
        case .program: return "LED"
        case .broadcast: return "Cửa sổ phát"
        case .stage: return "Màn hình nhắc"
        }
    }

    /// Thẻ đầu ra đang soạn. Màn hình nhắc mờ: bố cục riêng của màn nhắc làm sau (mẫu `looks.html`).
    private var targetPicker: some View {
        HStack(spacing: 2) {
            ForEach([OutputTarget.program, .broadcast, .stage], id: \.self) { output in
                Button {
                    targetRaw = output.rawValue
                } label: {
                    HStack(spacing: 5) {
                        if environment.currentLookID(for: output) == look?.id, output != .stage {
                            Circle().fill(Palette.accent).frame(width: 5, height: 5)
                        }
                        Text(verbatim: Self.targetName(output))
                    }
                    .font(Typography.caption)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: Metrics.radius)
                            .fill(output == target ? Palette.accentSoft : Color.clear)
                    )
                    .foregroundStyle(output == target ? Palette.text : Palette.text2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(output == .stage)
                .help(Text(verbatim: output == .stage ? "Màn hình nhắc dùng bố cục riêng (có ở bản sau)" : ""))
            }
        }
        .padding(2)
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
    }

    /// Sáu nút căn trong vùng an toàn và "Phủ kín khung".
    private func alignButtons(_ region: LookRegion, in look: OutputLook) -> some View {
        let options: [(LookAlignment, String, String)] = [
            (.left, "align.horizontal.left", "Căn trái"), (.centerX, "align.horizontal.center", "Căn giữa ngang"),
            (.right, "align.horizontal.right", "Căn phải"), (.top, "align.vertical.top", "Căn trên"),
            (.centerY, "align.vertical.center", "Căn giữa dọc"), (.bottom, "align.vertical.bottom", "Căn dưới"),
            (.fill, "arrow.up.left.and.arrow.down.right", "Phủ kín khung"),
        ]
        return HStack(spacing: 2) {
            ForEach(options, id: \.0) { option in
                Button {
                    var updated = look
                    updated.align(region.id, to: option.0, area: area)
                    commit(updated)
                } label: {
                    Image(systemName: option.1)
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .help(Text(verbatim: option.2))
            }
        }
        .disabled(look.builtIn || region.locked)
    }

    /// "Vừa khung" hoặc "Phủ kín" cho nội dung trong vùng; trang chiếu luôn vừa khung.
    @ViewBuilder
    private func fitPicker(_ region: LookRegion, in look: OutputLook) -> some View {
        if region.component != .slide {
            Picker(
                selection: Binding(
                    get: { region.fit == .fill ? ContentFit.fill : ContentFit.fit },
                    set: { fit in
                        var updated = look
                        updated.setFit(fit, of: region.id)
                        commit(updated)
                    })
            ) {
                Text(verbatim: "Vừa khung").tag(ContentFit.fit)
                Text(verbatim: "Phủ kín").tag(ContentFit.fill)
            } label: {
                Text(verbatim: "Nội dung")
            }
            .pickerStyle(.segmented)
            .disabled(look.builtIn || region.locked)
        }
    }

    // MARK: - Phần khuất (TB.4)

    /// Vùng xem chính của đầu ra chính theo Cài đặt: trình soạn dàn vùng trong phần này.
    private var area: ViewingArea {
        environment.viewingArea(for: target)
    }

    /// Nhãn của dải phần khuất trên khung vẽ, theo số mét trong Cài đặt.
    private var hiddenLabel: String {
        let metres = environment.blindZone(for: target).hiddenHeight
        return "Phần khuất · " + Self.metres(metres)
    }

    static func metres(_ value: Double) -> String {
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text.replacingOccurrences(of: ".", with: ",") + " m"
    }

    static let bleedNote =
        "Chỉ có tác dụng khi mép dưới vùng chạm đáy vùng xem chính. Chữ trên vùng vẫn nằm trên phần khuất."
    static let blindZoneNote =
        "Chỉ bật cho cảnh chiếu video toàn màn chấp nhận bị che. Bình thường mọi vùng nằm trong vùng xem chính."

    /// Cảnh có trang chiếu hoặc phụ đề đang hiện.
    static func showsText(_ look: OutputLook) -> Bool {
        look.regions.contains { $0.visible && $0.component.carriesText }
    }

    /// "Tràn xuống phần khuất" của vùng: chỉ nền, mảng màu, ảnh, nguồn vào.
    private func bleedToggle(_ region: LookRegion, in look: OutputLook) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(
                isOn: Binding(
                    get: { region.bleeds },
                    set: { bleeds in
                        var updated = look
                        if let index = updated.regions.firstIndex(where: { $0.id == region.id }) {
                            updated.regions[index].bleed = bleeds == region.component.bleedsByDefault ? nil : bleeds
                        }
                        commit(updated)
                    })
            ) {
                Text(verbatim: "Tràn xuống phần khuất").font(Typography.body).foregroundStyle(Palette.text)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(look.builtIn || region.locked)
            Text(verbatim: Self.bleedNote)
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "Dùng cả phần khuất" của cảnh: cảnh chiếu video toàn màn chấp nhận bị che.
    private func blindZoneToggle(_ look: OutputLook) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(
                isOn: Binding(
                    get: { look.usesBlindZone },
                    set: { uses in
                        var updated = look
                        updated.usesBlindZone = uses
                        commit(updated)
                    })
            ) {
                Text(verbatim: "Dùng cả phần khuất").font(Typography.body).foregroundStyle(Palette.text)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(look.builtIn)
            Text(verbatim: Self.blindZoneNote)
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Việc

    private func load(_ id: UUID) {
        let looks = environment.availableLooks(for: target)
        // Cảnh đã chọn không còn (đã xoá ở nơi khác): mở cảnh đang lên LED thay vì để trống.
        let onAir = environment.currentLookID(for: target)
        let stored = looks.first { $0.id == id } ?? looks.first { $0.id == onAir }
        attach(stored)
        deleteError = nil
        if let look, !look.regions.contains(where: { $0.id == selectedRegionID }) {
            selectedRegionID = nil
        }
    }

    /// Một lần thả tay, gõ số, bấm nút: một bước hoàn tác. Cảnh đang lên màn thì vào bản nháp, không thì lưu.
    private func commit(_ updated: OutputLook) {
        guard !updated.builtIn, let editor else { return }
        editor.apply({ $0 = updated }, actionName: "Sửa cảnh")
        documentDidChange()
    }

    private var canvas: PixelSize {
        environment.outputCanvas(for: target) ?? (target == .program ? Self.ledCanvas : .fullHD)
    }

    /// Lưu cảnh mới và mở để soạn; LED giữ nguyên cảnh đang chiếu.
    private func adopt(_ copy: OutputLook) {
        guard let library = environment.library else { return }
        library.save(copy)
        attach(copy)
        selectedRegionID = nil
        requestedID = copy.id.uuidString
    }

    /// Mở một cảnh để soạn, không đổi LED. Cảnh đang mở còn bản nháp thì hỏi trước.
    private func select(_ id: UUID) {
        guard id != look?.id else { return }
        perform(.select(id))
    }

    private func createNew() {
        var copy = OutputLook.fullScreen(canvas: canvas).duplicated(name: "Cảnh mới")
        copy.setCanvasSize(canvas)
        adopt(copy)
    }

    private func duplicate(_ source: OutputLook) {
        var copy = source.duplicated(name: source.name + " (bản sao)")
        copy.setCanvasSize(canvas)
        adopt(copy)
    }

    private func deleteCurrent() {
        guard let look, !look.builtIn, let library = environment.library else { return }
        // Xoá trước, đổi màn sau: xoá lỗi thì LED giữ nguyên cảnh đang chiếu.
        do {
            try library.moveToTrash([look.id])
        } catch {
            deleteError = "Hệ thống chưa xoá được cảnh này. Cảnh vẫn giữ nguyên trên màn."
            return
        }
        deleteError = nil
        // Cảnh đã vào thùng rác: bỏ bản nháp của nó, không hỏi lại khi mở cảnh khác.
        if environment.lookEditorDraft?.id == look.id { environment.lookEditorDraft = nil }
        editor = nil
        saved = nil
        for output in OutputTarget.allCases where environment.currentLookID(for: output) == look.id {
            environment.setOutputLook(output, lookID: OutputLook.fullScreenID)
        }
        select(environment.currentLookID(for: target))
    }
}

// MARK: - Bản nháp và hoàn tác

extension OutputLookEditorWindow {
    /// Việc đổi cảnh đang mở, chờ bạn quyết khi còn bản nháp.
    enum PendingAction: Equatable {
        case select(UUID)
        case create
    }

    /// Có thay đổi chưa lên màn.
    var hasDraft: Bool {
        guard let document = editor?.document, let saved else { return false }
        return !document.builtIn && document != saved
    }

    var changeCount: Int {
        guard let editor else { return 0 }
        return DraftPolicy.displayedChangeCount(
            steps: editor.changeCount(sinceDepth: savedDepth), differsFromSaved: hasDraft)
    }

    /// Các đầu ra đang dùng cảnh đang mở.
    var onAirTargets: Set<OutputTarget> {
        guard let id = look?.id, let state = environment.show?.state else { return [] }
        return state.targets(showingLook: id)
    }

    /// Mở `stored` để soạn; còn bản nháp trong bộ nhớ của đúng cảnh này thì nạp lại (hoàn tác về bản thư viện được).
    func attach(_ stored: OutputLook?) {
        applyNote = nil
        guard let stored else {
            editor = nil
            saved = nil
            look = nil
            return
        }
        let editor = DocumentEditor(document: stored)
        saved = stored
        savedDepth = 0
        if let draft = environment.lookEditorDraft, draft.id == stored.id, !stored.builtIn {
            editor.apply({ $0 = draft }, actionName: "Bản nháp")
        }
        self.editor = editor
        look = editor.document
        if let selected = selectedRegionID, !editor.document.regions.contains(where: { $0.id == selected }) {
            selectedRegionID = nil
        }
    }

    /// Sau mỗi thay đổi của bản soạn (sửa, hoàn tác, làm lại): cập nhật hình và chọn nơi đi theo `DraftPolicy`.
    func documentDidChange() {
        guard let editor else { return }
        let document = editor.document
        look = document
        if let selected = selectedRegionID, !document.regions.contains(where: { $0.id == selected }) {
            selectedRegionID = nil
        }
        guard !document.builtIn, let saved else { return }
        let differs = document != saved
        let route = DraftPolicy.route(
            mode: .manualApply, isOnAir: !onAirTargets.isEmpty,
            hasDraft: environment.lookEditorDraft?.id == document.id)
        if route == .saveToLibrary || !differs {
            if differs { saveDocument() }
            environment.lookEditorDraft = nil
        } else {
            environment.lookEditorDraft = document
        }
    }

    /// Ghi bản soạn vào thư viện, không đụng đầu ra.
    func saveDocument() {
        guard let editor, !editor.document.builtIn, let library = environment.library else { return }
        library.save(editor.document)
        saved = editor.document
        savedDepth = editor.undoDepth
        environment.lookEditorDraft = nil
    }

    /// "Áp dụng lên màn": lưu rồi dựng lại mọi đầu ra đang dùng cảnh (hoà tan theo mẫu trình bày).
    func applyDraft() {
        guard hasDraft else { return }
        saveDocument()
        pushToOutputs()
    }

    func pushToOutputs() {
        guard let id = look?.id else { return }
        applyNote = nil
        for target in onAirTargets.sorted(by: { $0.rawValue < $1.rawValue }) {
            let applied = environment.setOutputLook(target, lookID: id)
            if !applied, environment.show?.state.isFrozen == true {
                applyNote = "Đang đóng băng, bố cục sẽ lên màn khi bỏ đóng băng."
            }
        }
    }

    /// "Bỏ thay đổi": về đúng bản đang trên màn (bản thư viện).
    func discardDraft() {
        guard let saved, let editor else { return }
        editor.reset(to: saved)
        savedDepth = 0
        environment.lookEditorDraft = nil
        documentDidChange()
    }

    func undo() {
        editor?.undo()
        documentDidChange()
    }

    func redo() {
        editor?.redo()
        documentDidChange()
    }

    /// `⌫` trên khung vẽ: xoá vùng đang chọn (không áp cho vùng khoá, cảnh dựng sẵn).
    func deleteSelectedRegion() {
        guard let look, let id = selectedRegionID, LookCanvasRules.canEdit(id, in: look) else { return }
        var updated = look
        updated.removeRegion(id)
        selectedRegionID = nil
        commit(updated)
    }

    /// Đổi cảnh hoặc tạo cảnh: còn bản nháp thì hỏi trước.
    func perform(_ action: PendingAction) {
        if hasDraft {
            pendingAction = action
            return
        }
        pendingAction = action
        runPending()
    }

    func runPending() {
        guard let action = pendingAction else { return }
        pendingAction = nil
        switch action {
        case .select(let id):
            requestedID = id.uuidString
            load(id)
        case .create:
            createNew()
        }
    }

    var undoButtons: some View {
        HStack(spacing: 4) {
            Button {
                undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!(editor?.canUndo ?? false))
            .help(Text(verbatim: "Hoàn tác ⌘Z"))
            Button {
                redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
            }
            .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!(editor?.canRedo ?? false))
            .help(Text(verbatim: "Làm lại ⇧⌘Z"))
        }
    }

    /// Dải bản nháp trên khung vẽ (mẫu `looks.html`: "Trên màn: …", "Bản nháp · n thay đổi").
    func draftBar(_ look: OutputLook) -> some View {
        HStack(spacing: 10) {
            Circle().fill(Palette.accent).frame(width: 6, height: 6)
            Text(verbatim: "Trên màn: " + Self.targetNames(onAirTargets))
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .lineLimit(1)
            if hasDraft {
                Text(verbatim: "Bản nháp · \(changeCount) thay đổi")
                    .font(Typography.caption).foregroundStyle(Palette.text)
            }
            if let applyNote {
                Text(verbatim: applyNote).font(Typography.caption).foregroundStyle(Palette.warn).lineLimit(1)
            }
            Spacer()
            if hasDraft {
                Button {
                    discardDraft()
                } label: {
                    Text(verbatim: "Bỏ thay đổi")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                Button {
                    applyDraft()
                } label: {
                    Text(verbatim: "Áp dụng lên màn")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                .keyboardShortcut(.return, modifiers: .command)
                .help(Text(verbatim: "Áp dụng lên màn ⌘↩"))
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 36)
        .background(Palette.bgPanel)
    }

    /// Tên đầu ra cho dải nháp, theo thứ tự cố định.
    nonisolated static func targetNames(_ targets: Set<OutputTarget>) -> String {
        let names: [(OutputTarget, String)] = [
            (.program, "LED"), (.broadcast, "Cửa sổ phát"), (.stage, "Màn hình nhắc"),
        ]
        let shown = names.filter { targets.contains($0.0) }.map(\.1)
        return shown.isEmpty ? "không đầu ra nào" : shown.joined(separator: ", ")
    }
}

/// Quy tắc sửa vùng dùng chung cho khung vẽ và cửa sổ.
enum LookCanvasRules {
    /// Vùng sửa được: cảnh tự tạo và vùng không khoá.
    static func canEdit(_ regionID: UUID, in look: OutputLook) -> Bool {
        !look.builtIn && look.regions.first { $0.id == regionID }?.locked == false
    }
}

// MARK: - Khung vẽ

/// Khung vẽ thu nhỏ đúng tỉ lệ đầu ra. Kéo vùng để dời, kéo tay nắm để đổi cỡ (hút vào mép, tâm khung vẽ, vùng an
/// toàn và các vùng khác qua `LookEditing`), phím mũi tên dời 1 điểm ảnh (⇧: 10). `preview` nhận bố cục trong lúc
/// kéo, `commit` khi thả tay.
private struct LookCanvas: View {
    let look: OutputLook
    /// Vùng xem chính của đầu ra (TB.4): vùng dàn trong phần trên, phần khuất là dải kẻ sọc ở dưới.
    let area: ViewingArea
    let hiddenLabel: String
    @Binding var selection: UUID?
    let commit: (OutputLook) -> Void
    let preview: (OutputLook) -> Void

    @State private var dragStart: (look: OutputLook, frame: PixelRect)?
    @State private var guides: [CanvasGuide] = []
    @FocusState private var focused: Bool

    var body: some View {
        GeometryReader { proxy in
            let scale = Self.scale(for: look.canvasSize, in: proxy.size)
            let size = CGSize(width: look.canvasSize.width * scale, height: look.canvasSize.height * scale)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.black)
                    .onTapGesture { selection = nil }
                blindZone(size: size, scale: scale)
                safeArea(size: size, scale: scale)
                ForEach(look.regions.filter(\.visible)) { region in
                    regionView(region, scale: scale)
                }
                if let id = selection, let frame = look.pixelFrame(of: id, area: area), Self.canEdit(id, in: look) {
                    ForEach(ResizeHandle.all, id: \.rawValue) { handle in
                        handleView(handle, regionID: id, frame: frame, scale: scale)
                    }
                }
                ForEach(guides, id: \.self) { guide in
                    guideView(guide, size: size, scale: scale)
                }
            }
            .frame(width: size.width, height: size.height)
            .overlay(Rectangle().strokeBorder(Palette.lineStrong, lineWidth: 1))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            nudge(press)
        }
    }

    static func scale(for canvas: PixelSize, in size: CGSize) -> Double {
        guard canvas.width > 0, canvas.height > 0, size.width > 0, size.height > 0 else { return 0.0001 }
        return max(0.0001, min(size.width / canvas.width, size.height / canvas.height))
    }

    /// Vùng an toàn 3% của vùng xem chính.
    private func safeArea(size: CGSize, scale: Double) -> some View {
        let inset = LookEditing.safeInset
        let height = look.editingCanvas(area: area).height * scale
        return Rectangle()
            .strokeBorder(Palette.line, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .frame(width: size.width * (1 - 2 * inset), height: height * (1 - 2 * inset))
            .offset(x: size.width * inset, y: height * inset)
            .allowsHitTesting(false)
    }

    /// Phần khuất: dải kẻ sọc mờ ở đáy khung vẽ, có nhãn số mét. Cảnh dùng cả phần khuất hoặc đầu ra không khuất
    /// thì không vẽ.
    @ViewBuilder private func blindZone(size: CGSize, scale: Double) -> some View {
        let viewHeight = look.editingCanvas(area: area).height * scale
        let height = size.height - viewHeight
        if height > 0.5 {
            ZStack(alignment: .bottomTrailing) {
                HatchPattern()
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    .clipped()
                Rectangle().fill(Color.white.opacity(0.03))
                Rectangle().fill(Palette.lineStrong).frame(height: 1)
                    .frame(maxHeight: .infinity, alignment: .top)
                Text(verbatim: hiddenLabel)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.6))
                    .padding(6)
            }
            .frame(width: size.width, height: height)
            .offset(y: viewHeight)
            .allowsHitTesting(false)
        }
    }

    private func regionView(_ region: LookRegion, scale: Double) -> some View {
        // Kéo, ô số theo khung an toàn (trong vùng xem chính); vùng tràn vẽ thân kéo xuống phần khuất.
        let frame = (look.pixelFrame(of: region.id, area: area) ?? PixelRect(x: 0, y: 0, width: 0, height: 0))
        let shown = look.placement(of: region, area: area).frame
        let selected = region.id == selection
        let shape = RoundedRectangle(
            cornerRadius: region.filters.cornerRadius * min(shown.width, shown.height) * scale)
        return ZStack(alignment: .topLeading) {
            shape.fill(Self.color(for: region.component).opacity(0.28))
            shape.strokeBorder(
                selected ? Palette.accent : Self.color(for: region.component).opacity(0.8),
                lineWidth: selected ? 2 : 1)
            Text(verbatim: OutputLookQuickEditor.title(of: region))
                .font(Typography.caption)
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.black.opacity(0.5))
                .padding(4)
        }
        .frame(width: max(1, shown.width * scale), height: max(1, shown.height * scale))
        // Vùng bấm phải đặt trước `offset`: đặt sau thì vùng bấm nằm ở góc trên trái (chỗ chưa dời), bấm giữa
        // Nguồn Zoom lại trúng Nền.
        .contentShape(Rectangle())
        .offset(x: shown.x * scale, y: shown.y * scale)
        .onTapGesture {
            selection = region.id
            focused = true
        }
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    guard !look.builtIn, !region.locked else { return }
                    if dragStart == nil {
                        selection = region.id
                        focused = true
                        dragStart = (look, frame)
                    }
                    guard let start = dragStart else { return }
                    var moved = start.frame
                    moved.x += value.translation.width / scale
                    moved.y += value.translation.height / scale
                    let snapped = LookEditing.snapMove(moved, in: start.look, moving: region.id, area: area)
                    var updated = start.look
                    updated.setPixelFrame(snapped.rect, of: region.id, area: area)
                    guides = snapped.guides
                    preview(updated)
                }
                .onEnded { _ in
                    finishDrag()
                })
    }

    private func handleView(_ handle: ResizeHandle, regionID: UUID, frame: PixelRect, scale: Double) -> some View {
        let x =
            handle.contains(.left)
            ? frame.x : handle.contains(.right) ? frame.x + frame.width : frame.x + frame.width / 2
        let y =
            handle.contains(.top)
            ? frame.y : handle.contains(.bottom) ? frame.y + frame.height : frame.y + frame.height / 2
        let side: CGFloat = 10
        return Rectangle()
            .fill(Color.white)
            .overlay(Rectangle().strokeBorder(Palette.accent, lineWidth: 1.5))
            .frame(width: side, height: side)
            .offset(x: x * scale - side / 2, y: y * scale - side / 2)
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        if dragStart == nil { dragStart = (look, frame) }
                        guard let start = dragStart else { return }
                        let keepAspect = NSEvent.modifierFlags.contains(.shift)
                        let resized = LookEditing.resized(
                            start.frame, handle: handle, dx: value.translation.width / scale,
                            dy: value.translation.height / scale, keepAspect: keepAspect, in: start.look, area: area)
                        let snapped =
                            keepAspect
                            ? (rect: resized, guides: [])
                            : LookEditing.snapResize(
                                resized, handle: handle, in: start.look, moving: regionID, area: area)
                        var updated = start.look
                        updated.setPixelFrame(snapped.rect, of: regionID, area: area)
                        guides = snapped.guides
                        preview(updated)
                    }
                    .onEnded { _ in
                        finishDrag()
                    })
    }

    private func guideView(_ guide: CanvasGuide, size: CGSize, scale: Double) -> some View {
        let position = guide.position * scale
        return Rectangle()
            .fill(Palette.accent)
            .frame(
                width: guide.axis == .vertical ? 1 : size.width,
                height: guide.axis == .vertical ? size.height : 1
            )
            .offset(x: guide.axis == .vertical ? position : 0, y: guide.axis == .vertical ? 0 : position)
            .allowsHitTesting(false)
    }

    private func finishDrag() {
        guard dragStart != nil else { return }
        dragStart = nil
        guides = []
        commit(look)
    }

    /// Vùng sửa được: cảnh tự tạo và vùng không khoá (vùng khoá không có tay nắm, không dời bằng phím).
    static func canEdit(_ regionID: UUID, in look: OutputLook) -> Bool {
        LookCanvasRules.canEdit(regionID, in: look)
    }

    private func nudge(_ press: KeyPress) -> KeyPress.Result {
        guard let id = selection, Self.canEdit(id, in: look) else { return .ignored }
        let step: Double = press.modifiers.contains(.shift) ? 10 : 1
        var dx = 0.0
        var dy = 0.0
        switch press.key {
        case .leftArrow: dx = -step
        case .rightArrow: dx = step
        case .upArrow: dy = -step
        case .downArrow: dy = step
        default: return .ignored
        }
        var updated = look
        updated.nudge(id, dx: dx, dy: dy, area: area)
        commit(updated)
        return .handled
    }

    static func color(for component: LookComponent) -> Color {
        switch component {
        case .background: return Color(white: 0.45)
        case .slide: return Palette.accent
        case .captions: return Palette.freeze
        case .input: return Palette.ok
        case .foreground: return Palette.late
        case .clip: return Palette.warn
        case .image, .color: return Palette.groupBridge
        }
    }
}

/// Sọc chéo 45° của dải phần khuất.
private struct HatchPattern: Shape {
    var spacing: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        var path = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += spacing
        }
        return path
    }
}

// MARK: - Ô nhập

/// Ô tên cảnh: `Enter` hoặc rời ô thì lưu; tên rỗng thì trả về tên cũ.
private struct LookNameField: View {
    let name: String
    let commit: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(text: $text) {
            Text(verbatim: "Tên cảnh")
        }
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
        .focused($focused)
        .onSubmit(apply)
        .onAppear { text = name }
        .onChange(of: name) { _, newValue in
            if !focused { text = newValue }
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { apply() }
        }
    }

    private func apply() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != name else {
            text = name
            return
        }
        commit(trimmed)
    }
}

/// Ô số điểm ảnh: `Enter` hoặc rời ô thì áp; chữ không phải số thì trả về giá trị cũ.
private struct LookPixelField: View {
    let value: Double
    let enabled: Bool
    let commit: (Double) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(text: $text) {
            Text(verbatim: "px")
        }
        .labelsHidden()
        .textFieldStyle(.roundedBorder)
        .font(Typography.number)
        .multilineTextAlignment(.trailing)
        .frame(width: 96)
        .disabled(!enabled)
        .focused($focused)
        .onSubmit(apply)
        .onAppear { text = Self.format(value) }
        .onChange(of: value) { _, newValue in
            if !focused { text = Self.format(newValue) }
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { apply() }
        }
    }

    private func apply() {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let number = Int(trimmed), Double(number) != value.rounded() else {
            text = Self.format(value)
            return
        }
        commit(Double(number))
    }

    private static func format(_ value: Double) -> String {
        value.isFinite ? String(Int(value.rounded())) : ""
    }
}
