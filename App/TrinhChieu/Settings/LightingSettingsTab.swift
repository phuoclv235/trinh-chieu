import CoreModel
import Lighting
import LightingIO
import SwiftUI

/// Cài đặt › Đèn (TL.5 PR 2; mẫu `design/lighting.html?view=settings`, Phuoc duyệt 2026-12-17): công tắc "Dùng điều
/// khiển đèn", Đường xuất (dây USB-DMX, Kiểm đèn và bảng Thử kênh), Giàn đèn, Nhóm đèn (PR 3), Khi mở và thoát. Công tắc
/// tắt thì chỉ còn dòng công tắc. Mọi việc nằm ở ``LightingModule``; thẻ này chỉ hiển thị và gọi lệnh.
struct LightingSettingsTab: View {
    @Environment(AppEnvironment.self) private var environment

    private var module: LightingModule { environment.lighting }
    private var enabled: Bool { environment.settings.value.lighting.isEnabled }

    var body: some View {
        SettingsPage {
            SectionHeader(title: "Điều khiển đèn", systemImage: "lightbulb")
            SettingsGroup {
                SettingsRow(
                    title: "Dùng điều khiển đèn", detail: LightingSettingsText.switchDetail(enabled: enabled),
                    showsDivider: false
                ) {
                    Toggle(isOn: enabledBinding) { Text("Dùng điều khiển đèn") }
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
            }
            if enabled {
                if let problem = module.startProblem {
                    startProblemBanner(problem)
                }
                SectionHeader(
                    title: "Đường xuất", systemImage: "cable.connector", detail: "Dây USB-DMX nối máy với đèn.")
                SettingsGroup {
                    cableRow
                    cableChoices
                    testRow
                    if let session = runningSession, let test = module.channelTest {
                        ChannelTestPanel(module: module, session: session, test: test)
                    }
                }
                if case .dropped? = module.session?.link {
                    note(LightingSettingsText.droppedNote)
                }
                ForEach(module.session?.sessionIssues ?? [], id: \.self) { issue in
                    note(issue)
                }
                ForEach(LightingSettingsText.storageNotes(module.session?.controller.state.notes ?? []), id: \.self) {
                    note($0)
                }
                if let session = runningSession {
                    RigTableView(module: module, session: session)
                    GroupsEditor(module: module, session: session)
                } else if module.session == nil, module.startProblem == nil {
                    note(LightingSettingsText.noLibraryNote)
                }
                SectionHeader(
                    title: "Khi mở và thoát", systemImage: "power", detail: "Đèn làm gì khi mở và khi thoát Hệ thống.")
                SettingsGroup {
                    SettingsRow(title: "Mở lại Hệ thống", detail: LightingSettingsText.reopenDetail) {
                        EmptyView()
                    }
                    SettingsRow(
                        title: "Khi thoát", detail: String(localized: "Dây USB-DMX giữ khung cuối sau khi thoát"),
                        showsDivider: false
                    ) {
                        SegmentedChoice(
                            options: exitOptions, selection: exitBinding, accessibilityTitle: Text("Khi thoát"))
                    }
                }
            }
        }
        // Rời tab hoặc đóng Cài đặt: nhả Xem thử, đèn về cảnh đang chạy.
        .onDisappear { module.closeChannelTest() }
    }

    /// Phiên đã chạy (sửa giàn, thử kênh chỉ khi đó).
    private var runningSession: LightingSession? {
        guard let session = module.session, session.phase == .running else { return nil }
        return session
    }

    // MARK: - Công tắc

    private var enabledBinding: Binding<Bool> {
        Binding(get: { enabled }, set: { module.setEnabled($0, environment: environment) })
    }

    private func startProblemBanner(_ text: String) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late).accessibilityHidden(true)
            Text(verbatim: text).font(Typography.control).foregroundStyle(Palette.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Thử lại") { module.retry() }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.late, lineWidth: 1))
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .font(Typography.caption)
            .foregroundStyle(Palette.text3)
            .padding(.horizontal, 2)
            .padding(.top, -12)
    }

    // MARK: - Đường xuất

    private var cableRow: some View {
        let resolution = module.session?.cableResolution ?? .none
        return SettingsRow(
            title: "Dây USB-DMX", detail: LightingSettingsText.cableDetail(resolution), showsDivider: true
        ) {
            cableStatus
        }
    }

    @ViewBuilder private var cableStatus: some View {
        let status = LightingSettingsText.status(module.session?.link, loading: module.session?.phase == .loading)
        if let lamp = status.lamp {
            HStack(spacing: 6) {
                Lamp(style: .steady(lamp == .ok ? Palette.ok : Palette.late))
                Text(verbatim: status.text).font(Typography.controlStrong).foregroundStyle(Palette.text)
            }
            .fixedSize()
        } else {
            Pill(text: status.text, foreground: Palette.text2, background: Palette.bgPressed)
        }
    }

    /// Cổng chưa chắc là dây ("Dùng dây này") hoặc nhiều dây (chọn một); dây cố định thì nút về tự nhận.
    @ViewBuilder private var cableChoices: some View {
        let resolution = module.session?.cableResolution ?? .none
        let candidates = LightingSettingsText.choiceCandidates(resolution)
        ForEach(Array(candidates.enumerated()), id: \.element.path) { index, candidate in
            SettingsRow(
                title: "",
                verbatimTitle: UIText.s("Cổng %@", "\(candidate.name)"),
                detail: LightingSettingsText.candidateDetail(candidate),
                showsDivider: true
            ) {
                Button("Dùng dây này") {
                    if case .ambiguous = resolution {
                        module.chooseCable(candidate.name)
                    } else {
                        module.confirmCable(candidate.name)
                    }
                }
            }
        }
        if case .fixed(let name) = environment.settings.value.lighting.cable {
            SettingsRow(
                title: LocalizedStringKey(UIText.s("Chỉ dùng dây %@", "\(name)")),
                detail: String(localized: "Dây này vắng thì Hệ thống chờ, không lấy dây khác"), showsDivider: true
            ) {
                Button("Tự nhận dây") { module.chooseCable(nil) }
            }
        }
    }

    /// "Kiểm đèn": mở bảng Thử kênh (đóng thì bấm lại hoặc "Đóng bảng thử").
    private var testRow: some View {
        let canTest = runningSession.map { session in session.controller.rig.fixtures.contains { $0.address != nil } }
        return SettingsRow(
            title: "Kiểm đèn", detail: String(localized: "Đẩy từng kênh lên để biết đèn nào ở địa chỉ nào"),
            showsDivider: module.channelTest != nil
        ) {
            Button("Thử kênh…") {
                if module.channelTest == nil { module.openChannelTest() } else { module.closeChannelTest() }
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .disabled(canTest != true)
        }
    }

    // MARK: - Khi thoát

    private var exitOptions: [SegmentedChoice<LightingSettings.ExitMode>.Option] {
        var options = [
            SegmentedChoice<LightingSettings.ExitMode>.Option(value: .hold, title: String(localized: "Giữ nguyên đèn"))
        ]
        if let rest = LightingSettingsText.restScene(
            scenes: module.session?.controller.scenes ?? [:], exitMode: environment.settings.value.lighting.exitMode)
        {
            options.append(.init(value: .restScene(rest.id), title: UIText.s("Chạy cảnh “%@”", "\(rest.name)")))
        }
        return options
    }

    private var exitBinding: Binding<LightingSettings.ExitMode> {
        Binding(
            get: { environment.settings.value.lighting.exitMode },
            set: { module.setExitMode($0) })
    }
}

/// Chữ và lựa chọn của Cài đặt › Đèn, hàm thuần để test.
enum LightingSettingsText {
    enum LampKind: Equatable { case ok, late }

    static let reopenDetail = String(
        localized: "Dưới 12 giờ: đèn tự về đúng cảnh lúc đóng, không tắt rồi bật. Lâu hơn: chỉ mời chạy lại.")
    static let droppedNote =
        String(
            localized:
                "Đèn giữ cảnh cuối khi rớt dây. Cắm lại là Hệ thống tự mở lại và gửi tiếp cảnh đang chạy, không cần bấm gì."
        )

    static let noLibraryNote = String(
        localized: "Mở một thư viện để sửa Giàn đèn và Nhóm đèn (lưu trong thư mục lighting/ của thư viện).")

    /// Lỗi đọc ghi tệp `lighting/` (ví dụ `rig.json` hỏng, đã giữ bản `.bak`), ba lời mới nhất.
    static func storageNotes(_ notes: [LightingNote]) -> [String] {
        let messages = notes.compactMap { note -> String? in
            if case .storage = note { return note.message }
            return nil
        }
        var seen = Set<String>()
        return Array(messages.reversed().filter { seen.insert($0).inserted }.prefix(3).reversed())
    }

    static func switchDetail(enabled: Bool) -> String {
        enabled
            ? String(
                localized:
                    "Đang bật: ô Đèn hiện ở màn Trực tiếp, Hệ thống gửi đèn qua dây USB-DMX. Tắt là đèn giữ nguyên cảnh cuối."
            )
            : String(
                localized: """
                    Đang tắt: Hệ thống không mở dây USB-DMX, không gửi gì ra đèn, màn Trực tiếp không có ô Đèn. \
                    Bàn đèn cũ chạy như thường.
                    """)
    }

    /// Dòng mô tả của hàng "Dây USB-DMX".
    static func cableDetail(_ resolution: CableResolution) -> String {
        switch resolution {
        case .use(let candidate):
            let serial =
                candidate.serial.map {
                    $0.isEmpty ? String(localized: " · chưa ghi số máy") : UIText.s(" · số máy %@", "\($0)")
                } ?? ""
            return UIText.s("Dây %@%@ · đường DMX 1", "\(candidate.name)", "\(serial)")
        case .missing(let name):
            return UIText.s("Dây %@ · chờ cắm lại", "\(name)")
        case .needsConfirmation:
            return String(
                localized: "Thấy cổng nối tiếp nhưng chưa chắc là dây USB-DMX. Hệ thống không ghi gì vào cổng lạ.")
        case .ambiguous:
            return String(localized: "Thấy nhiều dây USB-DMX. Chọn dây dùng cho đèn.")
        case .none:
            return String(
                localized: "Cắm dây USB-DMX (loại có chip, kiểu ENTTEC DMX USB Pro) vào Mac. Cắm vào là tự nhận.")
        }
    }

    /// Nhãn trạng thái bên phải: có đèn (đang gửi, rớt) hoặc nhãn xám.
    static func status(_ link: LightingLinkStatus?, loading: Bool) -> (text: String, lamp: LampKind?) {
        guard let link, !loading else { return (String(localized: "Đang mở…"), nil) }
        switch link {
        case .noCable: return (String(localized: "Chưa thấy dây"), nil)
        case .unconfirmed: return (String(localized: "Chờ xác nhận"), nil)
        case .choose: return (String(localized: "Chọn dây"), nil)
        case .ready: return (String(localized: "Sẵn sàng"), nil)
        case .sending: return (String(localized: "Đang gửi · 40 khung/giây"), .ok)
        case .dropped(_, let since):
            return (UIText.s("Rớt lúc %@ · chờ cắm lại", "\(LightingLinkStatus.timeText(since))"), .late)
        case .busy: return (String(localized: "Phần mềm khác đang giữ dây"), .late)
        }
    }

    /// Cổng hiện nút "Dùng dây này".
    static func choiceCandidates(_ resolution: CableResolution) -> [DMXCableCandidate] {
        switch resolution {
        case .needsConfirmation(let list), .ambiguous(let list): return list
        default: return []
        }
    }

    static func candidateDetail(_ candidate: DMXCableCandidate) -> String {
        guard let serial = candidate.serial else {
            return UIText.s("%@ · không trả lời phép hỏi số máy", "\(candidate.path)")
        }
        return serial.isEmpty
            ? UIText.s("%@ · dây ENTTEC chưa ghi số máy", "\(candidate.path)")
            : UIText.s("%@ · số máy %@", "\(candidate.path)", "\(serial)")
    }

    /// Cảnh cho lựa chọn "Chạy cảnh … khi thoát": cảnh đang chọn nếu còn, không thì cảnh tên "Nghỉ".
    static func restScene(scenes: [UUID: LightScene], exitMode: LightingSettings.ExitMode) -> LightScene? {
        if case .restScene(let id) = exitMode, let scene = scenes[id] { return scene }
        // P15: cảnh khởi đầu mang tên theo ngôn ngữ lúc tạo; tìm cả tên Việt lẫn tên đã dịch.
        let names: Set<String> = ["Nghỉ", LightingUIText.t("Nghỉ")]
        return scenes.values.filter { names.contains($0.name) }.min { $0.id.uuidString < $1.id.uuidString }
    }
}
