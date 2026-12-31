import CoreModel
import Lighting
import LightingIO
import SwiftUI

/// Cửa sổ "Cảnh đèn" (TL.5 PR 5, mục 3.8; mẫu `design/lighting.html?view=scenes`, Phuoc duyệt 2026-12-17): cột trái
/// danh sách cảnh, giữa trình soạn (tên, loại cảnh, thời gian mờ, Nhóm đèn, Sửa riêng từng đèn, vấn đề), phải Xem trước
/// (sơ đồ chấm, "Xem thử trên đèn", Chạy cảnh này, Lưu).
///
/// Mọi sửa nằm ở bản nháp cục bộ (`LightSceneDraft`); chỉ "Lưu" gửi `saveScene`. "Xem thử trên đèn" mặc định tắt mỗi
/// lần mở và tự nhả khi đóng cửa sổ, chuyển cảnh, tắt mảng Đèn (mục 3.9). Mảng Đèn tắt thì cửa sổ tự đóng; nếu vẫn mở
/// được (khôi phục cửa sổ) thì chỉ hiện "Mảng Đèn đang tắt" và nút mở Cài đặt › Đèn.
struct LightSceneEditorWindow: View {
    static let windowID = "light-scenes"

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openSettings) private var openSettings
    @AppStorage(SettingsTab.storageKey) private var settingsTab = SettingsTab.outputs.rawValue

    var body: some View {
        let module = environment.lighting
        Group {
            if !module.isEnabled {
                placeholder(LightSceneEditing.moduleOffText) {
                    Button("Mở Cài đặt › Đèn") {
                        settingsTab = SettingsTab.lighting.rawValue
                        openSettings()
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                }
            } else if let session = module.session, session.phase == .running {
                LightSceneEditor(module: module, session: session)
                    // Phiên mới (đổi thư viện, bật lại) là trình soạn mới: không giữ bản nháp của thư viện cũ.
                    .id(ObjectIdentifier(session))
            } else {
                placeholder(module.startProblem ?? LightingLiveText.noLibrary) {
                    if module.startProblem != nil {
                        Button("Thử lại") { module.retry() }.buttonStyle(ControlButtonStyle(small: true))
                    }
                }
            }
        }
        .frame(minWidth: 960, minHeight: 600)
        .background(Palette.bgWindow)
        .onChange(of: module.isEnabled) { _, enabled in
            if !enabled { dismissWindow(id: Self.windowID) }
        }
    }

    private func placeholder<Extra: View>(_ text: String, @ViewBuilder extra: () -> Extra) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "lightbulb.slash").font(.system(size: 22)).foregroundStyle(Palette.text3)
                .accessibilityHidden(true)
            Text(verbatim: text).font(Typography.body).foregroundStyle(Palette.text2)
                .multilineTextAlignment(.center).frame(maxWidth: 360)
            extra()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Trình soạn khi mảng Đèn đang chạy.
private struct LightSceneEditor: View {
    let module: LightingModule
    let session: LightingSession

    @Environment(AppEnvironment.self) private var environment

    @State private var draft: LightSceneDraft?
    /// Đèn đang chọn trên sơ đồ (dòng sửa riêng đang mở điều khiển).
    @State private var selectedFixture: UUID?
    @State private var previewOn = false
    /// Hàng của nhóm trước khi tắt "Đổi nhóm này", để bật lại là về như cũ.
    @State private var parkedLooks: [UUID: LightLook] = [:]
    /// Việc chờ bạn quyết vì cảnh đang soạn còn thay đổi chưa lưu.
    @State private var pending: PendingAction?
    @State private var confirmDelete = false
    /// Lời báo của lần Lưu gần nhất không lưu được.
    @State private var saveNote: String?

    private enum PendingAction: Equatable {
        case select(UUID)
        case newScene
    }

    var body: some View {
        let controller = session.controller
        VStack(spacing: 0) {
            toolbar
            Hairline()
            HStack(spacing: 0) {
                SceneListColumn(
                    summaries: controller.state.scenes, scenes: controller.scenes, selectedID: draft?.scene.id,
                    unsaved: draft?.isNew == true ? draft?.scene : nil,
                    onSelect: { request(.select($0)) },
                    onReorder: { module.reorderScenes($0) }
                )
                .frame(width: 252)
                Divider()
                if let draft {
                    ScrollView {
                        editorColumn(draft)
                            .padding(24)
                            .frame(maxWidth: 720, alignment: .leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .background(Palette.bgPanel)
                    Divider()
                    sidePanel(draft).frame(width: 320)
                } else {
                    Text(verbatim: LightSceneEditing.noSceneText).font(Typography.body).foregroundStyle(Palette.text3)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear(perform: selectInitial)
        .onDisappear { setPreview(false) }
        .onChange(of: controller.scenes) { _, scenes in syncWithStore(scenes) }
        .onChange(of: draft?.scene) { _, scene in
            if previewOn, let scene { module.previewScene(scene) }
        }
        .confirmationDialog(
            Text(verbatim: LightSceneEditing.leaveQuestion(name: draft?.scene.name ?? "")),
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            presenting: pending
        ) { action in
            Button("Lưu rồi chuyển") {
                if save() { perform(action) }
            }
            .disabled(draft.map { LightSceneEditing.blocksSave(issues($0)) } ?? true)
            Button("Bỏ thay đổi", role: .destructive) { perform(action) }
            Button("Ở lại", role: .cancel) {}
        }
        .alert(
            Text(verbatim: UIText.s("Xoá cảnh “%@”?", draft?.scene.name ?? "")), isPresented: $confirmDelete
        ) {
            Button("Xoá", role: .destructive) { deleteCurrent() }
            Button("Thôi", role: .cancel) {}
        } message: {
            Text(verbatim: deleteMessage)
        }
    }

    /// Lời hộp hỏi xoá: số nơi đang gắn cảnh trong chương trình đang mở, các bộ trình chiếu của nó và Thao tác nhanh
    /// (TL.8 mục 7.10). Chỉ đếm dữ liệu đã nạp, không quét cả thư viện.
    private var deleteMessage: String {
        let base = String(localized: "Tệp cảnh chuyển vào thùng rác của thư viện, khôi phục được.")
        guard let id = draft?.scene.id else { return base }
        let plan = environment.activePlan
        let presentations = (plan?.items ?? []).compactMap { item -> Presentation? in
            guard case .presentation(let entry) = item else { return nil }
            return environment.library?.presentations[entry.presentationID]
        }
        let macros = (environment.library?.macros.values).map(Array.init) ?? []
        let count = LightSceneUsage.count(of: id, plan: plan, macros: macros, presentations: presentations)
        guard count > 0 else { return base }
        return UIText.s("Cảnh đang gắn ở ít nhất %@ nơi; các hành động đó sẽ bị bỏ qua. ", "\(count)") + base
    }

    // MARK: - Thanh công cụ

    private var toolbar: some View {
        HStack(spacing: 8) {
            Text("Cảnh đèn").font(Typography.bodyStrong).foregroundStyle(Palette.text)
            Spacer()
            Button {
                request(.newScene)
            } label: {
                Label("Cảnh mới", systemImage: "plus")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            Button("Nhân đôi") { duplicateCurrent() }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(draft == nil || draft?.isDirty == true)
                .help(
                    Text(
                        verbatim: draft?.isDirty == true
                            ? String(localized: "Lưu trước khi nhân đôi") : String(localized: "Nhân đôi cảnh này")))
            IconButton(systemImage: "trash", label: "Xoá cảnh (chuyển vào thùng rác, khôi phục được)") {
                if draft?.isNew == true {
                    discardNew()
                } else {
                    confirmDelete = true
                }
            }
            .disabled(draft == nil)
            .help(Text("Xoá cảnh (chuyển vào thùng rác, khôi phục được)"))
        }
        .padding(.horizontal, 16).frame(height: 46)
        .background(Palette.bgWindow)
    }

    // MARK: - Cột giữa

    @ViewBuilder private func editorColumn(_ draft: LightSceneDraft) -> some View {
        let scene = draft.scene
        let rig = session.controller.rig
        let profiles = session.controller.profiles
        let found = issues(draft)
        let duplicate = found.contains { $0.kind == .duplicateName }
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tên cảnh").font(Typography.caption).foregroundStyle(Palette.text2)
                    TextField(
                        "", text: Binding(get: { scene.name }, set: { name in edit { $0.name = name } })
                    )
                    .textFieldStyle(.roundedBorder)
                    .overlay(
                        RoundedRectangle(cornerRadius: 5).strokeBorder(
                            duplicate ? Palette.danger : .clear, lineWidth: 1)
                    )
                    .accessibilityLabel(Text("Tên cảnh"))
                }
                .frame(maxWidth: 320)
                Picker(
                    selection: Binding(get: { scene.stacking }, set: { stacking in edit { $0.stacking = stacking } })
                ) {
                    Text("Cảnh đèn nền").tag(LightScene.Stacking.base)
                    Text("Cảnh đèn chồng").tag(LightScene.Stacking.overlay)
                } label: {
                    Text("Loại cảnh")
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            HStack(spacing: 10) {
                Text("Mờ vào").font(Typography.caption).foregroundStyle(Palette.text2)
                SecondsField(value: scene.fadeIn, allowsEmpty: false, label: String(localized: "Mờ vào")) { value in
                    edit { $0.fadeIn = value ?? LightScene.defaultFadeIn }
                }
                if scene.stacking == .overlay {
                    Text("Mờ khi nhả").font(Typography.caption).foregroundStyle(Palette.text2)
                        .padding(.leading, 12)
                    SecondsField(value: scene.fadeOut, allowsEmpty: true, label: String(localized: "Mờ khi nhả")) {
                        value in
                        edit { $0.fadeOut = value }
                    }
                    .help(Text("Để trống là bằng thời gian mờ vào"))
                }
            }
            section(String(localized: "Nhóm đèn")) {
                let groups = rig.groups.filter { !$0.members.isEmpty }
                if groups.isEmpty {
                    Text(verbatim: LightSceneEditing.noGroupsText).font(Typography.caption)
                        .foregroundStyle(Palette.text3).padding(16)
                }
                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                    GroupLookRow(
                        group: group, kind: LightSceneEditing.kind(of: group, rig: rig, profiles: profiles),
                        stacking: scene.stacking, look: scene.look(group: group.id),
                        restoreLook: parkedLooks[group.id]
                            ?? LightLook.suggested(for: group, rig: rig, profiles: profiles),
                        showsDivider: index < groups.count - 1
                    ) { look in
                        if look.isEmpty, let old = scene.look(group: group.id) { parkedLooks[group.id] = old }
                        edit { $0 = SceneEditing.setLook(look, group: group.id, in: $0) }
                    }
                }
            }
            let overrides = scene.fixtures.filter { !$0.look.isEmpty }
            section(
                overrides.isEmpty
                    ? String(localized: "Sửa riêng từng đèn")
                    : UIText.s("Sửa riêng từng đèn · %@ đèn", "\(overrides.count)")
            ) {
                if overrides.isEmpty {
                    Text(verbatim: LightSceneEditing.noOverrideText).font(Typography.caption)
                        .foregroundStyle(Palette.text3).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                }
                ForEach(Array(overrides.enumerated()), id: \.element.target) { index, item in
                    overrideRow(item, rig: rig, profiles: profiles, showsDivider: index < overrides.count - 1)
                }
            }
            if let saveNote {
                issueLine(severity: .blocking, text: saveNote)
            }
            if !found.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(found) { issue in issueLine(severity: issue.severity, text: issue.message) }
                }
            }
        }
    }

    private func overrideRow(
        _ item: FixtureLook, rig: LightRig, profiles: RigValidator.ProfileLookup, showsDivider: Bool
    ) -> some View {
        let id = item.target.fixtureID
        let fixture = rig.fixture(id)
        let isOpen = selectedFixture == id
        let kind = fixture.map { LightSceneEditing.kind(of: $0, profiles: profiles) } ?? .dimmer
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    selectedFixture = isOpen ? nil : id
                } label: {
                    HStack(spacing: 10) {
                        Text(verbatim: fixture?.name ?? String(localized: "Đèn không còn trong giàn"))
                            .font(Typography.control.weight(.semibold)).foregroundStyle(Palette.text)
                            .frame(width: 120, alignment: .leading)
                        Text(verbatim: LightSceneEditing.overrideSummary(item.look))
                            .font(Typography.caption).foregroundStyle(Palette.text2)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlain)
                IconButton(systemImage: "xmark", label: "Bỏ sửa riêng", small: true) {
                    if selectedFixture == id { selectedFixture = nil }
                    edit { $0 = SceneEditing.clearOverride(fixture: id, in: $0) }
                }
                .help(Text("Bỏ sửa riêng"))
                .accessibilityLabel(Text(verbatim: UIText.s("Bỏ sửa riêng %@", fixture?.name ?? "")))
            }
            if isOpen {
                LookControls(kind: kind, look: item.look, subject: fixture?.name ?? "") { look in
                    edit { $0 = SceneEditing.setLook(look, fixture: item.target, in: $0) }
                }
                HStack {
                    Spacer()
                    Button("Tắt đèn này") {
                        edit { $0 = SceneEditing.setLook(LightLook(intensity: 0), fixture: item.target, in: $0) }
                    }
                    .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            if showsDivider { Hairline() }
        }
    }

    // MARK: - Cột phải

    private func sidePanel(_ draft: LightSceneDraft) -> some View {
        let rig = session.controller.rig
        let profiles = session.controller.profiles
        let blocks = LightSceneEditing.blocksSave(issues(draft))
        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Xem trước").font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Spacer()
                Text("vẽ đúng thứ sẽ ra đèn").font(Typography.small).foregroundStyle(Palette.text3)
            }
            .padding(.horizontal, 14).frame(height: 38)
            Hairline()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    StagePlotPreview(rig: rig, scene: draft.scene, selected: selectedFixture) { id in
                        selectFixture(id)
                    }
                    StagePlotLegend(
                        swatches: ScenePreview.swatches(scene: draft.scene, rig: rig, profiles: profiles), rig: rig)
                    VStack(alignment: .leading, spacing: 6) {
                        Toggle(isOn: Binding(get: { previewOn }, set: { setPreview($0) })) {
                            Text("Xem thử trên đèn").font(Typography.bodyStrong).foregroundStyle(Palette.text)
                        }
                        .toggleStyle(.switch).controlSize(.small)
                        if previewOn {
                            HStack(alignment: .top, spacing: 6) {
                                Lamp(style: .breathing(Palette.accent)).padding(.top, 3)
                                Text(verbatim: LightSceneEditing.previewOnText)
                            }
                            .font(Typography.caption).foregroundStyle(Palette.text)
                        } else {
                            Text(verbatim: LightSceneEditing.previewOffText)
                                .font(Typography.caption).foregroundStyle(Palette.text3)
                        }
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgWindow))
                    .overlay(
                        RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                            .strokeBorder(previewOn ? Palette.accentLine : Palette.line, lineWidth: 1))
                }
                .padding(14)
            }
            Hairline()
            HStack(spacing: 8) {
                Button {
                    module.runScene(draft.scene.id)
                } label: {
                    Label("Chạy cảnh này", systemImage: "play.fill")
                }
                .buttonStyle(ControlButtonStyle())
                .disabled(draft.isNew)
                .help(Text(verbatim: LightSceneEditing.runHelp(isDirty: draft.isDirty, isNew: draft.isNew)))
                Spacer()
                Button("Lưu") { save() }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .disabled(blocks || !draft.isDirty)
            }
            .padding(14)
        }
        .background(Palette.bgPanel)
    }

    // MARK: - Phần nhỏ

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: title).font(Typography.bodyStrong).foregroundStyle(Palette.text)
            SettingsGroup { content() }
        }
    }

    private func issueLine(severity: SceneIssue.Severity, text: String) -> some View {
        let style = LightSceneEditing.issueStyle(severity)
        let color: Color =
            switch severity {
            case .blocking: Palette.danger
            case .warning: Palette.late
            case .hint: Palette.text2
            }
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: style.systemImage).foregroundStyle(color).accessibilityLabel(Text(verbatim: style.label))
            Text(verbatim: text).font(Typography.caption).foregroundStyle(Palette.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(color.opacity(0.1)))
    }

    // MARK: - Việc

    private func issues(_ draft: LightSceneDraft) -> [SceneIssue] {
        let saved = session.controller.scenes.values.filter { $0.id != draft.scene.id }
        return LightSceneEditing.issues(
            draft: draft.scene, rig: session.controller.rig, profiles: session.controller.profiles,
            saved: Array(saved))
    }

    private func edit(_ change: (inout LightScene) -> Void) {
        guard var current = draft else { return }
        change(&current.scene)
        draft = current
        saveNote = nil
    }

    private func selectInitial() {
        guard draft == nil else { return }
        let state = session.controller.state
        let id = state.base?.sceneID ?? state.scenes.first?.id
        if let id, let scene = session.controller.scenes[id] { draft = LightSceneDraft(scene) }
    }

    /// Thư viện đổi (Lưu, xoá, đổi thứ tự, máy khác): bản nháp chưa sửa thì theo bản mới; cảnh bị xoá thì chọn cảnh khác.
    private func syncWithStore(_ scenes: [UUID: LightScene]) {
        guard let current = draft, !current.isNew else {
            if draft == nil { selectInitial() }
            return
        }
        if let stored = scenes[current.scene.id] {
            if !current.isDirty, stored != current.scene { draft = LightSceneDraft(stored) }
        } else if !current.isDirty {
            draft = nil
            selectInitial()
        }
    }

    private func request(_ action: PendingAction) {
        if case .select(let id) = action, id == draft?.scene.id, draft?.isNew != true { return }
        if draft?.isDirty == true {
            pending = action
        } else {
            perform(action)
        }
    }

    private func perform(_ action: PendingAction) {
        pending = nil
        setPreview(false)
        selectedFixture = nil
        parkedLooks = [:]
        saveNote = nil
        switch action {
        case .select(let id):
            draft = session.controller.scenes[id].map { LightSceneDraft($0) }
        case .newScene:
            let scene = LightSceneEditing.newScene(
                rig: session.controller.rig, profiles: session.controller.profiles,
                scenes: Array(session.controller.scenes.values))
            draft = LightSceneDraft(scene, isNew: true)
        }
    }

    @discardableResult private func save() -> Bool {
        guard let current = draft else { return false }
        guard !LightSceneEditing.blocksSave(issues(current)) else { return false }
        if let note = module.saveScene(current.scene) {
            saveNote = note
            return false
        }
        draft = LightSceneDraft(current.scene)
        saveNote = nil
        return true
    }

    /// "Nhân đôi": lưu ngay bản sao của bản đã lưu (tên "… (bản sao)" không trùng, đứng cuối) rồi mở nó.
    private func duplicateCurrent() {
        guard let current = draft, !current.isNew, !current.isDirty else { return }
        let all = Array(session.controller.scenes.values)
        var copy = SceneEditing.duplicate(current.scene)
        copy.name = LightSceneEditing.copyName(of: current.scene.name, existing: all.map(\.name))
        copy.position = (all.map(\.position).max() ?? -1) + 1
        if let note = module.saveScene(copy) {
            saveNote = note
            return
        }
        setPreview(false)
        selectedFixture = nil
        draft = LightSceneDraft(copy)
    }

    private func discardNew() {
        setPreview(false)
        draft = nil
        selectInitial()
    }

    private func deleteCurrent() {
        guard let current = draft, !current.isNew else { return }
        setPreview(false)
        selectedFixture = nil
        module.deleteScene(current.scene.id)
        draft = nil
        let next = session.controller.state.scenes.first { $0.id != current.scene.id }?.id
        if let next, let scene = session.controller.scenes[next] { draft = LightSceneDraft(scene) }
    }

    /// Bấm một chấm: mở dòng sửa riêng của đèn đó (chưa có thì thêm, bắt đầu từ đúng thứ đèn đang ra).
    private func selectFixture(_ id: UUID) {
        guard let current = draft, let fixture = session.controller.rig.fixture(id) else { return }
        selectedFixture = id
        if current.scene.fixtures.contains(where: { $0.target.fixtureID == id && !$0.look.isEmpty }) { return }
        let kind = LightSceneEditing.kind(of: fixture, profiles: session.controller.profiles)
        let start = LightSceneEditing.startingOverride(
            current: LightSceneEditing.resolvedLook(fixture: id, scene: current.scene, rig: session.controller.rig),
            kind: kind)
        edit { $0 = SceneEditing.setLook(start, fixture: HeadRef(fixtureID: id), in: $0) }
    }

    private func setPreview(_ on: Bool) {
        guard on != previewOn else { return }
        previewOn = on
        module.previewScene(on ? draft?.scene : nil)
    }
}

/// Ô gõ số giây ("2", "1,5"). Sai thì giữ chữ, không đổi cảnh; rời ô thì về giá trị đang có.
private struct SecondsField: View {
    let value: Double?
    let allowsEmpty: Bool
    let label: String
    let onCommit: (Double?) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 4) {
            TextField("", text: $text, prompt: allowsEmpty ? Text(verbatim: "=") : nil)
                .textFieldStyle(.roundedBorder).frame(width: 56).multilineTextAlignment(.trailing)
                .focused($focused)
                .accessibilityLabel(Text(verbatim: label))
                .onSubmit(commit)
            Text("giây").font(Typography.caption).foregroundStyle(Palette.text3)
        }
        .onAppear { text = value.map(LightSceneEditing.secondsText) ?? "" }
        .onChange(of: value) { _, newValue in
            if !focused { text = newValue.map(LightSceneEditing.secondsText) ?? "" }
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { commit() }
        }
    }

    private func commit() {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty, allowsEmpty {
            onCommit(nil)
        } else if let seconds = LightSceneEditing.parseSeconds(trimmed) {
            onCommit(seconds)
            text = LightSceneEditing.secondsText(seconds)
        } else {
            text = value.map(LightSceneEditing.secondsText) ?? ""
        }
    }
}
