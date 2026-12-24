import CoreModel
import Lighting
import LightingIO
import SwiftUI

/// Bảng Giàn đèn ở Cài đặt › Đèn (TL.5 PR 3; mẫu `design/lighting.html?view=settings`, Phuoc duyệt 2026-12-17):
/// "Giàn đèn · N đèn", Thêm đèn, Thêm nhiều đèn, cột Số / Tên / Loại đèn / Chế độ / Địa chỉ / Nhóm / Giữ khi tắt, dòng
/// chồng địa chỉ kèm nút "Dời … sang …". Mọi sửa đi qua ``LightingModule/editRig(_:)`` (phép của `RigEditing`).
struct RigTableView: View {
    let module: LightingModule
    let session: LightingSession
    @State private var showsAddMany = false

    var body: some View {
        let rig = session.controller.rig
        let profiles = session.controller.profiles
        let overlapping = RigTableText.overlapping(rig: rig, profiles: profiles)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(verbatim: RigTableText.title(count: rig.fixtures.count))
                    .font(Typography.bodyStrong).foregroundStyle(Palette.text)
                Spacer(minLength: 8)
                Button {
                    module.editRig { try RigTableText.addOne(to: $0, profiles: profiles) }
                } label: {
                    Label("Thêm đèn", systemImage: "plus")
                }
                Button("Thêm nhiều đèn…") { showsAddMany = true }
            }
            .buttonStyle(ControlButtonStyle(small: true))

            if rig.fixtures.isEmpty {
                SettingsGroup {
                    SettingsRow(title: "Chưa có đèn nào", detail: RigTableText.emptyDetail, showsDivider: false) {
                        EmptyView()
                    }
                }
            } else {
                table(rig: rig, profiles: profiles, overlapping: overlapping)
            }

            ForEach(RigEditing.overlapMoves(rig: rig, profiles: profiles), id: \.fixtureID) { move in
                overlapBox(move, rig: rig)
            }
            ForEach(RigTableText.otherIssues(rig: rig, profiles: profiles), id: \.id) { issue in
                issueLine(issue.message)
            }
            if let problem = module.rigEditProblem {
                issueLine(problem)
            }
        }
        .sheet(isPresented: $showsAddMany) {
            AddFixturesSheet(module: module, rig: rig, profiles: profiles)
        }
    }

    // MARK: - Bảng

    private func table(rig: LightRig, profiles: RigValidator.ProfileLookup, overlapping: Set<UUID>) -> some View {
        VStack(spacing: 0) {
            RigTableHeader()
            ForEach(rig.fixtures.sorted { $0.number < $1.number }) { fixture in
                FixtureRow(
                    module: module, fixture: fixture, profile: profiles[fixture.profileID], groups: rig.groups,
                    groupID: RigEditing.group(of: fixture.id, in: rig)?.id, isBad: overlapping.contains(fixture.id))
            }
        }
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgWindow))
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radiusLarge))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.line, lineWidth: 1))
    }

    private func overlapBox(_ move: AddressMove, rig: LightRig) -> some View {
        let mover = rig.fixture(move.fixtureID)?.name ?? ""
        let other = rig.fixture(move.otherID)?.name ?? ""
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late).accessibilityHidden(true)
            Text(verbatim: RigTableText.overlapText(other: other, mover: mover, channel: move.from))
                .font(Typography.control).foregroundStyle(Palette.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(RigTableText.moveTitle(mover: mover, to: move.to)) {
                module.editRig { try RigEditing.readdress($0, fixture: move.fixtureID, to: move.to) }
            }
            .buttonStyle(ControlButtonStyle(small: true))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.late, lineWidth: 1))
    }

    private func issueLine(_ text: String) -> some View {
        Text(verbatim: text).font(Typography.caption).foregroundStyle(Palette.text3).padding(.horizontal, 2)
    }
}

/// Bề rộng cột của bảng (mẫu: 52 / tên / 200 / 80 / 86 / 96 / 96, co lại cho cửa sổ Cài đặt 760).
private enum RigColumns {
    static let number: CGFloat = 40
    static let profile: CGFloat = 168
    static let mode: CGFloat = 64
    static let address: CGFloat = 76
    static let group: CGFloat = 108
    static let keeps: CGFloat = 72
}

private struct RigTableHeader: View {
    var body: some View {
        HStack(spacing: 8) {
            cell("Số", RigColumns.number, .trailing)
            Text("Tên").frame(maxWidth: .infinity, alignment: .leading)
            cell("Loại đèn", RigColumns.profile)
            cell("Chế độ", RigColumns.mode)
            cell("Địa chỉ", RigColumns.address)
            cell("Nhóm", RigColumns.group)
            cell("Giữ khi tắt", RigColumns.keeps, .center)
                .help("Tắt đèn không đụng tới đèn này (đèn hội trường)")
        }
        .font(Typography.caption).foregroundStyle(Palette.text3)
        .padding(.horizontal, 12).frame(height: 28)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func cell(_ title: LocalizedStringKey, _ width: CGFloat, _ alignment: Alignment = .leading) -> some View {
        Text(title).lineLimit(1).frame(width: width, alignment: alignment)
    }
}

/// Một dòng: tên và địa chỉ sửa tại chỗ (Enter hoặc rời ô là ghi), nhóm chọn từ danh sách, ô "Giữ khi tắt".
private struct FixtureRow: View {
    let module: LightingModule
    let fixture: Fixture
    let profile: FixtureProfile?
    let groups: [FixtureGroup]
    let groupID: UUID?
    let isBad: Bool

    @State private var name = ""
    @State private var address = ""
    @FocusState private var focus: Field?

    private enum Field { case name, address }

    var body: some View {
        let mode = profile?.mode(fixture.modeID)
        HStack(spacing: 8) {
            Text(verbatim: "\(fixture.number)").font(Typography.number).foregroundStyle(Palette.text2)
                .frame(width: RigColumns.number, alignment: .trailing)
            TextField("Tên đèn", text: $name)
                .textFieldStyle(.plain).focused($focus, equals: .name)
                .onSubmit(commitName)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: profile?.name ?? String(localized: "Loại đèn không còn")).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(profile == nil ? Palette.late : Palette.text2)
                .frame(width: RigColumns.profile, alignment: .leading)
            Text(verbatim: mode.map { UIText.s("%@ kênh", "\($0.channelCount)") } ?? "—").foregroundStyle(Palette.text2)
                .help(Text(verbatim: mode?.name ?? ""))
                .frame(width: RigColumns.mode, alignment: .leading)
            TextField("Chưa gắn", text: $address)
                .textFieldStyle(.plain).font(Typography.number).focused($focus, equals: .address)
                .foregroundStyle(isBad ? Palette.danger : Palette.text)
                .help(
                    isBad
                        ? String(localized: "Chồng địa chỉ với đèn khác")
                        : String(localized: "Gõ như 1.019 hoặc 19; để trống là gỡ địa chỉ")
                )
                .onSubmit(commitAddress)
                .frame(width: RigColumns.address, alignment: .leading)
            Picker(UIText.s("Nhóm của %@", "\(fixture.name)"), selection: groupBinding) {
                Text("Không nhóm").tag(UUID?.none)
                ForEach(groups) { group in
                    Text(verbatim: group.name).tag(UUID?.some(group.id))
                }
            }
            .labelsHidden().pickerStyle(.menu).controlSize(.small)
            .frame(width: RigColumns.group, alignment: .leading)
            Toggle(UIText.s("Giữ %@ khi Tắt đèn", "\(fixture.name)"), isOn: keepsBinding)
                .toggleStyle(.checkbox).labelsHidden()
                .frame(width: RigColumns.keeps, alignment: .center)
        }
        .font(Typography.control)
        .padding(.horizontal, 12).frame(height: 30)
        .background(isBad ? Palette.danger.opacity(0.08) : Color.clear)
        .overlay(alignment: .bottom) { Hairline() }
        .contextMenu {
            Button("Thử kênh đèn này") { module.openChannelTest(start: fixture.id) }
                .disabled(fixture.address == nil)
            Button("Xoá đèn") { module.editRig { RigEditing.remove($0, fixtures: [fixture.id]) } }
        }
        .onAppear(perform: reset)
        .onChange(of: fixture) { reset() }
        .onChange(of: focus) { old, _ in
            if old == .name { commitName() }
            if old == .address { commitAddress() }
        }
    }

    private var groupBinding: Binding<UUID?> {
        Binding(
            get: { groupID },
            set: { id in module.editRig { try RigEditing.setGroup($0, fixture: fixture.id, group: id) } })
    }

    private var keepsBinding: Binding<Bool> {
        Binding(
            get: { fixture.keepsOnBlackout },
            set: { keeps in module.editRig { try RigEditing.setKeepsOnBlackout($0, fixture: fixture.id, keeps) } })
    }

    private func reset() {
        if focus != .name { name = fixture.name }
        if focus != .address { address = fixture.address?.description ?? "" }
    }

    private func commitName() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != fixture.name else {
            name = fixture.name
            return
        }
        module.editRig { try RigEditing.rename($0, fixture: fixture.id, to: trimmed) }
    }

    private func commitAddress() {
        guard let parsed = RigEditing.parseAddress(address) else {
            module.reportRigProblem(RigTableText.badAddress)
            address = fixture.address?.description ?? ""
            return
        }
        guard parsed != fixture.address else {
            address = fixture.address?.description ?? ""
            return
        }
        module.editRig { try RigEditing.readdress($0, fixture: fixture.id, to: parsed) }
    }
}

/// "Thêm nhiều đèn…": loại đèn, chế độ kênh, số đèn, kênh bắt đầu. Địa chỉ xếp liền nhau từ chỗ trống đầu tiên.
private struct AddFixturesSheet: View {
    let module: LightingModule
    let rig: LightRig
    let profiles: RigValidator.ProfileLookup
    @Environment(\.dismiss) private var dismiss

    @State private var profileID = BuiltInProfiles.rgb
    @State private var modeID: UUID?
    @State private var count = 6
    @State private var start = "1"
    @State private var problem: String?

    var body: some View {
        let list = RigTableText.profileList(profiles)
        let profile = profiles[profileID] ?? list.first
        VStack(alignment: .leading, spacing: 16) {
            Text("Thêm nhiều đèn").font(Typography.blockTitle).foregroundStyle(Palette.text)
            Form {
                Picker("Loại đèn", selection: $profileID) {
                    ForEach(list) { item in Text(verbatim: item.name).tag(item.id) }
                }
                Picker("Chế độ", selection: modeBinding(profile)) {
                    ForEach(profile?.modes ?? []) { mode in Text(verbatim: mode.name).tag(UUID?.some(mode.id)) }
                }
                Stepper(value: $count, in: 1...64) {
                    Text(verbatim: UIText.s("Số đèn: %@", "\(count)"))
                }
                TextField("Từ kênh", text: $start, prompt: Text(verbatim: "1"))
            }
            if let problem {
                Text(verbatim: problem).font(Typography.caption).foregroundStyle(Palette.late)
            }
            HStack {
                Spacer()
                Button("Huỷ") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(UIText.s("Thêm %@ đèn", "\(count)")) { add(profile) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(ControlButtonStyle(kind: .primary))
            }
        }
        .padding(20)
        .frame(width: 420)
        .background(Palette.bgPanel)
    }

    private func modeBinding(_ profile: FixtureProfile?) -> Binding<UUID?> {
        Binding(
            get: { modeID.flatMap { profile?.mode($0)?.id } ?? profile?.modes.first?.id },
            set: { modeID = $0 })
    }

    private func add(_ profile: FixtureProfile?) {
        guard let profile, let mode = modeID.flatMap({ profile.mode($0) }) ?? profile.modes.first else { return }
        guard let address = RigEditing.parseAddress(start), let first = address else {
            problem = RigTableText.badAddress
            return
        }
        do {
            let result = try RigEditing.addFixtures(
                to: rig, profile: profile, modeID: mode.id, count: count, universe: first.universe,
                startingAt: first.channel, profiles: profiles)
            module.editRig { _ in result.rig }
            dismiss()
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? String(localized: "Không thêm được đèn.")
        }
    }
}

/// Chữ và phép phụ của bảng Giàn đèn, hàm thuần để test.
enum RigTableText {
    static let emptyDetail = String(
        localized: "Thêm đèn theo loại và chế độ kênh đang đặt trên đèn. Đèn mới xếp địa chỉ liền nhau.")
    static let badAddress = String(localized: "Địa chỉ gõ như 1.019 hoặc 19 (kênh 1 đến 512); để trống là gỡ địa chỉ.")

    static func title(count: Int) -> String { UIText.s("Giàn đèn · %@ đèn", "\(count)") }

    /// "Hai màu 1 và Hai màu 2 cùng dùng kênh 1.019. Hai đèn sẽ sáng y nhau."
    static func overlapText(other: String, mover: String, channel: DMXAddress) -> String {
        UIText.s("%@ và %@ cùng dùng kênh %@. Hai đèn sẽ sáng y nhau.", "\(other)", "\(mover)", "\(channel)")
    }

    static func moveTitle(mover: String, to address: DMXAddress) -> String {
        UIText.s("Dời %@ sang %@", "\(mover)", "\(address)")
    }

    /// Đèn đang chồng địa chỉ (dòng tô đỏ).
    static func overlapping(rig: LightRig, profiles: RigValidator.ProfileLookup) -> Set<UUID> {
        Set(
            RigValidator.issues(rig: rig, profiles: profiles).filter { $0.kind == .addressOverlap }
                .flatMap(\.fixtureIDs))
    }

    /// Vấn đề khác chồng địa chỉ (chồng đã có hộp riêng kèm nút dời).
    static func otherIssues(rig: LightRig, profiles: RigValidator.ProfileLookup) -> [RigIssue] {
        RigEditing.visibleIssues(rig: rig, profiles: profiles).filter { $0.kind != .addressOverlap }
    }

    /// Loại đèn để chọn: theo tên.
    static func profileList(_ profiles: RigValidator.ProfileLookup) -> [FixtureProfile] {
        profiles.values.sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
    }

    /// "Thêm đèn": một đèn cùng loại và chế độ với đèn số lớn nhất (giàn rỗng thì Đèn LED RGB 3 kênh), xếp vào chỗ
    /// trống đầu tiên của Đường DMX 1.
    static func addOne(to rig: LightRig, profiles: RigValidator.ProfileLookup) throws -> LightRig {
        let last = rig.fixtures.max { $0.number < $1.number }
        let profile = last.flatMap { profiles[$0.profileID] } ?? profiles[BuiltInProfiles.rgb]
        guard let profile, let mode = last.flatMap({ profile.mode($0.modeID) }) ?? profile.modes.first else {
            throw RigEditError.unknownMode
        }
        let next = (rig.fixtures.map(\.number).max() ?? 0) + 1
        return try RigEditing.addFixtures(
            to: rig, profile: profile, modeID: mode.id, count: 1, universe: 1, profiles: profiles,
            name: "\(profile.name) \(next)"
        ).rig
    }
}
