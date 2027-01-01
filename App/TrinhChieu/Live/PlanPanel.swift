import AppKit
import CoreModel
import SwiftUI
import UniformTypeIdentifiers

/// Chương trình buổi nhóm ở cột trái trên (mẫu `design/live.html`, `.plan-head` và `#plan`).
///
/// Bấm một mục: chọn và hiện lưới trang của mục ở giữa. Kéo thả để sắp xếp, kéo từ thư viện vào để thêm. `⌫` bỏ
/// mục đang chọn khỏi chương trình (không xoá bộ trình chiếu), `⌘Z` hoàn tác.
struct ServicePlanPanel: View {
    /// Đổi giá trị: cuộn mục đang chiếu vào giữa vùng nhìn (cột trái vừa đổi chiều cao, T1.20).
    var scrollToken = 0
    @Environment(AppEnvironment.self) private var environment
    @State private var prompt: TextPrompt?
    @State private var promptText = ""
    @State private var savingTemplate = false
    /// Chương trình đang chờ xác nhận xoá.
    @State private var deleting: ServicePlan?

    var body: some View {
        VStack(spacing: 0) {
            PlanHeader(onPrompt: show, onSaveTemplate: { savingTemplate = true }, onDelete: { deleting = $0 })
            if let plan = environment.activePlan, !plan.items.isEmpty {
                PlanOverviewBar(plan: plan)
            }
            Hairline()
            if let plan = environment.activePlan {
                if plan.items.isEmpty {
                    EmptyStateView(
                        systemImage: "text.badge.plus", title: "This service plan is empty",
                        message: "Double-click a song or media in the library below, or drag it here."
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .dropDestination(for: DropItem.self) { items, _ in
                        let (texts, files) = DropItem.split(items)
                        guard files.isEmpty else {
                            Task { await environment.importFilesIntoPlan(files, at: 0) }
                            return true
                        }
                        return insert(texts, at: 0)
                    }
                } else {
                    PlanList(plan: plan, scrollToken: scrollToken, onPrompt: show, onDrop: insert)
                }
            } else {
                EmptyStateView(
                    systemImage: "list.bullet.rectangle", title: "No service plan yet",
                    message: "Create a plan for the coming Lord's Day, then add songs, Bible passages and media."
                ) {
                    Button {
                        environment.createPlan()
                    } label: {
                        Text("New service plan")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: environment.library.map { ObjectIdentifier($0) }) {
            environment.openDefaultPlanIfNeeded()
        }
        .sheet(isPresented: $savingTemplate) {
            SaveTemplateSheet()
        }
        .confirmationDialog(
            Text(verbatim: "Xoá chương trình “\(deleting?.title ?? "")” vào thùng rác?"),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { plan in
            Button(role: .destructive) {
                environment.trashPlan(plan.id)
                deleting = nil
            } label: {
                Text("Xoá chương trình")
            }
            Button(role: .cancel) {
                deleting = nil
            } label: {
                Text("Giữ lại")
            }
        } message: { plan in
            Text(verbatim: PlanTrashText.confirmMessage(plan))
        }
        .alert(prompt?.title ?? "", isPresented: isPrompting, presenting: prompt) { prompt in
            TextField(text: $promptText) { Text(prompt.title) }
            Button(prompt.confirm) { commit(prompt) }
                .keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) {}
        } message: { prompt in
            if let message = prompt.message {
                Text(message)
            }
        }
    }

    private var isPrompting: Binding<Bool> {
        Binding(get: { prompt != nil }, set: { if !$0 { prompt = nil } })
    }

    private func show(_ prompt: TextPrompt) {
        promptText = prompt.initial
        self.prompt = prompt
    }

    private func commit(_ prompt: TextPrompt) {
        switch prompt.kind {
        case .addHeader: environment.addTextItem(header: true, text: promptText)
        case .addNote: environment.addTextItem(header: false, text: promptText)
        case .rename(let id): environment.setText(promptText, for: id)
        case .renamePlan: environment.renamePlan(promptText)
        case .startTime:
            // G34: gõ sai thì hỏi lại kèm lời báo, không bỏ qua lặng lẽ. Đợi hộp cũ đóng hẳn rồi mới mở lại.
            let typed = promptText
            guard !environment.setPlannedStart(typed) else { return }
            var retry = prompt
            retry.message = "Hệ thống chưa hiểu giờ “\(typed)”. Gõ giờ và phút, ví dụ 8:50."
            retry.initial = typed
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                show(retry)
            }
        case .renameTemplate(let id): environment.renamePlanTemplate(id, to: promptText)
        }
    }

    /// Thả dòng thư viện vào chương trình ở vị trí `index`.
    private func insert(_ values: [String], at index: Int) -> Bool {
        // Thẻ khung Media kéo mã media trần (cũng để thả vào chip nhóm): nhận như dòng media của thư viện.
        let rows = values.compactMap {
            LibraryDrag.row(from: $0, environment: environment)
                ?? environment.library?.media[MediaID($0)].map { LibraryRows.row(for: $0) }
        }
        let items = rows.compactMap { environment.planItem(for: $0) }
        environment.insertIntoPlan(items, at: index)
        return !items.isEmpty
    }
}

/// Tổng quan buổi nhóm dưới tên chương trình (T1.25 mục 0 điểm 11): năm số (mục, đã chạy, còn lại, so kế hoạch, giờ
/// xong) và dải dòng thời gian. Thay thanh tiến độ của T1.20.
private struct PlanOverviewBar: View {
    let plan: ServicePlan
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        TimelineView(DiagnosticSwitches.periodic(by: 5)) { context in
            let live = environment.livePlanItemID
            let liveStart = live.flatMap { environment.actualStart(of: $0) }
            let schedule = PlanSchedule(plan: plan)
            let overview = PlanOverview(
                plan: plan, schedule: schedule, liveItemID: live, liveStartedAt: liveStart,
                firstStartedAt: firstStart, now: context.date)
            VStack(alignment: .leading, spacing: 4) {
                // Số giờ đặt hai đầu vạch thời gian, chữ nhỏ không bị cắt (Phuoc chọn gọn tối đa 2026-12-30). Đủ năm số
                // (cả "Còn lại") ở lời nhắc khi rê chuột.
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        statText("\(overview.position.map(String.init) ?? "–")/\(overview.count)")
                        sep
                        statText(PlanOverview.minutesText(overview.elapsed))
                        label(String(localized: "đã chạy"))
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 4) {
                        if let drift = overview.driftText {
                            statText(drift, color: overview.isLate ? Palette.late : Palette.text)
                            sep
                        }
                        label(String(localized: "xong"))
                        statText(overview.finish.map { LiveClock.shortTime($0) } ?? "–")
                    }
                }
                .lineLimit(1)
                .help(Text(verbatim: overviewHelp(overview)))
                PlanTimelineStrip(
                    plan: plan, starts: schedule.projected(plan: plan, liveItemID: live, liveStartedAt: liveStart),
                    liveItemID: live, liveStartedAt: liveStart, now: context.date)
                if overview.unsetCount > 0 {
                    Text(verbatim: UIText.s("%@ mục chưa đặt giờ", "\(overview.unsetCount)"))
                        .font(Typography.small)
                        .foregroundStyle(Palette.text3)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .padding(.bottom, 9)
        }
    }

    private var sep: some View {
        Text(verbatim: "·").font(Typography.numberSmall).foregroundStyle(Palette.text3)
    }

    private func statText(_ value: String, color: Color = Palette.text) -> some View {
        Text(verbatim: value)
            .font(Typography.numberSmall.weight(.semibold))
            .foregroundStyle(color)
    }

    private func label(_ text: String) -> some View {
        Text(verbatim: text).font(Typography.numberSmall).foregroundStyle(Palette.text3)
    }

    /// Đủ năm số khi rê chuột: Mục, Đã chạy, Còn lại, So kế hoạch, Xong dự kiến.
    private func overviewHelp(_ overview: PlanOverview) -> String {
        [
            "\(String(localized: "Mục")): \(overview.position.map(String.init) ?? "–")/\(overview.count)",
            "\(String(localized: "Đã chạy")): \(PlanOverview.minutesText(overview.elapsed))",
            "\(String(localized: "Còn lại")): \(PlanOverview.minutesText(overview.remaining))",
            "\(String(localized: "So kế hoạch")): \(overview.driftText ?? "–")",
            "\(String(localized: "Xong dự kiến")): \(overview.finish.map { LiveClock.shortTime($0) } ?? "–")",
        ].joined(separator: "\n")
    }

    /// Giờ mục đầu tiên lên màn trong lần mở chương trình này.
    private var firstStart: Date? {
        plan.items.compactMap { environment.actualStart(of: $0.id) }.min()
    }

}

/// Dải dòng thời gian một hàng: đoạn đã xong mờ, đoạn đang chiếu cam đất có kim vị trí, đoạn chưa đặt thời lượng nét
/// đứt. Rê chuột thấy tên và giờ; bấm đoạn là chọn mục (không lên màn).
private struct PlanTimelineStrip: View {
    let plan: ServicePlan
    let starts: [UUID: Date]
    let liveItemID: UUID?
    let liveStartedAt: Date?
    let now: Date
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let items = plan.items.filter { !$0.isHeader }
        let liveIndex = items.firstIndex { $0.id == liveItemID }
        GeometryReader { proxy in
            let widths = PlanTimeline.widths(items.map(\.plannedDuration), width: proxy.size.width)
            HStack(spacing: PlanTimeline.gap) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    segment(item, index: index, liveIndex: liveIndex)
                        .frame(width: widths.indices.contains(index) ? widths[index] : 0)
                }
            }
        }
        .frame(height: 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Dòng thời gian chương trình"))
    }

    @ViewBuilder private func segment(_ item: ServicePlanItem, index: Int, liveIndex: Int?) -> some View {
        let isLive = index == liveIndex
        let isPast = liveIndex.map { index < $0 } ?? false
        let hasDuration = (item.plannedDuration ?? 0) > 0
        let shape = RoundedRectangle(cornerRadius: 2)
        ZStack(alignment: .leading) {
            if hasDuration {
                shape.fill(isLive ? Palette.accent : (isPast ? Palette.lineStrong : Palette.bgRaised))
                    .overlay(shape.strokeBorder(isLive ? Color.clear : Palette.line, lineWidth: 1))
            } else {
                shape.strokeBorder(Palette.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            }
            if isLive, let duration = item.plannedDuration, duration > 0, let liveStartedAt {
                GeometryReader { proxy in
                    let fraction = min(1, max(0, now.timeIntervalSince(liveStartedAt) / duration))
                    Rectangle().fill(Palette.text)
                        .frame(width: 2, height: 14)
                        .offset(x: max(0, proxy.size.width * fraction - 1), y: -2)
                }
            }
        }
        .opacity(isPast ? 0.55 : 1)
        .contentShape(Rectangle())
        .onTapGesture { environment.selectPlanItem(item) }
        .help(Text(verbatim: helpText(item)))
    }

    private func helpText(_ item: ServicePlanItem) -> String {
        let title = PlanItemInfo(item: item, environment: environment).title
        var parts = [title]
        if let start = starts[item.id] { parts.append(LiveClock.shortTime(start)) }
        parts.append(PlanSchedule.durationText(item.plannedDuration))
        return parts.joined(separator: " · ")
    }
}

/// Hộp thoại hỏi một dòng chữ (thêm tiêu đề phần, ghi chú, đổi tên, đổi giờ bắt đầu).
struct TextPrompt {
    enum Kind {
        case addHeader
        case addNote
        case rename(UUID)
        case renamePlan
        case startTime
        case renameTemplate(UUID)
    }

    let kind: Kind
    let title: LocalizedStringKey
    let confirm: LocalizedStringKey
    var message: LocalizedStringKey?
    var initial = ""
}

/// Đầu khối chương trình: tên, ngày và giờ bắt đầu, chọn chương trình, nút "+".
private struct PlanHeader: View {
    let onPrompt: (TextPrompt) -> Void
    let onSaveTemplate: () -> Void
    let onDelete: (ServicePlan) -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let plan = environment.activePlan
        HStack(alignment: .center, spacing: 8) {
            Menu {
                planMenu(current: plan)
            } label: {
                // Đầu khung gọn tối đa (Phuoc chọn 2026-12-30, mẫu `design/status-check-button.html`): một dòng tên,
                // ngày và giờ bắt đầu nằm ở lời nhắc khi rê chuột; đèn Kiểm tra đã lên nút trên thanh công cụ.
                HStack(spacing: 5) {
                    Text(verbatim: plan?.title ?? String(localized: "Service plan"))
                        .font(.system(size: 15, weight: .bold))
                        .tracking(-0.15)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Palette.text3)
                }
                .frame(height: Metrics.controlHeightSmall)
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.hoverPlain)
            .menuIndicator(.hidden)
            .fixedSize(horizontal: false, vertical: true)
            .help(Text(verbatim: plan.map(helpText) ?? String(localized: "Choose a service plan")))
            if environment.isActivePlanLocked {
                LockTag()
            }
            Spacer(minLength: 0)
            PlannedStartCountdown()
            Menu {
                Button("Add section heading…") {
                    onPrompt(TextPrompt(kind: .addHeader, title: "Add section heading", confirm: "Add"))
                }
                Button("Add note…") {
                    onPrompt(TextPrompt(kind: .addNote, title: "Add note", confirm: "Add"))
                }
                Divider()
                // TD.6: dựng vòng tự lặp từ ảnh, video rồi chèn lên đầu chương trình.
                Button {
                    environment.beginPreServiceLoop()
                } label: {
                    Text("Tạo Vòng trước giờ nhóm…")
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.text2)
                    .frame(width: Metrics.controlHeightSmall, height: Metrics.controlHeightSmall)
                    .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
                    .overlay {
                        RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1)
                    }
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.hoverPlain)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(plan == nil)
            .help(Text("Add a section heading or a note"))
            .accessibilityLabel(Text("Add item"))
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.top, 9)
        .padding(.bottom, 6)
        // Tự kiểm phần Nội dung khi nạp hoặc sửa chương trình (TD.8), chờ 1 giây cho thôi gõ rồi mới kiểm. Đổi Cảnh của
        // một đầu ra cũng kiểm lại, để dòng "ô nguồn vào thiếu" của Cảnh cũ không còn treo trên bảng (Phuoc 31/12).
        .task(id: AutoCheckKey(plan: plan, looks: environment.show?.state.looks ?? [:])) {
            guard plan != nil else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await environment.preflight.autoCheck(environment)
        }
    }

    @ViewBuilder private func planMenu(current: ServicePlan?) -> some View {
        let plans = (environment.library?.plans.values).map { Array($0) } ?? []
        ForEach(plans.sorted { ($0.date, $0.title) > ($1.date, $1.title) }) { plan in
            Button {
                environment.openPlan(plan.id)
            } label: {
                if plan.id == current?.id {
                    Label(plan.title, systemImage: "checkmark")
                } else {
                    Text(verbatim: plan.title)
                }
            }
        }
        if !plans.isEmpty {
            Divider()
        }
        Section {
            Button("New service plan") {
                environment.createPlan()
            }
            // ⇧⌥⌘N: ⌥⌘N là "Bài hát mới từ văn bản…" ở menu Tệp (G2, 22/12).
            .keyboardShortcut("n", modifiers: [.command, .option, .shift])
            templateButtons
        }
        ComposePlanOpenButton {
            Text("Dựng từ văn bản…")
        }
        if let current {
            Button("Rename…") {
                onPrompt(
                    TextPrompt(
                        kind: .renamePlan, title: "Rename service plan", confirm: "Rename", initial: current.title))
            }
            Button {
                onSaveTemplate()
            } label: {
                Text("Lưu thành mẫu…")
            }
            Button("Change start time…") {
                onPrompt(
                    TextPrompt(
                        kind: .startTime, title: "Planned start time", confirm: "Change",
                        message: "Hours and minutes, for example 8:50.",
                        initial: current.plannedStart.map(PlanSchedule.displayClock) ?? "9:00"))
            }
        }
        deleteButtons(current: current, plans: plans)
    }

    /// Xoá chương trình đang mở, và menu con xoá chương trình khác (chương trình cũ) mà không phải mở nó ra.
    @ViewBuilder private func deleteButtons(current: ServicePlan?, plans: [ServicePlan]) -> some View {
        let others = plans.filter { $0.id != current?.id }.sorted { ($0.date, $0.title) > ($1.date, $1.title) }
        if current != nil || !others.isEmpty {
            Divider()
        }
        if let current {
            let block = environment.planDeletionBlock(current.id)
            Button(role: .destructive) {
                onDelete(current)
            } label: {
                Text(verbatim: PlanTrashText.menuTitle(block: block))
            }
            .disabled(block != nil)
        }
        if !others.isEmpty {
            Menu {
                ForEach(others) { plan in
                    let block = environment.planDeletionBlock(plan.id)
                    Button(role: .destructive) {
                        onDelete(plan)
                    } label: {
                        Text(verbatim: PlanTrashText.otherTitle(plan, block: block))
                    }
                    .disabled(block != nil)
                }
            } label: {
                Text("Xoá chương trình khác")
            }
        }
    }

    /// Mẫu dựng sẵn rồi mẫu của bạn (TD.1). Chọn là tạo chương trình, tên mở sẵn để gõ đè. Mẫu của bạn có menu con
    /// để đổi tên, xoá (SwiftUI không có chuột phải trên mục menu).
    @ViewBuilder private var templateButtons: some View {
        let choices = environment.planTemplateChoices
        Text("Mẫu dựng sẵn")
        ForEach(choices.builtIn) { template in
            Button {
                create(from: template)
            } label: {
                Text(verbatim: "\(template.name)  ·  \(template.summary)")
            }
        }
        if !choices.mine.isEmpty {
            Text("Mẫu của bạn")
            ForEach(choices.mine) { template in
                Button {
                    create(from: template)
                } label: {
                    Text(verbatim: "\(template.name)  ·  \(template.summary)")
                }
            }
            Menu {
                ForEach(choices.mine) { template in
                    Menu {
                        Button {
                            onPrompt(
                                TextPrompt(
                                    kind: .renameTemplate(template.id), title: "Đổi tên mẫu", confirm: "Rename",
                                    initial: template.name))
                        } label: {
                            Text("Đổi tên…")
                        }
                        Button(role: .destructive) {
                            environment.trashPlanTemplate(template.id)
                        } label: {
                            Text("Xoá vào thùng rác")
                        }
                    } label: {
                        Text(verbatim: template.name)
                    }
                }
            } label: {
                Text("Quản lý mẫu của bạn")
            }
        }
    }

    /// Tạo từ mẫu rồi mở ô đổi tên với tên mặc định để gõ đè.
    private func create(from template: PlanTemplate) {
        guard let plan = environment.createPlan(fromTemplate: template.id) else { return }
        onPrompt(TextPrompt(kind: .renamePlan, title: "Rename service plan", confirm: "Rename", initial: plan.title))
    }

    /// "Chúa Nhật 29/11/2026 · bắt đầu 8:50".
    /// Lời nhắc khi rê chuột lên tên: "Chọn chương trình", rồi ngày và giờ bắt đầu.
    private func helpText(_ plan: ServicePlan) -> String {
        let detail = subtitle(plan)
        let choose = String(localized: "Choose a service plan")
        return detail.isEmpty ? choose : "\(choose)\n\(detail)"
    }

    private func subtitle(_ plan: ServicePlan) -> String {
        var parts: [String] = []
        if let day = PlanSchedule.day(plan.date) {
            parts.append(LiveClock.dayText(day))
        }
        if let start = plan.plannedStart {
            parts.append(String(format: String(localized: "starts %@"), PlanSchedule.displayClock(start)))
        }
        return parts.joined(separator: " · ")
    }
}

/// Danh sách mục (kéo thả sắp xếp, nhận dòng thư viện kéo vào).
/// Nhãn "Khoá" cạnh tên chương trình khi đang khoá khi đang nhóm (TD.2).
private struct LockTag: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "lock.fill")
                .font(.system(size: 10, weight: .medium))
            Text("Khoá")
                .font(Typography.small)
        }
        .foregroundStyle(Palette.lock)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.lockSoft))
        .fixedSize()
        .help(Text("Đang khoá khi đang nhóm"))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Đang khoá khi đang nhóm"))
    }
}

private struct PlanList: View {
    let plan: ServicePlan
    let scrollToken: Int
    let onPrompt: (TextPrompt) -> Void
    let onDrop: ([String], Int) -> Bool
    @Environment(AppEnvironment.self) private var environment
    /// Dòng mục đang có thẻ kéo ngang qua (viền nhạt và dòng chữ giải thích bên dưới).
    @State private var dropTargetID: UUID?
    /// Dòng Chương trình đang được kéo để đổi thứ tự và vạch chèn đang hiện (Phuoc 2026-12-23).
    @State private var draggingItemID: UUID?
    @State private var reorderMark: ReorderMark?

    /// Vạch chèn cam ở mép trên hay mép dưới của dòng mà mục kéo sẽ chiếm chỗ.
    private struct ReorderMark: Equatable {
        let rowID: UUID
        let below: Bool
    }

    var body: some View {
        let schedule = PlanSchedule(plan: plan)
        let live = environment.livePlanItemID
        let starts = schedule.projected(
            plan: plan, liveItemID: live, liveStartedAt: live.flatMap { environment.actualStart(of: $0) })
        let nowIndex = Self.nowIndex(plan: plan, schedule: schedule, now: Date())
        let progress = PlanProgress(
            plan: plan, liveItemID: environment.livePlanItemID, liveStartedAt: nil, now: Date())
        ScrollViewReader { proxy in
            list(starts: starts, nowIndex: nowIndex, progress: progress)
                .onChange(of: environment.livePlanItemID) { _, _ in scrollToLive(proxy) }
                .onChange(of: scrollToken) { _, _ in scrollToLive(proxy) }
        }
    }

    /// Mục đang chiếu vào giữa vùng nhìn, để phần Chương trình khi thấp vẫn thấy mục đang chiếu và mục kế.
    private func scrollToLive(_ proxy: ScrollViewProxy) {
        guard let id = environment.livePlanItemID, plan.items.contains(where: { $0.id == id }) else { return }
        proxy.scrollTo(id, anchor: .center)
    }

    private func list(starts: [UUID: Date], nowIndex: Int?, progress: PlanProgress) -> some View {
        List {
            ForEach(Array(plan.items.enumerated()), id: \.element.id) { index, item in
                VStack(spacing: 0) {
                    if index == nowIndex {
                        NowLine()
                    }
                    let stage = PlanRow.Stage(item: item.id, progress: progress, liveID: environment.livePlanItemID)
                    PlanRow(item: item, start: starts[item.id], stage: stage, onPrompt: onPrompt)
                        // Kéo dòng để đổi thứ tự (Phuoc 2026-12-23). Tự làm bằng mã kéo thay vì `List.onMove`: thả lên
                        // dòng (gắn thẻ vào mục, TD.9) chiếm mất lần kéo của `onMove` trên macOS. Đang khoá thì tắt.
                        .modifier(
                            PlanRowDrag(enabled: !environment.isActivePlanLocked) {
                                draggingItemID = item.id
                                return NSItemProvider(object: PlanReorder.payload(for: item.id) as NSString)
                            }
                        )
                        .overlay(alignment: reorderMark?.below == true ? .bottom : .top) {
                            if reorderMark?.rowID == item.id {
                                Rectangle().fill(Palette.accent).frame(height: 2)
                                    .allowsHitTesting(false)
                            }
                        }
                        .overlay {
                            if dropTargetID == item.id, item.isLiveable {
                                Rectangle().strokeBorder(Palette.accentLine, lineWidth: 1.5)
                                    .background(Palette.accentSoft.opacity(0.5))
                                    .allowsHitTesting(false)
                            }
                        }
                        // TD.9 PR 2b: thả thẻ Nền, Lớp phủ, Âm thanh, Cảnh lên dòng mục là gắn vào mục (thẻ Clip: thêm mục mới).
                        .dropDestination(for: DropItem.self) { items, _ in
                            dropOnRow(items, item: item, index: index)
                        } isTargeted: { targeted in
                            rowTargeted(targeted, item: item, index: index)
                        }
                    if dropTargetID == item.id, item.isLiveable {
                        DropTip(locked: !environment.canEditItemActions)
                    }
                    if stage == .next, environment.livePlanItemID != nil {
                        UpcomingBox(item: item)
                    }
                }
                .id(item.id)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            // Đang khoá khi đang nhóm: tắt kéo để sắp xếp, thả bài mới vào vẫn được (TD.2).
            .dropDestination(for: DropItem.self) { items, index in
                let (texts, files) = DropItem.split(items)
                if let moving = Self.planDrag(in: texts) {
                    endReorder()
                    environment.movePlanItem(moving, to: index)
                    return
                }
                if !files.isEmpty {
                    // Ảnh, PowerPoint từ Finder: thành bộ trình chiếu rồi vào chương trình (TN.1).
                    Task { await environment.importFilesIntoPlan(files, at: index) }
                }
                if !texts.isEmpty {
                    _ = onDrop(texts, index)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
    }

    /// Thả lên một dòng mục: thẻ Nền, Lớp phủ, Âm thanh, Cảnh thì gắn vào mục (giữ `⌥` khi thả là thêm thành mục mới như cũ);
    /// dòng thư viện (bài hát, Kinh Thánh, media), tệp từ Finder thì thêm thành mục ngay sau dòng đó.
    private func dropOnRow(_ items: [DropItem], item: ServicePlanItem, index: Int) -> Bool {
        dropTargetID = nil
        let (texts, files) = DropItem.split(items)
        // Dòng Chương trình thả lên dòng khác: đổi thứ tự, mục chiếm chỗ dòng đó.
        if let moving = Self.planDrag(in: texts) {
            endReorder()
            return environment.movePlanItem(moving, onto: item.id)
        }
        if !files.isEmpty {
            Task { await environment.importFilesIntoPlan(files, at: index + 1) }
            return true
        }
        let asNewItem = NSEvent.modifierFlags.contains(.option)
        if !asNewItem, item.isLiveable,
            let attachment = texts.lazy.compactMap({ environment.itemAttachment(fromDrag: $0) }).first
        {
            return environment.attachToItem(attachment, itemID: item.id)
        }
        // Thẻ Cảnh, nút Cảnh đèn không thành mục được.
        let insertable = texts.filter {
            !$0.hasPrefix(AppEnvironment.lookDragPrefix) && !$0.hasPrefix(AppEnvironment.lightSceneDragPrefix)
        }
        return !insertable.isEmpty && onDrop(insertable, index + 1)
    }

    /// Thẻ kéo vào / ra khỏi một dòng: dòng Chương trình thì hiện vạch chèn, thẻ khác thì viền và dòng chữ gắn vào mục.
    private func rowTargeted(_ targeted: Bool, item: ServicePlanItem, index: Int) {
        guard targeted else {
            if dropTargetID == item.id { dropTargetID = nil }
            if reorderMark?.rowID == item.id { reorderMark = nil }
            return
        }
        if let moving = currentPlanDrag() {
            dropTargetID = nil
            guard moving != item.id, let source = plan.items.firstIndex(where: { $0.id == moving }) else {
                reorderMark = nil
                return
            }
            reorderMark = ReorderMark(rowID: item.id, below: PlanReorder.insertsBelow(from: source, onto: index))
        } else {
            reorderMark = nil
            dropTargetID = item.id
        }
    }

    /// Mục Chương trình đang được kéo, đọc từ bảng kéo của macOS; bảng kéo chưa có chữ thì dùng mục vừa bắt đầu kéo.
    private func currentPlanDrag() -> UUID? {
        if let text = NSPasteboard(name: .drag).string(forType: .string) {
            return PlanReorder.itemID(fromDrag: text)
        }
        return NSEvent.pressedMouseButtons != 0 ? draggingItemID : nil
    }

    private func endReorder() {
        draggingItemID = nil
        reorderMark = nil
    }

    static func planDrag(in texts: [String]) -> UUID? {
        texts.lazy.compactMap(PlanReorder.itemID(fromDrag:)).first
    }

    /// Vạch "bây giờ" nằm trước mục đầu tiên có giờ dự kiến sau lúc này (chỉ trong ngày nhóm).
    static func nowIndex(plan: ServicePlan, schedule: PlanSchedule, now: Date) -> Int? {
        guard let start = schedule.start, let end = schedule.end, Calendar.current.isDate(start, inSameDayAs: now),
            now >= start, now < end
        else { return nil }
        return plan.items.firstIndex { (schedule.starts[$0.id] ?? .distantPast) > now }
    }
}

/// Cho kéo một dòng Chương trình để đổi thứ tự; tắt khi đang khoá khi đang nhóm.
private struct PlanRowDrag: ViewModifier {
    let enabled: Bool
    let provider: () -> NSItemProvider

    func body(content: Content) -> some View {
        if enabled {
            content.onDrag(provider)
        } else {
            content
        }
    }
}

/// Dòng chữ dưới dòng mục khi kéo thẻ ngang qua (TD.9 PR 2b, `.drop-tip`).
private struct DropTip: View {
    let locked: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: locked ? "lock.fill" : "plus.circle")
                .font(.system(size: 10))
                .accessibilityHidden(true)
            Text(
                verbatim: locked
                    ? String(localized: "Đang khoá khi đang nhóm: không gắn hành động mới được. Bấm ⌘L để mở khoá.")
                    : String(
                        localized: "Thả để gắn vào mục: thẻ chạy khi vào mục. Giữ ⌥ khi thả để thêm thành mục mới.")
            )
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
        }
        .font(Typography.small)
        .foregroundStyle(locked ? Palette.text2 : Palette.accent)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 40)
        .padding(.trailing, 12)
        .padding(.vertical, 4)
    }
}

/// Ô "Sắp đổi" dưới mục kế tiếp (TD.9, `.next-box`): những gì đổi khi bấm mục đó. Không có gì đổi thì không hiện.
private struct UpcomingBox: View {
    let item: ServicePlanItem
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let lines = ItemActionText.upcomingLines(next: item, environment: environment)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text(
                    verbatim: UIText.s(
                        "Sắp đổi khi bấm “%@”", "\(PlanItemInfo(item: item, environment: environment).title)")
                )
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.text2)
                .lineLimit(1)
                .truncationMode(.tail)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    HStack(spacing: 6) {
                        Image(systemName: line.icon)
                            .font(.system(size: 10))
                            .frame(width: 12)
                            .accessibilityHidden(true)
                        Text(verbatim: line.text)
                            .strikethrough(line.isMissing)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .font(Typography.small)
                    .foregroundStyle(line.isMissing ? Palette.late : Palette.text3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(Palette.line, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            )
            .padding(.leading, 40)
            .padding(.trailing, 12)
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Vạch giờ hiện tại (`.now-line`).
private struct NowLine: View {
    var body: some View {
        TimelineView(DiagnosticSwitches.periodic(by: 30)) { context in
            ZStack(alignment: .trailing) {
                Rectangle().fill(Palette.late).frame(height: 1)
                Text(verbatim: LiveClock.shortTime(context.date))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Palette.lateInk)
                    .padding(.horizontal, 5)
                    .frame(height: 17)
                    .background(RoundedRectangle(cornerRadius: 3).fill(Palette.late))
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .frame(height: 17)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Now"))
            .accessibilityValue(Text(verbatim: LiveClock.shortTime(context.date)))
        }
    }
}

/// Một mục chương trình (`.row`): giờ dự kiến, biểu tượng loại, tiêu đề, dòng phụ, đèn đang chiếu, thời lượng.
private struct PlanRow: View {
    /// Vị trí của mục so với mục đang chiếu (T1.20 mục 3.3b).
    enum Stage {
        case live
        case next
        case past
        case later

        init(item: UUID, progress: PlanProgress, liveID: UUID?) {
            if item == liveID {
                self = .live
            } else if item == progress.nextID {
                self = .next
            } else if progress.pastIDs.contains(item) {
                self = .past
            } else {
                self = .later
            }
        }
    }

    let item: ServicePlanItem
    let start: Date?
    let stage: Stage
    let onPrompt: (TextPrompt) -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false

    var body: some View {
        let info = PlanItemInfo(item: item, environment: environment)
        let isSelected = environment.planEditing.selectedItemID == item.id
        let isLive = stage == .live
        // Mục đang mở ở khung trang giữa (mục 5 mẫu `design/ui-fix-0926.html`): vạch cam 3 điểm ở mép trái nối với
        // viền cam của khung trang.
        let isBrowsed = environment.browseOrigin == .plan(itemID: item.id)
        Group {
            if case .header(let header) = item {
                VStack(alignment: .leading, spacing: 0) {
                    Rectangle().fill(Palette.line).frame(height: 1)
                    // Tiêu đề phần mỏng, chữ đậm in hoa (Phuoc 2026-12-23: "Cho khung Tiêu đề phần mỏng lại, chữ đậm
                    // in hoa"): cao 22 thay 36, chỉ đổi cách hiện, tên lưu trong tệp giữ nguyên.
                    Text(verbatim: header.title.uppercased(with: Locale(identifier: "vi_VN")))
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(Palette.text2)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
                        .padding(.leading, 16)
                        .padding(.trailing, 12)
                        .padding(.vertical, 2)
                        .padding(.bottom, 4)
                }
                .padding(.top, 6)
            } else {
                HStack(spacing: 8) {
                    Text(verbatim: start.map { LiveClock.shortTime($0) } ?? "")
                        .font(.system(size: 12, weight: isLive ? .semibold : .regular, design: .monospaced))
                        .foregroundStyle(isLive ? Palette.accent : Palette.text)
                        .frame(width: 40, alignment: .leading)
                    // Phuoc 2026-12-20 "Đủ thông tin nhưng thon gọn minimalism": nhãn lớp màu thay biểu tượng loại
                    // (loại nằm ở chữ phụ), dòng thường gọn một hàng; dòng đang chiếu giữ hai hàng.
                    Group {
                        if let layer = info.layer {
                            LayerTag(kind: layer, size: 14)
                                .help(Text(verbatim: Self.layerHelp(layer)))
                        } else {
                            Image(systemName: info.symbol)
                                .font(.system(size: 12))
                                .foregroundStyle(Palette.text3)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(width: 18)
                    if isLive {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: info.title)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(info.isMissing ? Palette.text3 : Palette.accent)
                                .strikethrough(info.isMissing)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .help(Text(verbatim: info.fileHelp))
                            HStack(spacing: 6) {
                                Pill(
                                    text: String(localized: "Đang chiếu"), foreground: Palette.onAccent,
                                    background: Palette.accent
                                )
                                .scaleEffect(0.9, anchor: .leading)
                                subtitleText(info)
                            }
                        }
                    } else {
                        HStack(spacing: 6) {
                            Text(verbatim: info.title)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(info.isMissing ? Palette.text3 : Palette.text)
                                .strikethrough(info.isMissing)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .layoutPriority(1)
                                .help(Text(verbatim: info.fileHelp))
                            if stage == .next {
                                Text("Kế tiếp")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(Palette.accent)
                                    .padding(.horizontal, 5)
                                    .frame(height: 16)
                                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.accentLine))
                            }
                            fittingSubtitle(info)
                        }
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 6) {
                        if isLive {
                            Lamp(style: .breathing(Palette.accent))
                                .accessibilityLabel(Text("On screen"))
                        }
                        actionMarks(isSelected: isSelected)
                        pageTimingMark(isSelected: isSelected)
                        if info.isLoop {
                            Pill(
                                text: String(localized: "Vòng"), foreground: Palette.text2, background: Palette.bgRaised
                            )
                            .help(Text("Vòng tự lặp, bấm mục khác là rời vòng"))
                        } else if isLive {
                            LiveItemClock(
                                duration: item.plannedDuration, startedAt: environment.actualStart(of: item.id))
                        } else {
                            Text(verbatim: PlanSchedule.durationText(item.plannedDuration))
                                .font(Typography.numberSmall)
                                .foregroundStyle(Palette.text3)
                        }
                    }
                }
                .padding(.leading, 14)
                .padding(.trailing, 12)
                .padding(.vertical, isLive ? 7 : 4)
                .frame(minHeight: isLive ? 52 : 32)
                .overlay(alignment: .bottom) {
                    if isLive {
                        LiveItemProgress(
                            duration: item.plannedDuration, startedAt: environment.actualStart(of: item.id))
                    }
                }
            }
        }
        .background {
            // Phuoc 2026-12-20 (góp ý trên mẫu `design/input-sources-compact.html`): dòng đang chiếu nổi bằng chữ cam
            // đậm và dải gradient cam chạy liên tục, không viền trái.
            if isLive {
                LiveRowSweep()
            } else {
                // Viền liền bốn góc, thụt trong khay, không vạch trái (Phuoc 2026-12-30 "bị mất ở góc").
                RowHighlight(
                    fill: rowBackground(isSelected: isSelected),
                    stroke: isSelected || isBrowsed ? Palette.accentLine : nil)
            }
        }
        .padding(.vertical, isLive ? 4 : 0)
        .opacity(stage == .past && !isSelected ? 0.5 : 1)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            environment.selectPlanItem(item)
        }
        .help(Text(verbatim: info.subtitle.isEmpty ? info.title : info.title + " · " + info.subtitle))
        .contextMenu { contextMenu }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func rowBackground(isSelected: Bool) -> Color {
        if stage == .live { return Palette.accentSoft }
        if isSelected { return Palette.accentSoft }
        return isHovered ? Palette.bgHover : Color.clear
    }

    /// Dấu hành động theo mục (TD.9): mỗi loại một biểu tượng, bấm mở bảng, di chuột thấy câu đầy đủ.
    /// Dòng thường: nhãn phụ rút dần theo chỗ trống, không để còn một chữ cái (Phuoc duyệt mẫu
    /// `nhan-loai-muc` 30/12): đủ thì "Bài hát · 8 trang", hẹp thì "8 trang", hẹp nữa thì ẩn. Biểu tượng bên trái và
    /// chú giải khi rê vẫn cho biết đủ.
    private func fittingSubtitle(_ info: PlanItemInfo) -> some View {
        ViewThatFits(in: .horizontal) {
            subtitleText(info).fixedSize()
            if !info.shortSubtitle.isEmpty {
                subtitleText(info, text: info.shortSubtitle).fixedSize()
            }
            Color.clear.frame(width: 0, height: 0)
        }
    }

    private func subtitleText(_ info: PlanItemInfo, text: String? = nil) -> some View {
        Text(verbatim: text ?? info.subtitle)
            .font(Typography.small)
            .foregroundStyle(info.isMissing ? Palette.late : Palette.text3)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    static func layerHelp(_ layer: LayerTagKind) -> String {
        layer == .audio ? "Phát ở hàng Âm thanh" : UIText.s("Lên lớp %@", "\(layer.title)")
    }

    /// Biểu tượng đồng hồ nhỏ cho bài có nhịp trang đã ghi (TA.6 PR 3, mẫu `design/live-follow.html`).
    @ViewBuilder private func pageTimingMark(isSelected: Bool) -> some View {
        if case .presentation(let entry) = item, let library = environment.library,
            !library.pageTimings(for: entry.presentationID).isEmpty
        {
            Image(systemName: "clock")
                .font(.system(size: 10))
                .foregroundStyle(isSelected ? Palette.text2 : Palette.text3)
                .help(Text("Có nhịp trang đã ghi"))
                .accessibilityLabel(Text("Có nhịp trang đã ghi"))
        }
    }

    @ViewBuilder private func actionMarks(isSelected: Bool) -> some View {
        let marks = ItemActionText.marks(item, environment: environment)
        if !marks.isEmpty {
            Button {
                environment.openItemActions(for: item.id)
            } label: {
                HStack(spacing: 3) {
                    ForEach(marks, id: \.self) { mark in
                        Image(systemName: mark.icon)
                            .font(.system(size: 10))
                            .foregroundStyle(
                                mark.isMissing ? Palette.late : (isSelected ? Palette.text2 : Palette.text3))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.hoverPlain)
            .help(Text(verbatim: ItemActionText.tooltip(item, environment: environment)))
            .accessibilityLabel(Text("Hành động của mục"))
        }
    }

    /// Đang khoá khi đang nhóm: các lệnh sửa mục mờ đi (TD.2). "Sửa bài hát…" vẫn được.
    private var locked: Bool { environment.isActivePlanLocked }

    @ViewBuilder private var contextMenu: some View {
        switch item {
        case .header(let header):
            Button("Rename…") {
                onPrompt(
                    TextPrompt(kind: .rename(item.id), title: "Rename item", confirm: "Rename", initial: header.title))
            }
            .disabled(locked)
        case .note(let note):
            Button("Edit note…") {
                onPrompt(TextPrompt(kind: .rename(item.id), title: "Edit note", confirm: "Save", initial: note.text))
            }
            .disabled(locked)
        case .presentation(let presentation):
            let document = environment.library?.presentations[presentation.presentationID]
            let isContent = document?.kind == .generic
            Button {
                environment.requestEdit(presentation.presentationID)
            } label: {
                Text(verbatim: isContent ? String(localized: "Sửa…") : String(localized: "Sửa bài hát…"))
            }
            .disabled(document == nil)
            if isContent {
                // Phuoc 2026-12-30: đổi bộ Nội dung trong Chương trình thành Bài hát ngay từ dòng mục, như menu kệ
                // Nội dung (T1.26). Sửa thông tin bộ, không sửa chương trình, nên vẫn dùng được khi đang khoá.
                Button {
                    environment.convertContentToSong(presentation.presentationID)
                } label: {
                    Text("Chuyển thành Bài hát")
                }
            }
            // TD.6: việc làm khi tới giờ bắt đầu của chương trình mà mục này đang chiếu.
            Picker(
                selection: Binding(
                    get: { presentation.atPlannedStart },
                    set: { environment.setAtPlannedStart($0, for: item.id) })
            ) {
                Text("Không làm gì").tag(PlannedStartBehavior?.none)
                Divider()
                Text("Chờ bấm (báo trên màn điều khiển)").tag(PlannedStartBehavior?.some(.wait))
                Text("Dừng ở trang đang chiếu").tag(PlannedStartBehavior?.some(.stop))
                Text("Sang mục kế").tag(PlannedStartBehavior?.some(.goNext))
            } label: {
                Text("Khi tới giờ bắt đầu")
            }
            .disabled(locked)
            Divider()
        case .media(let media):
            Button {
                onPrompt(
                    TextPrompt(
                        kind: .rename(item.id), title: "Đổi tên mục (để trống là tên tệp)", confirm: "Rename",
                        initial: media.title ?? ""))
            } label: {
                Text("Đổi tên…")
            }
            .disabled(locked)
            Picker(
                selection: Binding(
                    get: { media.layer },
                    set: { environment.setPlanItemLayer($0, for: item.id) })
            ) {
                Text("Lớp Clip (trên chữ)").tag(LayerKind?.some(.clip))
                Text("Lớp Nền").tag(LayerKind?.some(.background))
                Text("Lớp phủ").tag(LayerKind?.some(.overlay))
                Divider()
                Text("Thay trang (toàn màn)").tag(LayerKind?.none)
            } label: {
                Text("Chiếu ở lớp")
            }
            .disabled(locked)
            // T1.19 PR 3b: chỉ mục video chiếu thay trang; mục có lớp chiếu riêng không thay trang nên không tự sang.
            if media.layer == nil, environment.library?.media[media.mediaID]?.kind == .video {
                Picker(
                    selection: Binding(
                        get: { media.advanceOnEnd == true },
                        set: { environment.setPlanItemAdvanceOnEnd($0, for: item.id) })
                ) {
                    Text("Dừng ở khung cuối").tag(false)
                    Text("Sang mục kế").tag(true)
                } label: {
                    Text("Khi phát hết")
                }
                .disabled(locked)
            }
        case .scripture:
            EmptyView()
        }
        if item.isLiveable {
            // TD.9: bảng thay dòng "Cảnh khi vào mục" cũ (Cảnh Màn LED nằm trong bảng).
            Button {
                environment.openItemActions(for: item.id)
            } label: {
                Text("Hành động của mục…")
            }
        }
        Menu("Planned duration") {
            // Dấu chọn ở thời lượng hiện có của mục (T1.15 PR 2 mục 6); số lẻ (vd. 7 phút) cũng hiện để thấy giá trị.
            let current = item.plannedDuration.flatMap { $0 > 0 ? max(1, Int(saturating: ($0 / 60).rounded())) : nil }
            let choices = [1, 2, 3, 4, 5, 8, 10, 15, 20, 30, 45, 60]
            ForEach((choices + [current].compactMap { $0 }.filter { !choices.contains($0) }).sorted(), id: \.self) {
                minutes in
                Toggle(
                    String(format: String(localized: "%lld min"), minutes),
                    isOn: Binding(
                        get: { current == minutes },
                        set: { _ in environment.setPlannedDuration(minutes: minutes, for: item.id) }))
            }
            Divider()
            Toggle(
                "No duration",
                isOn: Binding(
                    get: { current == nil },
                    set: { _ in environment.setPlannedDuration(minutes: nil, for: item.id) }))
        }
        .disabled(locked)
        Divider()
        Button("Remove from service plan") {
            environment.removePlanItem(item.id)
        }
        .disabled(locked)
        if locked {
            Divider()
            Text("Đang khoá khi đang nhóm. Bấm ⌘L để mở khoá.")
        }
    }
}

/// "còn 2:15" của mục đang chiếu (T1.25 mục 0 điểm 11); quá giờ thì "quá 0:40" màu cảnh báo; chưa đặt thời lượng thì
/// "đã 3:05".
struct LiveItemClock: View {
    let duration: Double?
    let startedAt: Date?

    var body: some View {
        // Canvas trên chỗ cố định (`TickingText`): đổi chữ mỗi giây không dàn lại cửa sổ.
        TickingText(
            interval: 1, font: TickingText.mono(12, .semibold), color: Palette.accent,
            widthSample: Self.widthSample,
            tint: { date in state(at: date).isOver ? Palette.late : Palette.accent },
            text: { date in state(at: date).text })
    }

    /// Nhãn dài nhất trong "đã", "quá", "còn" (theo ngôn ngữ giao diện) cộng đồng hồ 99:59.
    private static var widthSample: String {
        let prefix =
            [String(localized: "đã "), String(localized: "quá "), String(localized: "còn ")]
            .max { $0.count < $1.count } ?? ""
        return TickingText.digitSample(prefix + LayerRow.clock(5_999))
    }

    private func state(at date: Date) -> (text: String, isOver: Bool) {
        Self.text(duration: duration, elapsed: date.timeIntervalSince(startedAt ?? date))
    }

    static func text(duration: Double?, elapsed: Double) -> (text: String, isOver: Bool) {
        let elapsed = max(0, elapsed)
        guard let duration, duration > 0 else { return (UIText.s("đã %@", LayerRow.clock(elapsed)), false) }
        if elapsed > duration {
            return (UIText.s("quá %@", LayerRow.clock(elapsed - duration)), true)
        }
        return (UIText.s("còn %@", LayerRow.clock(duration - elapsed)), false)
    }
}

/// Vạch tiến độ 3 px ở đáy mục đang chiếu; chưa đặt thời lượng thì không vẽ.
private struct LiveItemProgress: View {
    let duration: Double?
    let startedAt: Date?

    var body: some View {
        if let duration, duration > 0, let startedAt {
            // Vẽ ngoài SwiftUI theo nhịp (``TickingProgressStripe``): không dàn lại cửa sổ mỗi giây.
            TickingProgressStripe(
                interval: 1, track: Palette.lineStrong, fill: Palette.accent,
                fillTint: { date in date.timeIntervalSince(startedAt) >= duration ? Palette.late : Palette.accent },
                fraction: { date in date.timeIntervalSince(startedAt) / duration }
            )
            .frame(height: 3)
            .accessibilityHidden(true)
        }
    }
}

/// Tiêu đề, dòng phụ và biểu tượng của một mục chương trình.
@MainActor struct PlanItemInfo {
    var title: String
    var subtitle: String
    var symbol: String
    var isMissing = false
    /// Vòng trước giờ nhóm (TD.6): biểu tượng lặp, dòng phụ "Lặp 6 trang · tới 8:50 thì chờ bấm", nhãn "Vòng".
    var isLoop = false
    /// Lớp mục lên khi bấm (Phuoc 2026-12-20 "Đang thiếu thông tin lớp nào, thời lượng, loại"): nhãn lớp màu ở cột
    /// phải dòng. Tiêu đề, ghi chú không có lớp.
    var layer: LayerTagKind?
    /// Tên tệp của mục media (rê chuột lên tên đã đổi thì hiện).
    var fileName: String?

    /// Nhãn phụ bỏ phần loại đầu ("Bài hát · 8 trang" thành "8 trang") cho dòng hẹp; mục thiếu giữ nguyên.
    var shortSubtitle: String {
        if isMissing { return subtitle }
        let parts = subtitle.components(separatedBy: " · ")
        return parts.count > 1 ? parts.dropFirst().joined(separator: " · ") : ""
    }

    /// Chú thích khi rê chuột lên tên: tên tệp nếu mục media đã đổi tên.
    var fileHelp: String {
        guard let fileName, fileName != title else { return "" }
        return UIText.s("Tệp: %@", "\(fileName)")
    }

    /// "Lặp 6 trang · tới 8:50 thì chờ bấm".
    static func loopSubtitle(slides: Int, start: Date?, behavior: PlannedStartBehavior?) -> String {
        var text = UIText.s("Lặp %@ trang", "\(slides)")
        if let start, let behavior {
            let verb =
                switch behavior {
                case .wait: String(localized: "chờ bấm")
                case .stop: String(localized: "dừng")
                case .goNext: String(localized: "sang mục kế")
                }
            text += UIText.s(" · tới %@ thì %@", "\(LiveClock.shortTime(start))", "\(verb)")
        }
        return text
    }

    init(item: ServicePlanItem, environment: AppEnvironment) {
        let library = environment.library
        let source = environment.activePlan.map { LiveSource.planItem(planID: $0.id, itemID: item.id) }
        let sequence = item.isLiveable ? environment.sequence(for: source) : nil
        let notFound = String(localized: "Not found")
        switch item {
        case .header(let header):
            title = header.title
            subtitle = ""
            symbol = "textformat"
        case .note(let note):
            title = note.text
            subtitle = String(localized: "Note")
            symbol = "text.alignleft"
        case .presentation(let entry):
            let presentation = library?.presentations[entry.presentationID]
            title = presentation?.title ?? notFound
            layer = .slide
            symbol = presentation?.kind == .generic ? "rectangle.stack" : "music.note"
            let kind = presentation?.kind == .generic ? String(localized: "Presentation") : String(localized: "Song")
            if let sequence, environment.isPreServiceLoop(item) {
                isLoop = true
                symbol = "repeat"
                subtitle = Self.loopSubtitle(
                    slides: sequence.slides.count, start: environment.activePlanStartDate,
                    behavior: entry.atPlannedStart)
            } else if let sequence {
                subtitle = kind + " · " + String(format: String(localized: "%lld slides"), sequence.slides.count)
            } else {
                subtitle = notFound
                isMissing = true
            }
        case .scripture(let entry):
            title = sequence?.title ?? entry.reference
            layer = .slide
            symbol = "book"
            let name = environment.translations.first { $0.code.lowercased() == entry.translation.lowercased() }?.name
            if sequence != nil {
                subtitle = String(localized: "Bible") + " · " + (name ?? entry.translation)
            } else {
                subtitle = notFound
                isMissing = true
            }
        case .media(let entry):
            let info = library?.media[entry.mediaID]
            let file = info?.originalName ?? entry.mediaID.rawValue
            fileName = file
            title = entry.displayTitle(fallback: file)
            symbol = info?.kind == .image ? "photo" : info?.kind == .audio ? "waveform" : "film"
            // Media không chọn lớp riêng thì chiếu thay trang, tức lớp Trang chiếu.
            layer = info?.kind == .audio ? .audio : entry.layer.flatMap(LayerTagKind.init(layer:)) ?? .slide
            if let info {
                var parts = [info.kind == .image ? String(localized: "Picture") : String(localized: "Video")]
                if let duration = info.duration {
                    parts.append(LibraryRows.duration(duration))
                }
                subtitle = parts.joined(separator: " · ")
            } else {
                subtitle = notFound
                isMissing = true
            }
        }
        if item.isLiveable && sequence == nil {
            isMissing = true
            subtitle = notFound
        } else if let lookID = item.lookID {
            let name = environment.availableLooks(for: .program, includingRemoved: true).first { $0.id == lookID }?.name
            subtitle += String(localized: " · Cảnh: ") + (name ?? String(localized: "đã xoá"))
        }
    }
}

/// Kéo một dòng thư viện: chuỗi "trinhchieu:<loại>:<mã>" (bộ trình chiếu, media, Kinh Thánh).
enum LibraryDrag {
    static let prefix = "trinhchieu:"
    static let presentationPrefix = prefix + "presentation:"
    private static let mediaPrefix = prefix + "media:"
    private static let slidePrefix = prefix + "slide:"

    /// Mã media trong các mã kéo: thẻ media (mã trần) hay dòng media ở Thư viện. Thẻ Cảnh, bài, trang, Nguồn vào… (mã
    /// có loại đứng trước dấu hai chấm) bị bỏ, để chỗ nhận media không coi chúng là một media lạ.
    static func mediaIDs(in payloads: [String]) -> [MediaID] {
        payloads.compactMap { payload in
            let value = payload.hasPrefix(mediaPrefix) ? String(payload.dropFirst(mediaPrefix.count)) : payload
            return value.isEmpty || value.contains(":") ? nil : MediaID(value)
        }
    }

    /// Mã kéo của một thẻ trang: "trinhchieu:slide:<mã bài>|<mã trang>" (T1.31, thả lên nút Cảnh).
    static func slidePayload(presentationID: UUID, slideID: UUID) -> String {
        slidePrefix + presentationID.uuidString + "|" + slideID.uuidString
    }

    static func slide(from payload: String) -> (presentationID: UUID, slideID: UUID)? {
        guard payload.hasPrefix(slidePrefix) else { return nil }
        let parts = payload.dropFirst(slidePrefix.count).split(separator: "|").map { UUID(uuidString: String($0)) }
        guard parts.count == 2, let presentationID = parts[0], let slideID = parts[1] else { return nil }
        return (presentationID, slideID)
    }

    static func payload(for row: LibraryRow) -> String? {
        switch row.source {
        case .presentation(let id, _):
            return presentationPrefix + id.uuidString
        case .media(let id):
            return mediaPrefix + id.rawValue
        case .scripture(let translation, let reference):
            return prefix + "scripture:" + translation + "|" + reference
        case .planItem, nil:
            return nil
        }
    }

    @MainActor static func row(from payload: String, environment: AppEnvironment) -> LibraryRow? {
        guard payload.hasPrefix(prefix) else { return nil }
        let body = payload.dropFirst(prefix.count)
        guard let colon = body.firstIndex(of: ":") else { return nil }
        let kind = body[..<colon]
        let value = String(body[body.index(after: colon)...])
        switch kind {
        case "presentation":
            guard let id = UUID(uuidString: value), let presentation = environment.library?.presentations[id] else {
                return nil
            }
            return LibraryRows.row(for: presentation)
        case "media":
            guard let info = environment.library?.media[MediaID(value)] else { return nil }
            return LibraryRows.row(for: info)
        case "scripture":
            let parts = value.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return nil }
            return LibraryRow(
                id: value, leading: .symbol("book"), title: parts[1], subtitle: parts[0],
                source: .scripture(translation: parts[0], reference: parts[1]))
        default:
            return nil
        }
    }
}

/// Nền của dòng đang chiếu (Phuoc 2026-12-20, góp ý trên mẫu `design/input-sources-compact.html`; sửa theo mẫu
/// `design/ui-fix-0926.html`: "Gradient đỏ cam trôi từ trái qua phải, mờ dần bên phải"): dải liền từ mép trái sang mép
/// phải khung, không bo, nhạt dần về mép phải. Hai lớp: nền tĩnh đỏ cam sang cam, và một sóng sáng mềm (đường cos,
/// không mép gắt) trôi từ trái sang phải, một vòng 7 giây. Sóng chạy bằng hoạt ảnh Core Animation (``LiveRowWaveView``):
/// bộ ghép hình của macOS dời lớp, tiến trình Hệ thống không phải tính lại khung nhìn mỗi khung hình như hoạt ảnh lặp
/// của SwiftUI (T1.16: dòng đang chiếu hiện suốt buổi nhóm, nên đây là chi phí lúc đứng yên). Giảm chuyển động thì
/// sóng đứng yên.
struct LiveRowSweep: View {
    /// `false`: không mờ về mép phải, cam giữ 18% tới hết dòng (nút lớp ở ô Lớp, Phuoc 2026-12-30 "Đặc tới cuối nút").
    var fades = true
    /// `false`: sóng đứng yên (lớp tạm dừng).
    var moves = true
    /// Cam rực hơn cho dòng đang lên ở ô Lớp (Phuoc 2026-12-30 21:34 "Màu dải active rõ rực hơn").
    var vivid = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Đỏ cam ở đầu dải, đi cùng màu cam chủ đạo (không dùng hồng của Tập dượt).
    static let redOrange = Color(red: 0xE8 / 255, green: 0x48 / 255, blue: 0x34 / 255)

    /// Dải đứng yên, không sóng: dòng tạm dừng hay đã hết ở ô Lớp đang lên màn.
    static var still: some View {
        LinearGradient(
            stops: [
                .init(color: redOrange.opacity(0.22), location: 0),
                .init(color: Palette.accent.opacity(0.12), location: 0.45),
                .init(color: Palette.accent.opacity(0.04), location: 1),
            ], startPoint: .leading, endPoint: .trailing
        )
        .mask { LiveRowWaveView.fadeGradient }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            LinearGradient(
                stops: [
                    .init(color: Self.redOrange.opacity(vivid ? 0.52 : 0.30), location: 0),
                    .init(color: Palette.accent.opacity(vivid ? 0.38 : 0.18), location: 0.45),
                    .init(color: Palette.accent.opacity(vivid ? 0.30 : fades ? 0.06 : 0.18), location: 1),
                ], startPoint: .leading, endPoint: .trailing
            )
            .mask { fades ? LiveRowWaveView.fadeGradient : LiveRowWaveView.solidGradient }
            LiveRowWaveRepresentable(animates: moves && !reduceMotion, fades: fades)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct LiveRowWaveRepresentable: NSViewRepresentable {
    var animates: Bool
    var fades = true

    func makeNSView(context: Context) -> LiveRowWaveView {
        LiveRowWaveView()
    }

    func updateNSView(_ view: LiveRowWaveView, context: Context) {
        view.animates = animates
        view.fades = fades
    }
}

/// Sóng sáng của dòng đang chiếu: một `CAGradientLayer` rộng gấp đôi dòng (hai chu kỳ giống nhau để nối liền khi
/// lặp), dời từ −bề ngang về 0 trong 7 giây, lặp mãi; mặt nạ nhạt dần về mép phải như nền.
final class LiveRowWaveView: NSView {
    static let period: CFTimeInterval = 7
    private static let animationKey = "sweep"

    /// Mặt nạ nhạt dần về mép phải, dùng chung cho nền (SwiftUI) và sóng (Core Animation).
    static var fadeGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .black, location: 0), .init(color: .black, location: 0.6),
                .init(color: .black.opacity(0.15), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
    }

    /// Mặt nạ không mờ (nút lớp ở ô Lớp).
    static var solidGradient: LinearGradient {
        LinearGradient(colors: [.black, .black], startPoint: .leading, endPoint: .trailing)
    }

    var animates = true {
        didSet {
            guard animates != oldValue else { return }
            restartAnimation()
        }
    }

    /// `false`: sóng không mờ về mép phải.
    var fades = true {
        didSet {
            guard fades != oldValue else { return }
            layer?.mask = fades ? fade : nil
        }
    }

    private let wave = CAGradientLayer()
    private let fade = CAGradientLayer()
    private var animatedWidth: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        let color = CGColor(srgbRed: 0xE8 / 255, green: 0x48 / 255, blue: 0x34 / 255, alpha: 1)
        // Hai chu kỳ sóng cos trên bề ngang gấp đôi dòng (17 điểm như bản SwiftUI).
        let steps = (0...16).map { Double($0) / 16 }
        wave.colors = steps.map { location in
            color.copy(alpha: 0.18 * (1 - cos(location * 4 * .pi)) / 2) ?? color
        }
        wave.locations = steps.map { NSNumber(value: $0) }
        wave.startPoint = CGPoint(x: 0, y: 0.5)
        wave.endPoint = CGPoint(x: 1, y: 0.5)
        wave.anchorPoint = .zero
        fade.colors = [
            CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 0.15),
        ]
        fade.locations = [0, 0.6, 1]
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.addSublayer(wave)
        layer?.mask = fade
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        let width = max(bounds.width, 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        wave.bounds = CGRect(x: 0, y: 0, width: width * 2, height: bounds.height)
        wave.position = CGPoint(x: -width, y: 0)
        CATransaction.commit()
        if width != animatedWidth {
            restartAnimation()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Core Animation bỏ hoạt ảnh khi lớp rời cây hiển thị: gắn lại khi về cửa sổ.
        if window != nil {
            restartAnimation()
        }
    }

    private func restartAnimation() {
        wave.removeAnimation(forKey: Self.animationKey)
        let width = max(bounds.width, 1)
        animatedWidth = width
        guard animates, window != nil else { return }
        let animation = CABasicAnimation(keyPath: "position.x")
        animation.fromValue = -width
        animation.toValue = 0
        animation.duration = Self.period
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        animation.isRemovedOnCompletion = false
        wave.add(animation, forKey: Self.animationKey)
    }
}

/// Khoá tự kiểm phần Nội dung: chương trình và Cảnh của từng đầu ra.
private struct AutoCheckKey: Equatable {
    var plan: ServicePlan?
    var looks: [OutputTarget: UUID]
}
