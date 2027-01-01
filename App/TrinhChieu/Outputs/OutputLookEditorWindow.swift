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
    /// Thẻ đầu ra đang soạn (máy nhớ); bảng Kiểm tra đặt khoá này khi mở một Cảnh của đầu ra cụ thể.
    static let targetKey = "lookEditor.target"
    /// Ô cần chọn sẵn khi mở (bảng Kiểm tra: ô nguồn vào thiếu); chọn xong thì xoá khoá.
    static let regionKey = "lookEditor.requestedRegion"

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
    @AppStorage(OutputLookEditorWindow.regionKey) private var requestedRegionRaw = ""
    @State private var selectedRegionID: UUID?
    /// Khối màn nhắc đang chọn ở thẻ Màn hình nhắc (TB.7); chọn khối thì bỏ chọn vùng và ngược lại.
    @State private var selectedBlockID: UUID?
    /// Bộ lọc đã chép ("Chép bộ lọc" ở menu chuột phải của vùng), để dán sang vùng khác.
    @State private var copiedFilters: LookFilters?
    /// Bảng chọn ảnh đang mở: thêm vùng Ảnh mới, hay đổi ảnh của một vùng.
    @State private var imagePick: ImagePick?
    /// Vùng đang đổi tên trong cột thuộc tính.
    @State private var renamingRegionID: UUID?
    @State private var confirmDelete = false
    /// Lỗi của lần xoá gần nhất; hiện thay dòng hướng dẫn ở đầu khung vẽ.
    @State private var deleteError: String?
    /// Đầu ra đang soạn (thẻ LED, Cửa sổ phát); máy nhớ.
    @AppStorage(OutputLookEditorWindow.targetKey) private var targetRaw = OutputTarget.program.rawValue
    /// Z31: thẻ đầu ra trước khi bấm sang thẻ khác lúc còn bản nháp; chọn "Ở lại cảnh này" thì trả thẻ về đây để thẻ
    /// và khung vẽ khớp nhau.
    @State private var revertTargetRaw: String?
    @State private var ignoreTargetChange = false

    /// Khung vẽ khi chưa gắn màn: màn LED 4K của hội trường.
    static let ledCanvas = PixelSize(width: 3840, height: 2160)

    var body: some View {
        let onAirID = onAirLookID(for: target)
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
                        look: look, area: area, hiddenLabel: hiddenLabel, selection: $selectedRegionID,
                        stageBlocks: target == .stage, blockSamples: blockSamples, blockSelection: $selectedBlockID
                    ) { updated in
                        commit(updated)
                    } preview: { updated in
                        self.look = updated
                    }
                    .onDeleteCommand { deleteSelectedRegion() }
                    .background { regionKeyButtons(look) }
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
        .onChange(of: targetRaw) { old, _ in
            if ignoreTargetChange {
                ignoreTargetChange = false
                return
            }
            selectedBlockID = nil
            if hasDraft { revertTargetRaw = old }
            perform(.select(onAirLookID(for: target)))
        }
        .onChange(of: selectedRegionID) { _, id in
            if id != nil { selectedBlockID = nil }
        }
        // Chọn sẵn ô được yêu cầu khi cảnh đó đã nạp, ở mọi cỡ cửa sổ (Mac Studio thử PR 687: 1180 không chọn).
        .onChange(of: look?.id, initial: true) { selectRequestedRegion() }
        .onChange(of: requestedRegionRaw) { selectRequestedRegion() }
        .onChange(of: selectedBlockID) { _, id in
            if id != nil { selectedRegionID = nil }
        }
        .onChange(of: environment.show?.state.isFrozen) { _, frozen in
            // Bỏ đóng băng: đưa bản đã áp dụng lên màn.
            if frozen == false, applyNote != nil { pushToOutputs() }
        }
        .confirmationDialog(
            Text(verbatim: UIText.s("Cảnh \"%@\" còn %@ thay đổi chưa lên màn", look?.name ?? "", "\(changeCount)")),
            isPresented: Binding(get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } })
        ) {
            Button {
                applyDraft()
                runPending()
            } label: {
                Text("Áp dụng lên màn rồi tiếp")
            }
            Button(role: .destructive) {
                discardDraft()
                runPending()
            } label: {
                Text("Bỏ thay đổi")
            }
            Button(role: .cancel) {
                pendingAction = nil
                if let revert = revertTargetRaw, revert != targetRaw {
                    ignoreTargetChange = true
                    targetRaw = revert
                }
                revertTargetRaw = nil
            } label: {
                Text("Ở lại cảnh này")
            }
        }
        .confirmationDialog(
            Text(verbatim: UIText.s("Xoá cảnh \"%@\"?", look?.name ?? "")), isPresented: $confirmDelete
        ) {
            Button(role: .destructive) {
                deleteCurrent()
            } label: {
                Text("Chuyển vào thùng rác")
            }
            Button(role: .cancel) {
            } label: {
                Text("Giữ lại")
            }
        } message: {
            Text(
                "Cảnh vào thùng rác của thư viện, lấy lại được. Màn LED chuyển về \"Toàn màn\" nếu đang dùng cảnh này.")
        }
    }

    // MARK: - Cột trái

    private func lookList(onAirID: UUID) -> some View {
        let looks = environment.availableLooks(for: target)
        return VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    sectionTitle(String(localized: "Dựng sẵn"))
                    ForEach(looks.filter(\.builtIn)) { item in
                        lookRow(item, onAir: item.id == onAirID)
                    }
                    sectionTitle(String(localized: "Của Hội Thánh"))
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
                    Text("Cảnh mới")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                Button {
                    if let look { duplicate(look) }
                } label: {
                    Text("Nhân bản")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text("Nhân bản cảnh (⌘D khi chưa chọn vùng nào)"))
                Spacer()
                Button {
                    guard let look else { return }
                    if look.builtIn {
                        // Cảnh dựng sẵn: ẩn khỏi danh sách, khôi phục được (Phuoc 2026-12-29).
                        if LookDeletion.confirmRemoveBuiltIn(look, environment: environment) {
                            select(onAirLookID(for: target))
                        }
                    } else {
                        confirmDelete = true
                    }
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .disabled(look.map { !$0.builtIn || AppEnvironment.canRemoveBuiltIn($0) } != true)
                .help(Text("Xoá cảnh"))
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
        .buttonStyle(.hoverPlain)
    }

    // MARK: - Thanh trên khung vẽ

    private var header: some View {
        HStack(spacing: 10) {
            Text("Cảnh đầu ra").font(Typography.columnTitle).foregroundStyle(Palette.text)
            targetPicker
            if let look {
                Text(verbatim: "\(Int(look.canvasSize.width.rounded())) × \(Int(look.canvasSize.height.rounded()))")
                    .font(Typography.number).foregroundStyle(Palette.text3)
                if look.builtIn {
                    Text("Bố cục dựng sẵn chỉ xem. Nhân bản để chỉnh.")
                        .font(Typography.caption).foregroundStyle(Palette.text2)
                    Button {
                        duplicate(look)
                    } label: {
                        Text("Nhân bản")
                    }
                    .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                } else if let deleteError {
                    Text(verbatim: deleteError)
                        .font(Typography.caption).foregroundStyle(Palette.warn)
                        .lineLimit(1)
                } else {
                    Text("Kéo để dời, kéo tay nắm để đổi cỡ, ⇧ giữ tỉ lệ, phím mũi tên dời 1 điểm ảnh.")
                        .font(Typography.caption).foregroundStyle(Palette.text3)
                        .lineLimit(1)
                }
            }
            Spacer()
            undoButtons
            if let look {
                if onAirLookID(for: target) == look.id {
                    Text(verbatim: "Đang lên " + Self.targetName(target))
                        .font(Typography.caption).foregroundStyle(Palette.accent)
                } else {
                    // Soạn không đổi LED; muốn chiếu cảnh này thì bấm hẳn nút này (hoặc dùng dải Cảnh).
                    Button {
                        if hasDraft { saveDocument() }
                        environment.setOutputLook(target, lookID: look.id)
                    } label: {
                        Text(verbatim: target == .stage ? "Lên màn nhắc" : "Lên " + Self.targetName(target))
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
                        Text("Tên cảnh").font(Typography.caption).foregroundStyle(Palette.text3)
                        LookNameField(name: look.name) { name in
                            var updated = look
                            updated.name = name
                            commit(updated)
                        }
                    }
                    HStack(spacing: 6) {
                        Text("Vùng (trên cùng ở đầu)").font(Typography.caption).foregroundStyle(Palette.text3)
                        Spacer()
                        Text(verbatim: "\(look.regions.count) / \(LookEditing.maximumRegions)")
                            .font(Typography.numberSmall)
                            .foregroundStyle(
                                look.regions.count >= LookEditing.maximumRegions ? Palette.warn : Palette.text3)
                    }
                    ForEach(Array(look.regions.reversed())) { region in
                        regionRow(region, in: look)
                            .contextMenu { regionContextMenu(region, in: look) }
                    }
                    if !look.builtIn {
                        addRegionMenu(look)
                    }
                    if let id = selectedRegionID, let region = look.regions.first(where: { $0.id == id }) {
                        Divider()
                        regionInspector(region, in: look)
                    }
                    if target == .stage {
                        Divider()
                        StageBlockInspector(look: look, selection: $selectedBlockID) { updated in
                            commit(updated)
                        }
                    }
                    if target != .stage {
                        Divider()
                        blindZoneToggle(look)
                    }
                    ForEach(LookEditing.check(look).filter { $0.severity == .warning }) { issue in
                        Text(verbatim: OutputLookQuickEditor.message(for: issue.kind))
                            .font(Typography.caption).foregroundStyle(Palette.warn)
                        if issue.kind == .captionsOverSlide, !look.builtIn {
                            Button {
                                var updated = look
                                updated.moveCaptionsBelowSlide(area: area)
                                commit(updated)
                            } label: {
                                Text("Dời phụ đề xuống dưới chữ")
                            }
                            .buttonStyle(ControlButtonStyle(small: true))
                        }
                    }
                    if look.usesBlindZone && Self.showsText(look) {
                        Text("Chữ có thể bị che ở phần khuất.")
                            .font(Typography.caption).foregroundStyle(Palette.warn)
                    }
                }
            }
            .padding(14)
        }
        .background(Palette.bgPanel)
        .sheet(item: $imagePick) { pick in
            LookImagePickerSheet(title: pick == .add ? "Thêm vùng ảnh" : "Đổi ảnh của vùng") { info in
                pickedImage(info, for: pick)
            }
        }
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
                Text("Hiện")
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
            .buttonStyle(.hoverPlain)
            Button {
                var updated = look
                updated.setLocked(!region.locked, of: region.id)
                commit(updated)
            } label: {
                Image(systemName: region.locked ? "lock.fill" : "lock.open")
                    .foregroundStyle(region.locked ? Palette.text : Palette.text3)
            }
            .buttonStyle(.hoverPlain)
            .disabled(look.builtIn)
            .help(
                Text(
                    verbatim: region.locked
                        ? String(localized: "Mở khoá chỗ") : String(localized: "Khoá chỗ: không kéo, không đổi cỡ")))
        }
    }

    /// Bảng chọn ảnh mở cho việc gì.
    enum ImagePick: Identifiable, Hashable {
        case add
        case replace(UUID)

        var id: String {
            switch self {
            case .add: return "add"
            case .replace(let id): return id.uuidString
            }
        }
    }

    /// "Phông camera" (TV.5 + TV.6, mẫu `design/text-motion.html` trạng thái Trình soạn Cảnh đầu ra): Giữ nguyên, Làm mờ
    /// (giữ người nét, phông mờ ba mức) hay Bỏ phông (chỉ giữ người, nền trang vẽ bên dưới). Dòng trạng thái nói camera
    /// của vùng có cho phép tách không, hay máy đang bận.
    private func cutoutToggle(_ region: LookRegion, camera: InputSourceID, in look: OutputLook) -> some View {
        let sources = environment.captureSources
        let resolved = camera == .mainCamera ? sources.list.mainCameraID : camera
        let source = resolved.flatMap { sources.list[$0] }
        let notice = resolved.flatMap { sources.cutoutNotices[$0] }
        let disabled = look.builtIn || region.locked
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Phông camera").font(Typography.body).foregroundStyle(Palette.text)
                Pill(text: String(localized: "Thử nghiệm"), foreground: Palette.text2, background: Palette.bgHover)
            }
            SegmentedChoice(
                options: [
                    .init(value: BackdropMode.keep, title: "Giữ nguyên"),
                    .init(value: BackdropMode.blur, title: "Làm mờ"),
                    .init(value: BackdropMode.remove, title: "Bỏ phông"),
                ],
                selection: Binding(
                    get: { BackdropMode(region.cutout) },
                    set: { mode in
                        var updated = look
                        updated.setBackdrop(mode.cutout, level: region.backdropBlur, of: region.id)
                        commit(updated)
                    }),
                accessibilityTitle: Text("Phông camera"), small: true, fills: true
            )
            .disabled(disabled)
            if region.cutout == .blur {
                SegmentedChoice(
                    options: BackdropBlur.allCases.map { .init(value: $0, title: $0.title) },
                    selection: Binding(
                        get: { region.backdropBlur ?? .medium },
                        set: { level in
                            var updated = look
                            updated.setBackdrop(.blur, level: level, of: region.id)
                            commit(updated)
                        }),
                    accessibilityTitle: Text("Độ mờ phông"), small: true, fills: true
                )
                .disabled(disabled)
            }
            Text(verbatim: Self.backdropHint(region.cutout))
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
            if region.cutout != nil {
                cutoutStatus(source: source, notice: notice, blur: region.cutout == .blur)
            }
        }
    }

    private static func backdropHint(_ cutout: InputCutout?) -> String {
        switch cutout {
        case nil:
            return String(localized: "Hiện nguyên khung camera. Làm mờ hay Bỏ phông cần bật Tách nền ở camera trước.")
        case .blur:
            return String(localized: "Người giữ nét, phông phía sau mờ đi. Máy bận thì tự về nguyên khung.")
        case .person:
            return String(
                localized:
                    "Chỉ giữ người, bỏ phông phía sau; nền trang và chữ vẽ bên dưới. Máy bận thì tự về nguyên khung.")
        }
    }

    @ViewBuilder private func cutoutStatus(source: InputSource?, notice: CutoutNotice?, blur: Bool) -> some View {
        if let source, !source.allowsCutout {
            statusLine(
                UIText.s("%@ chưa bật Tách nền", source.name.isEmpty ? "Camera" : source.name),
                detail:
                    String(
                        localized:
                            "Vùng đang hiện nguyên khung camera. Cho phép ở khung Media › Nguồn vào › chuột phải camera › Thiết lập."
                    ),
                color: Palette.late)
        } else if let notice, notice != .lowered {
            statusLine(
                notice == .suspended
                    ? String(localized: "Tách nền đã tắt cho buổi này")
                    : String(localized: "Tách nền tạm tắt vì máy bận"),
                detail: notice.text, color: Palette.late)
        } else if let source {
            let level =
                notice == .lowered || source.cutoutQuality == .fast
                ? String(localized: "Nhẹ") : String(localized: "Cân bằng")
            statusLine(
                blur
                    ? UIText.s("Đang làm mờ phông · tách mức %@", "\(level)")
                    : UIText.s("Đang tách nền · mức %@", "\(level)"),
                detail: blur
                    ? String(localized: "Bản xem trước, hình gửi Zoom và bản ghi giống nhau.")
                    : String(
                        localized:
                            "Nền trang vẫn vẽ bên dưới người. Bản xem trước, hình gửi Zoom và bản ghi giống nhau."),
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
                Text("Chữ dàn theo vùng").font(Typography.body).foregroundStyle(Palette.text)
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

    /// Menu "Thêm vùng" (mẫu TB.3): nhóm thêm được nhiều lần (ảnh, mảng màu, nguồn vào), nhóm chỉ có một (vai đã có
    /// thì mờ, ghi "đã có"), dòng cuối đếm "n / 16". Đủ 16 vùng thì nút mờ và có dòng nhắc.
    private func addRegionMenu(_ look: OutputLook) -> some View {
        let full = !look.canAddRegion
        let sources = environment.captureSources.list.sources
        return VStack(alignment: .leading, spacing: 4) {
            Menu {
                Section {
                    Button {
                        imagePick = .add
                    } label: {
                        Label {
                            Text("Ảnh, logo…")
                        } icon: {
                            Image(systemName: "photo")
                        }
                    }
                    Button {
                        add(.color(LookComponent.defaultColor), to: look)
                    } label: {
                        Label {
                            Text("Mảng màu")
                        } icon: {
                            Image(systemName: "rectangle.fill")
                        }
                    }
                    Menu {
                        Button {
                            add(.input(.mainCamera), to: look)
                        } label: {
                            Label("Camera chính", systemImage: "video")
                        }
                        if sources.isEmpty {
                            Text("Chưa có nguồn vào. Thêm ở khung Media › Nguồn vào")
                        }
                        ForEach(sources) { source in
                            let used = look.regions.contains { $0.component == .input(source.id) }
                            Button {
                                add(.input(source.id), to: look)
                            } label: {
                                Text(verbatim: source.name + (used ? String(localized: " · đã có, thêm nữa") : ""))
                            }
                        }
                    } label: {
                        Label {
                            Text("Nguồn vào")
                        } icon: {
                            Image(systemName: "display")
                        }
                    }
                } header: {
                    Text("Thêm được nhiều lần")
                }
                Section {
                    ForEach(LookLayerText.singleRoles, id: \.title) { role in
                        let exists = look.region(for: role.component) != nil
                        Button {
                            add(role.component, to: look)
                        } label: {
                            Text(verbatim: role.title + (exists ? String(localized: " · đã có") : " · " + role.detail))
                        }
                        .disabled(exists)
                    }
                } header: {
                    Text("Chỉ có một trong mỗi bố cục")
                }
                if target == .stage {
                    Section {
                        ForEach(StageBlockText.order, id: \.self) { kind in
                            let exists = look.stageBlocks.contains { $0.block == kind }
                            Button {
                                var updated = look
                                if let added = LookEditing.addStageBlock(kind, to: &updated) {
                                    commit(updated)
                                    selectedBlockID = added.id
                                }
                            } label: {
                                Text(
                                    verbatim: StageBlockText.name(kind) + (exists ? String(localized: " · đã có") : ""))
                            }
                            .disabled(exists)
                        }
                        Button {
                            var updated = look
                            LookEditing.addDefaultStageBlocks(to: &updated)
                            commit(updated)
                        } label: {
                            Text("Thêm bộ khối mặc định")
                        }
                        .disabled(LookEditing.missingStageBlocks(in: look).isEmpty && !look.stageBlocks.isEmpty)
                    } header: {
                        Text("Khối màn nhắc")
                    }
                }
                Section {
                    Text(verbatim: LookLayerText.capacity(look.regions.count))
                }
            } label: {
                Label {
                    Text("Thêm vùng")
                } icon: {
                    Image(systemName: "plus")
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .menuHover()
            .font(Typography.control)
            .disabled(full && target != .stage)
            if full {
                Text(verbatim: LookLayerText.full)
                    .font(Typography.caption).foregroundStyle(Palette.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Thêm vùng rồi chọn nó; không thêm được (đủ vùng, vai đã có) thì thôi.
    /// Nguồn vào mặc định 16:9 (hình camera, Zoom); ảnh theo tỉ lệ ảnh.
    private func add(_ component: LookComponent, aspect: Double? = nil, to look: OutputLook) {
        var updated = look
        let ratio: Double? = if case .input = component { aspect ?? 16.0 / 9.0 } else { aspect }
        guard let id = updated.addRegion(component, aspect: ratio) else { return }
        commit(updated)
        selectedRegionID = id
    }

    /// Ảnh vừa chọn ở bảng chọn ảnh: thêm vùng Ảnh mới theo tỉ lệ ảnh, hay đổi ảnh của vùng đang có.
    private func pickedImage(_ info: MediaAssetInfo, for pick: ImagePick) {
        guard let look else { return }
        let aspect = info.pixelSize.flatMap { $0.height > 0 ? $0.width / $0.height : nil }
        switch pick {
        case .add:
            add(.image(info.id), aspect: aspect, to: look)
        case .replace(let regionID):
            var updated = look
            guard let index = updated.regions.firstIndex(where: { $0.id == regionID }), !updated.builtIn else {
                return
            }
            updated.regions[index].component = .image(info.id)
            commit(updated)
        }
    }

    /// Menu chuột phải của một dòng vùng (mẫu TB.3): đổi tên, nhân bản, chép, dán, đặt lại bộ lọc, lên xuống, xoá.
    @ViewBuilder
    private func regionContextMenu(_ region: LookRegion, in look: OutputLook) -> some View {
        let editable = !look.builtIn
        let index = look.regions.firstIndex { $0.id == region.id } ?? 0
        Button {
            selectedRegionID = region.id
            renamingRegionID = region.id
        } label: {
            Text("Đổi tên")
        }
        .disabled(!editable)
        Button {
            duplicateRegion(region.id, in: look)
        } label: {
            Text("Nhân bản")
        }
        .keyboardShortcut("d", modifiers: .command)
        .disabled(!editable || !region.component.allowsCopies || !look.canAddRegion)
        Divider()
        Button {
            copiedFilters = region.filters
        } label: {
            Text("Chép bộ lọc")
        }
        Button {
            guard let copiedFilters else { return }
            var updated = look
            updated.setFilters(copiedFilters, of: region.id)
            commit(updated)
        } label: {
            Text("Dán bộ lọc")
        }
        .disabled(!editable || region.locked || copiedFilters == nil)
        Button {
            var updated = look
            updated.resetFilters(of: region.id)
            commit(updated)
        } label: {
            Text("Đặt lại bộ lọc")
        }
        .disabled(!editable || region.locked || region.filters == .none)
        Divider()
        Button {
            var updated = look
            updated.bringForward(region.id)
            commit(updated)
        } label: {
            Text("Lên trên một bậc")
        }
        .keyboardShortcut("]", modifiers: .command)
        .disabled(!editable || region.locked || index >= look.regions.count - 1)
        Button {
            var updated = look
            updated.sendBackward(region.id)
            commit(updated)
        } label: {
            Text("Xuống dưới một bậc")
        }
        .keyboardShortcut("[", modifiers: .command)
        .disabled(!editable || region.locked || index == 0)
        Divider()
        Button(role: .destructive) {
            var updated = look
            updated.removeRegion(region.id)
            if selectedRegionID == region.id { selectedRegionID = nil }
            commit(updated)
        } label: {
            Text("Xoá vùng")
        }
        .disabled(!editable || region.locked)
    }

    /// Phím của mẫu TB.3 (`looks.html`, menu chuột phải vùng): `⌘D` nhân bản vùng đang chọn (chưa chọn vùng thì nhân
    /// bản cảnh, như trước), `⌘]` lên trên một bậc, `⌘[` xuống dưới một bậc. Nút ẩn, không chiếm chỗ.
    @ViewBuilder
    private func regionKeyButtons(_ look: OutputLook) -> some View {
        let region = selectedRegionID.flatMap { id in look.regions.first { $0.id == id } }
        let index = region.flatMap { region in look.regions.firstIndex { $0.id == region.id } }
        let movable = !look.builtIn && region.map { !$0.locked } == true
        Group {
            Button("") {
                if let region {
                    guard !look.builtIn, region.component.allowsCopies, look.canAddRegion else { return }
                    duplicateRegion(region.id, in: look)
                } else {
                    duplicate(look)
                }
            }
            .keyboardShortcut("d", modifiers: .command)
            Button("") {
                guard movable, let region, let index, index < look.regions.count - 1 else { return }
                var updated = look
                updated.bringForward(region.id)
                commit(updated)
            }
            .keyboardShortcut("]", modifiers: .command)
            Button("") {
                guard movable, let region, let index, index > 0 else { return }
                var updated = look
                updated.sendBackward(region.id)
                commit(updated)
            }
            .keyboardShortcut("[", modifiers: .command)
        }
        .buttonStyle(.hoverPlain)
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func duplicateRegion(_ regionID: UUID, in look: OutputLook) {
        var updated = look
        guard let copy = updated.duplicateRegion(regionID) else { return }
        commit(updated)
        selectedRegionID = copy
    }

    /// Cột thuộc tính của vùng đang chọn (mẫu TB.3, gọn theo khuyến nghị 7): tên và đổi tên, nhân bản; dòng loại;
    /// nguồn (ảnh, màu); X, Y, Rộng, Cao một hàng; Vừa khung / Phủ kín; Hiện và Khoá chỗ một hàng; Độ mờ; Bộ lọc.
    @ViewBuilder
    private func regionInspector(_ region: LookRegion, in look: OutputLook) -> some View {
        let editable = !look.builtIn && !region.locked
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: Self.icon(for: region.component))
                    .foregroundStyle(Palette.text2)
                if renamingRegionID == region.id && !look.builtIn {
                    LookNameField(name: OutputLookQuickEditor.title(of: region)) { name in
                        var updated = look
                        updated.rename(region.id, to: name)
                        commit(updated)
                        renamingRegionID = nil
                    }
                } else {
                    Text(verbatim: OutputLookQuickEditor.title(of: region))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .onTapGesture(count: 2) {
                            if !look.builtIn { renamingRegionID = region.id }
                        }
                }
                Spacer(minLength: 4)
                Button {
                    renamingRegionID = renamingRegionID == region.id ? nil : region.id
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .disabled(look.builtIn)
                .help(Text("Đổi tên"))
                Button {
                    duplicateRegion(region.id, in: look)
                } label: {
                    Image(systemName: "plus.square.on.square")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .disabled(look.builtIn || !region.component.allowsCopies || !look.canAddRegion)
                .help(
                    Text(
                        verbatim: region.component.allowsCopies
                            ? String(localized: "Nhân bản") : String(localized: "Vùng này chỉ có một")))
            }
            Text(verbatim: kindLine(region))
                .font(Typography.caption).foregroundStyle(Palette.text3)
                .lineLimit(1).truncationMode(.middle)
            sourceRow(region, in: look, editable: editable)
            if let frame = look.pixelFrame(of: region.id, area: area) {
                frameFields(frame, regionID: region.id, in: look)
                    // Đổi vùng: dựng lại ô số, để ô đang gõ không giữ số vùng cũ rồi ghi nhầm.
                    .id(region.id)
            }
            if region.component != .captions, !Self.isColor(region.component) {
                fitPicker(region, in: look)
            }
            HStack(spacing: 16) {
                Toggle(
                    isOn: Binding(
                        get: { region.visible },
                        set: { visible in
                            var updated = look
                            updated.setVisible(visible, of: region.id)
                            commit(updated)
                        })
                ) {
                    Text("Hiện").font(Typography.body)
                }
                .disabled(look.builtIn)
                Toggle(
                    isOn: Binding(
                        get: { region.locked },
                        set: { locked in
                            var updated = look
                            updated.setLocked(locked, of: region.id)
                            commit(updated)
                        })
                ) {
                    Text("Khoá chỗ").font(Typography.body)
                }
                .disabled(look.builtIn)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            LookOpacitySlider(opacity: region.opacity, enabled: editable) { opacity, committed in
                var updated = look
                updated.setOpacity(opacity, of: region.id)
                if committed {
                    commit(updated)
                } else {
                    self.look = updated
                }
            }
            if region.component.allowsBleed {
                bleedToggle(region, in: look)
            }
            if region.component == .slide {
                bandToggle(region, in: look)
            }
            if case .input(let source) = region.component, source.isCamera {
                cutoutToggle(region, camera: source, in: look)
            }
            Divider()
            LookEffectsPanel(
                filters: region.filters, editable: editable, carriesText: region.component.carriesText,
                canBlur: look.canBlur(region.id),
                blurredNames: look.blurredRegions.filter { $0.id != region.id }.map(OutputLookQuickEditor.title(of:))
            ) { filters, committed in
                var updated = look
                updated.setFilters(filters, of: region.id)
                if committed {
                    commit(updated)
                } else {
                    self.look = updated
                }
            }
        }
    }

    /// Dòng nguồn: ảnh (tên tệp, Đổi ảnh…; thiếu tệp thì cảnh báo và "Chọn ảnh khác…"), mảng màu (ô màu, mã màu).
    @ViewBuilder
    private func sourceRow(_ region: LookRegion, in look: OutputLook, editable: Bool) -> some View {
        switch region.component {
        case .image(let media):
            let info = environment.library?.media[media]
            let missing = info == nil || environment.content?.mediaURL(media) == nil
            if missing {
                VStack(alignment: .leading, spacing: 4) {
                    Label {
                        Text(
                            verbatim: UIText.s("Thiếu ảnh của vùng “%@”", "\(OutputLookQuickEditor.title(of: region))"))
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                    .font(Typography.caption.weight(.semibold))
                    .foregroundStyle(Palette.warn)
                    Text(
                        verbatim:
                            "Tệp không còn trong thư viện. Đầu ra bỏ qua vùng này, không hiện ô lỗi; các vùng khác không đổi."
                    )
                    .font(Typography.caption).foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    Button {
                        imagePick = .replace(region.id)
                    } label: {
                        Text("Chọn ảnh khác…")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .disabled(look.builtIn)
                }
            } else if let info {
                HStack(spacing: 8) {
                    MediaThumbnailView(info: info, checkerboard: true)
                        .frame(width: 40, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: info.originalName)
                            .font(Typography.body).foregroundStyle(Palette.text)
                            .lineLimit(1).truncationMode(.middle)
                        if let size = info.pixelSize {
                            Text(verbatim: "\(Int(size.width)) × \(Int(size.height))")
                                .font(Typography.numberSmall).foregroundStyle(Palette.text3)
                        }
                    }
                    Spacer(minLength: 4)
                    Button {
                        imagePick = .replace(region.id)
                    } label: {
                        Text("Đổi ảnh…")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    .disabled(look.builtIn)
                }
            }
        case .color(let color):
            HStack(spacing: 8) {
                ColorPicker(
                    selection: Binding(
                        get: { LookEffectsPanel.swiftUIColor(color) },
                        set: { picked in
                            guard let rgba = Self.rgba(picked, alpha: color.alpha) else { return }
                            setColor(rgba, of: region.id, in: look)
                        }),
                    supportsOpacity: false
                ) {
                    Text("Màu")
                }
                .labelsHidden()
                .disabled(!editable)
                Text("Màu").font(Typography.body).foregroundStyle(Palette.text)
                Spacer(minLength: 4)
                LookHexField(color: color, enabled: editable) { rgba in
                    setColor(rgba, of: region.id, in: look)
                }
            }
        default:
            EmptyView()
        }
    }

    private func setColor(_ color: RGBA, of regionID: UUID, in look: OutputLook) {
        var updated = look
        guard let index = updated.regions.firstIndex(where: { $0.id == regionID }), !updated.builtIn,
            case .color(let old) = updated.regions[index].component, old != color
        else { return }
        updated.regions[index].component = .color(color)
        commit(updated)
    }

    /// Màu SwiftUI đổi ra RGBA 8 bit (không gian sRGB), giữ độ trong `alpha`.
    static func rgba(_ color: Color, alpha: UInt8) -> RGBA? {
        guard let srgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        func byte(_ value: CGFloat) -> UInt8 { UInt8((min(max(value, 0), 1) * 255).rounded()) }
        return RGBA(
            red: byte(srgb.redComponent), green: byte(srgb.greenComponent), blue: byte(srgb.blueComponent),
            alpha: alpha)
    }

    static func isColor(_ component: LookComponent) -> Bool {
        if case .color = component { return true }
        return false
    }

    /// Biểu tượng theo loại vùng, dùng ở đầu cột thuộc tính.
    static func icon(for component: LookComponent) -> String {
        switch component {
        case .background: return "photo.on.rectangle"
        case .slide: return "textformat"
        case .captions: return "captions.bubble"
        case .input: return "display"
        case .foreground: return "square.3.layers.3d.top.filled"
        case .clip: return "film"
        case .image: return "photo"
        case .color: return "rectangle.fill"
        }
    }

    /// Dòng loại của vùng, có tên tệp ảnh hay tên nguồn vào.
    private func kindLine(_ region: LookRegion) -> String {
        var mediaName: String?
        var inputName: String?
        if case .image(let media) = region.component {
            mediaName = environment.library?.media[media]?.originalName
        }
        if case .input(let source) = region.component {
            inputName =
                source == .mainCamera
                ? String(localized: "Camera chính") : environment.captureSources.list[source]?.name
        }
        return LookLayerText.kind(region.component, mediaName: mediaName, inputName: inputName)
    }

    private func frameFields(_ frame: PixelRect, regionID: UUID, in look: OutputLook) -> some View {
        let editable = !look.builtIn && look.regions.first { $0.id == regionID }?.locked != true
        let fields: [(String, Double, (inout PixelRect, Double) -> Void)] = [
            ("X", frame.x, { $0.x = $1 }), ("Y", frame.y, { $0.y = $1 }),
            (String(localized: "Rộng"), frame.width, { $0.width = $1 }), ("Cao", frame.height, { $0.height = $1 }),
        ]
        return HStack(spacing: 6) {
            ForEach(fields, id: \.0) { field in
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: field.0).font(Typography.caption).foregroundStyle(Palette.text2)
                    LookPixelField(value: field.1, enabled: editable, width: 58) { value in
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
        OutputTarget(rawValue: targetRaw) ?? .program
    }

    /// Cảnh đang lên `output`. Màn hình nhắc chưa chọn Cảnh thì dùng "Màn nhắc mặc định" (không phải Cảnh soạn được).
    private func onAirLookID(for output: OutputTarget) -> UUID {
        output == .stage ? environment.stageLookID : environment.currentLookID(for: output)
    }

    /// Chữ mẫu của khối màn nhắc: chữ thật của trang đang chiếu (TB.7).
    private var blockSamples: [StageDisplayOptions.Block: String] {
        let live = environment.show?.state.live
        let sequence = live.flatMap { environment.content?.sequence(for: $0.source) }
        return StageBlockText.samples(sequence: sequence, index: live?.slideIndex, now: Date())
    }

    static func targetName(_ target: OutputTarget) -> String {
        switch target {
        case .program: return "LED"
        case .broadcast: return String(localized: "Cửa sổ phát")
        case .stage: return String(localized: "Màn hình nhắc")
        }
    }

    /// Thẻ đầu ra đang soạn. Thẻ Màn hình nhắc soạn thêm khối màn nhắc (TB.7, mẫu `live-leftovers.html` mục 3).
    private var targetPicker: some View {
        HStack(spacing: 2) {
            ForEach([OutputTarget.program, .broadcast, .stage], id: \.self) { output in
                Button {
                    targetRaw = output.rawValue
                } label: {
                    HStack(spacing: 5) {
                        if onAirLookID(for: output) == look?.id {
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
                .buttonStyle(.hoverPlain)
                .help(
                    Text(verbatim: output == .stage ? "Soạn Cảnh cho màn hình nhắc, thêm trang kế, ghi chú, giờ" : ""))
            }
        }
        .padding(2)
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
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
                Text("Vừa khung").tag(ContentFit.fit)
                Text("Phủ kín").tag(ContentFit.fill)
            } label: {
                Text("Nội dung")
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
        return String(localized: "Phần khuất · ") + Self.metres(metres)
    }

    static func metres(_ value: Double) -> String {
        var text = String(format: "%.2f", value)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text.replacingOccurrences(of: ".", with: ",") + " m"
    }

    static let bleedNote =
        String(
            localized:
                "Chỉ có tác dụng khi mép dưới vùng chạm đáy vùng xem chính. Chữ trên vùng vẫn nằm trên phần khuất.")
    static let blindZoneNote =
        String(
            localized:
                "Chỉ bật cho cảnh chiếu video toàn màn chấp nhận bị che. Bình thường mọi vùng nằm trong vùng xem chính."
        )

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
                Text("Tràn xuống phần khuất").font(Typography.body).foregroundStyle(Palette.text)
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
                Text("Dùng cả phần khuất").font(Typography.body).foregroundStyle(Palette.text)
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
        let onAir = onAirLookID(for: target)
        let stored = looks.first { $0.id == id } ?? looks.first { $0.id == onAir }
        attach(stored)
        deleteError = nil
        if let look, !look.regions.contains(where: { $0.id == selectedRegionID }) {
            selectedRegionID = nil
        }
        if let look, !look.stageBlocks.contains(where: { $0.id == selectedBlockID }) {
            selectedBlockID = nil
        }
    }

    /// Một lần thả tay, gõ số, bấm nút: một bước hoàn tác. Cảnh đang lên màn thì vào bản nháp, không thì lưu.
    private func commit(_ updated: OutputLook) {
        guard !updated.builtIn, let editor else { return }
        editor.apply({ $0 = updated }, actionName: String(localized: "Sửa cảnh"))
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
        var copy = OutputLook.fullScreen(canvas: canvas).duplicated(name: String(localized: "Cảnh mới"))
        copy.setCanvasSize(canvas)
        adopt(copy)
    }

    private func duplicate(_ source: OutputLook) {
        var copy = source.duplicated(name: source.name + String(localized: " (bản sao)"))
        copy.setCanvasSize(canvas)
        adopt(copy)
    }

    private func deleteCurrent() {
        guard let look, !look.builtIn, let library = environment.library else { return }
        // Xoá trước, đổi màn sau: xoá lỗi thì LED giữ nguyên cảnh đang chiếu.
        do {
            try library.moveToTrash([look.id])
        } catch {
            deleteError = String(localized: "Hệ thống chưa xoá được cảnh này. Cảnh vẫn giữ nguyên trên màn.")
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
        select(onAirLookID(for: target))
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

    private func selectRequestedRegion() {
        guard let id = UUID(uuidString: requestedRegionRaw), let look,
            look.regions.contains(where: { $0.id == id })
        else { return }
        selectedRegionID = id
        requestedRegionRaw = ""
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
            editor.apply({ $0 = draft }, actionName: String(localized: "Bản nháp"))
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
        if let selected = selectedBlockID, !document.stageBlocks.contains(where: { $0.id == selected }) {
            selectedBlockID = nil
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
                applyNote = String(localized: "Đang đóng băng, bố cục sẽ lên màn khi bỏ đóng băng.")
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
        if let look, let id = selectedBlockID, !look.builtIn {
            var updated = look
            LookEditing.removeStageBlock(id, from: &updated)
            selectedBlockID = nil
            commit(updated)
            return
        }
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
        revertTargetRaw = nil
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
            .help(Text("Hoàn tác ⌘Z"))
            Button {
                redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
            }
            .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!(editor?.canRedo ?? false))
            .help(Text("Làm lại ⇧⌘Z"))
        }
        // Menu Sửa (đề xuất 57): cùng ngăn với hai nút này.
        .focusedSceneValue(
            \.undoMenu,
            UndoMenuTarget(
                undoName: editor?.undoActionName, redoName: editor?.redoActionName,
                canUndo: editor?.canUndo ?? false, canRedo: editor?.canRedo ?? false
            ) { redo in
                if redo { self.redo() } else { undo() }
            })
    }

    /// Dải bản nháp trên khung vẽ (mẫu `looks.html`: "Trên màn: …", "Bản nháp · n thay đổi").
    func draftBar(_ look: OutputLook) -> some View {
        HStack(spacing: 10) {
            Circle().fill(Palette.accent).frame(width: 6, height: 6)
            Text(verbatim: "Trên màn: " + Self.targetNames(onAirTargets))
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .lineLimit(1)
            if hasDraft {
                Text(verbatim: UIText.s("Bản nháp · %@ thay đổi", "\(changeCount)"))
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
                    Text("Bỏ thay đổi")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                Button {
                    applyDraft()
                } label: {
                    Text("Áp dụng lên màn")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                .keyboardShortcut(.return, modifiers: .command)
                .help(Text("Áp dụng lên màn ⌘↩"))
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 36)
        .background(Palette.bgPanel)
    }

    /// Tên đầu ra cho dải nháp, theo thứ tự cố định.
    nonisolated static func targetNames(_ targets: Set<OutputTarget>) -> String {
        let names: [(OutputTarget, String)] = [
            (.program, "LED"), (.broadcast, String(localized: "Cửa sổ phát")),
            (.stage, String(localized: "Màn hình nhắc")),
        ]
        let shown = names.filter { targets.contains($0.0) }.map(\.1)
        return shown.isEmpty ? String(localized: "không đầu ra nào") : shown.joined(separator: ", ")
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
    /// Thẻ Màn hình nhắc: vẽ và cho kéo khối màn nhắc (TB.7).
    var stageBlocks = false
    var blockSamples: [StageDisplayOptions.Block: String] = [:]
    @Binding var blockSelection: UUID?
    let commit: (OutputLook) -> Void
    let preview: (OutputLook) -> Void

    @State private var dragStart: (look: OutputLook, frame: PixelRect)?
    @State private var guides: [CanvasGuide] = []
    /// Đang giữ ⌥ kéo tay nắm để cắt (TB.3).
    @State private var cropping = false
    @FocusState private var focused: Bool

    var body: some View {
        GeometryReader { proxy in
            let scale = Self.scale(for: look.canvasSize, in: proxy.size)
            let size = CGSize(width: look.canvasSize.width * scale, height: look.canvasSize.height * scale)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.black)
                    .onTapGesture {
                        selection = nil
                        blockSelection = nil
                    }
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
                if stageBlocks {
                    StageBlockCanvasLayer(
                        look: look, scale: scale, samples: blockSamples, selection: $blockSelection,
                        preview: preview, commit: commit)
                }
                ForEach(guides, id: \.self) { guide in
                    guideView(guide, size: size, scale: scale)
                }
            }
            .frame(width: size.width, height: size.height)
            .background(Rectangle().fill(Palette.bgRaised))
            .overlay(alignment: .top) {
                if cropping {
                    Text("⌥ Đang cắt: kéo tay nắm để cắt, thả chuột để giữ")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Palette.bgRaised, in: Capsule())
                        .overlay(Capsule().strokeBorder(Palette.line))
                        .padding(.top, 8)
                        .allowsHitTesting(false)
                }
            }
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
            cropMark(region.filters.crop, width: shown.width * scale, height: shown.height * scale)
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

    /// Khung nét đứt chỉ phần hình còn lại sau khi cắt (TB.3); không cắt thì không vẽ.
    @ViewBuilder private func cropMark(_ crop: CoreModel.EdgeInsets, width: Double, height: Double) -> some View {
        if crop != .zero {
            Rectangle()
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .foregroundStyle(Color.white.opacity(0.8))
                .frame(
                    width: max(1, width * (1 - crop.left - crop.right)),
                    height: max(1, height * (1 - crop.top - crop.bottom))
                )
                .offset(x: width * crop.left, y: height * crop.top)
                .allowsHitTesting(false)
        }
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
                        if dragStart == nil {
                            dragStart = (look, frame)
                            // TB.3: giữ ⌥ khi bắt đầu kéo là cắt hình, khung đứng yên.
                            cropping = NSEvent.modifierFlags.contains(.option)
                        }
                        guard let start = dragStart else { return }
                        if cropping {
                            guard let region = start.look.regions.first(where: { $0.id == regionID }) else { return }
                            var filters = region.filters
                            filters.crop = LookEditing.cropped(
                                region.filters.crop, handle: handle, dx: value.translation.width / scale,
                                dy: value.translation.height / scale, frame: start.frame)
                            var updated = start.look
                            updated.setFilters(filters, of: regionID)
                            preview(updated)
                            return
                        }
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
        cropping = false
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
            Text("Tên cảnh")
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
struct LookPixelField: View {
    let value: Double
    let enabled: Bool
    var width: CGFloat = 96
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
        .frame(width: width)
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

/// Ba lựa chọn "Phông camera" của vùng camera (TV.6).
private enum BackdropMode: Hashable {
    case keep
    case blur
    case remove

    init(_ cutout: InputCutout?) {
        switch cutout {
        case nil: self = .keep
        case .blur: self = .blur
        case .person: self = .remove
        }
    }

    var cutout: InputCutout? {
        switch self {
        case .keep: return nil
        case .blur: return .blur
        case .remove: return .person
        }
    }
}

extension BackdropBlur {
    /// Tên mức mờ trên giao diện.
    var title: String {
        switch self {
        case .light: return String(localized: "Nhẹ")
        case .medium: return String(localized: "Vừa")
        case .strong: return String(localized: "Mạnh")
        }
    }
}
