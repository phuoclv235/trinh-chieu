import AgentLink
import CoreModel
import SwiftUI

/// Mục của cửa sổ Cài đặt (`⌘,`). Lưu mục đang mở để "Chọn lại màn hình" mở thẳng mục Đầu ra.
enum SettingsTab: String, CaseIterable {
    /// Ngôn ngữ giao diện (TQ.1).
    case general
    case outputs
    case zoom
    case audio
    case recording
    case backup
    case library
    case live
    case stage
    case interpretation
    case lighting
    case remote
    case agent
    case audience
    case nodes
    case devices
    case shortcuts

    static let storageKey = "settings.tab"

    var title: String {
        switch self {
        case .general: String(localized: "Chung")
        case .outputs: String(localized: "Đầu ra")
        case .zoom: String(localized: "Zoom")
        case .audio: String(localized: "Âm thanh")
        case .recording: String(localized: "Ghi hình")
        case .backup: String(localized: "Sao lưu")
        case .library: String(localized: "Thư viện")
        case .live: String(localized: "Trực tiếp")
        case .stage: String(localized: "Màn hình nhắc")
        case .interpretation: String(localized: "Phiên dịch")
        case .lighting: String(localized: "Đèn")
        case .remote: String(localized: "Từ xa")
        case .agent: String(localized: "Claude")
        case .audience: String(localized: "Tương tác")
        case .nodes: String(localized: "Máy con")
        case .devices: String(localized: "Thiết bị")
        case .shortcuts: String(localized: "Phím tắt")
        }
    }

    /// Dòng phụ dưới tiêu đề trang.
    var summary: String {
        switch self {
        case .general: String(localized: "Ngôn ngữ giao diện")
        case .outputs: String(localized: "Vai từng màn, Cảnh đầu ra, phần khuất, chia sẻ hình")
        case .zoom: String(localized: "Cầu nối, hình gửi lên Zoom, khi bật Zoom")
        case .audio: String(localized: "Thiết bị ra cho media, tiếng Zoom về và gửi lên Zoom")
        case .recording: String(localized: "Ghi gì, lưu vào đâu, chất lượng, tiếng")
        case .backup: String(localized: "Tự sao lưu chương trình sắp tới mỗi tuần")
        case .library: String(localized: "Thư mục thư viện, Mẫu trình bày, mặc định")
        case .live: String(localized: "Chuyển trang và xoá lớp khi trình chiếu")
        case .stage: String(localized: "Khối thông tin trên màn bục giảng")
        case .interpretation: String(localized: "Nguồn tiếng, gợi ý Kinh Thánh, lời buổi nhóm")
        case .lighting: String(localized: "Điều khiển đèn qua dây USB-DMX")
        case .remote: String(localized: "Điều khiển bằng điện thoại, thiết bị đã ghép")
        case .agent: String(localized: "Claude trên máy này tìm bài, soạn chương trình, đưa lên Xem trước")
        case .audience: String(localized: "Trang hội chúng trên điện thoại")
        case .nodes: String(localized: "Máy con chiếu đồng bộ trong mạng nội bộ")
        case .devices: String(localized: "Bàn MIDI, OSC, bộ điều khiển, thiết bị ngoài")
        case .shortcuts: String(localized: "Phím tắt và nút gán cho từng việc")
        }
    }

    var systemImage: String {
        switch self {
        case .general: "globe"
        case .outputs: "display"
        case .zoom: "video"
        case .audio: "speaker.wave.2"
        case .recording: "record.circle"
        case .backup: "externaldrive"
        case .library: "folder"
        case .live: "dot.radiowaves.left.and.right"
        case .stage: "rectangle.on.rectangle"
        case .interpretation: "captions.bubble"
        case .lighting: "lightbulb"
        case .remote: "iphone"
        case .agent: "person.badge.key"
        case .audience: "person.3"
        case .nodes: "display.2"
        case .devices: "slider.horizontal.3"
        case .shortcuts: "keyboard"
        }
    }

    /// Từ khoá cho ô Tìm ở thanh bên, viết không dấu (so khớp bằng ``SettingsTab/fold(_:)``).
    var keywords: String {
        switch self {
        case .general: "chung ngon ngu tieng anh tieng viet english language"
        case .outputs: "man hinh led canh dau ra phan khuat keo goc live chia se hinh syphon obs trong suot"
        case .zoom: "zoom cau noi camera ao cua so phat oneway studio lam mo nen gui ca nguon vao"
        case .audio: "loa wing zoom kenh tieng media"
        case .recording: "ghi luu chat luong video"
        case .backup: "thu muc sao luu tuan"
        case .library: "mau trinh bay bai hat kinh thanh thu muc"
        case .live: "chuyen canh chuyen trang xoa lop trinh chieu do loi hat"
        case .stage: "dong ho loi nhan buc giang dem nguoc"
        case .interpretation: "dich phu de micro wing kinh thanh"
        case .lighting: "dmx usb canh den"
        case .remote: "dien thoai qr ghep"
        case .agent: "claude ai tro ly mcp soan chuong trinh tu dong"
        case .audience: "hoi chung qr dien thoai"
        case .nodes: "dong bo ghep mang may chu"
        case .devices: "midi osc stream deck pjlink may chieu ban tron"
        case .shortcuts: "phim gan nut midi"
        }
    }

    /// Bỏ dấu và chữ hoa để "zoom", "Đèn", "den" đều khớp.
    static func fold(_ text: String) -> String {
        text.replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "d")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
    }

    func matches(_ query: String) -> Bool {
        let needle = Self.fold(query.trimmingCharacters(in: .whitespaces))
        guard !needle.isEmpty else { return true }
        return Self.fold(title + " " + keywords).contains(needle)
    }
}

/// Nhóm của thanh bên (mẫu `design/settings-window.html`, phương án A).
enum SettingsSidebarSection: CaseIterable {
    case presenting
    case audioVideo
    case connections
    case system

    var title: String {
        switch self {
        case .presenting: String(localized: "Trình chiếu")
        case .audioVideo: String(localized: "Âm thanh và ghi hình")
        case .connections: String(localized: "Kết nối")
        case .system: String(localized: "Hệ thống")
        }
    }

    var tabs: [SettingsTab] {
        switch self {
        case .presenting: [.outputs, .zoom, .stage, .live, .library]
        case .audioVideo: [.audio, .recording, .interpretation]
        case .connections: [.nodes, .remote, .agent, .audience, .devices, .lighting]
        case .system: [.general, .shortcuts, .backup]
        }
    }
}

/// Cửa sổ Cài đặt: thanh bên đủ mọi mục (chia nhóm, ô Tìm, chấm cảnh báo, Xuất/Nhập cấu hình) và trang nội dung
/// rộng cố định; trang tự chia hai cột khi đủ chỗ (``SettingsPage``).
struct SettingsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(InterpretationController.self) private var interpretation
    @AppStorage(SettingsTab.storageKey) private var tab = SettingsTab.outputs.rawValue
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    /// Rộng cố định: vừa màn 1280 và đủ cho hai cột nội dung.
    static let windowWidth: CGFloat = 1240
    static let sidebarWidth: CGFloat = 232

    private var current: SettingsTab { SettingsTab(rawValue: tab) ?? .outputs }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: Self.sidebarWidth)
            Rectangle().fill(Palette.line).frame(width: 1)
            VStack(spacing: 0) {
                header
                Rectangle().fill(Palette.line).frame(height: 1)
                page(current)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .id(current)
            }
            .background(Palette.bgPanel)
        }
        .frame(width: Self.windowWidth)
        .frame(minHeight: 560, idealHeight: 780)
        .tint(Palette.accent)
        .background(Palette.bgPanel)
        .navigationTitle(Text(verbatim: current.title))
        // Nhập cấu hình (.tccfg) hay đổi ở thẻ Thiết bị: áp OSC mới ngay (N11.4).
        .onChange(of: environment.settings.value.oscInbound) { _, value in
            environment.controlLink.apply(value)
        }
        .onChange(of: environment.settings.value.externalDevices) { _, _ in
            environment.applyExternalDevices()
        }
    }

    // MARK: - Thanh bên

    private var sidebar: some View {
        VStack(spacing: 0) {
            SearchField(text: $query, prompt: "Tìm cài đặt", isFocused: $searchFocused)
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    let sections = visibleSections
                    if sections.isEmpty {
                        Text(verbatim: UIText.s("Không có mục nào khớp “%@”.", "\(query)"))
                            .font(Typography.caption)
                            .foregroundStyle(Palette.text3)
                            .padding(8)
                    }
                    ForEach(sections, id: \.section) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: entry.section.title)
                                .font(Typography.caption.weight(.semibold))
                                .foregroundStyle(Palette.text3)
                                .padding(.horizontal, 8)
                                .padding(.bottom, 2)
                            ForEach(entry.tabs, id: \.self) { item in
                                sidebarRow(item)
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
            Rectangle().fill(Palette.line).frame(height: 1)
            VStack(spacing: 6) {
                footerButton(String(localized: "Nhập cấu hình…"), systemImage: "square.and.arrow.down") {
                    SettingsTransferController(environment: environment, interpretation: interpretation).import()
                }
                footerButton(String(localized: "Xuất cấu hình…"), systemImage: "square.and.arrow.up") {
                    SettingsTransferController(environment: environment, interpretation: interpretation).export()
                }
            }
            .padding(12)
        }
        .background(Palette.bgPanel)
        .onSubmit {
            // Enter trong ô Tìm: mở mục đầu tiên khớp.
            if let first = SettingsSidebarSection.allCases.flatMap(\.tabs).first(where: { $0.matches(query) }) {
                tab = first.rawValue
            }
        }
    }

    /// Nhóm và mục còn khớp ô Tìm.
    private var visibleSections: [(section: SettingsSidebarSection, tabs: [SettingsTab])] {
        SettingsSidebarSection.allCases.compactMap { section in
            let tabs = section.tabs.filter { $0.matches(query) }
            return tabs.isEmpty ? nil : (section: section, tabs: tabs)
        }
    }

    private func sidebarRow(_ item: SettingsTab) -> some View {
        let selected = item == current
        return Button {
            tab = item.rawValue
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(selected ? Palette.accent : Palette.text3)
                    .frame(width: 18)
                Text(verbatim: item.title)
                    .font(Typography.body)
                    .foregroundStyle(selected ? Palette.text : Palette.text2)
                Spacer(minLength: 4)
                if let problem = problem(for: item) {
                    Circle().fill(Palette.late).frame(width: 7, height: 7)
                        .help(Text(verbatim: problem))
                        .accessibilityLabel(Text(verbatim: UIText.s("Cần để ý: %@", "\(problem)")))
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .fill(selected ? Palette.bgPressed : Color.clear)
            )
            .overlay(alignment: .leading) {
                if selected {
                    Capsule().fill(Palette.accent).frame(width: 2).padding(.vertical, 7)
                }
            }
        }
        .buttonStyle(.hoverPlain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func footerButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: systemImage)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(ControlButtonStyle(small: true))
    }

    /// Lời báo đang có của mục: hiện chấm vàng ở thanh bên. `nil` là ổn.
    private func problem(for item: SettingsTab) -> String? {
        let warnings = environment.warnings
        switch item {
        case .lighting: return warnings.lightingProblem
        case .nodes: return warnings.nodeProblems.first?.message
        case .devices: return warnings.controlProblem ?? warnings.deviceProblem
        case .remote: return warnings.remoteProblem
        case .agent: return environment.agentLink.problem
        case .audio: return warnings.zoomAudioProblem
        case .zoom: return warnings.zoomCaptionProblem
        default: return nil
        }
    }

    // MARK: - Trang

    private var header: some View {
        let chips = statusChips(for: current)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(verbatim: current.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Palette.text)
                Text(verbatim: current.summary)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            if !chips.isEmpty {
                HStack(spacing: 8) {
                    ForEach(chips) { SettingsStatusChipView(chip: $0) }
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 14)
        .frame(minHeight: 52)
        .background(Palette.bgWindow)
    }

    /// Dải trạng thái đầu trang: điều quan trọng nhất của trang đang đúng hay sai, đọc trong 2 giây
    /// (mẫu `design/settings-pages.html`). Chỉ hiện điều Hệ thống biết chắc, không đoán.
    private func statusChips(for item: SettingsTab) -> [SettingsStatusChip] {
        let settings = environment.settings.value
        var chips: [SettingsStatusChip] = []
        switch item {
        case .outputs:
            let router = environment.outputs
            chips.append(.init(tone: .ok, label: String(localized: "Màn đang cắm"), value: "\(router.displays.count)"))
            if let led = router.attached[.program] {
                chips.append(
                    .init(
                        tone: .ok, label: String(localized: "Màn LED"), value: "\(led.pixelWidth) × \(led.pixelHeight)")
                )
            } else {
                chips.append(
                    .init(tone: .off, label: String(localized: "Màn LED"), value: String(localized: "chưa gắn")))
            }
            if let stage = router.attached[.stage] {
                chips.append(.init(tone: .ok, label: String(localized: "Màn hình nhắc"), value: stage.name))
            }
        case .zoom:
            let window = settings.broadcastWindow
            chips.append(
                .init(
                    tone: window.enabled ? .ok : .off, label: String(localized: "Cửa sổ phát"),
                    value: window.enabled ? "bật · \(window.pixelHeight == 720 ? "1280 × 720" : "1920 × 1080")" : "tắt")
            )
        case .lighting:
            let on = settings.lighting.isEnabled
            chips.append(
                .init(
                    tone: on ? .ok : .off, label: String(localized: "Điều khiển đèn"),
                    value: on ? String(localized: "bật") : String(localized: "tắt")))
        case .nodes:
            let on = settings.nodeHost.enabled
            chips.append(
                .init(
                    tone: on ? .ok : .off, label: String(localized: "Cho máy con nối vào"),
                    value: on ? String(localized: "bật") : String(localized: "tắt")))
        case .agent:
            let link = settings.agentLink
            chips.append(
                .init(
                    tone: link.enabled ? .ok : .off, label: String(localized: "Kết nối"),
                    value: link.enabled ? String(localized: "bật") : String(localized: "tắt")))
            if link.enabled {
                let guest = environment.agentLink.knownGuests.first { $0.lastSeen != .distantPast }
                chips.append(
                    .init(
                        tone: guest == nil ? .off : .ok, label: guest == nil ? "Khách" : "Đã nối",
                        value: guest.map { AgentLinkText.clientTitle($0.name) } ?? String(localized: "chưa có")))
                let live = link.groups.contains(.live)
                chips.append(
                    .init(
                        tone: live ? .hot : .off, label: String(localized: "Lên Màn LED"),
                        value: live ? String(localized: "đang bật") : String(localized: "tắt")))
            }
            chips.append(
                .init(
                    tone: .ok, label: String(localized: "Phạm vi"),
                    value: String(localized: "chỉ máy này, không cổng mạng")))
        case .audience:
            let on = environment.audienceWeb.settings.enabled
            chips.append(
                .init(
                    tone: on ? .ok : .off, label: String(localized: "Trang hội chúng"),
                    value: on ? String(localized: "bật") : String(localized: "tắt")))
        default:
            break
        }
        if let problem = problem(for: item) {
            chips.append(.init(tone: .warn, label: String(localized: "Cần để ý"), value: problem))
        }
        return chips
    }

    @ViewBuilder
    private func page(_ item: SettingsTab) -> some View {
        switch item {
        case .general: GeneralSettingsTab()
        case .outputs: OutputsSettingsTab()
        case .zoom: ZoomSettingsTab()
        case .audio: AudioSettingsTab()
        case .recording: RecordingSettingsTab()
        case .backup: BackupSettingsTab()
        case .library: LibrarySettingsTab()
        case .live: LiveSettingsTab()
        case .stage: StageSettingsTab()
        case .interpretation: InterpretationSettingsTab()
        case .lighting: LightingSettingsTab()
        case .remote: RemoteSettingsTab()
        case .agent: AgentSettingsTab()
        case .audience: AudienceSettingsTab()
        case .nodes: NodesSettingsTab()
        case .devices: DevicesSettingsTab()
        case .shortcuts: ShortcutsSettingsTab()
        }
    }
}

/// Khung chung của một trang: cuộn dọc, lề 24 × 28, nền `--bg-panel`.
///
/// Trang tự chia thành các khối: mỗi ``SectionHeader`` (hay view có ``View/settingsSection()``) mở một khối mới, các view
/// theo sau thuộc khối đó. Đủ rộng thì các khối xếp hai cột kiểu xây gạch (``SettingsColumns``); view trước tiêu đề đầu
/// tiên (lời báo, sơ đồ) và view có ``View/settingsWide()`` trải cả hai cột.
struct SettingsPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            Group(subviews: content) { subviews in
                SettingsColumns(spacing: 24) {
                    ForEach(SettingsBlock.split(subviews)) { block in
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(block.views) { $0 }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutValue(key: SettingsWideKey.self, value: block.wide)
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 420, idealHeight: 640)
        .background(Palette.bgPanel)
    }
}

/// Một khối của ``SettingsPage``: tiêu đề và các view theo sau.
struct SettingsBlock: Identifiable {
    let id: Subview.ID
    var views: [Subview]
    /// Trải cả hai cột: view trước tiêu đề đầu tiên, hay view có ``View/settingsWide()``.
    var wide: Bool
    /// Không nhận thêm view (khối của ``View/settingsWide()``).
    var closed = false

    static func split(_ subviews: SubviewsCollection) -> [SettingsBlock] {
        var blocks: [SettingsBlock] = []
        for view in subviews {
            let values = view.containerValues
            if values.settingsWide {
                blocks.append(SettingsBlock(id: view.id, views: [view], wide: true, closed: true))
            } else if values.settingsSectionStart {
                blocks.append(SettingsBlock(id: view.id, views: [view], wide: false))
            } else if let last = blocks.indices.last, !blocks[last].closed {
                blocks[last].views.append(view)
            } else {
                blocks.append(SettingsBlock(id: view.id, views: [view], wide: true))
            }
        }
        return blocks
    }
}

extension ContainerValues {
    /// View mở một khối mới trong ``SettingsPage`` (``SectionHeader`` tự đặt).
    @Entry var settingsSectionStart = false
    /// View trải cả hai cột trong ``SettingsPage``.
    @Entry var settingsWide = false
}

extension View {
    /// Mở một khối mới trong ``SettingsPage`` (cho view tự có tiêu đề bên trong, như ``BlindZoneSettingsView``).
    func settingsSection() -> some View { containerValue(\.settingsSectionStart, true) }
    /// Trải cả hai cột trong ``SettingsPage`` (sơ đồ, bảng, thanh tìm).
    func settingsWide() -> some View { containerValue(\.settingsWide, true) }
}

private struct SettingsWideKey: LayoutValueKey {
    static let defaultValue = false
}

/// Xếp các khối của ``SettingsPage``: hai cột khi rộng từ `minColumnWidth × 2`, khối mới vào cột đang thấp hơn; khối
/// rộng bắt đầu dưới cả hai cột.
struct SettingsColumns: Layout {
    var spacing: CGFloat = 24
    var minColumnWidth: CGFloat = 400

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 720
        let frames = frames(width: width, subviews: subviews)
        return CGSize(width: width, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = frames(width: bounds.width, subviews: subviews)
        for (index, subview) in subviews.enumerated() {
            let frame = frames[index]
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        let columns = width >= minColumnWidth * 2 + spacing ? 2 : 1
        let columnWidth = columns == 1 ? width : (width - spacing) / 2
        var bottoms = [CGFloat](repeating: 0, count: columns)
        var frames: [CGRect] = []
        for subview in subviews {
            // Khối có phần không co được (bảng, hàng ô số) rộng hơn một cột thì trải cả hai cột, không đè cột bên.
            let fitted = subview.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil))
            if columns == 1 || subview[SettingsWideKey.self] || fitted.width > columnWidth + 0.5 {
                let top = bottoms.max() ?? 0
                let height = subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
                frames.append(CGRect(x: 0, y: top, width: width, height: height))
                bottoms = bottoms.map { _ in top + height + spacing }
            } else {
                let column = bottoms.firstIndex(of: bottoms.min() ?? 0) ?? 0
                let top = bottoms[column]
                let height = fitted.height
                frames.append(
                    CGRect(x: CGFloat(column) * (columnWidth + spacing), y: top, width: columnWidth, height: height))
                bottoms[column] = top + height + spacing
            }
        }
        return frames
    }
}

/// Nhóm biểu mẫu: viền 1 px, bo 8, các hàng chia bằng đường mảnh.
struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgWindow))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.line, lineWidth: 1))
    }
}

/// Một hàng trong nhóm: nhãn và mô tả bên trái, điều khiển bên phải. Cột hẹp (nhãn còn dưới 180 pt) thì điều khiển
/// xuống dưới nhãn (``SettingsRowLayout``) thay vì bóp chữ.
/// Một chip ở dải trạng thái đầu trang Cài đặt.
struct SettingsStatusChip: Identifiable, Equatable {
    enum Tone: Equatable {
        case ok
        case warn
        case off
        /// Đang bật việc hội chúng thấy (Kết nối Claude: Lên Màn LED).
        case hot
    }

    let tone: Tone
    let label: String
    let value: String
    var id: String { label }
}

struct SettingsStatusChipView: View {
    let chip: SettingsStatusChip

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(dotColor)
                .overlay(Circle().strokeBorder(Palette.text3, lineWidth: chip.tone == .off ? 1 : 0))
                .frame(width: 6, height: 6)
            Text(verbatim: chip.label).foregroundStyle(Palette.text2)
            Text(verbatim: chip.value)
                .fontWeight(.semibold)
                .monospacedDigit()
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .font(Typography.caption)
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .frame(height: 24)
        .background(Capsule().fill(Palette.bgRaised))
        .overlay(Capsule().strokeBorder(borderColor))
        .help(Text(verbatim: "\(chip.label): \(chip.value)"))
        .accessibilityElement(children: .combine)
    }

    private var dotColor: Color {
        switch chip.tone {
        case .ok: Palette.ok
        case .warn: Palette.late
        case .off: .clear
        case .hot: Palette.accent
        }
    }

    private var borderColor: Color {
        switch chip.tone {
        case .warn: Palette.late.opacity(0.5)
        case .hot: Palette.accentLine
        case .ok, .off: Palette.lineStrong
        }
    }
}

/// Số đo chung của trang Cài đặt: mọi ô chọn cùng rộng để hai cột thẳng hàng (mẫu `design/settings-pages.html`).
enum SettingsMetrics {
    static let controlWidth: CGFloat = 200
}

/// Dòng gập "Nâng cao: …" cuối một ``SettingsGroup``: việc hiếm dùng hoặc rộng (bảng vùng, kiểm đèn) ẩn đến khi cần.
struct SettingsDisclosure<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var content: Content
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .foregroundStyle(Palette.text3)
                    Text(title).font(Typography.caption).foregroundStyle(Palette.text2)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.hoverPlain)
            .accessibilityValue(isExpanded ? Text("Đang mở") : Text("Đang gập"))
            if isExpanded {
                Hairline()
                content
            }
        }
    }
}

struct SettingsRow<Control: View>: View {
    let title: LocalizedStringKey
    /// P30: tiêu đề đã dịch sẵn hoặc chứa dữ liệu (tên cổng): hiện nguyên văn, không tra bảng dịch, không đọc Markdown.
    var verbatimTitle: String?
    var detail: String?
    /// Màu dòng mô tả; đỏ khi mô tả đang nói một thiết bị mất.
    var detailColor = Palette.text3
    var showsDivider = true
    @ViewBuilder var control: Control

    var body: some View {
        SettingsRowLayout {
            VStack(alignment: .leading, spacing: 2) {
                Group {
                    if let verbatimTitle { Text(verbatim: verbatimTitle) } else { Text(title) }
                }
                .font(Typography.body).foregroundStyle(Palette.text)
                if let detail {
                    Text(verbatim: detail)
                        .font(Typography.caption)
                        .foregroundStyle(detailColor)
                        .lineLimit(4)
                        .truncationMode(.middle)
                        .help(Text(verbatim: detail))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // Gói lại để bố trí luôn nhận đúng hai view, dù `control` có nhiều view hay rỗng.
            HStack(spacing: 8) { control }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            if showsDivider {
                Hairline()
            }
        }
    }
}

/// Bố trí của ``SettingsRow``: nhãn trái, điều khiển phải; không đủ chỗ cho nhãn thì điều khiển xuống dòng dưới nhãn.
/// Cần đúng hai view: nhãn rồi điều khiển.
struct SettingsRowLayout: Layout {
    var spacing: CGFloat = 16
    var stackedSpacing: CGFloat = 8
    var minLabelWidth: CGFloat = 180

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let control = subviews[1].sizeThatFits(.unspecified)
        guard let width = proposal.width else {
            let label = subviews[0].sizeThatFits(.unspecified)
            return CGSize(width: label.width + spacing + control.width, height: max(label.height, control.height))
        }
        if stacks(width: width, controlWidth: control.width) {
            let label = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
            let stacked = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil))
            // Điều khiển không co được thì báo đúng bề rộng thật để khối chứa biết mà trải rộng ra.
            return CGSize(
                width: max(width, stacked.width, label.width), height: label.height + stackedSpacing + stacked.height)
        }
        let label = subviews[0].sizeThatFits(ProposedViewSize(width: width - control.width - spacing, height: nil))
        return CGSize(width: width, height: max(label.height, control.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let control = subviews[1].sizeThatFits(.unspecified)
        if stacks(width: bounds.width, controlWidth: control.width) {
            let labelProposal = ProposedViewSize(width: bounds.width, height: nil)
            let label = subviews[0].sizeThatFits(labelProposal)
            subviews[0].place(at: bounds.origin, proposal: labelProposal)
            subviews[1].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + label.height + stackedSpacing),
                proposal: ProposedViewSize(width: bounds.width, height: nil))
            return
        }
        let labelWidth = bounds.width - control.width - spacing
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
            proposal: ProposedViewSize(width: labelWidth, height: nil))
        subviews[1].place(
            at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing,
            proposal: ProposedViewSize(width: control.width, height: control.height))
    }

    private func stacks(width: CGFloat, controlWidth: CGFloat) -> Bool {
        width - controlWidth - spacing < minLabelWidth
    }
}
